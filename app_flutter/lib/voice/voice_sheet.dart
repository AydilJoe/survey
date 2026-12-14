// Talk to Kira (#voice-dialog in app/index.html, app/voice.js): type or
// say a spend and confirm the rows, or ask about your money. Commands open
// a screen at once; amounts are never saved without a tap on Save; the chat
// lives only while the sheet is open (VOICE_MAX_TURNS).
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart' show jsNumber, jsRound;
import '../data/state.dart';
import '../data/tier.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../money.dart' show formatRm;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import 'kira_answer.dart';
import 'voice_book.dart';
import 'voice_learn.dart';
import 'speech_kit.dart';
import 'voice_parse.dart' show voiceCombine, voiceCorrectHeard;

/// VOICE_MAX_TURNS: the chat keeps the last ten.
const kVoiceMaxTurns = 10;

/// What the sheet hands back: rows booked, or a screen to open.
class VoiceOutcome {
  const VoiceOutcome({this.booked = const [], this.action});
  final List<VoiceBooked> booked;
  final KiraAction? action;
}

Future<VoiceOutcome?> showVoiceSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required KiraTier tier,
  String? month,
  String initialText = '',
  bool listen = false,
}) => showDuitfulSheet<VoiceOutcome>(
  context,
  (_) => VoiceSheet(
    state: state,
    now: now,
    tier: tier,
    month: month,
    initialText: initialText,
    listen: listen,
  ),
);

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({
    super.key,
    required this.state,
    required this.now,
    required this.tier,
    this.month,
    this.initialText = '',
    this.listen = false,
  });

  final DuitfulState state;
  final DateTime now;
  final KiraTier tier;
  final String? month;
  final String initialText;

  /// Open already listening (a hold on the bubble).
  final bool listen;

  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  Json get _st => widget.state.raw;
  late final _input = TextEditingController(text: widget.initialText);
  final _focus = FocusNode();
  late final _learner = VoiceLearner(_st);
  late final _ask = KiraAsk(
    _st,
    today: widget.now,
    selectedMonth: widget.month,
  );
  late final _contacts = voiceKnownContacts(_st);
  late final _cats = scanAllCategories(_st);

  /// The rows on screen; empty when the box holds no amount.
  List<Json> _items = [];
  final _turns = <({String q, KiraAnswer a})>[];
  KiraContext? _last;

  /// The mic shows only when the phone can hear (voiceSyncMic).
  bool _canHear = false;
  bool _listening = false;
  String _status = '';
  bool _statusWarn = false;
  double _level = 0;

  @override
  void initState() {
    super.initState();
    _reparse();
    _checkMic();
  }

  Future<void> _checkMic() async {
    final ok = await speechKit.available(voiceLangTag());
    if (!mounted) return;
    setState(() => _canHear = ok);
    if (ok && widget.listen) _startListening();
  }

  @override
  void dispose() {
    if (_listening) speechKit.stop();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The mic: listen, fill the box as words come (corrected), then act on
  /// the final text like the web's after-speech step.
  Future<void> _startListening() async {
    if (_listening) {
      await speechKit.stop();
      return;
    }
    Haptics.light();
    setState(() {
      _listening = true;
      _status = tr('Listening…');
      _statusWarn = false;
    });
    String heard;
    try {
      heard = await speechKit.listen(
        voiceLangTag(),
        voiceSpeechHints(_st),
        onPartial: (t) {
          if (mounted) setState(() => _fill(t));
        },
        onLevel: (l) {
          if (mounted) setState(() => _level = l);
        },
      );
    } on SpeechDenied {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _status = tr('Allow the microphone in Settings to talk to Kira.');
        _statusWarn = true;
      });
      return;
    } on SpeechFailed {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _status = '';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _listening = false;
      _status = '';
      _level = 0;
      if (heard.isNotEmpty) _fill(heard);
    });
    final t = _input.text.trim();
    if (t.isEmpty) return;
    // A command opens at once; a question (or any words once the chat has
    // turns) goes to Kira; an amount waits for Save.
    if (voiceMatchLocalCommand(t) != null ||
        (_items.isEmpty &&
            (_turns.isNotEmpty ||
                voiceLooksLikeQuestion(t) ||
                _ask.isPeriodQuestion(t)))) {
      _submit();
    }
  }

  /// voiceFill: recognised speech is corrected, typed text never is.
  void _fill(String text) {
    final corrected = voiceCorrectHeard(text);
    _input.value = TextEditingValue(
      text: corrected,
      selection: TextSelection.collapsed(offset: corrected.length),
    );
    _reparse();
  }

  /// renderVoicePreview(parseVoiceEntry(text)), unless it is a command or
  /// a question about a period.
  void _reparse() {
    final t = _input.text.trim();
    if (t.isEmpty ||
        voiceMatchLocalCommand(t) != null ||
        _ask.isPeriodQuestion(t)) {
      _items = [];
      return;
    }
    final items = parseVoiceItems(
      t,
      _st,
      contacts: _contacts,
      learner: _learner,
    );
    _items = items.any((it) => _n(it['amount']) > 0) ? items : [];
  }

  static double _n(Object? v) {
    final n = jsNumber(v);
    return n.isNaN ? 0 : n;
  }

  static String _money(Object? v) => formatRm(jsRound(_n(v) * 100).toInt());

  /// Enter / send: a command opens its screen; anything without an amount
  /// is a chat turn.
  void _submit() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    final cmd = voiceMatchLocalCommand(t);
    if (cmd != null) {
      Navigator.of(context).pop(VoiceOutcome(action: KiraAction(cmd, '')));
      return;
    }
    if (_items.isNotEmpty) {
      _save();
      return;
    }
    final a = _ask.localAnswer(t, ctx: _last);
    setState(() {
      if (a.period != null) _last = (period: a.period, intent: a.intent);
      _turns.add((q: t, a: a));
      while (_turns.length > kVoiceMaxTurns) {
        _turns.removeAt(0);
      }
      _input.clear();
      _items = [];
    });
    _focus.requestFocus();
  }

  void _save() {
    if (_items.isEmpty) return;
    final booked = voiceSaveAll(
      widget.state,
      _items,
      dayIso(widget.now),
      nowMs: widget.now.millisecondsSinceEpoch,
    );
    Navigator.of(context).pop(VoiceOutcome(booked: booked));
  }

  /// The Save button names what it does (renderVoicePreview).
  String _saveLabel() {
    final n = _items.length;
    if (n > 1) {
      return _items.every((it) => it['entryKind'] == 'expense')
          ? trn(n, 'Save {n} spend', 'Save {n} spends')
          : trn(n, 'Save {n} entry', 'Save {n} entries');
    }
    final it = n == 1 ? _items.first : null;
    final sp = it?['split'];
    final people = sp is Map && sp['people'] is List
        ? (sp['people'] as List)
        : const [];
    if (people.isNotEmpty) {
      return people.length == 1
          ? tr('Save & send to {name}', {
              'name': '${(people.first as Map)['name']}',
            })
          : tr('Save & send split');
    }
    return switch (it?['entryKind']) {
      'income' => tr('Save income'),
      'debt' => tr('Record payment'),
      _ => tr('Save spend'),
    };
  }

  void _drop(int i) => setState(() => _items = [..._items]..removeAt(i));

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final paid = widget.tier.paid;
    return SheetFrame(
      title: paid ? tr('Talk to Kira') : tr('Voice entry'),
      closeKey: const Key('voice-close'),
      children: [
        if (_turns.isEmpty && _items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              tr(
                'Say or type a spend, split, income, or question. Nothing is saved until you tap Save.',
              ),
              key: const Key('voice-hint'),
              style: DuitfulType.body(c).copyWith(color: c.ink2),
            ),
          ),
        if (_turns.isNotEmpty)
          Column(
            key: const Key('voice-thread'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (var i = 0; i < _turns.length; i++) _turn(c, i)],
          ),
        if (_items.isNotEmpty) _preview(c),
        if (_status.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _status,
                key: const Key('voice-status'),
                style: DuitfulType.body(
                  c,
                  size: 14,
                ).copyWith(color: _statusWarn ? c.warn : c.ink2),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('voice-input'),
                controller: _input,
                focusNode: _focus,
                autofocus: widget.initialText.isEmpty,
                textInputAction: TextInputAction.send,
                minLines: 1,
                maxLines: 4,
                decoration: fieldBox(
                  c,
                  hint: tr('e.g. RM 12 nasi lemak, or ask about spending'),
                ),
                onChanged: (_) => setState(_reparse),
                onSubmitted: (_) => _submit(),
              ),
            ),
            if (_canHear) ...[
              const SizedBox(width: 4),
              Semantics(
                button: true,
                toggled: _listening,
                label: _listening
                    ? tr('Stop listening')
                    : tr('Start voice input'),
                excludeSemantics: true,
                child: Pressable(
                  key: const Key('voice-mic-btn'),
                  onTap: _startListening,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _listening
                          ? DuitfulColors.tint(c.primary, 0.14 + _level * 0.3)
                          : null,
                    ),
                    child: Center(
                      child: GlyphIcon(
                        Glyph.mic,
                        size: 22,
                        color: _listening ? c.primary : c.ink2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Semantics(
              button: true,
              label: tr('Send'),
              excludeSemantics: true,
              child: Pressable(
                key: const Key('voice-send'),
                onTap: _submit,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: GlyphIcon(Glyph.send, size: 22, color: c.primary),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DuitfulButton(
          key: const Key('voice-save'),
          label: _saveLabel(),
          onPressed: _items.isEmpty ? null : _save,
        ),
      ],
    );
  }

  Widget _turn(DuitfulColors c, int i) {
    final t = _turns[i];
    return Padding(
      key: Key('voice-turn-$i'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: DuitfulRadii.mdAll,
              ),
              child: Text(t.q, style: DuitfulType.body(c)),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: DuitfulColors.tint(c.primary, 0.08),
              borderRadius: DuitfulRadii.mdAll,
            ),
            child: SelectableText(
              t.a.reply,
              key: Key('voice-reply-$i'),
              style: DuitfulType.body(c),
            ),
          ),
          if (t.a.actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final a in t.a.actions)
                    ActionChip(
                      key: Key('voice-act-${a.kind}'),
                      label: Text(a.label),
                      onPressed: () =>
                          Navigator.of(context).pop(VoiceOutcome(action: a)),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _preview(DuitfulColors c) => Column(
    key: const Key('voice-preview'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < _items.length; i++) _row(c, i),
      if (_items.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            voiceCombine(_input.text, _items)['amount'] is num
                ? tr('Total {a}', {
                    'a': _money(voiceCombine(_input.text, _items)['amount']),
                  })
                : '',
            style: DuitfulType.body(c, size: 13).copyWith(color: c.ink2),
          ),
        ),
    ],
  );

  Widget _row(DuitfulColors c, int i) {
    final it = _items[i];
    final kind = it['entryKind'];
    final income = kind == 'income';
    final debt = kind == 'debt';
    final note = '${it['note'] ?? ''}';
    final cat = '${it['category'] ?? ''}';
    final shown = debt
        ? '${it['debtName'] ?? note}'
        : (note != cat ? note : '');
    final wallet = '${it['walletName'] ?? ''}';
    final words = [
      if (debt) tr('Pay debt'),
      if (shown.isNotEmpty) shown,
      if (wallet.isNotEmpty) wallet,
    ].join(' · ');
    final sp = it['split'];
    final people = sp is Map && sp['people'] is List
        ? [
            for (final x in sp['people'] as List)
              if (x is Map) x,
          ]
        : const <Map>[];
    return Container(
      key: Key('voice-item-$i'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        border: Border.all(color: c.line, width: hairline),
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${income ? '+' : ''}${_money(it['amount'])}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: income ? c.gain : null,
                        ),
                      ),
                      if (words.isNotEmpty) TextSpan(text: ' · $words'),
                    ],
                  ),
                  key: Key('voice-item-text-$i'),
                  style: DuitfulType.body(c),
                ),
                if (people.isNotEmpty)
                  Text(
                    tr('Split request: {list}', {
                      'list': people
                          .map((x) => '${x['name']} (${_money(x['amount'])})')
                          .join(', '),
                    }),
                    style: DuitfulType.body(
                      c,
                      size: 13,
                    ).copyWith(color: c.ink2),
                  ),
                if (!debt)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (people.isEmpty)
                          FilterChip(
                            key: Key('voice-kind-$i'),
                            label: Text(tr('Money in')),
                            selected: income,
                            onSelected: (on) => setState(
                              () => voiceSetKind(
                                it,
                                on ? 'income' : 'expense',
                                learner: _learner,
                              ),
                            ),
                          ),
                        if (!income)
                          DropdownButton<String>(
                            key: Key('voice-cat-$i'),
                            value: _cats.contains(cat) ? cat : null,
                            hint: Text(cat),
                            underline: const SizedBox.shrink(),
                            items: [
                              for (final x in _cats)
                                DropdownMenuItem(value: x, child: Text(tr(x))),
                            ],
                            onChanged: (v) =>
                                setState(() => voiceSetCategory(it, v ?? '')),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: tr('Remove {name}', {
              'name': shown.isNotEmpty ? shown : _money(it['amount']),
            }),
            excludeSemantics: true,
            child: Pressable(
              key: Key('voice-drop-$i'),
              onTap: () => _drop(i),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: GlyphIcon(Glyph.close, size: 16, color: c.ink2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
