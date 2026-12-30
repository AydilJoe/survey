/// The vault on this phone: lock, unlock, first open, save, relock. Mirrors
/// the web app's handleUnlock / handleSetup / save / relock / rekeyVault and
/// the lock screen's modes (script.js "lock screen").
library;

import 'copied_wallets.dart' show kCopiedWalletsAsked;
import '../onboarding/welcome2_sheet.dart' show kWelcome2Key;
import '../onboarding/whats_new_sheet.dart' show kWhatsNewId, kWhatsNewKey;
import '../onboarding/setup_core.dart'
    show setupEnabled, emptyOnboard, setupMarkRestored;
import '../kira/kira_greet_log.dart';
import '../kira/kira_look.dart';
import '../weather/kira_sky.dart';
import '../capture/capture_channel.dart' show captureKit;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../backup/cloud_backup.dart' show CloudBackup;
import '../haptics.dart';
import '../sound/sounds.dart';
import '../voice/voice_hold.dart'
    show kHoldSlideHintKey, kHoldTalkDoneKey, kVoiceNudgeKey;
import '../i18n.dart';
import '../money.dart';
import '../reminders/reminder_sync.dart';
import '../widget/boat_kit.dart';
import 'biometric.dart';
import 'coerce.dart';
import 'csv.dart';
import 'legacy.dart';
import 'local_store.dart';
import 'receipt_vault.dart';
import 'state.dart';
import 'vault_crypto.dart';

export 'vault_crypto.dart' show kOpenPasscode;

/// What the lock screen shows.
enum LockMode {
  /// Reading the store.
  loading,

  /// No vault yet: Get started / Set a passcode.
  setup,

  /// A vault with a passcode.
  unlock,

  /// A vault without a passcode opening itself (the splash).
  opening,

  /// Unlocked: the app.
  open,
}

typedef KeyDeriver = Future<VaultKey> Function(String passcode, String salt);

/// The web app's words, so translations line up later.
const kOpenRefused = "0000 can't be a passcode. Pick another, or skip it.";
const kNumbersOnly = 'Numbers only';
const kMinDigits = 'Min 4 digits';
const kNoMatch = "Passcodes don't match";
const kWrongPasscode = 'Incorrect passcode';
const kThemeKey = 'duitful.theme';
const kHapticsOffKey = 'duitful.hapticsOff';
const kSoundOffKey = 'duitful.soundOff';

/// Festive Kira ("off" = plain Kira, no greetings), like the web's key.
const kFestiveKiraKey = 'duitful.festiveKira';
const kKiraGreetKey = 'duitful.kiraGreet';

/// Kira in the water ("off" = the ring on Debts, no water on Home).
const kKiraWaterKey = 'duitful.kiraWater';

/// What Kira wears, kept outside the vault so the lock screen, the
/// home-screen widget and the notification can show it: names of drawings
/// only (kira/kira_look.dart), no amounts, dates or reasons.
const kKiraLookKey = 'duitful.kiraLook';

/// 'off' keeps the outfit inside the app.
const kKiraOutsideKey = 'duitful.kiraOutside';
const kLangKey = 'duitful.lang';

/// Settings → Appearance. System, Light and Dark are Kuih lapis; Ais
/// kacang and Riso are light themes of their own; Teh ais and Kopi ais are
/// the original Duitful look, light and dark.
enum ThemeChoice {
  system('System'),
  light('Light'),
  dark('Dark'),
  aisKacang('Ais kacang'),
  riso('Riso'),
  tehAis('Teh ais'),
  kopiAis('Kopi ais');

  const ThemeChoice(this.label);
  final String label;

  /// The web's Pastel and Ocean became Ais kacang and Riso in 2.0.
  static ThemeChoice parse(String? v) => switch (v) {
    'pastel' => aisKacang,
    'ocean' => riso,
    // Test builds had one Classic that followed the phone: its light half.
    'classic' => tehAis,
    _ => values.firstWhere((t) => t.name == v, orElse: () => system),
  };
}

const kNotCsv = "That file isn't a Duitful CSV export.";

/// Where a vault on the start screen came back from: the app says welcome
/// back once (showRestoreCelebration), then clears it.
class Restored {
  const Restored(this.from, {this.legacyCards = false});

  /// "csv", "icloud" or "drive".
  final String from;

  /// The CSV predates the card columns: its card spends count as cash.
  final bool legacyCards;
}

/// Backgrounded for longer than this locks again (AUTO_LOCK_MS).
const Duration kAutoLockAfter = Duration(seconds: 10);

class VaultController extends ChangeNotifier {
  VaultController({
    required this.store,
    this.biometric = const NoBiometricGate(),
    KeyDeriver? derive,
    DateTime Function()? clock,
    this.random,
    this.legacy,
  }) : _derive = derive ?? VaultKey.derive,
       _clock = clock ?? DateTime.now;

  /// Already open, for tests and previews: nothing is written.
  VaultController.unlocked(DuitfulState s, {DateTime Function()? clock})
    : store = MemoryLocalStore(),
      biometric = const NoBiometricGate(),
      _derive = VaultKey.derive,
      _clock = clock ?? DateTime.now,
      random = null,
      legacy = null,
      _readOnly = true {
    state = s;
    mode = LockMode.open;
  }

  final LocalStore store;
  final BiometricGate biometric;
  final KeyDeriver _derive;
  final DateTime Function() _clock;

  /// Salts, IVs and ids; a seeded one in tests.
  final Random? random;

  /// Brings the Capacitor app's vault over on a start with none.
  final LegacyMover? legacy;

  /// The vault on this start came over from the previous version.
  bool movedFromOldApp = false;
  bool _readOnly = false;

  LockMode mode = LockMode.loading;
  DuitfulState state = DuitfulState.empty();
  VaultKey? _key;

  /// The vault opens without a passcode.
  bool isOpenVault = false;

  /// Fingerprint / face unlock is on for this vault.
  bool biometricOn = false;

  /// First open: they chose "Set a passcode", so the fields show.
  bool wantsPasscode = false;

  /// The line under the form; null when there is nothing wrong.
  String? error;

  /// Set once after a passcode unlock or setup when the phone can scan and
  /// it was never offered; the lock screen's host asks once and clears it.
  String? offerBiometricFor;

  DateTime? _hiddenAt;
  Future<void> _saveChain = Future.value();

  bool get unlocked => _key != null || _readOnly;

  /// Where the receipt photos kept for tax live (the app's support folder);
  /// null where nothing can be kept.
  Directory? receiptsDir;

  /// Tests hand the vault a store with a fake key.
  ReceiptVault? receiptsForTest;

  /// The receipt photos, while unlocked.
  ReceiptVault? get receipts {
    if (receiptsForTest != null) return receiptsForTest;
    final key = _key, dir = receiptsDir;
    if (key == null || dir == null) return null;
    return ReceiptVault(dir, KeySealer(key, random), clock: _clock);
  }

  /// Photos nothing points at any more (a claim deleted, its Undo long
  /// gone) go once the vault opens.
  void _sweepReceipts() {
    final r = receipts;
    if (r == null) return;
    unawaited(r.sweep(receiptIdsIn(state.raw)).catchError((_) => 0));
  }

  /// Decide the first lock mode, like the boot block in script.js.
  Future<void> boot() async {
    await loadTheme();
    var hasEnc = await store.get(kEncKey) != null;
    final mover = legacy;
    if (!hasEnc && mover != null) {
      try {
        movedFromOldApp = await mover.moveVault() == LegacyMove.moved;
      } catch (_) {
        movedFromOldApp = false;
      }
      hasEnc = await store.get(kEncKey) != null;
    }
    isOpenVault = await store.get(kOpenFlag) == '1';
    biometricOn = await store.get(kBiometricFlag) == '1';
    if (hasEnc && isOpenVault) {
      await _openWithoutPasscode();
    } else {
      // An iPhone keeps the widget's item when the app is deleted.
      if (!hasEnc) unawaited(boatKit.clear());
      _set(hasEnc ? LockMode.unlock : LockMode.setup);
    }
  }

  Future<void> _openWithoutPasscode() async {
    _set(LockMode.opening);
    if (!await unlock(kOpenPasscode, silent: true)) {
      // The flag was stale: the fixed code no longer opens it.
      await store.remove(kOpenFlag);
      isOpenVault = false;
      _set(LockMode.unlock);
    }
  }

  void _set(LockMode m) {
    mode = m;
    notifyListeners();
  }

  void chooseSetPasscode() {
    wantsPasscode = true;
    error = null;
    notifyListeners();
  }

  /// handleUnlock: false (and the error line) on a wrong passcode.
  Future<bool> unlock(String passcode, {bool silent = false}) async {
    final rec = VaultRecord.tryParse(await store.get(kEncKey));
    if (rec == null) {
      if (!silent) _fail('No encrypted data.');
      return false;
    }
    try {
      final key = await _derive(passcode, rec.salt);
      final plain = await key.decrypt(rec);
      _key = key;
      state = DuitfulState.coerce(plain, now: _clock());
    } catch (_) {
      if (!silent) _fail(kWrongPasscode);
      return false;
    }
    error = null;
    if (passcode != kOpenPasscode) await _maybeOfferBiometric(passcode);
    _set(LockMode.open);
    _sweepReceipts();
    return true;
  }

  /// handleSetup. Returns false with [error] set when the passcode is refused.
  Future<bool> setup(
    String passcode,
    String confirm, {
    bool open = false,
    DuitfulState? initial,
  }) async {
    final why = passcodeProblem(passcode, confirm, open: open);
    if (why != null) {
      _fail(why);
      return false;
    }
    final salt = VaultKey.newSalt(random);
    _key = await _derive(passcode, salt);
    // A brand-new vault gets the first-run setup; a restore never does.
    state =
        initial ??
        (DuitfulState.empty()
          ..raw['onboard'] = setupEnabled ? emptyOnboard() : null);
    if (initial != null) {
      setupMarkRestored(state.raw);
    } else {
      // The setup covers new people, never the 2.0 welcome.
      await markWelcome2();
      // No copy in a new vault ever lost its wallet.
      state.raw[kCopiedWalletsAsked] = true;
      // Nothing is new to someone who has just installed.
      await markWhatsNew();
    }
    await _write();
    if (open) {
      await store.set(kOpenFlag, '1');
    } else {
      await store.remove(kOpenFlag);
    }
    isOpenVault = open;
    wantsPasscode = false;
    error = null;
    if (!open) await _maybeOfferBiometric(passcode);
    _set(LockMode.open);
    return true;
  }

  /// The start screen's restore from a CSV export: a new vault without a
  /// passcode, as Get started makes, holding the file's data (this
  /// device's own fields kept, as importCsvFile does). False with [error]
  /// set when the file isn't a Duitful export.
  Future<bool> restoreCsv(String text) async {
    final CsvImport imported;
    try {
      imported = fromCsv(
        text,
        coercer: Coercer(now: _clock(), random: random),
      );
    } on CsvFormatError catch (e) {
      _fail('$kNotCsv ${e.message}');
      return false;
    } catch (_) {
      _fail(kNotCsv);
      return false;
    }
    final next = DuitfulState.coerce(
      keepDeviceFields(imported.state, DuitfulState.empty().raw),
      now: _clock(),
    );
    // Someone bringing data back never sees the tour.
    next.raw['guideSeen'] = true;
    if (!await setup(kOpenPasscode, kOpenPasscode, open: true, initial: next)) {
      return false;
    }
    restored = Restored('csv', legacyCards: imported.legacyCards);
    notifyListeners();
    return true;
  }

  /// The start screen's "Restore from backup" (handleRestoreFromDrive): a
  /// backup made without a passcode opens with the open code, else with
  /// [passcode], the one used on the other phone, which this vault keeps.
  /// False when the code doesn't open it.
  Future<bool> restoreBackup(
    VaultRecord rec,
    String from, {
    String? passcode,
  }) async {
    final code = passcode ?? kOpenPasscode;
    Object? plain;
    try {
      plain = await (await _derive(code, rec.salt)).decrypt(rec);
    } catch (_) {
      return false;
    }
    final next = DuitfulState.coerce(plain, now: _clock());
    // Someone bringing data back never sees the tour.
    next.raw['guideSeen'] = true;
    final open = code == kOpenPasscode;
    if (!await setup(code, code, open: open, initial: next)) return false;
    restored = Restored(from);
    notifyListeners();
    return true;
  }

  /// Settings → Import CSV (importCsvFile): the file's data replaces this
  /// vault's in place, this device's own fields kept. Null when it worked,
  /// else why not; [lastImport] says what came in.
  Future<String?> importCsv(String text) async {
    final CsvImport imported;
    try {
      imported = fromCsv(
        text,
        coercer: Coercer(now: _clock(), random: random),
      );
    } on CsvFormatError catch (e) {
      return '$kNotCsv ${e.message}';
    } catch (_) {
      return kNotCsv;
    }
    final next = DuitfulState.coerce(
      keepDeviceFields(imported.state, state.raw),
      now: _clock(),
    );
    next.raw['guideSeen'] = true;
    _replace(next.raw);
    lastImport = imported;
    await save();
    return null;
  }

  /// What the last Settings import brought in.
  CsvImport? lastImport;

  /// Settings → Export CSV.
  String exportCsv() => toCsv(
    state.raw,
    coercer: Coercer(now: _clock(), random: random),
  );

  /// Settings → Clear all data: an empty vault under the same passcode.
  /// Unlike the web, Pro, the trial and this device's counters stay: they
  /// were bought or used here, not data.
  Future<void> clearAll() async {
    final next = DuitfulState.coerce(
      keepDeviceFields(DuitfulState.empty().raw, state.raw),
      now: _clock(),
    );
    next.raw['guideSeen'] = true;
    _replace(next.raw);
    await save();
  }

  /// The same [state] object keeps its identity, so every screen holding
  /// it sees the new data.
  void _replace(Json raw) {
    state.raw
      ..clear()
      ..addAll(raw);
  }

  /// The look: system, light or dark (device-only, like the web's
  /// localStorage theme).
  ThemeChoice theme = ThemeChoice.system;

  Future<void> loadTheme() async {
    theme = ThemeChoice.parse(await store.get(kThemeKey));
    haptics = await store.get(kHapticsOffKey) != '1';
    hapticsOn = haptics;
    sounds = await store.get(kSoundOffKey) != '1';
    holdTalkDone = await store.get(kHoldTalkDoneKey) == '1';
    slideHintShown = await store.get(kHoldSlideHintKey) == '1';
    voiceNudgeShown = await store.get(kVoiceNudgeKey) == '1';
    soundOn = sounds;
    setSoundOn = setSounds;
    festiveKira = await store.get(kFestiveKiraKey) != 'off';
    kiraWater = await store.get(kKiraWaterKey) != 'off';
    kiraLook = KiraLook.parse(await store.get(kKiraLookKey));
    kiraOutside = await store.get(kKiraOutsideKey) != 'off';
    await sky.load();
    kiraGreet = KiraGreetLog.parse(await store.get(kKiraGreetKey));
    welcome2 = await store.get(kWelcome2Key) ?? '';
    whatsNew = await store.get(kWhatsNewKey) ?? '';
    language = await store.get(kLangKey) ?? 'auto';
    await setAppLanguage(resolveLang(language, deviceLanguage()));
    notifyListeners();
  }

  /// Settings → Language: 'auto' (the phone's) or a code; device-only,
  /// like the web's `duitful.lang`.
  String language = 'auto';

  /// The phone's language code; replaced in tests.
  String Function() deviceLanguage = () =>
      PlatformDispatcher.instance.locale.languageCode;

  Future<void> setLanguage(String pref) async {
    language = pref;
    await setAppLanguage(resolveLang(pref, deviceLanguage()));
    notifyListeners();
    await store.set(kLangKey, pref);
  }

  /// Settings → Appearance → Festive Kira (device-only).
  bool festiveKira = true;

  /// Settings → Appearance → Kira in the water (device-only).
  bool kiraWater = true;

  Future<void> setKiraWater(bool on) async {
    kiraWater = on;
    notifyListeners();
    await store.set(kKiraWaterKey, on ? 'on' : 'off');
  }

  /// What Kira wears, from the vault's own record (data/kira_pet.dart).
  KiraLook kiraLook = KiraLook.plain;

  /// Settings and the closet: show it on the home screen and in the
  /// notification too (device-only).
  bool kiraOutside = true;
  KiraLook get kiraLookOutside => kiraOutside ? kiraLook : KiraLook.plain;

  Future<void> setKiraLook(KiraLook look) async {
    if (look == kiraLook) return;
    kiraLook = look;
    notifyListeners();
    if (look.isPlain) {
      await store.remove(kKiraLookKey);
    } else {
      await store.set(kKiraLookKey, look.encode());
    }
  }

  Future<void> setKiraOutside(bool on) async {
    kiraOutside = on;
    notifyListeners();
    await store.set(kKiraOutsideKey, on ? 'on' : 'off');
  }

  /// The sky over the city picked for Kira (weather/kira_sky.dart).
  late final KiraSkyWatch sky = KiraSkyWatch(
    store,
    clock: _clock,
    onChange: notifyListeners,
  );

  /// The season greetings shown on this device.
  KiraGreetLog kiraGreet = KiraGreetLog();

  /// Welcome to Duitful 2.0 on this device: '' not yet, 'x' seen (or a
  /// brand-new vault). Unread stores (tests) count as seen.
  String welcome2 = 'x';

  /// The welcome-back sheet while it is open; other sheets wait for it.
  Future<void>? welcomeBack;

  Future<void> markWelcome2() async {
    welcome2 = 'x';
    await store.set(kWelcome2Key, 'x');
  }

  /// The last What's new card seen on this device (kWhatsNewId). Unread
  /// stores (tests) count as seen.
  String whatsNew = kWhatsNewId;

  /// The day the wallet question (copied_wallets_sheet.dart) was closed
  /// without an answer since the app started. Never saved.
  String copiedWalletsClosed = '';

  Future<void> markWhatsNew() async {
    whatsNew = kWhatsNewId;
    await store.set(kWhatsNewKey, kWhatsNewId);
  }

  Future<void> saveKiraGreet() => store.set(kKiraGreetKey, kiraGreet.encode());

  Future<void> setFestiveKira(bool on) async {
    festiveKira = on;
    notifyListeners();
    await store.set(kFestiveKiraKey, on ? 'on' : 'off');
  }

  /// A hold on the bubble has opened Talk to Kira (the "Hold to talk" pill
  /// and the voice nudge stop). Unread stores (tests) count as done.
  bool holdTalkDone = true;

  /// The first hold's "Slide to Save · Let go to check" has shown.
  bool slideHintShown = true;

  /// The once-only "Faster next time" nudge after a manual save has shown.
  bool voiceNudgeShown = true;

  Future<void> markHoldTalkDone() async {
    if (holdTalkDone) return;
    holdTalkDone = true;
    notifyListeners();
    await store.set(kHoldTalkDoneKey, '1');
  }

  Future<void> markSlideHint() async {
    slideHintShown = true;
    await store.set(kHoldSlideHintKey, '1');
  }

  Future<void> markVoiceNudge() async {
    voiceNudgeShown = true;
    await store.set(kVoiceNudgeKey, '1');
  }

  /// Settings → Sounds: the bubble, saves and Kira's story (device-only,
  /// the web's `duitful.soundOff`).
  bool sounds = true;

  Future<void> setSounds(bool on) async {
    sounds = on;
    soundOn = on;
    if (!on) unawaited(Sounds.stopSurface());
    notifyListeners();
    await store.set(kSoundOffKey, on ? '' : '1');
  }

  /// Settings → Haptics (device-only, the web's `duitful.hapticsOff`).
  bool haptics = true;

  Future<void> setHaptics(bool on) async {
    haptics = on;
    hapticsOn = on;
    notifyListeners();
    await store.set(kHapticsOffKey, on ? '' : '1');
  }

  /// Settings → Reminders: how many days ahead Upcoming looks (0–31).
  Future<void> setDaysAhead(int days) {
    final r = state.raw['reminders'];
    final map = r is Map<String, dynamic> ? r : <String, dynamic>{};
    map['daysAhead'] = days.clamp(0, 31);
    state.raw['reminders'] = map;
    return save();
  }

  /// Settings → Currency: the display only; amounts stay as saved.
  Future<void> setCurrency(String code) {
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) return Future.value();
    state.raw['currency'] = code;
    return save();
  }

  /// The phone's reminders, rescheduled after each change while open.
  ReminderSync? reminders;

  /// iCloud / Google Drive backup; null in tests and builds without it.
  CloudBackup? cloud;

  @override
  void notifyListeners() {
    displayCurrency = state.currency.toUpperCase();
    if (unlocked) reminders?.request(state);
    super.notifyListeners();
  }

  Future<void> setTheme(ThemeChoice t) async {
    theme = t;
    notifyListeners();
    await store.set(kThemeKey, t.name);
  }

  /// Set on a restore from the start screen until the welcome is shown.
  Restored? restored;

  /// Gives an open vault a passcode, or a new one: the problem, or null
  /// once it is saved. Fingerprint / face is offered as after setup.
  Future<String?> setPasscode(String passcode, String confirm) async {
    final why = passcodeProblem(passcode, confirm);
    if (why != null) return why;
    await rekey(passcode);
    await _maybeOfferBiometric(passcode);
    notifyListeners();
    return null;
  }

  /// The checks handleSetup makes, in its order.
  static String? passcodeProblem(
    String passcode,
    String confirm, {
    bool open = false,
  }) {
    if (!open && passcode == kOpenPasscode) return kOpenRefused;
    if (!RegExp(r'^\d+$').hasMatch(passcode)) return kNumbersOnly;
    if (passcode.length < 4) return kMinDigits;
    if (passcode != confirm) return kNoMatch;
    return null;
  }

  void _fail(String why) {
    error = why;
    notifyListeners();
  }

  /// save(): stamp the device and the edit time, then encrypt a snapshot.
  /// Writes run one after another, so the last save always wins.
  Future<void> save() {
    if (_key == null) return Future.value(); // pre-unlock writes are ignored
    final raw = state.raw;
    if (raw['deviceId'] is! String || (raw['deviceId'] as String).isEmpty) {
      raw['deviceId'] = uid(random);
    }
    raw['lastEditedAt'] = _clock().toUtc().toIso8601String();
    notifyListeners();
    return _saveChain = _saveChain.then((_) => _write()).then((_) {
      for (final l in List.of(saveListeners)) {
        l();
      }
    });
  }

  /// Told after each save() is written: cloud backup schedules its upload.
  final List<void Function()> saveListeners = [];

  /// The encrypted record as stored (what a backup uploads).
  Future<String?> encryptedRecord() async {
    await _saveChain;
    return store.get(kEncKey);
  }

  /// restoreFromDrive's decrypt: the backup carries its own salt, so try
  /// this vault's key, then the fixed code of a vault without a passcode,
  /// or [passcode] when given. On success the data replaces this device's
  /// and is re-encrypted under the local key. False when nothing opens it.
  Future<bool> restoreRecord(VaultRecord rec, {String? passcode}) async {
    if (_key == null) return false;
    Object? plain;
    final tries = <Future<VaultKey> Function()>[
      if (passcode == null) () async => _key!,
      if (passcode == null) () => _derive(kOpenPasscode, rec.salt),
      if (passcode != null) () => _derive(passcode, rec.salt),
    ];
    for (final t in tries) {
      try {
        plain = await (await t()).decrypt(rec);
        break;
      } catch (_) {}
    }
    if (plain == null) return false;
    await _saveChain;
    state = DuitfulState.coerce(plain, now: _clock());
    await _write();
    // Kira's outfit kept outside the vault follows the restored one now,
    // not at the next save.
    try {
      await setKiraLook(KiraLook.fromJson(state.raw['kiraPet']));
    } catch (_) {}
    notifyListeners();
    return true;
  }

  Future<void> _write() async {
    final key = _key;
    if (key == null) return;
    final rec = await key.encrypt(state.raw, random);
    await store.set(kEncKey, rec.encode());
  }

  /// relock(): drop the key; nothing to lock without a passcode.
  void relock() {
    if (isOpenVault || _key == null) return;
    _key = null;
    state = DuitfulState.empty();
    error = null;
    _set(LockMode.unlock);
  }

  /// Auto-lock: away for longer than [kAutoLockAfter].
  void appHidden() {
    if (_key != null) _hiddenAt = _clock();
  }

  void appShown() {
    final at = _hiddenAt;
    _hiddenAt = null;
    if (at != null && _clock().difference(at) > kAutoLockAfter) relock();
  }

  /// "Forgot passcode? Reset and wipe data".
  Future<void> resetAndWipe() async {
    await _saveChain;
    final dir = receiptsDir;
    if (dir != null) {
      await ReceiptVault(dir, _NoSealer()).wipe(); // the photos go too
    }
    await store.remove(kEncKey);
    await store.remove(kOpenFlag);
    await store.remove(kBiometricFlag);
    await biometric.disable();
    _key = null;
    state = DuitfulState.empty();
    await setKiraLook(KiraLook.plain);
    await sky.pick(null);
    await captureKit.setKira(null); // and the notification's own picture
    await boatKit.clear(); // Kira's boat on the home screen goes misty
    isOpenVault = false;
    biometricOn = false;
    wantsPasscode = false;
    error = null;
    _set(LockMode.setup);
  }

  /// True when [passcode] opens the vault as it is stored now.
  Future<bool> passcodeMatches(String passcode) async {
    final rec = VaultRecord.tryParse(await store.get(kEncKey));
    if (rec == null) return false;
    try {
      await (await _derive(passcode, rec.salt)).decrypt(rec);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// rekeyVault: re-encrypt under a new code (or [kOpenPasscode] with
  /// [open]: no lock from now on). Biometrics follow the new code.
  Future<void> rekey(String newPass, {bool open = false}) async {
    await _saveChain;
    final old = receipts;
    final next = await _derive(newPass, VaultKey.newSalt(random));
    // The photos are sealed with the vault's key: reseal them first.
    if (old != null) await old.rekey(KeySealer(next, random));
    _key = next;
    await _write();
    if (open) {
      await store.set(kOpenFlag, '1');
    } else {
      await store.remove(kOpenFlag);
    }
    isOpenVault = open;
    if (biometricOn) {
      if (open || !await biometric.enable(newPass)) await disableBiometric();
    }
    notifyListeners();
  }

  Future<void> _maybeOfferBiometric(String passcode) async {
    if (biometricOn) return;
    if (await store.get(kBiometricOffered) == '1') return;
    if (!await biometric.available()) return;
    offerBiometricFor = passcode;
  }

  /// The offer was answered (or dismissed): never ask again.
  Future<bool> answerBiometricOffer({required bool enable}) async {
    final pass = offerBiometricFor;
    offerBiometricFor = null;
    await store.set(kBiometricOffered, '1');
    if (!enable || pass == null) return false;
    return enableBiometric(pass);
  }

  Future<bool> enableBiometric(String passcode) async {
    if (!await biometric.enable(passcode)) return false;
    await store.set(kBiometricFlag, '1');
    biometricOn = true;
    notifyListeners();
    return true;
  }

  Future<void> disableBiometric() async {
    await biometric.disable();
    await store.remove(kBiometricFlag);
    biometricOn = false;
    notifyListeners();
  }

  /// One scan; a cancel or a stale passcode leaves the passcode field.
  Future<bool> biometricUnlock() async {
    if (!biometricOn || mode != LockMode.unlock) return false;
    final pass = await biometric.unlock();
    if (pass == null) return false;
    if (await unlock(pass, silent: true)) return true;
    // The kept passcode no longer opens the vault: switch it off.
    await disableBiometric();
    return false;
  }
}

class _NoSealer implements ReceiptSealer {
  @override
  Future<({String iv, String ct})> seal(List<int> plain) =>
      throw UnsupportedError('locked');
  @override
  Future<Uint8List> open(String iv, String ct) =>
      throw UnsupportedError('locked');
}
