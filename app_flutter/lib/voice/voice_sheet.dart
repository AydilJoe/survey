import 'dart:async';

// Talk to Kira (#voice-dialog in app/index.html, app/voice.js): type or
// say a spend and confirm the rows, or ask about your money. Commands open
// a screen at once; amounts are never saved without a tap on Save; the chat
// lives only while the sheet is open (VOICE_MAX_TURNS).
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart' show jsNumStr, jsNumber, jsRound;
import '../data/state.dart';
import '../data/tier.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../money.dart' show formatRm;
import '../pro/ai_cloud.dart';
import '../pro/ai_cloud_ui.dart';
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import 'kira_answer.dart';
import 'voice_clarify.dart';
import 'voice_cloud.dart';
import 'voice_book.dart';
import 'voice_learn.dart';
import 'speech_kit.dart';
import 'voice_parse.dart' show voiceCombine, voiceCorrectHeard;

/// VOICE_MAX_TURNS: the chat keeps the last ten.
const kVoiceMaxTurns = 10;

/// VOICE_HISTORY_TURNS: how much of the chat goes back to Kira AI+.
const kVoiceHistoryTurns = 8;

/// One line of the chat: the person's, or Kira's with its chips and its
/// own follow-up question.
class VoiceTurn {
  const VoiceTurn.user(this.text)
    : kira = false,
      actions = const [],
      ask = null;
  const VoiceTurn.kira(this.text, {this.actions = const [], this.ask})
    : kira = true;
  final bool kira;
  final String text;
  final List<KiraAction> actions;
  final ({String question, List<String> options})? ask;

  /// voiceTurnLine.
  String get line {
    var l = '${kira ? 'Kira' : 'User'}: $text';
    final a = ask;
    if (kira && a != null) {
      l += ' [Kira asked: ${a.question} Options: ${a.options.join(' / ')}]';
    }
    return l.length > 260 ? l.substring(0, 260) : l;
  }
}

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
  AiPlusApi? api,
  VoidCallback? save,
}) => showDuitfulSheet<VoiceOutcome>(
  context,
  (_) => VoiceSheet(
    state: state,
    now: now,
    tier: tier,
    month: month,
    initialText: initialText,
    listen: listen,
    api: api ?? aiHub?.api,
    save: save,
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
    this.api,
    this.save,
  });

  /// Kira AI+'s server (aiHub's); none means offline answers only.
  final AiPlusApi? api;

  /// Persists the vault (the first-send preview, the AI+ meter).
  final VoidCallback? save;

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
  final _turns = <VoiceTurn>[];
  KiraContext? _last;
  bool _thinking = false;

  /// The mic shows only when the phone can hear (voiceSyncMic).
  bool _canHear = false;
  bool _listening = false;
  String _status = '';
  bool _statusWarn = false;
  double _level = 0;

  /// Kira's question about an unclear row waits until typing settles
  /// (voiceClarifyMaybe after the labels); asked / skipped keys stay done
  /// for the session (voiceClarifyDone).
  final _clarifyDone = <String>{};
  bool _settled = false;
  Json? _cloudClarify;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _reparse();
    _settleSoon();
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
    _settle?.cancel();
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
    _settleSoon();
  }

  void _settleSoon() {
    _settled = false;
    _cloudClarify = null;
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 450), () async {
      if (!mounted) return;
      final t = _input.text.trim();
      if (t.length >= 4 &&
          !voiceLooksLikeQuestion(t) &&
          voiceMatchLocalCommand(t) == null &&
          !_ask.isPeriodQuestion(t)) {
        await _cloudLabel(t);
      }
      if (mounted && _input.text.trim() == t) setState(() => _settled = true);
    });
  }

  /// voiceSmartThenAi: AI+ labels what the sheet shows when it answers;
  /// the phone keeps every amount (voiceMergeCloud).
  Future<void> _cloudLabel(String text) async {
    final api = widget.api;
    final ms = widget.now.millisecondsSinceEpoch;
    if (api == null || !aiCloudAllowed(_st, ms)) return;
    final input = <String, dynamic>{
      'sentence': text.length > kVoiceCloudSentenceMax
          ? text.substring(0, kVoiceCloudSentenceMax)
          : text,
      'categories': _cats.take(60).toList(),
      'wallets': [for (final w in voiceActiveWallets(_st)) '${w['name']}']
          .take(40)
          .toList(),
      'people': _contacts.take(30).toList(),
    };
    final out = await aiCloudRun(
      context,
      state: widget.state,
      api: api,
      task: 'voice-entry',
      input: input,
      now: widget.now,
      save: widget.save ?? () {},
      check: (o, redacted) => aiCheckVoiceEntry(o, redacted),
    );
    if (!mounted || _input.text.trim() != text) return;
    if (out.quota) {
      setState(() {
        _status = tr('Kira reached the monthly limit — using on-device voice.');
        _statusWarn = true;
      });
    }
    final base = _items.isNotEmpty
        ? _items
        : parseVoiceItems(text, _st, contacts: _contacts, learner: _learner);
    final m = voiceMergeCloud(
      base,
      out.result,
      text,
      VoiceCloudCtx(
        st: _st,
        categories: _cats,
        contacts: _contacts,
        learner: _learner,
      ),
    );
    if (m == null) return;
    setState(() {
      _items = m.items;
      _cloudClarify = m.clarify;
    });
  }

  /// One question, if a row still needs one: AI+'s own first.
  VoiceClarify? get _question {
    if (!_settled || _listening || _items.isEmpty) return null;
    return voiceCloudClarify(
          _items,
          _cloudClarify,
          st: _st,
          categories: _cats,
          done: _clarifyDone,
        ) ??
        voiceLocalClarify(
          _items,
          contacts: _contacts,
          wallets: voiceActiveWallets(_st),
          done: _clarifyDone,
        );
  }

  void _answer(VoiceClarify q, String value) {
    Haptics.light();
    setState(
      () => voiceClarifyApply(
        _items[q.row],
        q,
        value,
        st: _st,
        categories: _cats,
        done: _clarifyDone,
        learner: _learner,
      ),
    );
  }

  void _skip(VoiceClarify q) =>
      setState(() => _clarifyDone.add(voiceClarifyKey(_items[q.row], q.field)));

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

  /// toLocaleString("en-MY") for the meter: 1,000.
  static String _group(double n) => jsNumStr(n).replaceAllMapped(
    RegExp(r'^(\d+)'),
    (m) => m[1]!.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ','),
  );

  static String _money(Object? v) => formatRm(jsRound(_n(v) * 100).toInt());

  /// Enter / send: a command opens its screen; an amount saves; anything
  /// else is a chat turn.
  void _submit() {
    final t = _input.text.trim();
    if (t.isEmpty || _thinking) return;
    final cmd = voiceMatchLocalCommand(t);
    if (cmd != null) {
      Navigator.of(context).pop(VoiceOutcome(action: KiraAction(cmd, '')));
      return;
    }
    if (_items.isNotEmpty) {
      _save();
      return;
    }
    _askKira(t);
  }

  void _push(VoiceTurn t) {
    _turns.add(t);
    while (_turns.length > kVoiceMaxTurns) {
      _turns.removeAt(0);
    }
  }

  /// voiceAskKira: Kira AI+ with the redacted summary when it is on, else
  /// (or when it can't answer) the offline answer.
  Future<void> _askKira(String q) async {
    final ms = widget.now.millisecondsSinceEpoch;
    final ctx = _last;
    final asked = _ask.resolvePeriod(q);
    final focus =
        asked ??
        (ctx?.period != null && q.split(RegExp(r'\s+')).length <= 6
            ? ctx!.period
            : null);
    final history = [for (final t in _turns) t.line];
    final recent = history.length > kVoiceHistoryTurns
        ? history.sublist(history.length - kVoiceHistoryTurns)
        : history;
    setState(() {
      _push(VoiceTurn.user(q));
      _input.clear();
      _items = [];
      _thinking = true;
      if (!_statusWarn) _status = tr('Thinking…');
    });
    Json? cloud;
    final api = widget.api;
    if (api != null && aiCloudAllowed(_st, ms)) {
      final input = <String, dynamic>{
        'question': q.length > 300 ? q.substring(0, 300) : q,
        'lang': appLang,
        'summary': _ask.summary(period: focus, question: q),
        'history': recent,
      };
      final out = await aiCloudRun(
        context,
        state: widget.state,
        api: api,
        task: 'kira-ask',
        input: input,
        now: widget.now,
        save: widget.save ?? () {},
        check: (o, redacted) => aiCheckKiraAsk(o, redacted),
      );
      if (!mounted) return;
      cloud = out.result;
      if (out.quota) {
        _status = tr('Kira reached the monthly limit — using on-device voice.');
        _statusWarn = true;
      }
    }
    final VoiceTurn turn;
    if (cloud != null) {
      final ask = cloud['ask'] is Map
          ? (
              question: '${(cloud['ask'] as Map)['question']}',
              options: [
                for (final o in (cloud['ask'] as Map)['options'] as List) '$o',
              ],
            )
          : null;
      turn = VoiceTurn.kira(
        '${cloud['reply']}',
        actions: [
          if (cloud['actions'] is List)
            for (final a in (cloud['actions'] as List).cast<Map>())
              KiraAction(
                '${a['kind']}',
                '${a['label']}',
                sentence: a['sentence'] is String
                    ? a['sentence'] as String
                    : null,
              ),
        ],
        ask: ask,
      );
      if (focus != null) {
        _last = (period: focus, intent: ctx?.intent ?? KiraAsk.intentOf(q));
      }
    } else {
      final a = _ask.localAnswer(q, ctx: ctx);
      turn = VoiceTurn.kira(a.reply, actions: a.actions);
      if (a.period != null) {
        _last = (period: a.period, intent: a.intent ?? 'total');
      } else if (focus != null) {
        _last = (period: focus, intent: ctx?.intent ?? KiraAsk.intentOf(q));
      }
    }
    setState(() {
      _thinking = false;
      if (!_statusWarn) _status = '';
      _push(turn);
    });
    _focus.requestFocus();
  }

  /// voiceRunAction: prefill_spend fills the box; the rest close the sheet.
  void _runAction(KiraAction a) {
    if (a.kind == 'prefill_spend' && (a.sentence ?? '').isNotEmpty) {
      setState(() {
        _input.text = a.sentence!;
        _reparse();
      });
      return;
    }
    Navigator.of(context).pop(VoiceOutcome(action: a));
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

  void _drop(int i) => setState(() {
    _items = [..._items]..removeAt(i);
    _cloudClarify = null;
  });

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final paid = widget.tier.paid;
    return SheetFrame(
      title: paid ? tr('Talk to Kira') : tr('Voice entry'),
      closeKey: const Key('voice-close'),
      children: [
        if (widget.tier.paid &&
            aiCloudAllowed(_st, widget.now.millisecondsSinceEpoch)) ...[
          AiQualityPicker(
            key: const Key('voice-quality'),
            keyPrefix: 'voice-quality',
            value: aiCloudQuality(_st),
            onChanged: (q) {
              setState(() => _st['aiQuality'] = q);
              widget.save?.call();
            },
          ),
          if (kiraQuota(_st, widget.now) case final q?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tr('Kira this month: {n} of {m} left', {
                  'n': _group(q.left),
                  'm': _group(q.limit),
                }),
                key: const Key('voice-quality-hint'),
                style: DuitfulType.body(c, size: 13).copyWith(color: c.ink2),
              ),
            ),
          const SizedBox(height: 10),
        ],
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
        if (_question case final q?) _clarifyRow(c, q),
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
                onChanged: (_) => setState(() {
                  _reparse();
                  _settleSoon();
                }),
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
    if (!t.kira) {
      return Padding(
        key: Key('voice-turn-$i'),
        padding: const EdgeInsets.only(bottom: 6),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: DuitfulRadii.mdAll,
            ),
            child: Text(t.text, style: DuitfulType.body(c)),
          ),
        ),
      );
    }
    final k = _turns.take(i).where((x) => x.kira).length;
    final ask = t.ask;
    final newest = i == _turns.length - 1;
    return Padding(
      key: Key('voice-turn-$i'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: DuitfulColors.tint(c.primary, 0.08),
              borderRadius: DuitfulRadii.mdAll,
            ),
            child: SelectableText(
              t.text,
              key: Key('voice-reply-$k'),
              style: DuitfulType.body(c),
            ),
          ),
          // Kira's own question: its quick replies only on the newest turn.
          if (ask != null && newest) ...[
            const SizedBox(height: 6),
            Text(
              ask.question,
              key: Key('voice-ask-$k'),
              style: DuitfulType.body(c, size: 15),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final o in ask.options)
                  ActionChip(
                    key: Key('voice-reply-chip-$o'),
                    label: Text(o),
                    onPressed: _thinking ? null : () => _askKira(o),
                  ),
              ],
            ),
          ],
          if (t.actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final a in t.actions)
                    ActionChip(
                      key: Key('voice-act-${a.kind}'),
                      label: Text(a.label),
                      onPressed: () => _runAction(a),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// voiceAskRow: Kira's question with its quick replies and Skip.
  Widget _clarifyRow(DuitfulColors c, VoiceClarify q) => Padding(
    key: const Key('voice-clarify'),
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: DuitfulColors.tint(c.primary, 0.08),
            borderRadius: DuitfulRadii.mdAll,
          ),
          child: Text(
            q.question,
            key: const Key('voice-clarify-q'),
            style: DuitfulType.body(c),
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          container: true,
          label: q.question,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final o in q.options)
                ActionChip(
                  key: Key('voice-clarify-opt-${o.value}'),
                  label: Text(o.label),
                  onPressed: () => _answer(q, o.value),
                ),
              ActionChip(
                key: const Key('voice-clarify-skip'),
                label: Text(tr('Skip')),
                onPressed: () => _skip(q),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _preview(DuitfulColors c) => Column(
    key: const Key('voice-preview'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < _items.length; i++) _row(c, i),
      if (_items.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _items.every((it) => it['entryKind'] == 'expense')
                ? trn(_items.length, '{n} spend · {a}', '{n} spends · {a}', {
                    'a': _money(voiceCombine(_input.text, _items)['amount']),
                  })
                : trn(_items.length, '{n} entry', '{n} entries'),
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
