import 'dart:async';

import 'voice_device_ai.dart' show voiceDeviceLabel;

import 'dart:math' as math;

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
import '../pro/ai_plus.dart' show AiPlusApi, aiAuthHeaders;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../shell/side_nav.dart' show NavMode, navModeOf;
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import 'kira_answer.dart';
import 'voice_clarify.dart';
import 'voice_cloud.dart';
import 'voice_book.dart';
import 'voice_learn.dart';
import 'speech_kit.dart';
import 'voice_hold.dart';
import 'live_audio.dart';
import 'live_call.dart';
import 'voice_parse.dart' show voiceCombine, voiceCorrectHeard;
import 'voice_stage.dart';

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

/// Opens Talk to Kira as the full-screen stage over the blurred app.
/// [hold] follows the finger that popped the bubble (Slide to Save);
/// [slideHint] shows the first hold's hint.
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
  VoiceHold? hold,
  bool slideHint = false,
}) {
  VoiceSheet sheet({
    Key? key,
    ValueChanged<VoiceOutcome?>? onDone,
    VoidCallback? onRelease,
  }) => VoiceSheet(
    key: key,
    state: state,
    now: now,
    tier: tier,
    month: month,
    initialText: initialText,
    listen: listen || hold != null,
    api: api ?? aiHub?.api,
    save: save,
    hold: hold,
    slideHint: slideHint,
    onDone: onDone,
    onRelease: onRelease,
  );
  PageRouteBuilder<VoiceOutcome> route(Widget child, {bool fade = true}) =>
      PageRouteBuilder<VoiceOutcome>(
        opaque: false,
        fullscreenDialog: true,
        transitionDuration: Duration(milliseconds: fade ? 220 : 0),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => child,
        transitionsBuilder: (context, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: child,
        ),
      );
  final nav = Navigator.of(context);
  if (hold == null) return nav.push(route(sheet()));

  // Pushing a route cancels the finger still on the bubble (the Navigator
  // cancels active pointers), so the held stage starts in the overlay and
  // moves into a route, state and all, once the finger lifts.
  final done = Completer<VoiceOutcome?>();
  final key = GlobalKey();
  final shown = ValueNotifier<double>(1);
  late final OverlayEntry entry;
  var moved = false;
  void finish(VoiceOutcome? r) {
    if (moved || done.isCompleted) return;
    done.complete(r);
    shown.value = 0;
    Timer(const Duration(milliseconds: 180), entry.remove);
  }

  void release() {
    if (moved || done.isCompleted) return;
    moved = true;
    entry.remove();
    nav.push(route(sheet(key: key), fade: false)).then(done.complete);
  }

  entry = OverlayEntry(
    builder: (_) => ValueListenableBuilder<double>(
      valueListenable: shown,
      builder: (_, v, child) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: v),
        duration: Duration(milliseconds: v > 0 ? 220 : 180),
        curve: Curves.easeOut,
        builder: (_, o, child) => Opacity(opacity: o, child: child),
        child: child,
      ),
      child: sheet(key: key, onDone: finish, onRelease: release),
    ),
  );
  nav.overlay!.insert(entry);
  return done.future;
}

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
    this.hold,
    this.slideHint = false,
    this.onDone,
    this.onRelease,
  });

  /// Shown in the overlay while held: closes it with the outcome (no route
  /// to pop yet).
  final ValueChanged<VoiceOutcome?>? onDone;

  /// Shown in the overlay while held: the finger lifted, move into a route.
  final VoidCallback? onRelease;

  /// The finger still down after a hold on the bubble (Slide to Save).
  final VoiceHold? hold;

  /// The first hold's "Slide to Save · Let go to check".
  final bool slideHint;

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

class _VoiceSheetState extends State<VoiceSheet> with WidgetsBindingObserver {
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

  /// The mic level (0..1): only the waves, the mic and the hold layer
  /// follow it, so the whole stage doesn't rebuild ~40 times a second.
  final _level = ValueNotifier<double>(0);

  /// The phone sent a level this listen (else the waves move calmly).
  bool _hasLevel = false;

  /// Slide to Save: the finger is still down.
  bool get _holding => widget.hold != null && widget.hold!.released == null;

  /// After a hold ends anywhere but Cancel / armed Save: the rows to check,
  /// with Cancel and Save as tap buttons (is-hold-review).
  bool _review = false;

  /// Closing (Save, Cancel): late words from the recogniser are dropped.
  bool _closing = false;
  Completer<void>? _listenDone;

  /// Kira's question about an unclear row waits until typing settles
  /// (voiceClarifyMaybe after the labels); asked / skipped keys stay done
  /// for the session (voiceClarifyDone).
  final _clarifyDone = <String>{};
  bool _settled = false;
  Json? _cloudClarify;
  Timer? _settle;

  /// Talk with Kira (1.132.0): `live` (Kira AI+'s live voice), `phone`
  /// (the phone's own voice reads Kira's replies, then listens again), or
  /// null. [_call] is the live call while one runs.
  String? _talk;
  KiraLiveCall? _call;
  bool _calling = false;
  bool _kiraTalking = false;
  bool _muted = false;
  int _silentListens = 0;

  /// This month's live voice minutes left (from the server), or null.
  int? _minutesLeft;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.hold?.addListener(_holdChanged);
    _reparse();
    _settleSoon();
    _checkMic();
  }

  /// The app leaving the screen while held: stop and check (the web's
  /// blur / visibilitychange).
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) widget.hold?.cancel();
    // A call never runs on in the background.
    if (s == AppLifecycleState.paused && _talk != null) _endTalk();
  }

  /// voiceHoldRelease: Cancel closes, armed Save saves, anything else
  /// stops listening and leaves the rows to check.
  void _holdChanged() {
    final h = widget.hold!;
    if (h.released == null) {
      return;
    }
    h.removeListener(_holdChanged);
    var at = '';
    final p = h.releasedAt;
    if (h.released == 'up' && p != null) {
      final box = context.findRenderObject() as RenderBox?;
      final local = box == null ? p : box.globalToLocal(p);
      final size = box?.size ?? MediaQuery.sizeOf(context);
      at = voiceHoldHit(
        local,
        voiceHoldLayout(
          h.bubble.shift(-(box?.localToGlobal(Offset.zero) ?? Offset.zero)),
          size,
          side: navModeOf(context) != NavMode.bottom,
        ),
        armed: voiceHoldArmed(_items),
      );
    }
    if (at == 'cancel') {
      _closing = true;
      if (_listening) speechKit.stop();
      _pop();
      return;
    }
    if (at == 'save') {
      _holdSave();
      return;
    }
    widget.onRelease?.call();
    setState(() => _review = true);
    if (_listening) speechKit.stop();
  }

  /// voiceHoldSave: stop, wait for the last words (≤ 600 ms), parse them
  /// on the phone and save with Undo; nothing to save → the rows to check.
  Future<void> _holdSave() async {
    _closing = true;
    setState(() => _review = true);
    if (_listening) {
      await speechKit.stop();
      await _listenDone?.future.timeout(kVoiceSlideFinal, onTimeout: () {});
    }
    if (!mounted) return;
    setState(_reparse);
    if (voiceHoldArmed(_items)) {
      _save();
      return;
    }
    _closing = false;
    widget.onRelease?.call();
  }

  Future<void> _checkMic() async {
    final ok = await speechKit.available(voiceLangTag());
    if (!mounted) return;
    setState(() => _canHear = ok);
    if (ok && widget.listen) _startListening();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.hold?.removeListener(_holdChanged);
    if (_listening) speechKit.stop();
    _endTalk(quiet: true);
    _settle?.cancel();
    _input.dispose();
    _focus.dispose();
    _level.dispose();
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
      _hasLevel = false;
      _status = tr('Listening…');
      _statusWarn = false;
    });
    final done = _listenDone = Completer<void>();
    String heard;
    try {
      heard = await speechKit.listen(
        voiceLangTag(),
        voiceSpeechHints(_st),
        // Hold to talk: a pause never ends it while the finger is down.
        continuous: _holding,
        onPartial: (t) {
          if (mounted) setState(() => _fill(t));
        },
        onLevel: (l) {
          if (!mounted) return;
          _level.value = l;
          if (!_hasLevel) setState(() => _hasLevel = true);
        },
      );
    } on SpeechDenied {
      done.complete();
      if (!mounted) return;
      setState(() {
        _listening = false;
        if (_talk == 'phone') _talk = null;
        _status = tr('Allow the microphone in Settings to talk to Kira.');
        _statusWarn = true;
      });
      return;
    } on SpeechFailed {
      done.complete();
      if (!mounted) return;
      setState(() {
        _listening = false;
        if (_talk == 'phone') _talk = null;
        _status = '';
      });
      return;
    }
    if (!mounted) {
      done.complete();
      return;
    }
    setState(() {
      _listening = false;
      _status = '';
      _level.value = 0;
      if (heard.isNotEmpty) _fill(heard);
    });
    done.complete();
    // Slide to Save or Cancel takes it from here.
    if (_closing) return;
    final t = _input.text.trim();
    if (_talk == 'phone') {
      _phoneHeard(heard.trim().isEmpty ? '' : t);
      return;
    }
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
        if (mounted && _input.text.trim() == t) await _deviceLabel(t);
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

  /// The phone's own AI for rows nothing else answered; rows the person
  /// touched are left alone, and answers stop once the box changes.
  Future<void> _deviceLabel(String text) async {
    final items = _items;
    if (items.isEmpty) return;
    await voiceDeviceLabel(
      _st,
      items,
      _cats,
      still: () =>
          mounted && identical(_items, items) && _input.text.trim() == text,
      onRow: () {
        if (mounted) setState(() {});
      },
    );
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
      _pop(VoiceOutcome(action: KiraAction(cmd, '')));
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
    if (_talk == 'phone') {
      await _phoneSay(turn.text);
      return;
    }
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
    _pop(VoiceOutcome(action: a));
  }

  void _save() {
    if (_items.isEmpty) return;
    final booked = voiceSaveAll(
      widget.state,
      _items,
      dayIso(widget.now),
      nowMs: widget.now.millisecondsSinceEpoch,
    );
    _pop(VoiceOutcome(booked: booked));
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
    final mq = MediaQuery.of(context);
    final holding = _holding;
    final question = _question;
    final asking =
        question != null || (_turns.isNotEmpty && _turns.last.ask != null);
    final armed = voiceHoldArmed(_items);
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                paid ? tr('Talk to Kira') : tr('Voice entry'),
                style: DuitfulType.title(c).copyWith(fontSize: 20),
              ),
            ),
          ),
          if (_talk == 'live' && !_calling) _muteButton(c),
          if (_canHear || _liveAllowed) _talkButton(c),
          Semantics(
            button: true,
            label: tr('Close'),
            excludeSemantics: true,
            child: Pressable(
              key: const Key('voice-close'),
              onTap: _close,
              scale: 0.94,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: DuitfulColors.tint(c.card, 0.8),
                      shape: BoxShape.circle,
                    ),
                    child: GlyphIcon(Glyph.close, size: 16, color: c.ink2),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    // The chat (quality, thread, live words) scrolls; the newest stays in
    // sight above Kira.
    final chat = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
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
        if (_turns.isNotEmpty)
          Column(
            key: const Key('voice-thread'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (var i = 0; i < _turns.length; i++) _turn(c, i)],
          ),
        // The words as they are heard (#voice-transcript); tap to edit.
        if (_listening && _input.text.trim().isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: () => _focus.requestFocus(),
              child: Container(
                key: const Key('voice-transcript'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: DuitfulRadii.mdAll,
                ),
                child: Text(_input.text, style: DuitfulType.body(c)),
              ),
            ),
          ),
      ],
    );

    final centre = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (MediaQuery.disableAnimationsOf(context))
          ValueListenableBuilder<double>(
            valueListenable: _level,
            builder: (_, l, _) => VoiceFigure(
              kira: paid,
              listening: _listening || _talk == 'live',
              level: l,
              small: asking || _items.length > 1,
            ),
          )
        else
          VoiceFigure(
            kira: paid,
            listening: _listening || _talk == 'live',
            level: 0,
            small: asking || _items.length > 1,
          ),
        if (!MediaQuery.disableAnimationsOf(context))
          VoiceWaves(
            listening: _listening || _talk == 'live',
            level: _level,
            hasLevel: _hasLevel,
            height: asking ? 0 : 64,
          ),
        if (_status.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: DuitfulColors.tint(c.card, 0.86),
                borderRadius: DuitfulRadii.pillAll,
              ),
              child: Text(
                _status,
                key: const Key('voice-status'),
                textAlign: TextAlign.center,
                style: DuitfulType.body(c, size: 14).copyWith(
                  color: _statusWarn ? c.warn : c.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );

    // The rows and the box sit on one card at the bottom.
    final bottom = Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: c.classic ? DuitfulRadii.mdAll : DuitfulRadii.lgAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_turns.isEmpty && _items.isEmpty && !holding)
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
          if (_items.isNotEmpty || question != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: mq.size.height * 0.36),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_items.isNotEmpty) _preview(c),
                    if (question != null) _clarifyRow(c, question),
                  ],
                ),
              ),
            ),
          if (!holding) ...[
            const SizedBox(height: 8),
            _inputRow(c),
            const SizedBox(height: 12),
            Row(
              children: [
                if (_review) ...[
                  Expanded(
                    child: DuitfulButton(
                      key: const Key('voice-cancel'),
                      label: tr('Cancel'),
                      look: ButtonLook.ghost,
                      onPressed: _close,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  flex: 2,
                  child: DuitfulButton(
                    key: const Key('voice-save'),
                    label: _saveLabel(),
                    onPressed: _items.isEmpty ? null : _save,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _closing = true;
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            const VoiceBackdrop(),
            Padding(
              padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    head,
                    Expanded(
                      child: SingleChildScrollView(
                        reverse: true,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [chat, const SizedBox(height: 8), centre],
                        ),
                      ),
                    ),
                    bottom,
                    // Room for the targets above the bubble while held.
                    if (holding) SizedBox(height: _holdZone(mq)),
                  ],
                ),
              ),
            ),
            if (holding)
              Positioned.fill(
                child: VoiceHoldLayer(
                  hold: widget.hold!,
                  armed: armed,
                  level: _level,
                  hint: widget.slideHint,
                  side: navModeOf(context) != NavMode.bottom,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// --voice-hold-zone: keep the rows above the targets (and the hint).
  double _holdZone(MediaQueryData mq) {
    final h = widget.hold!;
    // Beside a rail or sidebar the targets sit next to the bubble, clear
    // of the rows, so nothing needs lifting.
    if (navModeOf(context) != NavMode.bottom) return 0;
    final pts = voiceHoldLayout(h.bubble, mq.size);
    final top = math.min(pts.cancel.dy, pts.save.dy) - 32;
    final hint = widget.slideHint ? 40 : 0;
    return math.max(
      0,
      mq.size.height - mq.padding.bottom - (top - 14 - hint) - 8,
    );
  }

  void _close() {
    _closing = true;
    if (_listening) speechKit.stop();
    _endTalk(quiet: true);
    _pop();
  }

  /* ---------- Talk with Kira (1.132.0) ---------- */

  /// Kira AI+'s live voice: AI+ / trial with Kira AI+ on.
  bool get _liveAllowed =>
      widget.api != null &&
      widget.tier.paid &&
      aiCloudAllowed(_st, widget.now.millisecondsSinceEpoch);

  /// The Talk button: a live call when the plan has one, else the phone's
  /// voice; ends the talk that is running.
  Future<void> _toggleTalk() async {
    if (_talk != null) {
      _endTalk();
      return;
    }
    Haptics.light();
    if (_listening) await speechKit.stop();
    if (_liveAllowed) {
      await _startLive();
    } else {
      _startPhone();
    }
  }

  Future<void> _startLive() async {
    final api = widget.api!;
    final ms = widget.now.millisecondsSinceEpoch;
    final history = [for (final t in _turns) t.line];
    final input = redactForCloudAi({
      'lang': appLang,
      'summary': _ask.summary(),
      if (history.isNotEmpty)
        'history': history.length > kVoiceHistoryTurns
            ? history.sublist(history.length - kVoiceHistoryTurns)
            : history,
    });
    final ok = await aiConfirmFirstSend(
      context,
      raw: _st,
      task: 'kira-ask',
      redacted: input,
      save: widget.save ?? () {},
    );
    if (!mounted) return;
    if (!ok) return;
    setState(() {
      _talk = 'live';
      _calling = true;
      _status = tr('Calling Kira…');
      _statusWarn = false;
    });
    final start = await api.live(input, headers: aiAuthHeaders(_st, ms));
    if (!mounted || _talk != 'live') return;
    _minutesFrom(start.voice);
    if (!start.ok) {
      _talk = null;
      _calling = false;
      _startPhone(
        note: start.reason == 'quota'
            ? tr(
                "You've used this month's live voice minutes. Kira will talk with the phone's voice.",
              )
            : tr(
                "Couldn't reach Kira's live voice. Kira will talk with the phone's voice.",
              ),
      );
      return;
    }
    final call = _call = KiraLiveCall(
      start: start,
      tick: () async {
        final r = await api.liveTick(aiAuthHeaders(_st, ms));
        if (mounted) setState(() => _minutesFrom(r.voice));
        return r.ok;
      },
      onConnected: () {
        if (!mounted) return;
        Haptics.light();
        setState(() {
          _calling = false;
          _status = _liveStatus();
        });
      },
      onUserPartial: (t) {
        if (mounted) setState(() => _liveHeard(t, partial: true));
      },
      onUser: (t) {
        if (!mounted) return;
        setState(() {
          _push(VoiceTurn.user(t));
          _liveHeard(t, partial: false);
        });
      },
      onKira: (t, _) {
        if (!mounted) return;
        final sources = [_ask.summary(), for (final x in _turns) x.text];
        setState(
          () => _push(
            VoiceTurn.kira(
              t,
              actions: liveFiguresOk(t, sources)
                  ? const []
                  : [KiraAction('open_reports', tr('Check in Reports'))],
            ),
          ),
        );
      },
      onSpeaking: (on) {
        if (!mounted) return;
        setState(() {
          _kiraTalking = on;
          if (!_calling) _status = _liveStatus();
        });
      },
      onLevel: (l) {
        _level.value = l;
        if (!_hasLevel && mounted) setState(() => _hasLevel = true);
      },
      onEnd: _liveEnded,
    );
    await call.begin();
  }

  void _minutesFrom(Map? voice) {
    if (voice == null) return;
    final used = voice['used'], limit = voice['limit'];
    if (used is num && limit is num) {
      _minutesLeft = math.max(0, (limit - used).toInt());
    }
  }

  String _liveStatus() {
    if (_muted) return tr('Muted');
    final base = _kiraTalking ? tr('Kira is talking…') : tr('Listening…');
    final left = _minutesLeft;
    if (left == null) return base;
    return '$base · ${trn(left, '{n} min left this month', '{n} min left this month')}';
  }

  /// The person's words in a call: an amount shows its Confirm rows (kept
  /// when a later turn has none); anything else is just the chat.
  void _liveHeard(String t, {required bool partial}) {
    final before = _input.text;
    final hadItems = _items.isNotEmpty;
    _fill(t);
    if (_items.isEmpty && hadItems) _fill(before);
    if (!partial && _items.isEmpty) _input.clear();
  }

  void _liveEnded(LiveEnd why) {
    if (!mounted) return;
    _call = null;
    final wasLive = _talk == 'live';
    setState(() {
      _calling = false;
      _kiraTalking = false;
      _level.value = 0;
    });
    if (!wasLive || _closing) return;
    switch (why) {
      case LiveEnd.hangup:
        setState(() {
          _talk = null;
          _status = '';
        });
      case LiveEnd.time:
        // The token's minutes ran out: carry on with a fresh one.
        _talk = null;
        _startLive();
      case LiveEnd.minutes:
        _talk = null;
        _startPhone(
          note: tr(
            "You've used this month's live voice minutes. Kira will talk with the phone's voice.",
          ),
        );
      case LiveEnd.denied:
        setState(() {
          _talk = null;
          _status = tr('Allow the microphone in Settings to talk to Kira.');
          _statusWarn = true;
        });
      case LiveEnd.error:
        _talk = null;
        _startPhone(
          note: tr(
            "Couldn't reach Kira's live voice. Kira will talk with the phone's voice.",
          ),
        );
    }
  }

  /// The phone's own voice: listen, answer aloud, listen again.
  void _startPhone({String? note}) {
    if (!_canHear) {
      setState(() {
        _talk = null;
        _status =
            note ??
            tr("This phone can't hear speech yet. You can type instead.");
        _statusWarn = true;
      });
      return;
    }
    setState(() {
      _talk = 'phone';
      _silentListens = 0;
      _status = note ?? '';
      _statusWarn = note != null;
    });
    if (note != null) {
      _phoneSay(note);
    } else {
      _startListening();
    }
  }

  /// A listen in phone talk ended with [t] (empty: silence).
  void _phoneHeard(String t) {
    if (t.isEmpty) {
      // Two quiet listens in a row end the talk.
      if (++_silentListens >= 2) {
        setState(() {
          _talk = null;
          _status = '';
        });
        return;
      }
      _startListening();
      return;
    }
    _silentListens = 0;
    if (voiceMatchLocalCommand(t) != null) {
      _submit();
      return;
    }
    if (_items.isNotEmpty) {
      // An amount: the rows wait for Save (never saved by voice alone).
      _phoneSay(tr('Got it. Tap Save to keep it.'), listenAfter: false);
      return;
    }
    _askKira(t);
  }

  Future<void> _phoneSay(String text, {bool listenAfter = true}) async {
    if (_talk != 'phone') return;
    setState(() => _kiraTalking = true);
    await phoneVoice.say(text, appLang);
    if (!mounted) return;
    setState(() => _kiraTalking = false);
    if (_talk == 'phone' && listenAfter && !_closing) _startListening();
  }

  void _toggleMute() {
    final call = _call;
    if (call == null) return;
    setState(() {
      _muted = !_muted;
      call.setMuted(_muted);
      _status = _liveStatus();
    });
  }

  /// Ends whichever talk runs; [quiet] when the sheet is closing.
  void _endTalk({bool quiet = false}) {
    final was = _talk;
    _talk = null;
    _muted = false;
    _call?.hangUp();
    _call = null;
    if (was == 'phone') {
      phoneVoice.stop();
      if (_listening) speechKit.stop();
    }
    if (!quiet && mounted && was != null) {
      setState(() {
        _calling = false;
        _kiraTalking = false;
        _status = '';
        _statusWarn = false;
        _level.value = 0;
      });
    }
  }

  /// Closes the stage: the route's pop, or the overlay's while held.
  void _pop([VoiceOutcome? r]) {
    final done = widget.onDone;
    if (done != null) {
      done(r);
    } else {
      Navigator.of(context).pop(r);
    }
  }

  /// Talk with Kira: starts a call (live voice on Kira AI+, else the
  /// phone's voice); while one runs it is the red End button.
  Widget _talkButton(DuitfulColors c) {
    final on = _talk != null;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Semantics(
        button: true,
        label: on ? tr('End talk') : tr('Talk with Kira'),
        excludeSemantics: true,
        child: Pressable(
          key: Key(on ? 'voice-talk-end' : 'voice-talk'),
          onTap: _toggleTalk,
          scale: 0.96,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: on ? c.danger : DuitfulColors.tint(c.primary, 0.14),
              borderRadius: DuitfulRadii.pillAll,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!on) ...[
                  GlyphIcon(Glyph.mic, size: 16, color: c.primary),
                  const SizedBox(width: 6),
                ],
                Text(
                  on ? tr('End') : tr('Talk'),
                  style: DuitfulType.body(c, size: 14).copyWith(
                    color: on ? c.card : c.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _muteButton(DuitfulColors c) => Semantics(
    button: true,
    toggled: _muted,
    label: _muted ? tr('Unmute') : tr('Mute'),
    excludeSemantics: true,
    child: Pressable(
      key: const Key('voice-talk-mute'),
      onTap: _toggleMute,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _muted
                  ? DuitfulColors.tint(c.warn, 0.2)
                  : DuitfulColors.tint(c.card, 0.8),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: GlyphIcon(
                Glyph.mic,
                size: 16,
                color: _muted ? c.warn : c.ink2,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _inputRow(DuitfulColors c) => Row(
    children: [
      Expanded(
        child: TextField(
          key: const Key('voice-input'),
          controller: _input,
          focusNode: _focus,
          autofocus: widget.initialText.isEmpty && !widget.listen,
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
          label: _listening ? tr('Stop listening') : tr('Start voice input'),
          excludeSemantics: true,
          child: Pressable(
            key: const Key('voice-mic-btn'),
            onTap: _startListening,
            child: ValueListenableBuilder<double>(
              valueListenable: _level,
              builder: (_, level, child) => AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _listening
                      ? DuitfulColors.tint(c.primary, 0.14 + level * 0.3)
                      : null,
                ),
                child: child,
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
  );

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
                          fontWeight: FontWeight.w600,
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
                        if (it['ai'] == true)
                          Tooltip(
                            message: tr("Suggested by your phone's AI"),
                            child: Text(
                              'AI',
                              key: Key('voice-ai-$i'),
                              style: DuitfulType.label(
                                c,
                                size: 12,
                                weight: FontWeight.w600,
                                color: c.brandInk,
                              ),
                            ),
                          ),
                        // One switch with both sides shown and the current
                        // one filled, so a spend never reads as money in.
                        if (people.isEmpty)
                          SegmentedButton<bool>(
                            key: Key('voice-kind-$i'),
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(
                                  tr('Spend'),
                                  key: Key('voice-kind-$i-out'),
                                ),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(
                                  tr('Money in'),
                                  key: Key('voice-kind-$i-in'),
                                ),
                              ),
                            ],
                            selected: {income},
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                            ),
                            onSelectionChanged: (s) => setState(
                              () => voiceSetKind(
                                it,
                                s.first ? 'income' : 'expense',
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
