import Flutter
import UIKit
import UserNotifications
import WebKit
import CloudKit
import Vision
import VisionKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var legacyMove: DuitfulLegacyMove?
  private var icloud: DuitfulICloud?
  private var kit: DuitfulKit?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Reminders (flutter_local_notifications) also show while the app is open.
    UNUserNotificationCenter.current().delegate = self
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
      case "recognizeText":
        DuitfulKit.recognize(path: args["path"] as? String ?? "", result: result)
      case "scanDocument":
        self?.scan(pages: args["pages"] as? Int ?? 5, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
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
