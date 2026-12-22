// What every add sheet is made of (the web's dialog.edit-dialog and its
// .field rows): the sheet frame with its title and ✕, field labels, boxes,
// the big amount field, pickers and the "More details" toggle.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dates.dart';
import '../data/money_out.dart' show Choice;
import '../haptics.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import '../i18n.dart';

/// Opens [child] as a bottom sheet over a dimmed backdrop.
Future<T?> showDuitfulSheet<T>(BuildContext context, WidgetBuilder child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: DuitfulColors.tint(const Color(0xFF181411), 0.42),
      sheetAnimationStyle: DuitfulMotion.sheet(context),
      builder: child,
    );

/// The card a sheet sits on: title, ✕, then the fields; it rises above the
/// keyboard and scrolls inside.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.title,
    required this.closeKey,
    required this.children,
    this.titleColor,
  });

  final String title;
  final Key closeKey;
  final Color? titleColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        decoration: c.classic
            ? BoxDecoration(
                color: c.card,
                borderRadius: DuitfulRadii.mdAll,
                border: Border.all(color: c.line, width: hairline),
              )
            : BoxDecoration(color: c.card, borderRadius: DuitfulRadii.lgAll),
        child: SingleChildScrollView(
          padding: c.classic
              ? const EdgeInsets.all(16)
              : const EdgeInsets.fromLTRB(20, 10, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Soft themes: a grab handle, so it reads as a sheet.
              if (!c.classic)
                Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: c.line,
                      borderRadius: DuitfulRadii.pillAll,
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: DuitfulType.title(c).copyWith(
                          fontSize: c.classic ? 17.6 : 22,
                          letterSpacing: c.classic ? null : -0.4,
                          color: titleColor,
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: tr('Close'),
                    excludeSemantics: true,
                    child: Pressable(
                      key: closeKey,
                      onTap: () => Navigator.of(context).pop(),
                      scale: 0.94,
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: c.classic
                                ? null
                                : BoxDecoration(
                                    color: c.bg,
                                    shape: BoxShape.circle,
                                  ),
                            child: GlyphIcon(
                              Glyph.close,
                              size: c.classic ? 20 : 16,
                              color: c.ink2,
                              stroke: c.classic ? 1.8 : 2.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// `.field > span`: plain sentence case, ink2, 0.8rem.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: DuitfulSpace.s4),
      child: Text(
        text,
        style: DuitfulType.label(
          c,
          size: 12.8,
          weight: FontWeight.w500,
          color: c.ink2,
        ),
      ),
    );
  }
}

/// A label over its field.
class LabelledField extends StatelessWidget {
  const LabelledField({
    super.key,
    required this.label,
    required this.child,
    this.badge,
  });
  final String label;
  final Widget child;

  /// Beside the label, e.g. the AI+ tag on a box Kira filled.
  final Widget? badge;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: DuitfulSpace.s8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (badge == null)
          FieldLabel(label)
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(child: FieldLabel(label)),
              badge!,
            ],
          ),
        child,
      ],
    ),
  );
}

/// The box every input sits in: page colour, hairline, ink focus ring.
InputDecoration fieldBox(DuitfulColors c, {String? hint, String? error}) =>
    InputDecoration(
      hintText: hint,
      errorText: error,
      hintStyle: DuitfulType.body(c, size: 15.2).copyWith(color: c.muted),
      isDense: true,
      filled: true,
      fillColor: c.bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      // Soft themes: a filled, rounder box with no outline until focused.
      border: OutlineInputBorder(
        borderRadius: c.classic ? DuitfulRadii.smAll : DuitfulRadii.mdAll,
        borderSide: c.classic
            ? BorderSide(color: c.line, width: hairline)
            : BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: c.classic ? DuitfulRadii.smAll : DuitfulRadii.mdAll,
        borderSide: c.classic
            ? BorderSide(color: c.line, width: hairline)
            : BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: c.classic ? DuitfulRadii.smAll : DuitfulRadii.mdAll,
        borderSide: BorderSide(
          color: c.classic ? c.brandInk : c.primary,
          width: 2,
        ),
      ),
    );

/// `.field.big`: the amount, large and tabular, a decimal keyboard, at most
/// two decimals (the input's step="0.01").
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.currency,
    this.error,
    this.onSubmitted,
    this.onChanged,
    this.autofocus = true,
  });

  /// On the text field itself, for tests.
  final Key? fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String currency;
  final String? error;
  final VoidCallback? onSubmitted;
  final VoidCallback? onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(tr('Amount ({cur})', {'cur': currency})),
        TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(\.\d{0,2})?')),
          ],
          textInputAction: TextInputAction.done,
          onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
          onChanged: onChanged == null ? null : (_) => onChanged!(),
          style: DuitfulType.figure(c, size: 24, weight: FontWeight.w500),
          decoration: fieldBox(c, hint: '0.00', error: error).copyWith(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 15.2,
              vertical: 14.4,
            ),
          ),
        ),
      ],
    );
  }
}

/// A `<select>`: the system-style dropdown over the same box.
class ChoiceField extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String value;
  final List<Choice> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final safe = options.any((o) => o.value == value)
        ? value
        : options.first.value;
    return DropdownButtonFormField<String>(
      initialValue: safe,
      isExpanded: true,
      decoration: fieldBox(c),
      style: DuitfulType.body(c, size: 15.2),
      dropdownColor: c.card,
      items: [
        for (final o in options)
          DropdownMenuItem(
            value: o.value,
            child: Text(o.text, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => onChanged(v ?? ''),
    );
  }
}

/// A field that opens a picker (date, month): the value in the same box.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
  });

  final String label;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      label: '$label, $text',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: InputDecorator(
          decoration: fieldBox(c),
          child: Text(text, style: DuitfulType.body(c, size: 15.2)),
        ),
      ),
    );
  }
}

/// "▾ More details": opens and closes the optional fields.
class MoreToggle extends StatelessWidget {
  const MoreToggle({
    super.key,
    required this.open,
    required this.label,
    required this.onTap,
  });

  final bool open;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      expanded: open,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: const Duration(milliseconds: 150),
                child: Text('▾', style: DuitfulType.label(c, color: c.ink2)),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.label(
                    c,
                    size: 13.6,
                    weight: FontWeight.w500,
                    color: c.ink2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "10 Dec 2026".
String dayLabel(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return dayMonthYear(d);
}

/// "December 2026".
String monthLabel(String iso) {
  final p = iso.split('-');
  if (p.length != 2) return iso;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]);
  if (y == null || m == null || m < 1 || m > 12) return iso;
  return monthYear(DateTime(y, m));
}

/// The month picker (the web's `<input type="month">`): a year with ‹ ›
/// and its twelve months.
Future<String?> showMonthPicker(BuildContext context, String current) {
  final p = current.split('-');
  var year = int.tryParse(p.isNotEmpty ? p[0] : '') ?? DateTime.now().year;
  final picked = int.tryParse(p.length > 1 ? p[1] : '') ?? 0;
  final startYear = year;
  return showDialog<String>(
    context: context,
    builder: (context) {
      final c = DuitfulColors.of(context);
      return StatefulBuilder(
        builder: (context, set) => AlertDialog(
          backgroundColor: c.card,
          shape: const RoundedRectangleBorder(borderRadius: DuitfulRadii.mdAll),
          title: Row(
            children: [
              IconButton(
                tooltip: tr('Previous year'),
                onPressed: () => set(() => year--),
                icon: Text('‹', style: DuitfulType.title(c)),
              ),
              Expanded(
                child: Text(
                  '$year',
                  key: const Key('month-picker-year'),
                  textAlign: TextAlign.center,
                  style: DuitfulType.title(c).copyWith(fontSize: 17.6),
                ),
              ),
              IconButton(
                tooltip: tr('Next year'),
                onPressed: () => set(() => year++),
                icon: Text('›', style: DuitfulType.title(c)),
              ),
            ],
          ),
          content: SizedBox(
            width: 280,
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              childAspectRatio: 2.2,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              children: [
                for (var m = 1; m <= 12; m++)
                  Builder(
                    builder: (context) {
                      final on = year == startYear && m == picked;
                      final iso =
                          '${year.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
                      return Semantics(
                        button: true,
                        selected: on,
                        label: monthYear(DateTime(year, m)),
                        excludeSemantics: true,
                        child: Pressable(
                          key: Key('month-$m'),
                          onTap: () => Navigator.of(context).pop(iso),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: on
                                  ? DuitfulColors.mix(c.brand, 0.14, c.card)
                                  : null,
                              borderRadius: DuitfulRadii.smAll,
                              border: Border.all(
                                color: on
                                    ? DuitfulColors.tint(c.brand, 0.65)
                                    : c.line,
                                width: hairline,
                              ),
                            ),
                            child: Text(
                              shortMonth(m),
                              style: DuitfulType.body(c, size: 14.4),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// A label with a switch on the right; the whole row toggles it.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    void tick(bool on) {
      Haptics.selection();
      onChanged(on);
    }

    return Semantics(
      toggled: value,
      label: label,
      excludeSemantics: true,
      onTap: () => tick(!value),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => tick(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                child: Text(label, style: DuitfulType.body(c, size: 15.2)),
              ),
              Switch.adaptive(
                value: value,
                activeTrackColor: activeColor ?? c.primary,
                onChanged: tick,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A whole day of the month, 1–31: the Pay day / Due day box.
class DayField extends StatelessWidget {
  const DayField({
    super.key,
    required this.controller,
    required this.focusNode,
    this.hint = 'e.g. 25',
    this.error,
    this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final String? error;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: TextInputType.number,
      maxLength: 2,
      buildCounter: (
        _, {
        required currentLength,
        required isFocused,
        maxLength,
      }) => null,
      onChanged: (_) => onChanged?.call(),
      style: DuitfulType.body(c, size: 15.2),
      decoration: fieldBox(c, hint: hint, error: error),
    );
  }
}

/// The line under a pool picker (Money out, a bill): where this entry puts
/// the pool in its month. Red past the limit, amber from 80 %.
class PoolLine extends StatelessWidget {
  const PoolLine({super.key, required this.preview});
  final ({String text, String? tone})? preview;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    if (p == null) return const SizedBox.shrink();
    final c = DuitfulColors.of(context);
    final color = switch (p.tone) {
      'red' => c.danger,
      'yellow' => c.warn,
      _ => c.ink2,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        liveRegion: true,
        child: Text(
          p.text,
          style: DuitfulType.label(
            c,
            size: 12.5,
            weight: p.tone == null ? FontWeight.w400 : FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Category: type anything, or pick one used before (the web's datalist).
class CategoryField extends StatefulWidget {
  const CategoryField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.options,
    required this.decoration,
    this.picks = const [],
  });

  /// On the text field itself, for tests.
  final Key? fieldKey;
  final TextEditingController controller;
  final List<String> options;
  final InputDecoration decoration;

  /// Ready-made categories shown as chips under the box (categoryPicks).
  final List<String> picks;

  @override
  State<CategoryField> createState() => _CategoryFieldState();
}

class _CategoryFieldState extends State<CategoryField> {
  final _focus = FocusNode();

  /// Chips shown before "More".
  static const _shown = 10;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(CategoryField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _pick(String v) {
    final ctrl = widget.controller;
    final on = ctrl.text.trim().toLowerCase() == v.toLowerCase();
    ctrl.value = TextEditingValue(
      text: on ? '' : v,
      selection: TextSelection.collapsed(offset: on ? 0 : v.length),
    );
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final field = _field(context);
    final picks = widget.picks;
    if (picks.isEmpty) return field;
    final c = DuitfulColors.of(context);
    final cur = widget.controller.text.trim().toLowerCase();
    final shown = _all || picks.length <= _shown + 1
        ? picks
        : picks.take(_shown).toList();
    final hairline = 1 / MediaQuery.devicePixelRatioOf(context);
    Widget chip(Key key, String text, bool on, VoidCallback tap) => Semantics(
      button: true,
      selected: on,
      label: text,
      excludeSemantics: true,
      child: Pressable(
        key: key,
        onTap: tap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on
                ? DuitfulColors.tint(c.brand, 0.14)
                : DuitfulColors.tint(c.cardSoft, 0.6),
            borderRadius: DuitfulRadii.pillAll,
            border: Border.all(
              color: on ? c.brand : DuitfulColors.tint(c.border, 0.6),
              width: hairline,
            ),
          ),
          child: Text(
            text,
            style: DuitfulType.label(
              c,
              size: 13.1,
              weight: FontWeight.w500,
              color: on ? c.brandInk : c.ink2,
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        const SizedBox(height: 8),
        Wrap(
          spacing: 6.4,
          runSpacing: 6.4,
          children: [
            for (final (i, p) in shown.indexed)
              chip(
                Key('cat-pick-$i'),
                p,
                p.toLowerCase() == cur,
                () => _pick(p),
              ),
            if (shown.length < picks.length)
              chip(
                const Key('cat-pick-more'),
                tr('More'),
                false,
                () => setState(() => _all = true),
              ),
          ],
        ),
      ],
    );
  }

  Widget _field(BuildContext context) {
    final c = DuitfulColors.of(context);
    final options = [
      ...widget.options,
      for (final p in widget.picks)
        if (!widget.options.contains(p)) p,
    ];
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        return options.where((o) => q.isEmpty || o.toLowerCase().contains(q));
      },
      fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextField(
        key: widget.fieldKey,
        controller: ctrl,
        focusNode: focus,
        textCapitalization: TextCapitalization.words,
        style: DuitfulType.body(c, size: 15.2),
        decoration: widget.decoration,
        onSubmitted: (_) => onSubmit(),
      ),
      optionsViewBuilder: (context, onSelected, list) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          color: c.card,
          elevation: 4,
          borderRadius: DuitfulRadii.smAll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200, maxWidth: 320),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final o in list)
                  InkWell(
                    onTap: () => onSelected(o),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Text(o, style: DuitfulType.body(c, size: 15.2)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
