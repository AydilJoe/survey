/// Day 3 on the phone: the first time Duitful asks to notify, on Home with
/// a reason instead of by the OS on top of setup (#reminder-ask in
/// app/index.html). A yes asks the phone, then for the due days that are
/// missing, because a reminder with no date never fires.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show fieldBox;
import '../data/reminders.dart';
import '../data/state.dart';
import '../reminders/reminder_sync.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import '../i18n.dart';
import '../usage/usage.dart' show track;

enum _Phase { checking, offer, dates, blocked, closed }

class ReminderAskCard extends StatefulWidget {
  const ReminderAskCard({
    super.key,
    required this.state,
    required this.now,
    required this.reminders,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;
  final ReminderSync reminders;

  /// Saves the vault (which reschedules the reminders).
  final VoidCallback onChanged;
  final void Function(String) say;

  @override
  State<ReminderAskCard> createState() => _ReminderAskCardState();
}

class _ReminderAskCardState extends State<ReminderAskCard> {
  _Phase _phase = _Phase.checking;
  bool _busy = false;
  List<UndatedRow> _rows = const [];
  final Map<UndatedRow, TextEditingController> _days = {};

  @override
  void initState() {
    super.initState();
    if (!reminderAskDue(widget.state, widget.now)) {
      _phase = _Phase.closed;
      return;
    }
    // Someone who already allowed notifications has nothing to be asked.
    widget.reminders.scheduler.granted().then((ok) {
      if (!mounted) return;
      if (ok) {
        _finish();
      } else {
        setState(() => _phase = _Phase.offer);
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    for (final c in _days.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _finish() {
    if (widget.state.raw['reminderAskDone'] != true) {
      widget.state.raw['reminderAskDone'] = true;
      widget.onChanged();
    }
    if (mounted) setState(() => _phase = _Phase.closed);
  }

  Future<void> _yes() async {
    setState(() => _busy = true);
    final ok = await widget.reminders.sync(widget.state, ask: true);
    track('permission', {
      'kind': 'reminders',
      'result': ok ? 'on' : 'blocked',
      'where': 'home_card',
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      widget.state.raw['reminderAskDone'] = true;
      widget.onChanged();
      setState(() => _phase = _Phase.blocked);
      return;
    }
    final rows = reminderAskUndated(widget.state, widget.now);
    if (rows.isEmpty) {
      _finish();
      widget.say(tr('Reminders are on — 9am on each due date.'));
      return;
    }
    setState(() {
      _rows = rows;
      for (final r in rows) {
        _days[r] = TextEditingController();
      }
      _phase = _Phase.dates;
    });
  }

  void _no() {
    track('permission', {
      'kind': 'reminders',
      'result': 'later',
      'where': 'home_card',
    });
    _finish();
    widget.say(
      tr('No reminders. You can turn them on in Settings → Reminders.'),
    );
  }

  void _saveDays() {
    final set = applyAskDays(widget.state, {
      for (final e in _days.entries) e.key: e.value.text,
    });
    _finish(); // saves, which reschedules with the new dates
    widget.say(
      set == 0
          ? tr('Reminders are on. Add a due day to a bill or debt any time.')
          : set == 1
          ? '1 reminder set — 9am on the day.'
          : tr('{n} reminders set — 9am on the day.', {'n': set}),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_phase == _Phase.closed || _phase == _Phase.checking) {
      return const SizedBox.shrink();
    }
    final c = DuitfulColors.of(context);
    final title = switch (_phase) {
      _Phase.dates => tr('Reminders are on. When is each one due?'),
      _Phase.blocked => tr('Reminders can’t reach you yet'),
      _ => tr('Want a nudge on the day payments are due?'),
    };
    Text body(String s) => Text(s, style: DuitfulType.label(c, size: 14));
    Widget actions(List<Widget> b) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(spacing: 8, runSpacing: 8, children: b),
    );
    return LedgerCard(
      key: const Key('reminder-ask'),
      color: c.classic ? null : c.cardSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!c.classic) ...[
                GlyphBubble(
                  glyph: Glyph.monthly,
                  fill: c.card,
                  ink: c.text,
                  size: 36,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: DuitfulType.title(c)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_phase == _Phase.offer) ...[
            body(tr('A 9am reminder on each due date.')),
            actions([
              DuitfulButton(
                key: const Key('reminder-ask-yes'),
                label: tr('Turn on reminders'),
                busy: _busy,
                onPressed: _yes,
              ),
              DuitfulButton(
                key: const Key('reminder-ask-no'),
                label: tr('Not now'),
                look: ButtonLook.ghost,
                onPressed: _no,
              ),
            ]),
          ],
          if (_phase == _Phase.dates) ...[
            body(
              tr(
                'Which day of the month is each one due? Leave blank to skip.',
              ),
            ),
            const SizedBox(height: 8),
            for (final r in _rows)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.name,
                        overflow: TextOverflow.ellipsis,
                        style: DuitfulType.body(c, size: 15),
                      ),
                    ),
                    SizedBox(
                      width: 88,
                      child: Semantics(
                        label: tr('Day of the month {name} is due', {
                          'name': r.name,
                        }),
                        child: TextField(
                          key: Key('reminder-ask-day-${r.id}'),
                          controller: _days[r],
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          style: DuitfulType.body(c, size: 15.2),
                          decoration: fieldBox(c, hint: tr('Day')),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            actions([
              DuitfulButton(
                key: const Key('reminder-ask-save'),
                label: tr('Save due dates'),
                onPressed: _saveDays,
              ),
              DuitfulButton(
                key: const Key('reminder-ask-later'),
                label: tr('Later'),
                look: ButtonLook.ghost,
                onPressed: _finish,
              ),
            ]),
          ],
          if (_phase == _Phase.blocked) ...[
            body(
              tr(
                'Notifications are off for Duitful. Turn them on in your '
                'phone’s Settings → Apps → Duitful → Notifications, then tap '
                'Allow notifications in Settings → Reminders here.',
              ),
            ),
            actions([
              DuitfulButton(
                key: const Key('reminder-ask-ok'),
                label: tr('OK'),
                look: ButtonLook.ghost,
                onPressed: _finish,
              ),
            ]),
          ],
        ],
      ),
    );
  }
}
