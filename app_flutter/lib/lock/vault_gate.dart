/// Shows the lock screen until the vault is open, then the app; locks again
/// after [kAutoLockAfter] in the background, and offers fingerprint / face
/// unlock once after a passcode unlock (maybeOfferBiometric).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../backup/cloud_card.dart' show offerNewerBackup;
import '../data/vault.dart';
import '../shell/app_shell.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'lock_screen.dart';
import 'restore.dart';
import '../i18n.dart';

class VaultGate extends StatefulWidget {
  const VaultGate({super.key, required this.vault, this.now});

  final VaultController vault;

  /// Fixed "now" for tests.
  final DateTime? now;

  @override
  State<VaultGate> createState() => _VaultGateState();
}

class _VaultGateState extends State<VaultGate> {
  late final AppLifecycleListener _life;
  bool _offering = false;
  bool _cloudChecked = false;

  /// checkDriveOnBoot: once per unlock, after the other first questions.
  void _maybeCloud() {
    final v = widget.vault;
    final cloud = v.cloud;
    if (_cloudChecked || cloud == null || !v.unlocked) return;
    _cloudChecked = true;
    Timer(const Duration(milliseconds: 900), () {
      if (mounted && v.unlocked) offerNewerBackup(context, cloud);
    });
  }

  bool _wasOpen = false;

  /// A page or sheet opened over the app (All entries, Reports, Settings,
  /// Kira's closet) sits above this gate. When the vault locks, they close,
  /// so nothing stays readable over the lock screen.
  void _onVault() {
    final open = widget.vault.mode == LockMode.open;
    if (_wasOpen && !open && mounted) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
    _wasOpen = open;
  }

  @override
  void initState() {
    super.initState();
    _wasOpen = widget.vault.mode == LockMode.open;
    widget.vault.addListener(_onVault);
    _life = AppLifecycleListener(
      onHide: widget.vault.appHidden,
      onShow: widget.vault.appShown,
    );
  }

  @override
  void didUpdateWidget(VaultGate old) {
    super.didUpdateWidget(old);
    if (old.vault != widget.vault) {
      old.vault.removeListener(_onVault);
      widget.vault.addListener(_onVault);
      _wasOpen = widget.vault.mode == LockMode.open;
    }
  }

  @override
  void dispose() {
    widget.vault.removeListener(_onVault);
    _life.dispose();
    super.dispose();
  }

  void _maybeOffer() {
    final v = widget.vault;
    if (_offering || v.offerBiometricFor == null || !v.unlocked) return;
    _offering = true;
    Timer(const Duration(milliseconds: 1400), () async {
      if (!mounted || !v.unlocked) {
        _offering = false;
        return;
      }
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final c = DuitfulColors.of(ctx);
          return AlertDialog(
            key: const Key('bio-offer'),
            backgroundColor: c.card,
            shape: const RoundedRectangleBorder(
              borderRadius: DuitfulRadii.mdAll,
            ),
            title: Text(
              tr('Unlock with your fingerprint?'),
              style: DuitfulType.title(c).copyWith(fontSize: 19),
            ),
            content: Text(
              tr('Skip the passcode next time. Your passcode still works.'),
              style: DuitfulType.label(c, size: 14.4),
            ),
            actions: [
              DuitfulButton(
                label: tr('Not now'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              DuitfulButton(
                label: tr('Enable fingerprint unlock'),
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          );
        },
      );
      _offering = false;
      final asked = yes ?? false;
      final ok = await v.answerBiometricOffer(enable: asked);
      if (!asked || !mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? tr(
                    tr(
                      'Fingerprint unlock is on. Turn it off anytime in Settings → Security.',
                    ),
                  )
                : tr(
                    'Couldn\'t enable it — you can try again in Settings → Security.',
                  ),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.vault,
      builder: (context, _) {
        final v = widget.vault;
        if (v.mode != LockMode.open) {
          _cloudChecked = false;
          return LockScreen(vault: v);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _maybeCloud();
          if (v.restored != null) {
            // Welcome back first; the fingerprint offer waits for it.
            v.welcomeBack = showWelcomeBack(context, v).then((_) {
              v.welcomeBack = null;
              _maybeOffer();
            });
          } else {
            _maybeOffer();
          }
        });
        return AppShell(
          state: v.state,
          now: widget.now,
          onChanged: v.save,
          vault: v,
        );
      },
    );
  }
}
