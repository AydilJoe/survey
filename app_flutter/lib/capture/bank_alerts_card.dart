/// Settings → Bank alerts (#bank-alerts-card, the quick-add switch) and
/// Your own accounts (#own-accounts-card, renderOwnAccounts). The alerts
/// part is Android only; own accounts show wherever names were saved
/// (statement import uses them too).
library;

import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'capture_channel.dart';
import 'capture_queue.dart' show coerceOwnAccounts;
import 'capture_sheets.dart';

class BankAlertsCard extends StatefulWidget {
  const BankAlertsCard({
    super.key,
    required this.state,
    required this.onChanged,
  });

  final DuitfulState state;

  /// Saves the vault after a name was removed.
  final Future<void> Function() onChanged;

  @override
  State<BankAlertsCard> createState() => _BankAlertsCardState();
}

class _BankAlertsCardState extends State<BankAlertsCard>
    with WidgetsBindingObserver {
  bool? _access;
  bool? _quick;

  CaptureKit get _kit => captureKit;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android's settings: the access may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (!_kit.available) return;
    final a = await _kit.isEnabled();
    final q = await _kit.quickAddOn();
    if (mounted) {
      setState(() {
        _access = a;
        _quick = q;
      });
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _setQuick(bool on) async {
    setState(() => _quick = on);
    final shown = await _kit.setQuickAdd(on);
    if (!mounted) return;
    if (on && !shown) {
      _say(
        tr(
          'Notifications are off for Duitful — turn them on in Android settings first.',
        ),
      );
      await _kit.setQuickAdd(false);
      if (mounted) setState(() => _quick = false);
      return;
    }
    if (on) _say(tr('Quick add is in your notification shade'));
  }

  Future<void> _remove(String name) async {
    final st = widget.state.raw;
    st['ownAccounts'] = coerceOwnAccounts(st['ownAccounts'])
        .where((n) => n != name)
        .toList();
    setState(() {});
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final names = coerceOwnAccounts(widget.state.raw['ownAccounts']);
    final alerts = _kit.available;
    if (!alerts && names.isEmpty) return const SizedBox.shrink();
    return LedgerCard(
      key: const Key('settings-bank-alerts'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              alerts ? tr('Bank alerts') : tr('Your own accounts'),
              style: DuitfulType.title(c).copyWith(fontSize: 17),
            ),
          ),
          if (alerts) ...[
            const SizedBox(height: 6),
            Text(
              _access == null
                  ? ''
                  : _access!
                  ? tr(
                      'On. Alerts with an amount become cards on Home for you to check.',
                    )
                  : tr('Off. Duitful can read alerts from your bank apps.'),
              key: const Key('capture-access-status'),
              style: DuitfulType.label(c, size: 14),
            ),
            if (_access == false)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: DuitfulButton(
                  key: const Key('capture-allow'),
                  label: tr('Allow access'),
                  onPressed: _kit.openSettings,
                ),
              ),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const Key('pref-quickadd-notif'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr('Quick add from the notification shade'),
                  style: DuitfulType.body(c, size: 15),
                ),
                subtitle: Text(
                  tr(
                    "Type an amount from the notification shade. You review it before it's added.",
                  ),
                  style: DuitfulType.label(c),
                ),
                value: _quick ?? false,
                onChanged: Haptics.ticked(_quick == null ? null : _setQuick),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DuitfulButton(
                  key: const Key('capture-check-open'),
                  label: tr('Check auto-capture'),
                  look: ButtonLook.ghost,
                  onPressed: () => showCaptureCheckSheet(
                    context,
                    diag: widget.state.raw['captureDiag'],
                    say: _say,
                  ),
                ),
                DuitfulButton(
                  key: const Key('capture-share-open'),
                  label: tr('Share the wording'),
                  look: ButtonLook.ghost,
                  onPressed: () => showCaptureShareSheet(context),
                ),
              ],
            ),
          ],
          if (names.isNotEmpty) ...[
            if (alerts) ...[
              const SizedBox(height: 16),
              Text(
                tr('Your own accounts'),
                style: DuitfulType.body(
                  c,
                  size: 15,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              tr('Transfers to these names count as moves, not spending.'),
              style: DuitfulType.label(c),
            ),
            for (final n in names)
              Row(
                key: Key('own-account-$n'),
                children: [
                  Expanded(
                    child: Text(n, style: DuitfulType.body(c, size: 15)),
                  ),
                  Semantics(
                    label: tr('Remove {name}', {'name': n}),
                    excludeSemantics: true,
                    button: true,
                    child: DuitfulButton(
                      key: Key('own-remove-$n'),
                      label: tr('Remove'),
                      look: ButtonLook.ghost,
                      onPressed: () => _remove(n),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
