/// Buttons as DESIGN.md has them: one filled (ink, or warm sand in dark
/// mode), the rest outlined; 8px corners; Instrument Sans 600; a 0.98 press.
library;

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';

enum ButtonLook { primary, ghost, danger, gain }

class DuitfulButton extends StatefulWidget {
  const DuitfulButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.look = ButtonLook.primary,
    this.busy = false,
    this.big = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final ButtonLook look;

  /// Working: a spinner, and taps are ignored (beginWork in script.js).
  final bool busy;

  /// The lock screen's full-width, roomier button.
  final bool big;
  final Widget? icon;

  @override
  State<DuitfulButton> createState() => _DuitfulButtonState();
}

class _DuitfulButtonState extends State<DuitfulButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final soft = !c.classic;
    final (bg, fg, side) = switch (widget.look) {
      // Soft themes: a green pill, a quiet filled pill and a red-washed
      // pill; no outlines.
      ButtonLook.primary when soft => (c.primary, dark ? c.bg : c.card, null),
      ButtonLook.ghost when soft => (c.bg, c.ink2, null),
      ButtonLook.danger when soft => (
        DuitfulColors.tint(c.danger, 0.12),
        c.danger,
        null,
      ),
      ButtonLook.primary => (
        dark ? c.primary : c.text,
        dark ? c.bg : c.card,
        null,
      ),
      ButtonLook.ghost => (Colors.transparent, c.ink2, c.line),
      // The Income sheet's Save (.income-submit): gain, card-coloured text.
      ButtonLook.gain => (c.gain, c.card, null),
      ButtonLook.danger => (
        Colors.transparent,
        c.danger,
        DuitfulColors.tint(c.danger, 0.4),
      ),
    };
    final enabled = widget.onPressed != null && !widget.busy;
    final size = widget.look == ButtonLook.ghost && !widget.big ? 13.6 : 15.2;
    final reduce = MediaQuery.of(context).disableAnimations;
    final label = Text(
      widget.label,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: c.sans,
        fontSize: widget.big ? 16 : size,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: fg,
      ),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      onTap: enabled ? widget.onPressed : null,
      child: AnimatedScale(
        scale: _down && !reduce ? 0.98 : 1,
        duration: Duration(milliseconds: _down ? 60 : 220),
        child: Material(
          color: bg,
          shape: soft
              ? const StadiumBorder()
              : RoundedRectangleBorder(
                  borderRadius: DuitfulRadii.smAll,
                  side: side == null
                      ? BorderSide.none
                      : BorderSide(color: side),
                ),
          child: InkWell(
            customBorder: soft ? const StadiumBorder() : null,
            borderRadius: soft ? null : DuitfulRadii.smAll,
            onTap: enabled ? widget.onPressed : null,
            onHighlightChanged: (v) => setState(() => _down = v),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: widget.big
                    ? const EdgeInsets.symmetric(horizontal: 16, vertical: 13)
                    : widget.look == ButtonLook.ghost
                    ? const EdgeInsets.symmetric(horizontal: 11, vertical: 7)
                    : const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                child: Row(
                  mainAxisSize: widget.big
                      ? MainAxisSize.max
                      : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.busy)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: fg,
                          ),
                        ),
                      )
                    else if (widget.icon != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: IconTheme(
                          data: IconThemeData(color: fg, size: 18),
                          child: widget.icon!,
                        ),
                      ),
                    Flexible(child: label),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// duitfulConfirm: a sheet-like question with Cancel and one action; true
/// only for the action. `danger` puts the action in red.
Future<bool> duitfulConfirm(
  BuildContext context,
  String message, {
  String? title,
  String ok = 'OK',
  String cancel = 'Cancel',
  bool danger = false,
}) async {
  final c = DuitfulColors.of(context);
  final answer = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(borderRadius: DuitfulRadii.mdAll),
      title: title == null
          ? null
          : Text(title, style: DuitfulType.title(c).copyWith(fontSize: 19)),
      content: Text(message, style: DuitfulType.body(c, size: 15.2)),
      actions: [
        DuitfulButton(
          label: cancel,
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
        DuitfulButton(
          label: ok,
          look: danger ? ButtonLook.danger : ButtonLook.primary,
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return answer ?? false;
}
