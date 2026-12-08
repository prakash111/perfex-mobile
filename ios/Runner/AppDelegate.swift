import Flutter
import LocalAuthentication
import PDFKit
import UIKit
import UniformTypeIdentifiers
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var documentResult: FlutterResult?
  private var exportDirectory: URL?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ZoomDocumentPicker") else {
      return
    }
    registrar.register(
      ZoomWebViewFactory(messenger: registrar.messenger()),
      withId: "zoomcrm/webview"
    )
    FlutterMethodChannel(name: "zoomcrm/security", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        switch call.method {
        case "deviceInfo":
          let defaults = UserDefaults.standard
          let existing = defaults.string(forKey: "zoomcrm_device_id")
          let deviceId = existing?.isEmpty == false ? existing! : {
            let created = UUID().uuidString
            defaults.set(created, forKey: "zoomcrm_device_id")
            return created
          }()
          result([
            "device_id": deviceId,
            "device_name": UIDevice.current.name,
            "platform": "ios",
          ])
        case "ensureBiometricKey":
          let context = LAContext()
          var err: NSError?
          context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
          if let state = context.evaluatedPolicyDomainState {
            UserDefaults.standard.set(state, forKey: "zoomcrm_biometric_domain")
          }
          result(true)
        case "verifyBiometricKeyValid":
          guard let stored = UserDefaults.standard.data(forKey: "zoomcrm_biometric_domain") else {
            result(true)
            return
          }
          let context = LAContext()
          var err: NSError?
          context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
          if let current = context.evaluatedPolicyDomainState {
            result(current == stored)
          } else {
            result(true)
          }
        case "clearBiometricKey":
          UserDefaults.standard.removeObject(forKey: "zoomcrm_biometric_domain")
          result(true)
        case "setPrivacyScreen":
          result(true)
        case "openSecuritySettings":
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
            result(true)
          } else {
            result(false)
          }
        case "clearWebViewCookies":
          let types = WKWebsiteDataStore.allWebsiteDataTypes()
          WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
            result(true)
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    FlutterMethodChannel(name: "zoomcrm/documents", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        self?.handleDocumentCall(call: call, result: result)
      }
  }

  private func handleDocumentCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "renderPdfInfo" {
      guard let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData,
            let doc = PDFDocument(data: bytes.data) else {
        result(FlutterError(code: "pdf", message: "Couldn't read the PDF.", details: nil))
        return
      }
      result(["pageCount": doc.pageCount])
      return
    }
    if call.method == "renderPdfPage" {
      guard let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData,
            let pageIndex = args["pageIndex"] as? Int,
            let doc = PDFDocument(data: bytes.data),
            let page = doc.page(at: pageIndex) else {
        result(FlutterError(code: "pdf", message: "Couldn't render the PDF page.", details: nil))
        return
      }
      let targetWidth = CGFloat(min(max((args["width"] as? Int) ?? 1200, 320), 2400))
      let bounds = page.bounds(for: .mediaBox)
      let ratio = targetWidth / max(bounds.width, 1)
      let size = CGSize(width: targetWidth, height: max(bounds.height * ratio, 1))
      let img = page.thumbnail(of: size, for: .mediaBox)
      if let png = img.pngData() {
        result(FlutterStandardTypedData(bytes: png))
      } else {
        result(FlutterError(code: "pdf", message: "Couldn't encode PDF page.", details: nil))
      }
      return
    }
    if call.method == "printPdf" {
      guard let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "print", message: "Invalid PDF.", details: nil))
        return
      }
      let controller = UIPrintInteractionController.shared
      let info = UIPrintInfo(dictionary: nil)
      info.outputType = .general
      info.jobName = (args["name"] as? String) ?? "document.pdf"
      controller.printInfo = info
      controller.printingItem = bytes.data
      controller.present(animated: true) { _, completed, _ in
        result(completed)
      }
      return
    }
    if call.method == "share" {
      guard let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData,
            let presenter = Self.topPresenter() else {
        result(FlutterError(code: "share", message: "Couldn't share file.", details: nil))
        return
      }
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let name = ((args["name"] as? String ?? "document") as NSString).lastPathComponent
      let file = dir.appendingPathComponent(name)
      do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try bytes.data.write(to: file, options: .atomic)
        let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        presenter.present(activity, animated: true)
        result(true)
      } catch {
        result(FlutterError(code: "share", message: "Couldn't prepare file for sharing.", details: nil))
      }
      return
    }

    guard documentResult == nil else {
      result(FlutterError(code: "busy", message: "A document picker is already open.", details: nil))
      return
    }
    guard let presenter = Self.topPresenter() else {
      result(FlutterError(code: "picker", message: "Unable to open the document picker.", details: nil))
      return
    }
    let picker: UIDocumentPickerViewController
    switch call.method {
    case "pick":
      picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
    case "save":
      guard let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData, bytes.data.count <= 25_000_000 else {
        result(FlutterError(code: "document", message: "The file is unavailable or exceeds 25 MB.", details: nil))
        return
      }
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let name = ((args["name"] as? String ?? "attachment") as NSString).lastPathComponent
      let file = directory.appendingPathComponent(name)
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.data.write(to: file, options: .atomic)
      } catch {
        try? FileManager.default.removeItem(at: directory)
        result(FlutterError(code: "document", message: "Couldn’t prepare the document.", details: nil))
        return
      }
      exportDirectory = directory
      picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    default:
      result(FlutterMethodNotImplemented)
      return
    }
    documentResult = result
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  private static func topPresenter() -> UIViewController? {
    guard var presenter = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow })?.rootViewController else {
      return nil
    }
    while let top = presenter.presentedViewController {
      presenter = top
    }
    return presenter
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = documentResult else { return }
    documentResult = nil
    if let directory = exportDirectory {
      exportDirectory = nil
      try? FileManager.default.removeItem(at: directory)
      result(true)
      return
    }
    guard let file = urls.first else {
      result(nil)
      return
    }
    do {
      let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
      guard let size, size <= 25_000_000 else {
        result(FlutterError(code: "document", message: "The file exceeds 25 MB.", details: nil))
        return
      }
      let contents = try Data(contentsOf: file)
      result(["name": file.lastPathComponent, "bytes": FlutterStandardTypedData(bytes: contents)])
    } catch {
      result(FlutterError(code: "document", message: "Couldn’t open the document.", details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if let directory = exportDirectory {
      try? FileManager.default.removeItem(at: directory)
      exportDirectory = nil
    }
    let result = documentResult
    documentResult = nil
    result?(nil)
  }
}

final class ZoomWebViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    ZoomWebViewPlatform(frame: frame, viewId: viewId, args: args as? [String: Any] ?? [:], messenger: messenger)
  }
}

final class ZoomWebViewPlatform: NSObject, FlutterPlatformView, WKNavigationDelegate, WKUIDelegate {
  private let webView: WKWebView
  private let channel: FlutterMethodChannel
  private var allowedHost: String
  private var authenticatedMode: Bool
  private var progressObserver: NSKeyValueObservation?

  init(frame: CGRect, viewId: Int64, args: [String: Any], messenger: FlutterBinaryMessenger) {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    webView = WKWebView(frame: frame, configuration: config)
    channel = FlutterMethodChannel(name: "zoomcrm/webview_\(viewId)", binaryMessenger: messenger)
    allowedHost = ((args["allowedHost"] as? String) ?? "").lowercased()
    authenticatedMode = (args["authenticated"] as? Bool) ?? true
    super.init()

    webView.navigationDelegate = self
    webView.uiDelegate = self
    progressObserver = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
      self?.channel.invokeMethod("onProgress", arguments: ["progress": view.estimatedProgress])
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "loadUrl":
        if let map = call.arguments as? [String: Any],
           let raw = map["url"] as? String,
           let url = URL(string: raw),
           url.scheme?.lowercased() == "https" {
          self.webView.load(URLRequest(url: url))
        }
        result(nil)
      case "reload":
        self.webView.reload()
        result(nil)
      case "goBack":
        if self.webView.canGoBack {
          self.webView.goBack()
          result(true)
        } else {
          result(false)
        }
      case "canGoBack":
        result(self.webView.canGoBack)
      case "currentUrl":
        result(self.webView.url?.absoluteString)
      case "setAllowedHost":
        if let map = call.arguments as? [String: Any] {
          self.allowedHost = ((map["host"] as? String) ?? "").lowercased()
          self.authenticatedMode = (map["authenticated"] as? Bool) ?? self.authenticatedMode
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    if let initial = args["initialUrl"] as? String, let url = URL(string: initial), url.scheme?.lowercased() == "https" {
      webView.load(URLRequest(url: url))
    }
  }

  func view() -> UIView { webView }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let url = navigationAction.request.url else {
      decisionHandler(.cancel)
      return
    }
    let scheme = (url.scheme ?? "").lowercased()
    if ["file", "intent", "javascript", "data"].contains(scheme) {
      decisionHandler(.cancel)
      return
    }
    if ["tel", "mailto", "sms", "geo"].contains(scheme) {
      channel.invokeMethod("onOsScheme", arguments: ["url": url.absoluteString])
      decisionHandler(.cancel)
      return
    }
    if scheme == "https" {
      let host = (url.host ?? "").lowercased()
      if !allowedHost.isEmpty && host != allowedHost {
        channel.invokeMethod("onBlockedNavigation", arguments: ["url": url.absoluteString])
        decisionHandler(.cancel)
        return
      }
      decisionHandler(.allow)
      return
    }
    decisionHandler(.cancel)
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    channel.invokeMethod("onPageStarted", arguments: ["url": webView.url?.absoluteString ?? ""])
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if let title = webView.title, !title.isEmpty {
      channel.invokeMethod("onTitleChanged", arguments: ["title": title])
    }
    let current = webView.url?.absoluteString ?? ""
    channel.invokeMethod("onPageFinished", arguments: ["url": current])
    if authenticatedMode, let path = webView.url?.path.lowercased(), (path == "/admin/login" || path == "/login" || path.hasSuffix("/admin/login")) {
      channel.invokeMethod("onSessionExpired", arguments: ["url": current])
    }
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    channel.invokeMethod("onWebError", arguments: [
      "url": webView.url?.absoluteString ?? "",
      "description": error.localizedDescription,
    ])
  }

  deinit {
    progressObserver?.invalidate()
    channel.setMethodCallHandler(nil)
  }
}
