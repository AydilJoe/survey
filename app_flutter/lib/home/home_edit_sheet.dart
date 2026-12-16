// Edit Home (#home-edit-dialog in app/home-cards.js): ↑ / ↓ / remove per
// card, a goal picker on goal cards, "Add a card", Reset to default. Every
// change is saved at once and said aloud, like the web's live line. With
// motion allowed, each row also has a grip: drag it to reorder (the order
// is saved when the finger lifts; ↑ / ↓ stay the way for screen readers).
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show showDuitfulSheet, SheetFrame;
import '../data/state.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/sub_page.dart' show LinkButton;
import 'home_layout.dart';

Future<void> showHomeEditSheet(
  BuildContext context, {
  required DuitfulState state,
  required VoidCallback onChanged,
}) => showDuitfulSheet<void>(
  context,
  (_) => HomeEditSheet(state: state, onChanged: onChanged),
);

class HomeEditSheet extends StatefulWidget {
  const HomeEditSheet({
    super.key,
    required this.state,
    required this.onChanged,
  });

  final DuitfulState state;
  final VoidCallback onChanged;

  @override
  State<HomeEditSheet> createState() => _HomeEditSheetState();
}

class _HomeEditSheetState extends State<HomeEditSheet> {
  Json get _st => widget.state.raw;

  void _done(String? say) {
    if (say == null) return;
    Haptics.light();
    setState(() {});
    widget.onChanged();
    SemanticsService.sendAnnouncement(
      View.of(context),
      say,
      Directionality.of(context),
    );
  }

  List<Json> get _goals => [
    for (final g in (_st['savings'] is List ? _st['savings'] as List : []))
      if (g is Map) g.cast<String, dynamic>(),
  ];

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cards = homeLayoutCards(_st);
    final add = homeAddable(_st);
    return SheetFrame(
      key: const Key('home-edit'),
      title: tr('Edit Home'),
      closeKey: const Key('home-edit-close'),
      children: [
        Text(
          tr('Choose what Home shows and in what order.'),
          style: DuitfulType.label(c, size: 14),
        ),
        _Heading(tr('On Home')),
        ReorderableListView(
          key: const Key('home-edit-list'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          padding: EdgeInsets.zero,
          proxyDecorator: (child, _, _) => Material(
            color: Colors.transparent,
            elevation: 6,
            borderRadius: DuitfulRadii.mdAll,
            child: child,
          ),
          onReorderItem: (from, to) => _done(homeEditMove(_st, from, to)),
          children: [
            for (final (i, card) in cards.indexed)
              _OnRow(
                key: Key('home-edit-row-${homeCardKey(card)}'),
                index: i,
                grip: !MediaQuery.disableAnimationsOf(context),
                name: homeRowName(_st, card),
                first: i == 0,
                last: i == cards.length - 1,
                removable: card['id'] != 'hero',
                goals: card['id'] == 'goal' && _goals.length > 1
                    ? _goals
                    : null,
                goalId: homeGoalFor(_st, card)?['id'] as String?,
                onAct: (act) => _done(homeEditAct(_st, act, homeCardKey(card))),
                onGoal: (id) {
                  homeEditGoal(_st, homeCardKey(card), id);
                  _done(
                    homeRowName(_st, {
                      'id': 'goal',
                      'opts': {'goalId': id},
                    }),
                  );
                },
              ),
          ],
        ),
        _Heading(tr('Add a card')),
        if (add.isEmpty)
          Text(
            tr('Every card is on Home.'),
            key: const Key('home-edit-add-none'),
            style: DuitfulType.label(c, size: 14),
          ),
        for (final a in add)
          _AddRow(
            key: Key('home-edit-add-${homeCardKey(a)}'),
            name: homeRowName(_st, a),
            onAdd: () => _done(
              homeEditAdd(
                _st,
                '${a['id']}',
                (a['opts'] as Map?)?['goalId'] as String?,
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (_st['homeLayout'] != null)
              LinkButton(
                key: const Key('home-edit-reset'),
                label: tr('Reset to default'),
                onTap: () => _done(homeEditReset(_st)),
              ),
            const Spacer(),
            DuitfulButton(
              key: const Key('home-edit-done'),
              label: tr('Done'),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: DuitfulType.label(
            c,
            size: 13,
            weight: FontWeight.w600,
            color: c.ink2,
          ),
        ),
      ),
    );
  }
}

class _OnRow extends StatelessWidget {
  const _OnRow({
    super.key,
    required this.name,
    required this.first,
    required this.last,
    required this.removable,
    required this.goals,
    required this.goalId,
    required this.onAct,
    required this.onGoal,
    this.index = 0,
    this.grip = false,
  });

  final int index;

  /// The drag grip (motion allowed only, like the web).
  final bool grip;
  final String name;
  final bool first, last, removable;
  final List<Json>? goals;
  final String? goalId;
  final void Function(String act) onAct;
  final void Function(String id) onGoal;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    Widget btn(String act, Glyph g, String tip, bool on) => IconButton(
      key: Key('home-edit-$act'),
      tooltip: tip,
      onPressed: on ? () => onAct(act) : null,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      icon: GlyphIcon(g, size: 18, color: on ? c.text : c.border),
    );
    final gs = goals;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: EdgeInsets.only(left: grip ? 0 : 12),
      decoration: BoxDecoration(
        color: c.cardSoft,
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Row(
        children: [
          if (grip)
            ReorderableDragStartListener(
              index: index,
              child: ExcludeSemantics(
                child: Container(
                  key: Key('home-edit-grip-$index'),
                  width: 36,
                  height: 44,
                  alignment: Alignment.center,
                  child: CustomPaint(
                    size: const Size(14, 18),
                    painter: _GripPainter(c.muted),
                  ),
                ),
              ),
            ),
          Expanded(
            child: gs == null
                ? Text(name, style: DuitfulType.body(c, size: 14.5))
                : DropdownButton<String>(
                    key: const Key('home-edit-goal'),
                    value: goalId,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    style: DuitfulType.body(c, size: 14.5),
                    items: [
                      for (final g in gs)
                        DropdownMenuItem(
                          value: g['id'] as String?,
                          child: Text(
                            '${homeCardLabel('goal')}: ${g['name'] ?? ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null && v != goalId) onGoal(v);
                    },
                  ),
          ),
          btn(
            'up',
            Glyph.chevronUp,
            tr('Move {name} up', {'name': name}),
            !first,
          ),
          btn(
            'down',
            Glyph.chevronDown,
            tr('Move {name} down', {'name': name}),
            !last,
          ),
          if (removable)
            btn(
              'remove',
              Glyph.close,
              tr('Remove {name}', {'name': name}),
              true,
            )
          else
            const SizedBox(width: 44),
        ],
      ),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({super.key, required this.name, required this.onAdd});
  final String name;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      label: tr('Add {name}', {'name': name}),
      excludeSemantics: true,
      child: InkWell(
        onTap: onAdd,
        borderRadius: DuitfulRadii.mdAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              GlyphIcon(Glyph.plus, size: 18, color: c.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(name, style: DuitfulType.body(c, size: 14.5)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Six dots (the web's grip icon).
class _GripPainter extends CustomPainter {
  const _GripPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (final x in [size.width * .25, size.width * .75]) {
      for (final y in [
        size.height * .17,
        size.height * .5,
        size.height * .83,
      ]) {
        canvas.drawCircle(Offset(x, y), 1.6, p);
      }
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.color != color;
}
