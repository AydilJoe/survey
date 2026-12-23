// Kira's closet: who Kira is, what it wears, and a card of it to share.
// Whatever is picked here shows everywhere Kira does (KiraScope.look).
//
// Nothing here ever shows an amount, and the card says only the name, the
// character and how many things have been found.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import '../data/debt_water.dart';
import '../data/kira_pet.dart';
import '../data/state.dart';
import '../data/vault.dart';
import '../debts/water_scene.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../story/story_page.dart' show storySharer, storyTempDir;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../weather/city_sheet.dart';
import '../weather/kira_sky.dart' show skyOffered;
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/pill_row.dart';
import '../widgets/sub_page.dart';
import 'kira.dart';
import 'kira_look.dart';
import 'kira_paint.dart';
import 'kira_wear.g.dart';

enum ClosetTab { cast, dress, card }

Future<void> openKiraCloset(
  BuildContext context, {
  required VaultController vault,
  required DateTime Function() now,
  required VoidCallback onChanged,
  ClosetTab tab = ClosetTab.cast,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        KiraClosetPage(vault: vault, now: now, onChanged: onChanged, tab: tab),
  ),
);

class KiraClosetPage extends StatefulWidget {
  const KiraClosetPage({
    super.key,
    required this.vault,
    required this.now,
    required this.onChanged,
    this.tab = ClosetTab.cast,
  });

  final VaultController vault;
  final DateTime Function() now;

  /// Something to save.
  final VoidCallback onChanged;
  final ClosetTab tab;

  @override
  State<KiraClosetPage> createState() => _KiraClosetPageState();
}

class _KiraClosetPageState extends State<KiraClosetPage> {
  late ClosetTab _tab = widget.tab;
  List<String> _fresh = const [];
  String _slot = 'head';

  /// A locked thing that was tapped: how to earn it shows under the grid.
  String? _asked;
  final _shot = GlobalKey();
  bool _sharing = false;

  DuitfulState get _state => widget.vault.state;
  KiraPet get _pet => KiraPet.of(_state.raw);
  String get _today => dayIso(widget.now());

  @override
  void initState() {
    super.initState();
    checkKiraPet(_state.raw, _today);
    _fresh = _pet.fresh;
    if (_fresh.isNotEmpty) {
      // Open where the news is.
      final first = _fresh.last;
      if (widget.tab == ClosetTab.cast && !first.startsWith('cast-')) {
        _tab = _fresh.any((x) => x.startsWith('cast-'))
            ? ClosetTab.cast
            : ClosetTab.dress;
      }
      _slot = kiraSlotOf(first) ?? 'head';
      _state.raw['kiraPet'] = _pet.copyWith(fresh: const []).toJson();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onChanged();
      });
    }
  }

  void _keep(KiraPet pet) {
    _state.raw['kiraPet'] = pet.toJson();
    // A name or a first card earns something of its own: shown right here.
    final more = checkKiraPet(_state.raw, _today).fresh;
    if (more.isNotEmpty) {
      _fresh = more;
      _state.raw['kiraPet'] = _pet.copyWith(fresh: const []).toJson();
      Haptics.medium();
    }
    widget.vault.setKiraLook(pet.look);
    widget.onChanged();
    if (mounted) setState(() {});
  }

  void _wear(KiraLook look) {
    Haptics.selection();
    _asked = null;
    _keep(_pet.copyWith(look: look));
  }

  /// A bit of everything that is there.
  void _surprise() {
    final pet = _pet, dice = math.Random();
    final cast = [
      for (final c in kKiraCast.keys)
        if (pet.owns(castId(c))) c,
    ];
    final wear = <String, String>{};
    for (final s in kKiraSlots) {
      final own = [
        for (final id in kKiraItemIds)
          if (kiraSlotOf(id) == s && pet.owns(id)) id,
      ];
      if (own.isEmpty || dice.nextDouble() < 0.35) continue;
      wear[s] = own[dice.nextInt(own.length)];
    }
    _wear(KiraLook(cast: cast[dice.nextInt(cast.length)], wear: wear));
  }

  Future<void> _rename() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(name: _pet.name),
    );
    if (name == null) return;
    _keep(_pet.copyWith(name: cleanKiraName(name)));
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final box = _shot.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary) return;
      final img = await box.toImage(pixelRatio: 1080 / box.size.width);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bytes == null) return;
      final dir = await storyTempDir();
      final f = File('${dir.path}/duitful-kira.png');
      await f.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await storySharer(
        f.path,
        tr('Meet {name}, my Kira on Duitful.', {'name': _pet.shownName}),
      );
      if (mounted && !_pet.card) _keep(_pet.copyWith(card: true));
    } catch (_) {
      // Nothing to say: the share sheet simply didn't open.
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final pet = _pet;
    final count = kiraCounts(_state.raw, _today);
    return SubPage(
      key: const Key('kira-closet'),
      title: tr("Kira's closet"),
      children: [
        LedgerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WaterScene(
                view: debtWaterView(_state, widget.now()),
                look: pet.look,
              ),
              const SizedBox(height: DuitfulSpace.s8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      pet.shownName,
                      key: const Key('closet-name'),
                      style: DuitfulType.title(c).copyWith(fontSize: 19),
                    ),
                  ),
                  TextButton(
                    key: const Key('closet-rename'),
                    onPressed: _rename,
                    child: Text(
                      pet.name.isEmpty ? tr('Give a name') : tr('Rename'),
                    ),
                  ),
                ],
              ),
              Text(
                tr('{n} of {max} found', {
                  'n': _found(pet),
                  'max': kKiraItemIds.length + kKiraCast.length,
                }),
                key: const Key('closet-found'),
                style: DuitfulType.label(c, size: 13.5),
              ),
            ],
          ),
        ),
        if (_fresh.isNotEmpty)
          LedgerCard(
            key: const Key('closet-news'),
            color: DuitfulColors.tint(c.brand, 0.12),
            child: Text(
              _fresh.length == 1
                  ? tr('New: {thing}', {'thing': kiraNameOf(_fresh.single)})
                  : trn(
                      _fresh.length,
                      '{n} new thing for Kira, earned by looking after your money.',
                      '{n} new things for Kira, earned by looking after your money.',
                    ),
              style: DuitfulType.body(c, size: 15),
            ),
          ),
        PillRow<ClosetTab>(
          value: _tab,
          options: [
            (ClosetTab.cast, tr('Characters')),
            (ClosetTab.dress, tr('Dress up')),
            (ClosetTab.card, tr('Kira card')),
          ],
          keyOf: (t) => 'closet-tab-${t.name}',
          onChanged: (t) => setState(() {
            _tab = t;
            _asked = null;
          }),
        ),
        const SizedBox(height: DuitfulSpace.s12),
        ...switch (_tab) {
          ClosetTab.cast => _castTab(c, pet, count),
          ClosetTab.dress => _dressTab(c, pet, count),
          ClosetTab.card => _cardTab(c, pet),
        },
      ],
    );
  }

  static int _found(KiraPet pet) => pet.got.length + 1;

  List<Widget> _castTab(
    DuitfulColors c,
    KiraPet pet,
    KiraCount? Function(String) count,
  ) => [
    _Grid(
      least: 150,
      children: [
        for (final x in kiraCharacters())
          _CastTile(
            key: Key('closet-cast-${x.id}'),
            character: x,
            owned: pet.owns(castId(x.id)),
            on: pet.look.cast == x.id,
            fresh: _fresh.contains(castId(x.id)),
            count: count(castId(x.id)),
            onTap: pet.owns(castId(x.id)) ? () => _wear(x.look) : null,
          ),
      ],
    ),
    const SizedBox(height: DuitfulSpace.s12),
    Text(
      tr(
        'Everything is earned by looking after your money, and nothing is ever taken away.',
      ),
      style: DuitfulType.label(c, size: 13),
    ),
  ];

  List<Widget> _dressTab(
    DuitfulColors c,
    KiraPet pet,
    KiraCount? Function(String) count,
  ) {
    final all = kiraThings();
    final here = [
      for (final t in all)
        if (t.slot == _slot) t,
    ];
    final asked = all.where((t) => t.id == _asked).firstOrNull;
    final v = widget.vault;
    return [
      Wrap(
        spacing: 6,
        runSpacing: 2,
        children: [
          for (final s in kKiraSlots)
            ChoiceChip(
              key: Key('closet-slot-$s'),
              label: Text(kiraSlotName(s)),
              selected: s == _slot,
              showCheckmark: false,
              onSelected: (_) => setState(() {
                _slot = s;
                _asked = null;
              }),
            ),
        ],
      ),
      const SizedBox(height: DuitfulSpace.s12),
      _Grid(
        least: 104,
        children: [
          _ThingTile(
            key: const Key('closet-none'),
            name: tr('Nothing'),
            on: pet.look[_slot] == null,
            onTap: () => _wear(pet.look.put(_slot, null)),
          ),
          for (final t in here)
            _ThingTile(
              key: Key('closet-thing-${t.id}'),
              id: t.id,
              name: t.name,
              on: pet.look[_slot] == t.id,
              owned: pet.owns(t.id),
              fresh: _fresh.contains(t.id),
              onTap: pet.owns(t.id)
                  ? () => _wear(pet.look.put(_slot, t.id))
                  : () => setState(() => _asked = t.id),
            ),
        ],
      ),
      if (asked != null)
        Padding(
          padding: const EdgeInsets.only(top: DuitfulSpace.s12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              '${asked.name}: ${_howLine(asked.how, count(asked.id))}',
              key: const Key('closet-how'),
              style: DuitfulType.body(c, size: 15),
            ),
          ),
        ),
      const SizedBox(height: DuitfulSpace.s16),
      DuitfulButton(
        key: const Key('closet-surprise'),
        label: tr('Surprise me'),
        onPressed: _surprise,
      ),
      const SizedBox(height: DuitfulSpace.s8),
      DuitfulButton(
        key: const Key('closet-off'),
        label: tr('Take everything off'),
        look: ButtonLook.ghost,
        onPressed: pet.look.wear.isEmpty
            ? null
            : () => _wear(KiraLook(cast: pet.look.cast)),
      ),
      const SizedBox(height: DuitfulSpace.s12),
      LedgerCard(
        child: Column(
          children: [
            if (skyOffered)
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  key: const Key('closet-weather'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    tr("Kira's weather"),
                    style: DuitfulType.body(c, size: 15),
                  ),
                  subtitle: Text(
                    v.sky.city?.label ??
                        tr('Pick a city for real sun, rain and storms.'),
                    style: DuitfulType.label(c, size: 13),
                  ),
                  onTap: () async {
                    await showCitySheet(context, v.sky);
                    if (mounted) setState(() {});
                  },
                ),
              ),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const Key('closet-outside'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr('Wear it outside the app'),
                  style: DuitfulType.body(c, size: 15),
                ),
                subtitle: Text(
                  tr('On the home-screen widget and in notifications.'),
                  style: DuitfulType.label(c, size: 13),
                ),
                value: v.kiraOutside,
                onChanged: Haptics.ticked((on) async {
                  await v.setKiraOutside(on);
                  widget.onChanged();
                  if (mounted) setState(() {});
                }),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _cardTab(DuitfulColors c, KiraPet pet) => [
    Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: RepaintBoundary(
          key: _shot,
          child: KiraCardPicture(pet: pet, found: _found(pet)),
        ),
      ),
    ),
    const SizedBox(height: DuitfulSpace.s16),
    DuitfulButton(
      key: const Key('closet-share'),
      label: tr('Share this card'),
      busy: _sharing,
      onPressed: _share,
    ),
    const SizedBox(height: DuitfulSpace.s8),
    Text(
      tr('The card has Kira on it and nothing about your money.'),
      textAlign: TextAlign.center,
      style: DuitfulType.label(c, size: 13),
    ),
  ];
}

String _howLine(String how, KiraCount? n) => n == null || n.have == 0
    ? how
    : '$how (${tr('{n} of {max}', {'n': n.have, 'max': n.need})})';

/// The picture that is shared: Kira on a calm sea of its own, never the
/// person's water, so it can't say how anyone's debts are going.
class KiraCardPicture extends StatelessWidget {
  const KiraCardPicture({super.key, required this.pet, required this.found});

  final KiraPet pet;
  final int found;

  static const sea = DebtWaterView(
    state: WaterState.dry,
    level: 0.32,
    drift: 0,
    cleared: 45,
    goals: 0,
    buoys: 0,
    payments: 0,
    paidToday: false,
    kicking: false,
    title: '',
    line: '',
    mood: 'happy',
    beachIn: null,
    charge: '',
  );

  @override
  Widget build(BuildContext context) {
    // Its own colours, the same in every theme: it goes to other people.
    const paper = Color(0xFFFFF7EC), ink = Color(0xFF2B1D24);
    const quiet = Color(0xFF6E5560), line = Color(0xFFE0567A);
    final who = kiraCharacters().firstWhere((x) => x.id == pet.look.cast);
    TextStyle style(double size, {Color color = ink, bool bold = false}) =>
        TextStyle(
          fontFamily: 'Instrument Sans',
          fontSize: size,
          height: 1.25,
          color: color,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        );
    return MediaQuery(
      // The same picture whatever the phone's text size.
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.noScaling, disableAnimations: true),
      child: Container(
        key: const Key('kira-card'),
        decoration: BoxDecoration(
          color: paper,
          borderRadius: DuitfulRadii.lgAll,
          border: Border.all(color: line, width: 2),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            WaterScene(
              view: sea,
              height: 236,
              look: pet.look,
              weather: KiraWeather.fine,
              afloat: true,
            ),
            const SizedBox(height: 14),
            Text(
              pet.shownName,
              key: const Key('kira-card-name'),
              style: style(26, bold: true),
            ),
            Text(who.name, style: style(15, color: quiet)),
            const SizedBox(height: 8),
            Text('“${who.line}”', style: style(15)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    trn(found, '{n} thing found', '{n} things found'),
                    style: style(13, color: quiet),
                  ),
                ),
                Text('duitful.app', style: style(13, color: line, bold: true)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.name});
  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _t = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Name your Kira')),
    content: TextField(
      key: const Key('closet-name-field'),
      controller: _t,
      autofocus: true,
      maxLength: kKiraNameMax,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(hintText: 'Kira'),
      onSubmitted: (v) => Navigator.of(context).pop(v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr('Cancel')),
      ),
      TextButton(
        key: const Key('closet-name-save'),
        onPressed: () => Navigator.of(context).pop(_t.text),
        child: Text(tr('Save')),
      ),
    ],
  );
}

/// As many columns as fit, each row as tall as its tallest.
class _Grid extends StatelessWidget {
  const _Grid({required this.least, required this.children});

  final double least;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final n = math.max(
        1,
        ((box.maxWidth + 8) / (least * math.max(1, scale * 0.8) + 8)).floor(),
      );
      return Column(
        children: [
          for (var i = 0; i < children.length; i += n)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var k = i; k < i + n; k++) ...[
                      if (k > i) const SizedBox(width: 8),
                      Expanded(
                        child: k < children.length
                            ? children[k]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.on,
    required this.label,
    required this.onTap,
    required this.child,
    this.fresh = false,
  });

  final bool on, fresh;
  final String label;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: onTap != null,
      selected: on,
      label: fresh ? '$label. ${tr('Just found')}' : label,
      excludeSemantics: true,
      child: Material(
        color: on ? DuitfulColors.mix(c.brand, 0.14, c.card) : c.card,
        shape: RoundedRectangleBorder(
          borderRadius: DuitfulRadii.mdAll,
          side: BorderSide(
            color: on ? c.brand : DuitfulColors.tint(c.border, 0.6),
            width: on ? 1.6 : hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Align(alignment: Alignment.topCenter, child: child),
              ),
              if (fresh)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: c.brand,
                      shape: BoxShape.circle,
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

class _CastTile extends StatelessWidget {
  const _CastTile({
    super.key,
    required this.character,
    required this.owned,
    required this.on,
    required this.fresh,
    required this.count,
    required this.onTap,
  });

  final KiraCharacter character;
  final bool owned, on, fresh;
  final KiraCount? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final under = owned ? character.line : _howLine(character.how, count);
    return _Tile(
      on: on,
      fresh: fresh,
      onTap: onTap,
      label: '${character.name}. $under',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 4),
          Opacity(
            opacity: owned ? 1 : 0.5,
            child: Kira(
              width: 76,
              look: character.look.put('fx', null),
              plain: true,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            character.name,
            textAlign: TextAlign.center,
            style: DuitfulType.body(
              c,
              size: 15,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            under,
            textAlign: TextAlign.center,
            style: DuitfulType.label(c, size: 13),
          ),
        ],
      ),
    );
  }
}

class _ThingTile extends StatelessWidget {
  const _ThingTile({
    super.key,
    this.id,
    required this.name,
    required this.on,
    this.owned = true,
    this.fresh = false,
    required this.onTap,
  });

  final String? id;
  final String name;
  final bool on, owned, fresh;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return _Tile(
      on: on,
      fresh: fresh,
      onTap: onTap,
      label: owned ? name : '$name. ${tr('Not found yet')}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 56,
            width: 76,
            child: id == null
                ? Icon(Icons.block, color: c.muted, size: 24)
                : DecoratedBox(
                    // The things keep their own fixed colours, some of them
                    // dark: a light card behind keeps them clear in the
                    // dark themes too.
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFF7EC),
                      borderRadius: BorderRadius.all(Radius.circular(10)),
                    ),
                    child: Opacity(
                      opacity: owned ? 1 : 0.35,
                      child: CustomPaint(painter: KiraThingPainter(id!)),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            textAlign: TextAlign.center,
            style: DuitfulType.label(
              c,
              size: 13,
              color: owned ? c.text : c.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// One thing on its own, fitted into its box.
class KiraThingPainter extends CustomPainter {
  const KiraThingPainter(this.id);
  final String id;

  static const _boat = (-26.0, 40.0, 90.0, 83.0);
  static const _bits = {
    'chest': (-15.0, -28.0, 15.0, 6.0),
    'hut': (-24.0, -42.0, 24.0, 4.0),
  };
  static const _water = {
    'fx-neon': ['neonA', 'neonB', 'neonA'],
    'fx-hearts': ['heartA', 'heartB', 'heartA'],
    'fx-leaves': ['leafA', 'leafB', 'leafA'],
    'fx-rain': ['drop', 'drop', 'drop'],
    'fx-gold': ['goldA', 'goldB', 'goldA'],
    'fx-fireworks': ['burstA', 'burstB', 'burstC'],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final hull = kKiraHulls[id.replaceFirst('hull-', '')];
    final bits = _water[id];
    final (l, t, r, b) = id.startsWith('hull-')
        ? _boat
        : bits != null
        ? (-50.0, -28.0, 50.0, 28.0)
        : _bits[id] ?? kKiraReach[id] ?? (0.0, 0.0, 64.0, 64.0);
    final k = math.min(size.width / (r - l), size.height / (b - t));
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(k)
      ..translate(-(l + r) / 2, -(t + b) / 2);
    if (id.startsWith('hull-') && hull != null) {
      paintKiraHull(canvas, hull);
    } else if (bits != null) {
      for (final (i, bit) in bits.indexed) {
        canvas
          ..save()
          ..translate((i - 1) * 26.0, i.isOdd ? -12 : 8);
        paintKiraShapes(canvas, kKiraBits[bit]);
        canvas.restore();
      }
    } else {
      paintKiraShapes(canvas, kKiraBits[id] ?? kKiraWear[id]);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(KiraThingPainter old) => old.id != id;
}
