import Flutter
import Accelerate
import AVFoundation
import AppIntents
import BackgroundTasks
import CryptoKit
import Security
import Speech
import UIKit
import UserNotifications
import WebKit
import WidgetKit
import CloudKit
#if canImport(FoundationModels)
import FoundationModels
#endif
import Vision
import VisionKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var legacyMove: DuitfulLegacyMove?
  private var icloud: DuitfulICloud?
  private var kit: DuitfulKit?
  private var live: DuitfulLive?
  private var video: DuitfulVideo?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Reminders (flutter_local_notifications) also show while the app is open.
    UNUserNotificationCenter.current().delegate = self
    // The split-payment check must be registered before launch ends.
    DuitfulRelayWatch.register()
    // Siri and Spotlight only learn the App Shortcuts when the app says so.
    if #available(iOS 17.0, *) { DuitfulAppShortcuts.updateAppShortcutParameters() }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Moving data over from the Capacitor app (DuitfulLegacyMove below).
    legacyMove = DuitfulLegacyMove(messenger: engineBridge.applicationRegistrar.messenger())
    // iCloud backup (lib/backup/icloud_transport.dart).
    icloud = DuitfulICloud(messenger: engineBridge.applicationRegistrar.messenger())
    // Receipt scan: Vision text reading and the document camera.
    kit = DuitfulKit(messenger: engineBridge.applicationRegistrar.messenger())
    // Talk with Kira's live voice: mic + speaker at once (DuitfulLive below).
    live = DuitfulLive(messenger: engineBridge.applicationRegistrar.messenger())
    // Kira's story shared as a short video (DuitfulVideo below).
    video = DuitfulVideo(messenger: engineBridge.applicationRegistrar.messenger())
    // Share / Open in: statement PDFs and photos (DuitfulSharedIn below).
    DuitfulSharedIn.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())
    // Home Screen quick actions and Siri / Shortcuts (DuitfulQuickLinks below).
    DuitfulQuickLinks.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())
  }
}

/// Share / Open in Duitful (the Capacitor app's readSharedFile): iOS copies a
/// PDF or photo from Mail, Files or a bank app into the app's Inbox and opens
/// Duitful with its file URL (SceneDelegate). Each one is moved straight into
/// tmp/shared (nothing left in Documents/Inbox) and kept until the app is
/// unlocked and asks. Channel `duitful/share`: `take` → [{path, mime, name}],
/// once; `shared` (to Dart) when something new arrives while open. Only
/// files inside the app's own container, PDFs and images, at most 12, each at
/// most 25 MB.
final class DuitfulSharedIn {
  static let shared = DuitfulSharedIn()
  private var channel: FlutterMethodChannel?
  private var kept: [[String: String]] = []
  private let maxFiles = 12
  private let maxBytes = 25 * 1024 * 1024

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "duitful/share", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "take":
        let out = self.kept
        self.kept = []
        result(out)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  /// File URLs from an open; true when any was kept.
  @discardableResult
  func keep(_ urls: [URL]) -> Bool {
    let fm = FileManager.default
    let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.resolvingSymlinksInPath().path
    let dir = fm.temporaryDirectory.appendingPathComponent("shared", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    var got: [[String: String]] = []
    for url in urls where url.isFileURL {
      let path = url.standardizedFileURL.resolvingSymlinksInPath().path
      guard path.hasPrefix(home + "/") else { continue }
      let ext = url.pathExtension.lowercased()
      let mime: String
      switch ext {
      case "pdf": mime = "application/pdf"
      case "jpg", "jpeg": mime = "image/jpeg"
      case "png": mime = "image/png"
      case "heic", "heif": mime = "image/heic"
      case "webp": mime = "image/webp"
      default: try? fm.removeItem(at: url); continue
      }
      let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
      guard size > 0, size <= maxBytes, got.count < maxFiles else {
        try? fm.removeItem(at: url)
        continue
      }
      let dest = dir.appendingPathComponent("in-\(UUID().uuidString).\(ext)")
      do {
        try fm.moveItem(at: url, to: dest)
      } catch {
        guard (try? fm.copyItem(at: url, to: dest)) != nil else { continue }
        try? fm.removeItem(at: url)
      }
      got.append(["path": dest.path, "mime": mime, "name": url.lastPathComponent])
    }
    guard !got.isEmpty else { return false }
    kept = got
    channel?.invokeMethod("shared", arguments: nil)
    return true
  }
}

/// iCloud backup, the same record the Capacitor app's DuitfulICloudPlugin
/// writes: CloudKit's private database in iCloud.com.aydiljoe.duitful,
/// record type `Backup`, name `duitful-backup`, the body as an asset in
/// `payload`. Channel `duitful/icloud`: `status` → {available, reason},
/// `read` → {data} (NSNull when there is none), `write` {data}.
final class DuitfulICloud: NSObject {
  private static let containerId = "iCloud.com.aydiljoe.duitful"
  private static let recordType = "Backup"
  private static let recordName = "duitful-backup"
  private static let payloadKey = "payload"

  private let channel: FlutterMethodChannel
  private lazy var container = CKContainer(identifier: Self.containerId)
  private var database: CKDatabase { container.privateCloudDatabase }
  private var recordID: CKRecord.ID { CKRecord.ID(recordName: Self.recordName) }

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "duitful/icloud", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "GONE", message: nil, details: nil))
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "status": self.status(result)
      case "read": self.read(result)
      case "write": self.write(args["data"] as? String, result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func reply(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async { result(value) }
  }

  private func status(_ result: @escaping FlutterResult) {
    container.accountStatus { status, error in
      switch status {
      case .available:
        self.reply(result, ["available": true, "reason": ""])
      case .noAccount:
        self.reply(result, ["available": false, "reason": "no-account"])
      case .restricted:
        self.reply(result, ["available": false, "reason": "restricted"])
      case .temporarilyUnavailable:
        self.reply(result, ["available": false, "reason": "temporarily-unavailable"])
      default:
        self.reply(result, [
          "available": false,
          "reason": "error",
          "message": error?.localizedDescription ?? "Couldn't determine the iCloud account",
        ])
      }
    }
  }

  private func write(_ text: String?, _ result: @escaping FlutterResult) {
    guard let text = text, let data = text.data(using: .utf8) else {
      reply(result, FlutterError(code: "BAD_INPUT", message: "Nothing to save", details: nil))
      return
    }
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("duitful-backup-\(UUID().uuidString).json")
    do {
      try data.write(to: tmp, options: .atomic)
    } catch {
      reply(result, FlutterError(
        code: "WRITE_FAILED",
        message: "Couldn't prepare the backup: \(error.localizedDescription)",
        details: nil))
      return
    }
    let record = CKRecord(recordType: Self.recordType, recordID: recordID)
    record[Self.payloadKey] = CKAsset(fileURL: tmp)
    let op = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)
    op.savePolicy = .allKeys
    op.qualityOfService = .userInitiated
    op.modifyRecordsResultBlock = { outcome in
      try? FileManager.default.removeItem(at: tmp)
      switch outcome {
      case .success:
        self.reply(result, ["ok": true])
      case .failure(let error):
        let (message, code) = Self.describe(error, verb: "save to")
        self.reply(result, FlutterError(code: code, message: message, details: nil))
      }
    }
    database.add(op)
  }

  private func read(_ result: @escaping FlutterResult) {
    database.fetch(withRecordID: recordID) { record, error in
      if let ck = error as? CKError, ck.code == .unknownItem {
        self.reply(result, ["data": NSNull()])
        return
      }
      if let error = error {
        let (message, code) = Self.describe(error, verb: "read from")
        self.reply(result, FlutterError(code: code, message: message, details: nil))
        return
      }
      guard let asset = record?[Self.payloadKey] as? CKAsset,
        let url = asset.fileURL,
        let data = try? Data(contentsOf: url),
        let text = String(data: data, encoding: .utf8)
      else {
        self.reply(result, FlutterError(
          code: "READ_FAILED", message: "The iCloud backup is damaged", details: nil))
        return
      }
      self.reply(result, ["data": text])
    }
  }

  private static func describe(_ error: Error, verb: String) -> (String, String) {
    guard let ck = error as? CKError else {
      return ("Couldn't \(verb) iCloud: \(error.localizedDescription)", "FAILED")
    }
    if ck.code == .partialFailure, let inner = ck.partialErrorsByItemID?.values.first {
      return describe(inner, verb: verb)
    }
    switch ck.code {
    case .notAuthenticated:
      return ("Sign in to iCloud in the Settings app first.", "NO_ACCOUNT")
    case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
      return ("iCloud can't be reached right now. It will try again on your next change.", "OFFLINE")
    case .quotaExceeded:
      return ("Your iCloud storage is full.", "QUOTA")
    default:
      return ("Couldn't \(verb) iCloud (\(ck.code.rawValue)): \(ck.localizedDescription)", "FAILED")
    }
  }
}

/// Moving data over from the Capacitor app (lib/data/legacy.dart).
///
/// The Capacitor app kept its data in its WKWebView, at capacitor://localhost,
/// in the default website data store. A WKWebView in this app at that same
/// address, with the same store, sees the same localStorage and IndexedDB, so
/// this opens one (1 pt, see-through, never touched) on a blank page served
/// from memory, runs the script Dart sends (assets/legacy_move.js) and hands
/// each message it posts back over the `duitful/legacy` channel. Nothing goes
/// to the network, and the script only reads.
///
/// Dart: `run` {session, origin, script} → true once started; `stop`
/// {session}. Back to Dart: `message` {session, body}, body being the
/// script's JSON text. A run that goes quiet for 15 s gets a "failed".
final class DuitfulLegacyMove: NSObject, WKNavigationDelegate {
  private final class Run {
    let web: WKWebView
    let script: String
    var started = false
    var idle: DispatchWorkItem?

    init(web: WKWebView, script: String) {
      self.web = web
      self.script = script
    }
  }

  /// Holds the message handler weakly: WebKit keeps a strong reference to it.
  private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var owner: DuitfulLegacyMove?
    let session: Int

    init(owner: DuitfulLegacyMove, session: Int) {
      self.owner = owner
      self.session = session
    }

    func userContentController(
      _ userContentController: WKUserContentController,
      didReceive message: WKScriptMessage
    ) {
      guard let body = message.body as? String else { return }
      owner?.deliver(session: session, body: body)
    }
  }

  /// Answers every capacitor:// request with an empty page from memory.
  private final class BlankPage: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
      let url = urlSchemeTask.request.url ?? URL(string: "capacitor://localhost/")!
      let html = "<!doctype html><html><head><meta charset=\"utf-8\"></head><body></body></html>"
      let response = HTTPURLResponse(
        url: url,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "text/html; charset=utf-8"]
      )
      if let response = response {
        urlSchemeTask.didReceive(response)
      }
      urlSchemeTask.didReceive(Data(html.utf8))
      urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
  }

  private static let handlerName = "duitfulMove"
  private static let idleSeconds = 15.0

  private let channel: FlutterMethodChannel
  private var runs: [Int: Run] = [:]

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "duitful/legacy", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      self.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "run":
      guard let session = args["session"] as? Int,
        let origin = args["origin"] as? String,
        let script = args["script"] as? String
      else {
        result(false)
        return
      }
      result(start(session: session, origin: origin, script: script))
    case "stop":
      if let session = args["session"] as? Int {
        finish(session: session)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start(session: Int, origin: String, script: String) -> Bool {
    finish(session: session)
    // Only the old app's own address.
    guard origin == "capacitor://localhost", let url = URL(string: origin + "/") else {
      return false
    }
    let config = WKWebViewConfiguration()
    config.websiteDataStore = WKWebsiteDataStore.default()
    config.setURLSchemeHandler(BlankPage(), forURLScheme: "capacitor")
    config.userContentController.add(
      WeakHandler(owner: self, session: session),
      name: DuitfulLegacyMove.handlerName
    )
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
    web.navigationDelegate = self
    web.alpha = 0.01
    web.isUserInteractionEnabled = false
    web.accessibilityElementsHidden = true
    // In a window, so WebKit doesn't put the page to sleep.
    DuitfulLegacyMove.hostWindow()?.addSubview(web)
    let run = Run(web: web, script: script)
    runs[session] = run
    watch(session: session, run: run)
    web.load(URLRequest(url: url))
    return true
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard let entry = runs.first(where: { $0.value.web === webView }), !entry.value.started
    else { return }
    let session = entry.key
    let run = entry.value
    run.started = true
    watch(session: session, run: run)
    webView.evaluateJavaScript(run.script) { _, _ in }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    failRun(of: webView)
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    failRun(of: webView)
  }

  private func failRun(of webView: WKWebView) {
    guard let entry = runs.first(where: { $0.value.web === webView }) else { return }
    deliver(session: entry.key, body: "{\"kind\":\"failed\"}")
  }

  fileprivate func deliver(session: Int, body: String) {
    guard let run = runs[session] else { return }
    watch(session: session, run: run)
    channel.invokeMethod("message", arguments: ["session": session, "body": body])
    // "done" and "failed" are short; a photo never needs parsing here.
    if body.count < 200,
      let data = body.data(using: .utf8),
      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let kind = obj["kind"] as? String,
      kind == "done" || kind == "failed"
    {
      finish(session: session)
    }
  }

  private func watch(session: Int, run: Run) {
    run.idle?.cancel()
    let idle = DispatchWorkItem { [weak self, weak run] in
      guard let self = self, let run = run, self.runs[session] === run else { return }
      self.deliver(session: session, body: "{\"kind\":\"failed\"}")
    }
    run.idle = idle
    DispatchQueue.main.asyncAfter(deadline: .now() + DuitfulLegacyMove.idleSeconds, execute: idle)
  }

  private func finish(session: Int) {
    guard let run = runs.removeValue(forKey: session) else { return }
    run.idle?.cancel()
    run.web.stopLoading()
    run.web.navigationDelegate = nil
    run.web.configuration.userContentController.removeScriptMessageHandler(
      forName: DuitfulLegacyMove.handlerName
    )
    run.web.removeFromSuperview()
  }

  private static func hostWindow() -> UIWindow? {
    for scene in UIApplication.shared.connectedScenes {
      guard let windows = (scene as? UIWindowScene)?.windows else { continue }
      if let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first {
        return window
      }
    }
    return nil
  }
}

/// The phone's own kits for the receipt scan (DuitfulTextReader.swift and
/// DuitfulKitPlugin.swift in the Capacitor app). Channel `duitful/kit`:
/// `recognizeText {path}` → `{text, words: [{text, x0, y0, x1, y1}]}` (Apple
/// Vision, on the device, image pixels with a top-left origin; no ML Kit and
/// no Tesseract on iPhone), `scanDocument {pages}` → `{paths}` / `{cancelled}`
/// (VisionKit's document camera).
final class DuitfulKit: NSObject, VNDocumentCameraViewControllerDelegate {
  private let channel: FlutterMethodChannel
  private var scanResult: FlutterResult?
  private var pageLimit = 5

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "duitful/kit", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "drainQuickAdd":
        // The Siri & Shortcuts queue ("Log a spend"), taken once.
        let defaults = UserDefaults.standard
        let items = defaults.array(forKey: DuitfulQuickAddQueue.key) ?? []
        defaults.removeObject(forKey: DuitfulQuickAddQueue.key)
        result(items)
      case "syncWidget":
        // The widget summary (words and counts, never an amount) and the
        // wallet names "Log a spend" offers, as the Capacitor kit kept them.
        UserDefaults.standard.set(args.filter { !($0.value is [Any]) }, forKey: "duitful.widget.summary")
        let locked = args["locked"] as? Bool ?? false
        let names = locked ? [] : (args["walletNames"] as? [Any] ?? []).compactMap {
          ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        UserDefaults.standard.set(Array(names.prefix(12)), forKey: "duitful.assistant.wallets")
        result(true)
      case "boatHome":
        // Kira's boat (ios/Shared/KiraBoatShare.swift): on a Home Screen?
        WidgetCenter.shared.getCurrentConfigurations { found in
          let placed = ((try? found.get()) ?? []).contains { $0.kind == KiraBoatShare.kind }
          var home = "none"
          if placed {
            home = "empty"
            if case .picture = KiraBoatShare.load() { home = "shown" }
          }
          DispatchQueue.main.async { result(home) }
        }
      case "boatShow":
        do {
          let data = try JSONSerialization.data(withJSONObject: args["picture"] as? [String: Any] ?? [:])
          let status = KiraBoatShare.save(try JSONDecoder().decode(KiraBoatPicture.self, from: data))
          guard status == errSecSuccess else {
            return result(FlutterError(code: "FAILED", message: "keychain \(status)", details: nil))
          }
          WidgetCenter.shared.reloadTimelines(ofKind: KiraBoatShare.kind)
          result(true)
        } catch {
          result(FlutterError(code: "FAILED", message: "\(error)", details: nil))
        }
      case "boatClear":
        KiraBoatShare.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: KiraBoatShare.kind)
        result(true)
      case "relayWatch":
        // The split bills to watch while Duitful is closed (DuitfulRelayWatch).
        do {
          let data = try JSONSerialization.data(withJSONObject: args["boxes"] as? [Any] ?? [])
          let boxes = try JSONDecoder().decode([DuitfulRelayWatch.Box].self, from: data)
          DuitfulRelayWatch.update(
            boxes: boxes,
            seen: (args["seen"] as? [Any] ?? []).compactMap { $0 as? String },
            on: args["on"] as? Bool ?? false,
            strings: (args["strings"] as? [String: Any])?.compactMapValues { $0 as? String })
          result(true)
        } catch {
          result(FlutterError(code: "FAILED", message: "\(error)", details: nil))
        }
      case "recognizeText":
        DuitfulKit.recognize(path: args["path"] as? String ?? "", result: result)
      case "extractEntities":
        // Dates only (NSDataDetector): iPhones get no bank alerts, which is
        // what money entities were for.
        let text = args["text"] as? String ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let dates = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? [] : DuitfulDateReader.dates(in: text)
          DispatchQueue.main.async { result(["money": [Any](), "dates": dates]) }
        }
      case "aiStatus", "aiReadReceipt", "aiReadVoice", "aiWriteRecap":
        DuitfulDeviceAI.handle(call.method, args: args, result: result)
      case "scanDocument":
        self?.scan(pages: args["pages"] as? Int ?? 5, result: result)
      case "speechAvailable":
        let lang = args["lang"] as? String ?? "en-MY"
        // iOS 26+: Apple's newer on-device model when it has this language
        // (a missing one starts downloading); else the older recogniser.
        if #available(iOS 26.0, *) {
          Task {
            let locale = await DuitfulAnalyzerSpeech.locale(for: lang)
            DispatchQueue.main.async {
              if let locale = locale {
                result(["available": true, "onDevice": true, "locale": locale.identifier(.bcp47),
                        "engine": "analyzer", "reason": ""])
              } else {
                result(DuitfulSpeech.status(lang: lang))
              }
            }
          }
        } else {
          result(DuitfulSpeech.status(lang: lang))
        }
      case "speechStart":
        self?.speechStart(
          lang: args["lang"] as? String ?? "en-MY",
          hints: DuitfulSpeech.cleanHints((args["hints"] as? [Any] ?? []).compactMap { $0 as? String }),
          result: result)
      case "speechStop":
        DuitfulKit.stopListening()
        result(nil)
      case "micPermission":
        // Talk with Kira's live voice asks once, then DuitfulLive starts.
        AVAudioSession.sharedInstance().requestRecordPermission { ok in
          DispatchQueue.main.async { result(ok) }
        }
      case "playSound":
        if let wav = args["wav"] as? FlutterStandardTypedData {
          DuitfulSound.play(wav.data)
        }
        result(nil)
      case "playTune":
        if let mp3 = args["mp3"] as? FlutterStandardTypedData {
          DuitfulSound.playTune(
            mp3.data, volume: Float(args["volume"] as? Double ?? 1),
            slot: args["slot"] as? String ?? "kira")
        }
        result(nil)
      case "stopTune":
        DuitfulSound.stopTune(slot: args["slot"] as? String ?? "kira")
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private var speechObserver: NSObjectProtocol?

  /// Talk to Kira: speech, then the mic, are asked at the first listen;
  /// partial text and the level go back as speechPartial / speechLevel.
  private func speechStart(lang: String, hints: [String], result: @escaping FlutterResult) {
    DuitfulSpeech.authorize { [weak self] granted in
      guard let self = self else { return }
      guard granted else {
        result(FlutterError(code: "DENIED", message: "Speech recognition or the microphone isn't allowed", details: nil))
        return
      }
      if self.speechObserver == nil {
        // Leaving the app ends the listen with what was heard.
        self.speechObserver = NotificationCenter.default.addObserver(
          forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { _ in DuitfulKit.stopListening() }
      }
      let partial: (String) -> Void = { [weak self] text in
        self?.channel.invokeMethod("speechPartial", arguments: ["text": text])
      }
      let level: (Double) -> Void = { [weak self] level in
        self?.channel.invokeMethod("speechLevel", arguments: ["level": level])
      }
      DuitfulSound.micBusy = true
      let finish: (Result<String, DuitfulSpeech.Failure>) -> Void = { outcome in
        DuitfulSound.micBusy = false
        switch outcome {
        case .success(let text): result(["text": text])
        case .failure(let f): result(FlutterError(code: f.code, message: f.message, details: nil))
        }
      }
      let classic = {
        DuitfulSpeech.shared.start(lang: lang, hints: hints, partial: partial, level: level, finish: finish)
      }
      if #available(iOS 26.0, *) {
        Task {
          let locale = await DuitfulAnalyzerSpeech.locale(for: lang)
          DispatchQueue.main.async {
            if let locale = locale {
              DuitfulAnalyzerSpeech.shared.start(locale: locale, partial: partial, level: level, finish: finish)
            } else {
              classic()
            }
          }
        }
      } else {
        classic()
      }
    }
  }

  /// Whichever recogniser is listening stops with what it heard.
  static func stopListening() {
    DuitfulSpeech.shared.stop()
    if #available(iOS 26.0, *) {
      DuitfulAnalyzerSpeech.shared.stop()
    }
  }

  private static let wantedLanguages = ["en-US", "ms-MY", "zh-Hans"]

  static func recognize(path: String, result: @escaping FlutterResult) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard let image = UIImage(contentsOfFile: path), let cg = upright(image) else {
        DispatchQueue.main.async { result(FlutterError(code: "IMAGE", message: "Unable to read the image", details: nil)) }
        return
      }
      let width = CGFloat(cg.width), height = CGFloat(cg.height)
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      // The English dictionary "fixes" Malay item names (TEH → THE).
      request.usesLanguageCorrection = false
      if let supported = try? request.supportedRecognitionLanguages() {
        let langs = wantedLanguages.filter { supported.contains($0) }
        if !langs.isEmpty { request.recognitionLanguages = langs }
      }
      do {
        try VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:]).perform([request])
      } catch {
        DispatchQueue.main.async { result(FlutterError(code: "VISION", message: error.localizedDescription, details: nil)) }
        return
      }
      var lines: [String] = []
      var words: [[String: Any]] = []
      for obs in request.results ?? [] {
        guard let best = obs.topCandidates(1).first else { continue }
        let s = best.string
        if s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
        lines.append(s)
        let lineRect = pixelRect(obs.boundingBox, width, height)
        var ranges: [Range<String.Index>] = []
        var i = s.startIndex
        while i < s.endIndex {
          while i < s.endIndex, s[i].isWhitespace { i = s.index(after: i) }
          guard i < s.endIndex else { break }
          var j = i
          while j < s.endIndex, !s[j].isWhitespace { j = s.index(after: j) }
          ranges.append(i..<j)
          i = j
        }
        let total = CGFloat(max(1, s.count))
        for r in ranges {
          var rect: CGRect?
          if let b = try? best.boundingBox(for: r) {
            let c = pixelRect(b.boundingBox, width, height)
            let wholeLine = ranges.count > 1 && c.width >= lineRect.width * 0.95
            if c.width > 0, c.height > 0, !wholeLine { rect = c }
          }
          if rect == nil {
            let a = CGFloat(s.distance(from: s.startIndex, to: r.lowerBound)) / total
            let b = CGFloat(s.distance(from: s.startIndex, to: r.upperBound)) / total
            rect = CGRect(x: lineRect.minX + lineRect.width * a, y: lineRect.minY,
                          width: lineRect.width * (b - a), height: lineRect.height)
          }
          guard let w = rect else { continue }
          words.append(["text": String(s[r]), "x0": Double(w.minX), "y0": Double(w.minY),
                        "x1": Double(w.maxX), "y1": Double(w.maxY)])
        }
      }
      let out: [String: Any] = ["text": lines.joined(separator: "\n"), "words": words]
      DispatchQueue.main.async { result(out) }
    }
  }

  /// Normalised, bottom-left origin → pixels, top-left origin.
  private static func pixelRect(_ r: CGRect, _ width: CGFloat, _ height: CGFloat) -> CGRect {
    let x0 = max(0, min(1, r.minX)) * width
    let x1 = max(0, min(1, r.maxX)) * width
    let top = (1 - max(0, min(1, r.maxY))) * height
    let bottom = (1 - max(0, min(1, r.minY))) * height
    return CGRect(x: x0, y: top, width: max(0, x1 - x0), height: max(0, bottom - top))
  }

  /// A photo carrying EXIF orientation is redrawn the right way up.
  private static func upright(_ image: UIImage) -> CGImage? {
    if image.imageOrientation == .up, let cg = image.cgImage { return cg }
    let size = image.size
    guard size.width > 0, size.height > 0 else { return image.cgImage }
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = image.scale
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }.cgImage
  }

  private func scan(pages: Int, result: @escaping FlutterResult) {
    guard VNDocumentCameraViewController.isSupported else {
      result(FlutterError(code: "UNAVAILABLE", message: "No document camera", details: nil))
      return
    }
    guard scanResult == nil, let top = DuitfulKit.topController() else {
      result(FlutterError(code: "BUSY", message: "A scan is already open", details: nil))
      return
    }
    scanResult = result
    pageLimit = max(1, min(20, pages))
    let vc = VNDocumentCameraViewController()
    vc.delegate = self
    top.present(vc, animated: true)
  }

  private static func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var top = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
    while let p = top?.presentedViewController { top = p }
    return top
  }

  private func finish(_ value: Any, _ controller: UIViewController) {
    controller.dismiss(animated: true)
    let r = scanResult
    scanResult = nil
    r?(value)
  }

  func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                    didFinishWith scan: VNDocumentCameraScan) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("scan", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var paths: [String] = []
    let stamp = Int(Date().timeIntervalSince1970 * 1000)
    for i in 0..<min(scan.pageCount, pageLimit) {
      guard let data = scan.imageOfPage(at: i).jpegData(compressionQuality: 0.85) else { continue }
      let url = dir.appendingPathComponent("page-\(stamp)-\(i).jpg")
      if (try? data.write(to: url, options: .completeFileProtection)) != nil { paths.append(url.path) }
    }
    finish(["paths": paths], controller)
  }

  func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
    finish(["cancelled": true], controller)
  }

  func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                    didFailWithError error: Error) {
    finish(FlutterError(code: "SCAN", message: error.localizedDescription, details: nil), controller)
  }
}

/// "Talk to Kira": Apple's Speech framework (DuitfulSpeech.swift in the
/// Capacitor app, kept in step) turns a short spoken
/// spend into text for the Voice sheet.
///
/// On-device only. A language whose recogniser can't run on this iPhone
/// (`supportsOnDeviceRecognition` false) is reported as unavailable and the
/// mic stays hidden for it, so audio is never sent to Apple's servers:
/// `requiresOnDeviceRecognition` is always true. Nothing is recorded or
/// kept; the audio buffers go straight into the recogniser and the text goes
/// back to the app.
///
/// One listen at a time, at most `maxSeconds` (30 s), ended early by
/// `silenceSeconds` without a new word, by the person letting go of Kira or
/// tapping the mic (`stop`), or by the app leaving the foreground. The audio
/// session is deactivated every time, so other apps' audio comes back.
///
/// 1.102.4: the audio session (setCategory / setActive) and the engine are
/// switched on and off on `audioQueue`, never the main thread. Activating the
/// session can block for a few hundred milliseconds, and a blocked main thread
/// freezes the WebView's animations (the voice stage snapped open and shut).
final class DuitfulSpeech {
    static let shared = DuitfulSpeech()
    static let maxSeconds: TimeInterval = 30
    /// No new words for this long after the first one: done.
    static let silenceSeconds: TimeInterval = 2.2
    /// Nothing heard at all for this long: done.
    static let firstWordSeconds: TimeInterval = 8

    struct Failure: Error {
        let code: String
        let message: String
    }

    /// Only touched on `audioQueue` (serial, so a stop or the next start
    /// always waits for the one before).
    private let engine = AVAudioEngine()
    private let audioQueue = DispatchQueue(label: "app.duitful.speech.audio", qos: .userInitiated)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var onPartial: ((String) -> Void)?
    private var onLevel: ((Double) -> Void)?
    private var onFinish: ((Result<String, Failure>) -> Void)?
    private var lastText = ""
    private var maxTimer: Timer?
    private var silenceTimer: Timer?
    private var generation = 0

    /// The recogniser to use for a BCP-47 tag: that locale if it runs on this
    /// iPhone, else another region of the same language that does (en-MY →
    /// en-GB / en-US …), else nil.
    /// Tag → the locale that worked (main queue only). Looking through every
    /// region of a language costs time on the main thread at each listen, so
    /// it happens once; a miss isn't kept (a language model may download).
    private static var localeCache: [String: String] = [:]

    static func recognizer(for tag: String) -> SFSpeechRecognizer? {
        let wanted = tag.replacingOccurrences(of: "_", with: "-")
        if let id = localeCache[wanted], let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.supportsOnDeviceRecognition {
            return r
        }
        let r = findRecognizer(wanted)
        if let r = r { localeCache[wanted] = r.locale.identifier }
        return r
    }

    private static func findRecognizer(_ wanted: String) -> SFSpeechRecognizer? {
        if let r = SFSpeechRecognizer(locale: Locale(identifier: wanted)), r.supportsOnDeviceRecognition {
            return r
        }
        let language = wanted.split(separator: "-").first.map(String.init)?.lowercased() ?? wanted.lowercased()
        let candidates = SFSpeechRecognizer.supportedLocales()
            .map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
            .filter { $0.lowercased() == language || $0.lowercased().hasPrefix(language + "-") }
            .sorted()
        for id in candidates {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.supportsOnDeviceRecognition {
                return r
            }
        }
        return nil
    }

    /// {available, onDevice, locale}. available is false unless the words can
    /// be heard on the phone itself.
    static func status(lang: String) -> [String: Any] {
        guard let r = recognizer(for: lang) else {
            return ["available": false, "onDevice": false, "reason": "not-on-device"]
        }
        let auth = SFSpeechRecognizer.authorizationStatus()
        if auth == .denied || auth == .restricted {
            return ["available": true, "onDevice": true, "locale": r.locale.identifier, "reason": "denied"]
        }
        return ["available": r.isAvailable, "onDevice": true, "locale": r.locale.identifier, "reason": ""]
    }

    /// Speech recognition, then the microphone. Answers on the main queue.
    static func authorize(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { done(false) }
                return
            }
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async { done(granted) }
            }
        }
    }

    /// The hints JS sends (`speechStart({ lang, hints })`): strings only,
    /// trimmed, 1–40 characters, no duplicates, at most `maxHints`.
    static let maxHints = 100
    static func cleanHints(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for s in raw {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t.count <= 40 else { continue }
            let key = t.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(t)
            if out.count >= maxHints { break }
        }
        return out
    }

    /// Main queue only. `level` receives a single normalised 0..1 float (~20 Hz)
    /// computed from the buffer's RMS so the UI can animate waves; no audio is
    /// stored or sent anywhere.
    func start(lang: String,
               hints: [String] = [],
               partial: @escaping (String) -> Void,
               level: ((Double) -> Void)? = nil,
               finish: @escaping (Result<String, Failure>) -> Void) {
        guard onFinish == nil else {
            finish(.failure(Failure(code: "BUSY", message: "Already listening")))
            return
        }
        guard let r = Self.recognizer(for: lang), r.isAvailable else {
            finish(.failure(Failure(code: "UNAVAILABLE", message: "Speech isn't available on this iPhone for this language")))
            return
        }
        generation += 1
        onPartial = partial
        onLevel = level
        onFinish = finish
        lastText = ""
        recognizer = r

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        // Never Apple's servers: the words are heard on this iPhone or not at all.
        req.requiresOnDeviceRecognition = true
        req.taskHint = .dictation
        // "nasi" is heard as "Nazi" without these: words the person is
        // likely to say (contextualStrings bias the on-device recogniser too).
        if !hints.isEmpty { req.contextualStrings = hints }
        request = req

        let mine = generation
        // Off the main thread: the session and the engine can take a moment.
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            let failure = self.startAudio(req, mine)
            DispatchQueue.main.async {
                guard self.generation == mine, self.onFinish != nil else { return }
                if let failure = failure {
                    self.end(.failure(failure))
                    return
                }
                self.beginRecognition(r, req, mine)
            }
        }
    }

    /// audioQueue only. nil when the mic is running.
    private func startAudio(_ req: SFSpeechAudioBufferRecognitionRequest, _ mine: Int) -> Failure? {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            return Failure(code: "SPEECH", message: "The microphone is busy")
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return Failure(code: "SPEECH", message: "No microphone input")
        }
        var lastLevelAt: CFAbsoluteTime = 0
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak req] buffer, _ in
            req?.append(buffer)
            guard let self = self, let ch = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastLevelAt >= 0.048 else { return }
            lastLevelAt = now
            var sum: Float = 0
            for i in 0..<count {
                let s = ch[i]
                sum += s * s
            }
            let rms = sqrtf(sum / Float(count))
            let db = 20.0 * log10(max(Double(rms), 1e-6))
            let norm = max(0.0, min(1.0, (db + 50.0) / 42.0))
            DispatchQueue.main.async {
                guard self.generation == mine, self.onFinish != nil else { return }
                self.onLevel?(norm)
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return Failure(code: "SPEECH", message: "Could not start the microphone")
        }
        return nil
    }

    /// Main queue only.
    private func beginRecognition(_ r: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest, _ mine: Int) {
        task = r.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.generation == mine, self.onFinish != nil else { return }
                if let result = result {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty && text != self.lastText {
                        self.lastText = text
                        self.onPartial?(text)
                        self.arm(silence: Self.silenceSeconds)
                    }
                    if result.isFinal {
                        self.end(.success(text.isEmpty ? self.lastText : text))
                        return
                    }
                }
                if error != nil {
                    // "No speech detected" and the like: whatever was heard.
                    self.end(.success(self.lastText))
                }
            }
        }

        maxTimer = Timer.scheduledTimer(withTimeInterval: Self.maxSeconds, repeats: false) { [weak self] _ in
            self?.stop()
        }
        arm(silence: Self.firstWordSeconds)
    }

    /// Let go, tap the mic, silence or time up: finish with what was heard.
    /// Main queue only.
    func stop() {
        guard onFinish != nil else { return }
        stopAudio(ending: request)
        // The final result normally follows endAudio within a moment.
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self, self.generation == mine else { return }
            self.end(.success(self.lastText))
        }
    }

    private func arm(silence seconds: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.stop()
        }
    }

    /// Queued on audioQueue; deactivate also hands the audio back to other
    /// apps. Never waits on the main thread.
    /// The request is ended after the tap is gone, so no buffer reaches it late.
    private func stopAudio(ending req: SFSpeechAudioBufferRecognitionRequest?, deactivate: Bool = false) {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.engine.isRunning { self.engine.stop() }
            self.engine.inputNode.removeTap(onBus: 0)
            req?.endAudio()
            if deactivate {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func end(_ result: Result<String, Failure>) {
        guard let finish = onFinish else { return }
        onFinish = nil
        onPartial = nil
        onLevel = nil
        maxTimer?.invalidate()
        maxTimer = nil
        silenceTimer?.invalidate()
        silenceTimer = nil
        stopAudio(ending: request, deactivate: true)
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
        finish(result)
    }
}

/// iOS 26+: Apple's newer on-device speech model (SpeechAnalyzer +
/// SpeechTranscriber), better than SFSpeechRecognizer at long and
/// conversational speech. Used only where its model for the language is
/// already on the iPhone; a missing model is downloaded in the background
/// for next time (AssetInventory) and that listen uses DuitfulSpeech. On
/// device only: nothing is recorded, kept or sent; the text goes to the app.
/// Same limits as DuitfulSpeech: 30 s, silence ends it, stop finishes with
/// what was heard, the audio session is handed back every time.
@available(iOS 26.0, *)
final class DuitfulAnalyzerSpeech {
    static let shared = DuitfulAnalyzerSpeech()

    /// Models being fetched (main queue only).
    private static var fetching = Set<String>()

    /// The transcriber locale installed for `tag`, or nil (a supported but
    /// missing one starts downloading).
    static func locale(for tag: String) async -> Locale? {
        let wanted = tag.replacingOccurrences(of: "_", with: "-")
        let supported = await SpeechTranscriber.supportedLocales
        guard let pick = match(wanted, supported) else { return nil }
        let key = pick.identifier(.bcp47).lowercased()
        let installed = await SpeechTranscriber.installedLocales
        if installed.contains(where: { $0.identifier(.bcp47).lowercased() == key }) {
            return pick
        }
        fetch(pick)
        return nil
    }

    /// That tag, else another region of the language (Malaysian English is
    /// closest to Singapore / British English).
    private static func match(_ wanted: String, _ list: [Locale]) -> Locale? {
        let tags = list.map { ($0, $0.identifier(.bcp47).lowercased()) }
        let w = wanted.lowercased()
        if let hit = tags.first(where: { $0.1 == w }) { return hit.0 }
        let language = w.split(separator: "-").first.map(String.init) ?? w
        let same = tags.filter { $0.1 == language || $0.1.hasPrefix(language + "-") }
        for preferred in ["en-sg", "en-gb", "en-au", "zh-cn"] {
            if let hit = same.first(where: { $0.1 == preferred }) { return hit.0 }
        }
        return same.sorted { $0.1 < $1.1 }.first?.0
    }

    private static func fetch(_ locale: Locale) {
        let key = locale.identifier(.bcp47)
        DispatchQueue.main.async {
            guard !fetching.contains(key) else { return }
            fetching.insert(key)
            Task {
                let module = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                               reportingOptions: [], attributeOptions: [])
                do {
                    if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                        try await request.downloadAndInstall()
                    }
                } catch {
                    // Try again at a later listen.
                }
                DispatchQueue.main.async { fetching.remove(key) }
            }
        }
    }

    /// Only touched on `audioQueue` (and the tap, which runs while the engine does).
    private let engine = AVAudioEngine()
    private let audioQueue = DispatchQueue(label: "app.duitful.speech.analyzer", qos: .userInitiated)
    private var converter: AVAudioConverter?

    /// Main queue only.
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?
    private var onPartial: ((String) -> Void)?
    private var onLevel: ((Double) -> Void)?
    private var onFinish: ((Result<String, DuitfulSpeech.Failure>) -> Void)?
    private var finalText = ""
    private var volatileText = ""
    private var lastText = ""
    private var maxTimer: Timer?
    private var silenceTimer: Timer?
    private var generation = 0

    /// Main queue only.
    func start(locale: Locale,
               partial: @escaping (String) -> Void,
               level: ((Double) -> Void)? = nil,
               finish: @escaping (Result<String, DuitfulSpeech.Failure>) -> Void) {
        guard onFinish == nil else {
            finish(.failure(DuitfulSpeech.Failure(code: "BUSY", message: "Already listening")))
            return
        }
        generation += 1
        let mine = generation
        onPartial = partial
        onLevel = level
        onFinish = finish
        finalText = ""
        volatileText = ""
        lastText = ""

        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.analyzer = analyzer
        input = continuation

        results = Task { [weak self] in
            do {
                for try await r in transcriber.results {
                    let text = String(r.text.characters)
                    let isFinal = r.isFinal
                    DispatchQueue.main.async { self?.heard(text, isFinal: isFinal, mine) }
                }
            } catch {
                // Ended or cancelled: whatever was heard.
            }
            DispatchQueue.main.async {
                guard let self = self, self.generation == mine else { return }
                self.end(.success(self.lastText), mine)
            }
        }

        Task { [weak self] in
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            do {
                try await analyzer.start(inputSequence: stream)
            } catch {
                DispatchQueue.main.async {
                    self?.end(.failure(DuitfulSpeech.Failure(code: "SPEECH", message: "Could not start listening")), mine)
                }
                return
            }
            guard let self = self else { return }
            self.audioQueue.async {
                let failure = self.startAudio(format, continuation, mine)
                DispatchQueue.main.async {
                    guard self.generation == mine, self.onFinish != nil else { return }
                    if let failure = failure {
                        self.end(.failure(failure), mine)
                        return
                    }
                    self.maxTimer = Timer.scheduledTimer(withTimeInterval: DuitfulSpeech.maxSeconds, repeats: false) { [weak self] _ in
                        self?.stop()
                    }
                    self.arm(DuitfulSpeech.firstWordSeconds)
                }
            }
        }
    }

    /// Main queue only. Finished segments add up; the volatile one is replaced.
    private func heard(_ text: String, isFinal: Bool, _ mine: Int) {
        guard generation == mine, onFinish != nil else { return }
        if isFinal {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { finalText = finalText.isEmpty ? t : finalText + " " + t }
            volatileText = ""
        } else {
            volatileText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let all = [finalText, volatileText].filter { !$0.isEmpty }.joined(separator: " ")
        if !all.isEmpty && all != lastText {
            lastText = all
            onPartial?(all)
            arm(DuitfulSpeech.silenceSeconds)
        }
    }

    /// audioQueue only. nil when the mic is running.
    private func startAudio(_ format: AVAudioFormat?,
                            _ cont: AsyncStream<AnalyzerInput>.Continuation,
                            _ mine: Int) -> DuitfulSpeech.Failure? {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            return DuitfulSpeech.Failure(code: "SPEECH", message: "The microphone is busy")
        }
        let node = engine.inputNode
        let micFormat = node.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else {
            return DuitfulSpeech.Failure(code: "SPEECH", message: "No microphone input")
        }
        let target = format ?? micFormat
        converter = nil
        var lastLevelAt: CFAbsoluteTime = 0
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { [weak self] buffer, _ in
            guard let self = self else { return }
            if let converted = self.convert(buffer, to: target) {
                cont.yield(AnalyzerInput(buffer: converted))
            }
            guard let ch = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastLevelAt >= 0.048 else { return }
            lastLevelAt = now
            var sum: Float = 0
            for i in 0..<count {
                let v = ch[i]
                sum += v * v
            }
            let rms = sqrtf(sum / Float(count))
            let db = 20.0 * log10(max(Double(rms), 1e-6))
            let norm = max(0.0, min(1.0, (db + 50.0) / 42.0))
            DispatchQueue.main.async {
                guard self.generation == mine, self.onFinish != nil else { return }
                self.onLevel?(norm)
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            node.removeTap(onBus: 0)
            return DuitfulSpeech.Failure(code: "SPEECH", message: "Could not start the microphone")
        }
        return nil
    }

    /// The tap's buffer in the analyzer's format.
    private func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        if converter == nil || converter?.outputFormat != format || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        guard let conv = converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard capacity > 0, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        let status = conv.convert(to: out, error: &error) { _, inputStatus in
            if fed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            fed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        return status == .error ? nil : out
    }

    /// Let go, tap the mic, silence or time up: finish with what was heard.
    /// Main queue only.
    func stop() {
        guard onFinish != nil else { return }
        let mine = generation
        let cont = input
        let analyzer = self.analyzer
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.engine.isRunning { self.engine.stop() }
            self.engine.inputNode.removeTap(onBus: 0)
            cont?.finish()
            Task { try? await analyzer?.finalizeAndFinishThroughEndOfInput() }
        }
        // The last words normally arrive within a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self, self.generation == mine else { return }
            self.end(.success(self.lastText), mine)
        }
    }

    private func arm(_ seconds: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.stop()
        }
    }

    private func end(_ result: Result<String, DuitfulSpeech.Failure>, _ mine: Int) {
        guard generation == mine, let finish = onFinish else { return }
        onFinish = nil
        onPartial = nil
        onLevel = nil
        maxTimer?.invalidate()
        maxTimer = nil
        silenceTimer?.invalidate()
        silenceTimer = nil
        let cont = input
        let analyzer = self.analyzer
        let task = results
        input = nil
        self.analyzer = nil
        results = nil
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.engine.isRunning { self.engine.stop() }
            self.engine.inputNode.removeTap(onBus: 0)
            cont?.finish()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            Task {
                try? await analyzer?.finalizeAndFinishThroughEndOfInput()
                task?.cancel()
            }
        }
        finish(result)
    }
}

/// "Siti says they paid" while Duitful is closed — the iPhone half of
/// DuitfulRelayWatch.java.
///
/// The app hands over the split bills that still have someone owing
/// (the `relayWatch` call on `duitful/kit`): each mailbox's id and key, the bill's title and
/// the names. When iOS gives the app background time (a BGAppRefreshTask,
/// asked for every 15 minutes and granted when iOS sees fit), this fetches
/// those mailboxes from /api/relay/, opens the events with the key on the
/// phone, and posts a local notification for each "I've paid" it hasn't
/// seen. Duitful's server still only ever sees mailbox ids and ciphertext.
///
/// The list is kept in the Keychain (this device only, after first unlock),
/// because the check runs without the passcode. It holds only open bills and
/// is deleted when the user turns the notifications off.
///
/// AppDelegate calls register() at launch, and Info.plist lists the task id
/// under BGTaskSchedulerPermittedIdentifiers. The same task id and Keychain
/// item as the Capacitor app's, so its list carries over the update.
public enum DuitfulRelayWatch {
    public static let taskId = "com.aydiljoe.duitful.relay-watch"
    static let service = "com.aydiljoe.duitful.relay-watch"
    static let origin = "https://duitful.app"
    static let seenCap = 400

    struct Box: Codable {
        let id: String
        let key: String
        let ti: String
        let p: [String: String]
    }

    struct State: Codable {
        var boxes: [Box]
        var seen: [String]
        /// The app's words in its chosen language; nil (an older list) = English.
        var s: [String: String]?
    }

    /// Before the end of launch, or iOS refuses the task later.
    public static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refresh)
        }
    }

    /// Replaces the watch list; empty or off cancels and deletes it.
    static func update(boxes: [Box], seen: [String], on: Bool, strings: [String: String]? = nil) {
        guard on, !boxes.isEmpty else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
            deleteState()
            return
        }
        var merged = load()?.seen ?? []
        for e in seen where !merged.contains(e) { merged.append(e) }
        save(State(boxes: boxes, seen: Array(merged.suffix(seenCap)), s: strings))
        schedule()
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func handle(_ task: BGAppRefreshTask) {
        schedule() // the next one, whatever happens to this one
        let work = Task {
            await check()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    static func check() async {
        guard var state = load(), !state.boxes.isEmpty else { return }
        var seen = state.seen
        var fresh: [(id: String, text: String, title: String)] = []
        for box in state.boxes {
            if Task.isCancelled { break }
            guard box.id.range(of: "^[A-Za-z0-9_-]{16}$", options: .regularExpression) != nil,
                  let url = URL(string: "\(origin)/api/relay/?op=get&id=\(box.id)"),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let events = obj["events"] as? [String] else { continue }
            for sealed in events {
                guard let ev = open(sealed, box: box),
                      ev["t"] as? String == "paid",
                      let eventId = ev["e"] as? String, !eventId.isEmpty,
                      !seen.contains(eventId) else { continue }
                seen.append(eventId)
                guard let personId = ev["id"] as? String, let name = box.p[personId] else { continue }
                let from = (ev["fr"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name
                let amount = (ev["a"] as? NSNumber)?.doubleValue ?? 0
                let text = word(state.s, "paid", "{who} says they paid {a}")
                    .replacingOccurrences(of: "{who}", with: from)
                    .replacingOccurrences(of: "{a}", with: String(format: "RM %.2f", amount))
                let bill = box.ti.isEmpty ? word(state.s, "bill", "Split bill") : box.ti
                fresh.append((id: eventId, text: text,
                              title: word(state.s, "confirm", "{title} · Open Duitful to confirm").replacingOccurrences(of: "{title}", with: bill)))
            }
        }
        state.seen = Array(seen.suffix(seenCap))
        save(state)
        for f in fresh { await post(id: f.id, text: f.text, title: f.title) }
    }

    /// Same sealing as app/split.js: iv(12) ‖ ciphertext ‖ tag(16), AES-GCM,
    /// "duitful-relay/1/event/<id>" as associated data.
    static func open(_ text: String, box: Box) -> [String: Any]? {
        guard let all = b64url(text), all.count >= 12 + 16, let key = b64url(box.key), key.count == 16 else { return nil }
        let bytes = [UInt8](all)
        guard let nonce = try? AES.GCM.Nonce(data: Data(bytes[0..<12])),
              let sealedBox = try? AES.GCM.SealedBox(nonce: nonce,
                                                     ciphertext: Data(bytes[12..<(bytes.count - 16)]),
                                                     tag: Data(bytes[(bytes.count - 16)...])),
              let plain = try? AES.GCM.open(sealedBox, using: SymmetricKey(data: key),
                                            authenticating: Data("duitful-relay/1/event/\(box.id)".utf8)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any]
    }

    static func word(_ words: [String: String]?, _ key: String, _ english: String) -> String {
        guard let v = words?[key], !v.isEmpty else { return english }
        return v
    }

    static func post(id: String, text: String, title: String) async {
        let content = UNMutableNotificationContent()
        content.title = text
        content.body = title
        content.sound = .default
        let request = UNNotificationRequest(identifier: "duitful-split-\(id)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func b64url(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    /* ---- Keychain: one item, this device only ---- */

    static func baseQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "state"]
    }

    static func save(_ state: State) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        let query = baseQuery()
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(query as CFDictionary, attrs as CFDictionary) == errSecItemNotFound {
            SecItemAdd(query.merging(attrs) { $1 } as CFDictionary, nil)
        }
    }

    static func load() -> State? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    static func deleteState() {
        SecItemDelete(baseQuery() as CFDictionary)
    }
}

// MARK: - Quick actions (Home Screen menu, Siri / Shortcuts)

/// duitful://action/<name> links that come from inside the app: a Home Screen
/// quick action (SceneDelegate) or an App Intent that opens Duitful. Kept
/// until Dart takes them at launch (`take` → [String]); later ones go
/// straight over as `link`. Channel `duitful/quick`; lib/split/split_links.dart
/// treats them like any other link, and lib/shell/quick_actions.dart only
/// runs names it knows. Main thread only.
final class DuitfulQuickLinks {
  static let shared = DuitfulQuickLinks()
  private var channel: FlutterMethodChannel?
  private var taken = false
  private var kept: [String] = []

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "duitful/quick", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "take":
        self.taken = true
        let out = self.kept
        self.kept = []
        result(out)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  func keep(_ url: URL) {
    guard url.scheme == "duitful" else { return }
    let link = url.absoluteString
    if taken, let ch = channel {
      ch.invokeMethod("link", arguments: link)
    } else {
      kept.append(link)
      if kept.count > 5 { kept.removeFirst(kept.count - 5) }
    }
  }

  /// "com.aydiljoe.duitful.spend" → duitful://action/spend.
  @discardableResult
  func keep(_ item: UIApplicationShortcutItem) -> Bool {
    guard let name = item.type.components(separatedBy: ".").last, !name.isEmpty,
          let url = URL(string: "duitful://action/" + name) else { return false }
    keep(url)
    return true
  }
}

// MARK: - Siri & Shortcuts (from scripts/patch-ios.mjs section 3b)

/// The queue "Log a spend" writes to. The key is shared with
/// the `drainQuickAdd` case of DuitfulKit above; rename both or neither.
enum DuitfulQuickAddQueue {
    static let key = "duitful.quickAdd.queue"
    static let cap = 50

    /// "RM12.50", "12.5", "MYR 1,234.00" -> 12.5 / 1234.0. Wallet hands the
    /// amount over as formatted currency text.
    static func parseAmount(_ raw: String) -> Double? {
        let cleaned = raw.replacingOccurrences(of: ",", with: "")
        guard let range = cleaned.range(of: #"\d+(?:\.\d{1,2})?"#, options: .regularExpression),
              let value = Double(cleaned[range]), value > 0, value < 1_000_000 else { return nil }
        return (value * 100).rounded() / 100
    }

    static func append(amount: Double, merchant: String?, category: String? = nil, wallet: String? = nil) {
        let defaults = UserDefaults.standard
        var items = defaults.array(forKey: key) as? [[String: Any]] ?? []
        var entry: [String: Any] = ["a": amount, "t": Date().timeIntervalSince1970 * 1000, "s": "shortcut"]
        if let name = merchant?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            entry["c"] = String(name.prefix(60))
        }
        if let cat = category?.trimmingCharacters(in: .whitespacesAndNewlines), !cat.isEmpty {
            entry["cat"] = String(cat.prefix(32))
        }
        if let w = wallet?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty {
            entry["w"] = String(w.prefix(40))
        }
        items.append(entry)
        if items.count > cap { items.removeFirst(items.count - cap) }
        defaults.set(items, forKey: key)
    }
}

@available(iOS 16.0, *)
enum DuitfulCategoryEnum: String, AppEnum {
    case food = "Food"
    case groceries = "Groceries"
    case transport = "Transport"
    case bills = "Bills"
    case health = "Health"
    case shopping = "Shopping"
    case others = "Others"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Category"
    static var caseDisplayRepresentations: [DuitfulCategoryEnum: DisplayRepresentation] = [
        .food: "Food",
        .groceries: "Groceries",
        .transport: "Transport",
        .bills: "Bills",
        .health: "Health",
        .shopping: "Shopping",
        .others: "Others",
    ]
}

@available(iOS 16.0, *)
struct DuitfulWalletEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Wallet"
    static var defaultQuery = DuitfulWalletQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

@available(iOS 16.0, *)
struct DuitfulWalletQuery: EntityQuery {
    private static func savedNames() -> [String] {
        UserDefaults.standard.stringArray(forKey: "duitful.assistant.wallets") ?? []
    }

    func entities(for identifiers: [String]) async throws -> [DuitfulWalletEntity] {
        let known = Set(Self.savedNames())
        return identifiers.filter { known.contains($0) }.map { DuitfulWalletEntity(id: $0, name: $0) }
    }

    func suggestedEntities() async throws -> [DuitfulWalletEntity] {
        Self.savedNames().map { DuitfulWalletEntity(id: $0, name: $0) }
    }
}

@available(iOS 16.0, *)
struct DuitfulLogSpendIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a spend"
    static var description = IntentDescription(
        "Adds a spend to Duitful to confirm next time you open it. Add it to a Wallet transaction automation to log every card tap.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Amount", requestValueDialog: "How much did you spend?")
    var amount: String

    @Parameter(title: "Merchant")
    var merchant: String?

    @Parameter(title: "Category")
    var category: DuitfulCategoryEnum?

    @Parameter(title: "Wallet")
    var wallet: DuitfulWalletEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) at \(\.$merchant) in Duitful") {
            \.$category
            \.$wallet
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let value = DuitfulQuickAddQueue.parseAmount(amount) else {
            throw $amount.needsValueError("What was the amount? For example 12.50")
        }
        DuitfulQuickAddQueue.append(amount: value, merchant: merchant, category: category?.rawValue, wallet: wallet?.name)
        return .result(dialog: "Added to Duitful. Open it to confirm.")
    }
}

@available(iOS 16.0, *)
struct DuitfulScanReceiptIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan a receipt"
    static var description = IntentDescription("Opens Duitful's receipt scanner.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        // The same door the Home Screen quick action uses (DuitfulQuickLinks).
        if let url = URL(string: "duitful://action/scan") {
            DuitfulQuickLinks.shared.keep(url)
        }
        return .result()
    }
}

@available(iOS 16.0, *)
struct DuitfulNoSpendTodayIntent: AppIntent {
    static var title: LocalizedStringResource = "No spend today"
    static var description = IntentDescription("Checks in today as a no-spend day to keep your Duitful streak alive.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if let url = URL(string: "duitful://action/no-spend") {
            DuitfulQuickLinks.shared.keep(url)
        }
        return .result()
    }
}

@available(iOS 16.0, *)
struct DuitfulLogBySentenceIntent: AppIntent {
    static var title: LocalizedStringResource = "Tell Duitful"
    static var description = IntentDescription("Say a sentence like 'RM 40 nasi lemak, split half with Ali' and Duitful pre-fills the spend or split for 1-tap confirmation.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Sentence", requestValueDialog: "What did you spend?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Tell Duitful \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let q = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "duitful://action/voice?text=\(q)") {
            DuitfulQuickLinks.shared.keep(url)
        }
        return .result()
    }
}

@available(iOS 16.0, *)
struct DuitfulCreateSplitRequestIntent: AppIntent {
    static var title: LocalizedStringResource = "Draft a split request"
    static var description = IntentDescription("Builds a ready-to-send split request message you can chain into Send Message or WhatsApp in Shortcuts, and queues the spend in Duitful.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Total amount", requestValueDialog: "What was the total bill?")
    var totalAmount: String

    @Parameter(title: "Person", requestValueDialog: "Who are you splitting with?")
    var person: String

    @Parameter(title: "Item", default: "Shared bill")
    var item: String

    @Parameter(title: "Share percent", default: 50)
    var sharePercent: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Split \(\.$totalAmount) for \(\.$item) (\(\.$sharePercent)%) with \(\.$person)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let total = DuitfulQuickAddQueue.parseAmount(totalAmount) else {
            throw $totalAmount.needsValueError("What was the total amount? For example 40")
        }
        let pct = max(1, min(100, sharePercent))
        let share = ((total * Double(pct) / 100.0) * 100).rounded() / 100
        let cleanPerson = person.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanItem = item.trimmingCharacters(in: .whitespacesAndNewlines)
        DuitfulQuickAddQueue.append(amount: total, merchant: cleanItem.isEmpty ? "Shared bill" : cleanItem)
        let msg = String(format: "Hi %@, your share for %@ is RM %.2f (from RM %.2f total).", cleanPerson, cleanItem.isEmpty ? "our bill" : cleanItem, share, total)
        return .result(value: msg, dialog: "Drafted split request for \(cleanPerson).")
    }
}

// Siri only runs an App Shortcut when what you say is close to one of these
// phrases; anything else goes to Siri's own answer ("Duitful does not
// support Siri"). A phrase can't carry the amount (only an AppEntity or
// AppEnum can be spoken inline), so each one starts the intent and Siri asks
// "How much did you spend?".
// Keep 3 to 5 plain English phrases per shortcut, in the base language only.
// 1.69.0 to 1.70.0 mixed Malay and Chinese lines into this English list, and
// Siri on a real iPhone never picked the shortcuts up. Other languages belong
// in an AppShortcuts.strings per .lproj, keyed by these English phrases (Siri
// has no Malay, so a Malay list would never be heard). tests/e2e.mjs checks it.
@available(iOS 17.0, *)
struct DuitfulAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DuitfulLogSpendIntent(), phrases: [
            "Log a spend in \(.applicationName)",
            "Add a spend to \(.applicationName)",
            "Add spending to \(.applicationName)",
            "Log spending in \(.applicationName)",
            "Add an expense to \(.applicationName)",
        ], shortTitle: "Log a spend", systemImageName: "plus.circle")
        AppShortcut(intent: DuitfulScanReceiptIntent(), phrases: [
            "Scan a receipt in \(.applicationName)",
            "Scan a receipt with \(.applicationName)",
            "Scan receipt in \(.applicationName)",
        ], shortTitle: "Scan a receipt", systemImageName: "doc.viewfinder")
        AppShortcut(intent: DuitfulNoSpendTodayIntent(), phrases: [
            "No spend today in \(.applicationName)",
            "Mark no spend today in \(.applicationName)",
            "Log a no spend day in \(.applicationName)",
        ], shortTitle: "No spend today", systemImageName: "flame")
        AppShortcut(intent: DuitfulLogBySentenceIntent(), phrases: [
            "Tell \(.applicationName)",
            "Tell \(.applicationName) what I spent",
            "Log by voice in \(.applicationName)",
            "Help me log in \(.applicationName)",
            "Log it in \(.applicationName)",
        ], shortTitle: "Tell Duitful", systemImageName: "mic")
    }
}

/// One short bubble / save tone (lib/sound/tones.dart makes the WAV) played
/// from memory. Ambient: it mixes with other audio and the silent switch
/// mutes it. While Talk to Kira is listening nothing plays, so the mic's
/// session is never touched.
enum DuitfulSound {
  /// Players are made and started here, never on the main thread: on iOS
  /// Flutter's UI runs on the main thread, and making a player or switching
  /// the audio session there dropped frames mid-animation (1.120.0).
  private static let queue = DispatchQueue(label: "app.duitful.sound", qos: .userInteractive)
  private static var playing: [AVAudioPlayer] = []
  private static var ready = false

  /// True from speechStart until the listen finishes (read on any thread).
  static var micBusy: Bool {
    get { lock.lock(); defer { lock.unlock() }; return busy }
    set { lock.lock(); busy = newValue; lock.unlock() }
  }
  private static var busy = false
  private static let lock = NSLock()

  /// Mixes with music and stays silent under the silent switch.
  private static func ambient() {
    let session = AVAudioSession.sharedInstance()
    if !ready || session.category != .ambient {
      try? session.setCategory(.ambient, options: [.mixWithOthers])
      try? session.setActive(true, options: [])
      ready = true
    }
  }

  /// Kira's sound (assets/sound) and the story scene's, one of each at a time.
  private static var tunes: [String: AVAudioPlayer] = [:]

  static func playTune(_ data: Data, volume: Float, slot: String) {
    if micBusy { return }
    queue.async {
      if micBusy { return }
      ambient()
      tunes[slot]?.stop()
      let player = try? AVAudioPlayer(data: data)
      tunes[slot] = player
      player?.volume = max(0, min(1, volume))
      player?.play()
    }
  }

  /// A short fade, so muting never clicks.
  static func stopTune(slot: String) {
    queue.async {
      guard let player = tunes.removeValue(forKey: slot) else { return }
      player.setVolume(0, fadeDuration: 0.12)
      queue.asyncAfter(deadline: .now() + .milliseconds(160)) { player.stop() }
    }
  }

  static func play(_ data: Data) {
    if micBusy { return }
    queue.async {
      if micBusy { return }
      ambient()
      guard let player = try? AVAudioPlayer(data: data) else { return }
      playing.append(player)
      player.play()
      let ms = Int(player.duration * 1000) + 200
      queue.asyncAfter(deadline: .now() + .milliseconds(ms)) {
        playing.removeAll { $0 === player }
      }
    }
  }
}


// MARK: - On-device AI (Apple's Foundation Models, iOS 26 with Apple Intelligence)

/// The Capacitor kit's aiStatus / aiReadReceipt / aiReadVoice / aiWriteRecap
/// on Flutter's channel. The app checks every answer against its own text:
/// the model never sets an amount it can't find there. No aiReadAlert:
/// iPhones get no bank alerts (and so no statement or tax suggestions).
enum DuitfulDeviceAI {
  static func handle(_ method: String, args: [String: Any], result: @escaping FlutterResult) {
    let done: (Any?) -> Void = { v in DispatchQueue.main.async { result(v) } }
    if method == "aiStatus" {
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *) {
        switch SystemLanguageModel.default.availability {
        case .available:
          done(["available": true, "reason": ""])
        case .unavailable(let reason):
          done(["available": false, "reason": String(describing: reason)])
        }
        return
      }
      #endif
      done(["available": false, "reason": "unsupported"])
      return
    }
    let key = method == "aiWriteRecap" ? "facts" : "text"
    let limit = method == "aiReadReceipt" ? DuitfulReceiptAI.maxChars
      : method == "aiReadVoice" ? DuitfulVoiceAI.maxChars : 1200
    let text = String((args[key] as? String ?? "").prefix(limit))
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      done(FlutterError(code: "EMPTY", message: "No text", details: nil))
      return
    }
    let cats = (args["categories"] as? [Any] ?? []).compactMap { $0 as? String }
      .prefix(40).joined(separator: ", ")
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      Task {
        do {
          switch method {
          case "aiReadReceipt":
            done(try await DuitfulReceiptAI.read(text))
          case "aiReadVoice":
            done(try await DuitfulVoiceAI.read(text, categories: String(cats.prefix(500))))
          default:
            let session = LanguageModelSession(instructions: DuitfulRecapAI.instructions)
            let response = try await session.respond(to: "Facts:\n" + text)
            done(["text": response.content])
          }
        } catch {
          done(FlutterError(code: "AI", message: error.localizedDescription, details: nil))
        }
      }
      return
    }
    #endif
    done(FlutterError(code: "UNSUPPORTED", message: "Needs iOS 26 with Apple Intelligence", details: nil))
  }
}

enum DuitfulRecapAI {
    static let instructions = """
        You write a short monthly spending recap for a personal finance app. \
        Use only the facts you are given. Write two or three short sentences in plain, friendly English, not formal. \
        Copy every number exactly as written in the facts. Do not calculate, round, or add any number or percentage. \
        Describe only; do not give advice or suggestions. No greeting, no emoji, no lists.
        """
}

enum DuitfulVoiceAI {
    static let maxChars = 200
    static let instructions = """
        You label one short money note a person said to a Malaysian personal finance app. \
        direction is spend when the person paid for something, income when money came to them \
        (pay, freelance work, a gift, a refund, money found), or empty if unsure. \
        category must be one of the categories you are given, or empty. \
        note is two to four words copied from the text naming what it was, without the amount. Never write a number.
        """
}

enum DuitfulReceiptAI {
    static let maxChars = 3000
    static let instructions = """
        You read the OCR text of a shop receipt, usually from Malaysia, and pull out four fields. \
        total is the final amount the customer paid after tax, service charge and rounding. \
        It is never the cash handed over, the change, a subtotal, or a savings line. \
        merchant is the shop or company name without its registration number. \
        If a field isn't on the receipt, leave it empty (0 for total).
        """
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct DuitfulReceiptFields {
    @Guide(description: "Final amount paid, e.g. 23.40. 0 if not found.")
    var total: Double
    @Guide(description: "Shop or company name, without its registration number")
    var merchant: String
    @Guide(description: "Receipt date as YYYY-MM-DD, or empty")
    var date: String
    @Guide(description: "ISO 4217 currency code such as MYR, or empty")
    var currency: String
}

@available(iOS 26.0, *)
@Generable
struct DuitfulVoiceFields {
    @Guide(description: "spend, income, or empty if unsure")
    var direction: String
    @Guide(description: "One of the given categories, or empty")
    var category: String
    @Guide(description: "Two to four words from the text naming what it was; no numbers")
    var note: String
}

@available(iOS 26.0, *)
extension DuitfulVoiceAI {
    static func read(_ text: String, categories: String) async throws -> [String: Any] {
        let session = LanguageModelSession(instructions: instructions)
        let prompt = "Categories: " + categories + "\n\nText:\n" + text
        let response = try await session.respond(to: prompt, generating: DuitfulVoiceFields.self)
        let f = response.content
        return ["direction": f.direction, "category": f.category, "note": f.note]
    }
}

@available(iOS 26.0, *)
extension DuitfulReceiptAI {
    static func read(_ text: String) async throws -> [String: Any] {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: "Receipt:\n" + text, generating: DuitfulReceiptFields.self)
        let f = response.content
        return [
            "total": f.total > 0 ? f.total : 0,
            "merchant": f.merchant,
            "date": f.date,
            "currency": f.currency,
        ]
    }

}
#endif

/// Dates in text for DuitfulKit.extractEntities on iOS, with Foundation's
/// NSDataDetector (no model, no download). Until 1.64 this was ML Kit Entity
/// Extraction; on iPhone its only job was a receipt's date when the parser
/// found none (iPhones don't see bank alerts), so money is no longer read.
enum DuitfulDateReader {
    static func dates(in text: String) -> [[String: Any]] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else {
            return []
        }
        let ns = text as NSString
        var out: [[String: Any]] = []
        detector.enumerateMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match = match, let date = match.date else { return }
            let snippet = ns.substring(with: match.range)
            out.append([
                "text": snippet,
                "start": match.range.location,
                "end": NSMaxRange(match.range),
                "timestamp": Int64(date.timeIntervalSince1970 * 1000),
                "hasDay": hasDay(snippet),
            ])
        }
        return out
    }

    /// NSDataDetector fills in a missing day ("Nov 2026" → the 1st) without
    /// saying so. A receipt date names its day: two numbers ("24/11/26"), or a
    /// number of at most two digits beside a month name ("24 Nov 2026").
    static func hasDay(_ s: String) -> Bool {
        let groups = s.split(whereSeparator: { !$0.isNumber }).map(String.init)
        if groups.count >= 3 { return true }
        let months = ["jan", "feb", "mac", "mar", "apr", "may", "mei", "jun", "jul", "ogo", "aug", "sep", "okt", "oct", "nov", "dis", "dec"]
        let lower = s.lowercased()
        let hasMonthName = months.contains { lower.contains($0) }
        return hasMonthName && groups.contains { $0.count <= 2 }
    }
}

/// Talk with Kira's live voice (1.132.0): the microphone and the speaker at
/// once, like a call. lib/voice/live_audio.dart drives it. Channel
/// `duitful/live`: `start` (the mic must already be allowed: the kit's
/// `micPermission`), `play` {pcm: 24 kHz 16-bit mono}, `flush` (Kira was
/// interrupted: drop what hasn't been heard), `stop`. Events
/// `duitful/live/events`: {mic: 16 kHz 16-bit mono, ~100 ms, level 0..1},
/// {speaking: bool}, {out: level 0..1}.
///
/// AVAudioEngine with Apple's voice processing (echo cancelling), so Kira's
/// own voice stays out of the mic and the person can talk over her; the
/// loudspeaker unless a headset is in. The session and the engine start and
/// stop on `queue`, never the main thread (see DuitfulSpeech, 1.102.4).
/// Audio is only passed through, never kept.
final class DuitfulLive: NSObject, FlutterStreamHandler {
  private let channel: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?
  private let queue = DispatchQueue(label: "app.duitful.live.audio", qos: .userInitiated)
  private let micFormat = AVAudioFormat(
    commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
  private let outFormat = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
  // Only touched on `queue`.
  private var engine: AVAudioEngine?
  private var player: AVAudioPlayerNode?
  private var pending = 0
  private var generation = 0
  private var speaking = false
  private var lastOutLevel = Date.distantPast
  // Set before the mic tap is installed; read on the tap's thread.
  private var converter: AVAudioConverter?
  private var micHold = Data()

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "duitful/live", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "duitful/live/events", binaryMessenger: messenger)
    super.init()
    events.setStreamHandler(self)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "start":
        self.queue.async {
          let answer = self.startNow()
          DispatchQueue.main.async { result(answer) }
        }
      case "play":
        if let pcm = args["pcm"] as? FlutterStandardTypedData {
          let data = pcm.data
          self.queue.async { self.playNow(data) }
        }
        result(nil)
      case "flush":
        self.queue.async { self.flushNow() }
        result(nil)
      case "stop":
        self.queue.async { self.stopNow() }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func emit(_ map: [String: Any]) {
    DispatchQueue.main.async { [weak self] in self?.sink?(map) }
  }

  /// queue only.
  private func startNow() -> Any? {
    stopNow()
    let session = AVAudioSession.sharedInstance()
    guard session.recordPermission == .granted else {
      return FlutterError(code: "DENIED", message: "Microphone permission denied", details: nil)
    }
    do {
      try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
      try? session.setPreferredIOBufferDuration(0.02)
      try session.setActive(true, options: [])
      let engine = AVAudioEngine()
      let input = engine.inputNode
      try input.setVoiceProcessingEnabled(true)
      let player = AVAudioPlayerNode()
      engine.attach(player)
      engine.connect(player, to: engine.mainMixerNode, format: outFormat)
      let inFormat = input.outputFormat(forBus: 0)
      guard inFormat.sampleRate > 0, let conv = AVAudioConverter(from: inFormat, to: micFormat) else {
        throw NSError(domain: "DuitfulLive", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone format"])
      }
      converter = conv
      micHold = Data()
      input.installTap(onBus: 0, bufferSize: 1024, format: inFormat) { [weak self] buffer, _ in
        self?.mic(buffer)
      }
      engine.prepare()
      try engine.start()
      player.play()
      self.engine = engine
      self.player = player
      pending = 0
      return ["aec": true]
    } catch {
      stopNow()
      return FlutterError(code: "FAILED", message: "\(error)", details: nil)
    }
  }

  /// The mic tap's thread: to 16 kHz 16-bit mono, sent every ~100 ms.
  private func mic(_ buffer: AVAudioPCMBuffer) {
    guard let conv = converter, buffer.frameLength > 0 else { return }
    let ratio = micFormat.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
    guard let out = AVAudioPCMBuffer(pcmFormat: micFormat, frameCapacity: capacity) else { return }
    var given = false
    var error: NSError?
    conv.convert(to: out, error: &error) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    guard error == nil, out.frameLength > 0, let channels = out.int16ChannelData else { return }
    micHold.append(Data(bytes: channels[0], count: Int(out.frameLength) * 2))
    if micHold.count >= 3200 {
      let chunk = micHold
      micHold = Data()
      emit(["mic": FlutterStandardTypedData(bytes: chunk), "level": DuitfulLive.level(chunk)])
    }
  }

  /// queue only: 24 kHz 16-bit mono from Gemini onto the player.
  private func playNow(_ data: Data) {
    guard let player = player, engine?.isRunning == true else { return }
    let frames = data.count / 2
    guard frames > 0,
      let buf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(frames)),
      let dst = buf.floatChannelData?[0]
    else { return }
    buf.frameLength = AVAudioFrameCount(frames)
    var sum: Float = 0
    data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
      let bytes = raw.bindMemory(to: UInt8.self)
      for i in 0..<frames {
        let v = Int16(bitPattern: UInt16(bytes[2 * i]) | (UInt16(bytes[2 * i + 1]) << 8))
        let s = Float(v) / 32768
        dst[i] = s
        sum += s * s
      }
    }
    let gen = generation
    pending += 1
    if !speaking {
      speaking = true
      emit(["speaking": true])
    }
    player.scheduleBuffer(buf) { [weak self] in
      guard let self = self else { return }
      self.queue.async {
        guard gen == self.generation else { return }
        self.pending -= 1
        if self.pending <= 0 {
          self.pending = 0
          if self.speaking {
            self.speaking = false
            self.emit(["speaking": false])
          }
        }
      }
    }
    if Date().timeIntervalSince(lastOutLevel) > 0.05 {
      lastOutLevel = Date()
      emit(["out": Double(min(1, sqrt(sum / Float(frames)) * 4))])
    }
  }

  /// queue only: interrupted, so what Kira hasn't said yet goes.
  private func flushNow() {
    generation += 1
    pending = 0
    if let player = player {
      player.stop()
      player.play()
    }
    if speaking {
      speaking = false
      emit(["speaking": false])
    }
  }

  /// queue only.
  private func stopNow() {
    generation += 1
    pending = 0
    if let engine = engine {
      engine.inputNode.removeTap(onBus: 0)
      player?.stop()
      engine.stop()
      try? engine.inputNode.setVoiceProcessingEnabled(false)
    }
    engine = nil
    player = nil
    converter = nil
    if speaking {
      speaking = false
      emit(["speaking": false])
    }
    try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
  }

  /// RMS of 16-bit PCM as 0..1 (speech sits around 0.05–0.3).
  static func level(_ pcm: Data) -> Double {
    let n = pcm.count / 2
    if n == 0 { return 0 }
    var sum = 0.0
    pcm.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
      let bytes = raw.bindMemory(to: UInt8.self)
      for i in 0..<n {
        let v = Int16(bitPattern: UInt16(bytes[2 * i]) | (UInt16(bytes[2 * i + 1]) << 8))
        let s = Double(v) / 32768
        sum += s * s
      }
    }
    return min(1, (sum / Double(n)).squareRoot() * 4)
  }
}

// MARK: - Kira's story as a video

/// One slide of Kira's story as an mp4 (H.264 and AAC), made by the phone's
/// own encoder from the frames Flutter draws (lib/story/story_video.dart). It
/// only writes the file it is told to; nothing leaves the phone here.
///
/// Channel `duitful/video`: `begin {path, width, height, fps, bitRate, sound,
/// soundRate}` (sound: 16-bit stereo, or null), `frame {rgba, stride, offset}`
/// in order, answered once it is taken, `finish`, `cancel` (removes the file).
final class DuitfulVideo {
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "app.duitful.video", qos: .userInitiated)
  /// The video being made; `queue` only.
  private var film: DuitfulFilm?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "duitful/video", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(FlutterMethodNotImplemented) }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "begin":
        self.run(result) {
          self.film?.drop()
          self.film = nil
          guard let path = args["path"] as? String,
            let width = args["width"] as? Int, let height = args["height"] as? Int,
            let fps = args["fps"] as? Int, let bitRate = args["bitRate"] as? Int
          else { throw DuitfulFilm.Trouble.badInput }
          self.film = try DuitfulFilm(
            url: URL(fileURLWithPath: path), width: width, height: height,
            fps: fps, bitRate: bitRate,
            sound: (args["sound"] as? FlutterStandardTypedData)?.data,
            soundRate: args["soundRate"] as? Int ?? 44100)
        }
      case "frame":
        self.run(result) {
          guard let film = self.film,
            let rgba = (args["rgba"] as? FlutterStandardTypedData)?.data,
            let stride = args["stride"] as? Int, let offset = args["offset"] as? Int
          else { throw DuitfulFilm.Trouble.badInput }
          try film.frame(rgba, stride: stride, offset: offset)
        }
      case "finish":
        self.run(result) {
          guard let film = self.film else { throw DuitfulFilm.Trouble.badInput }
          try film.finish()
          self.film = nil
        }
      case "cancel":
        self.run(result) {
          self.film?.drop()
          self.film = nil
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func run(_ result: @escaping FlutterResult, _ job: @escaping () throws -> Void) {
    queue.async {
      var answer: Any?
      do {
        try autoreleasepool { try job() }
      } catch {
        answer = FlutterError(code: "VIDEO", message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(answer) }
    }
  }
}

final class DuitfulFilm {
  enum Trouble: Error { case badInput, stopped, noBuffer }

  private let url: URL
  private let width: Int, height: Int, fps: Int
  private let writer: AVAssetWriter
  private let picture: AVAssetWriterInput
  private let frames: AVAssetWriterInputPixelBufferAdaptor
  private var tune: AVAssetWriterInput?
  private var tuneFormat: CMAudioFormatDescription?
  private let sound: Data
  private let soundRate: Int
  /// Stereo samples already handed over, and frames.
  private var soundAt = 0
  private var count = 0

  init(
    url: URL, width: Int, height: Int, fps: Int, bitRate: Int, sound: Data?, soundRate: Int
  ) throws {
    self.url = url
    self.width = width
    self.height = height
    self.fps = fps
    self.sound = sound ?? Data()
    self.soundRate = soundRate
    try? FileManager.default.removeItem(at: url)
    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: bitRate,
        AVVideoExpectedSourceFrameRateKey: fps,
        AVVideoMaxKeyFrameIntervalKey: fps,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      ],
    ])
    picture.expectsMediaDataInRealTime = false
    frames = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: picture,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      ])
    guard writer.canAdd(picture) else { throw Trouble.badInput }
    writer.add(picture)
    if !self.sound.isEmpty {
      let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: soundRate,
        AVNumberOfChannelsKey: 2,
        AVEncoderBitRateKey: 160_000,
      ])
      input.expectsMediaDataInRealTime = false
      guard writer.canAdd(input) else { throw Trouble.badInput }
      writer.add(input)
      tune = input
      var kind = AudioStreamBasicDescription(
        mSampleRate: Double(soundRate), mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
        mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
      CMAudioFormatDescriptionCreate(
        allocator: nil, asbd: &kind, layoutSize: 0, layout: nil, magicCookieSize: 0,
        magicCookie: nil, extensions: nil, formatDescriptionOut: &tuneFormat)
      guard tuneFormat != nil else { throw Trouble.badInput }
    }
    guard writer.startWriting() else { throw writer.error ?? Trouble.stopped }
    writer.startSession(atSourceTime: .zero)
  }

  func frame(_ rgba: Data, stride: Int, offset: Int) throws {
    guard offset >= 0, stride >= width * 4,
      offset + stride * (height - 1) + width * 4 <= rgba.count
    else { throw Trouble.badInput }
    try wait { self.picture.isReadyForMoreMediaData }
    guard let pool = frames.pixelBufferPool else { throw Trouble.noBuffer }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let buffer = made else { throw Trouble.noBuffer }
    CVPixelBufferLockBaseAddress(buffer, [])
    guard let base = CVPixelBufferGetBaseAddress(buffer) else {
      CVPixelBufferUnlockBaseAddress(buffer, [])
      throw Trouble.noBuffer
    }
    // Flutter draws RGBA, the encoder takes BGRA.
    rgba.withUnsafeBytes { raw in
      var from = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: raw.baseAddress! + offset),
        height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
      var to = vImage_Buffer(
        data: base, height: vImagePixelCount(height), width: vImagePixelCount(width),
        rowBytes: CVPixelBufferGetBytesPerRow(buffer))
      vImagePermuteChannels_ARGB8888(&from, &to, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard frames.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(count), timescale: CMTimeScale(fps)))
    else { throw writer.error ?? Trouble.stopped }
    count += 1
    try hum()
  }

  func finish() throws {
    picture.markAsFinished()
    try wait { self.soundAt * 4 >= self.sound.count }
    tune?.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    guard done.wait(timeout: .now() + 10) == .success, writer.status == .completed
    else { throw writer.error ?? Trouble.stopped }
  }

  /// Stops and removes what was written.
  func drop() {
    if writer.status == .writing { writer.cancelWriting() }
    try? FileManager.default.removeItem(at: url)
  }

  /// Hands the sound over as fast as the writer takes it: it holds the picture
  /// back until the sound has caught up, and the other way round.
  private func hum() throws {
    guard let tune = tune, let format = tuneFormat else { return }
    let all = sound.count / 4
    while soundAt < all, tune.isReadyForMoreMediaData {
      let n = min(soundRate / 10, all - soundAt)
      var block: CMBlockBuffer?
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: n * 4, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: n * 4,
        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
      guard let bytes = block else { throw Trouble.noBuffer }
      let start = soundAt * 4
      sound.withUnsafeBytes { raw in
        _ = CMBlockBufferReplaceDataBytes(
          with: raw.baseAddress! + start, blockBuffer: bytes, offsetIntoDestination: 0,
          dataLength: n * 4)
      }
      var sample: CMSampleBuffer?
      CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: bytes, formatDescription: format, sampleCount: n,
        presentationTimeStamp: CMTime(
          value: CMTimeValue(soundAt), timescale: CMTimeScale(soundRate)),
        packetDescriptions: nil, sampleBufferOut: &sample)
      guard let ready = sample, tune.append(ready) else {
        throw writer.error ?? Trouble.stopped
      }
      soundAt += n
    }
  }

  private func wait(_ ready: () -> Bool) throws {
    let until = Date().addingTimeInterval(8)
    try hum()
    while !ready() {
      guard writer.status == .writing, Date() < until else {
        throw writer.error ?? Trouble.stopped
      }
      Thread.sleep(forTimeInterval: 0.002)
      try hum()
    }
  }
}
