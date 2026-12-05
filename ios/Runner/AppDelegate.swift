import Flutter
import QuickLook
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
  private var documentResult: FlutterResult?
  private var exportDirectory: URL?
  private var previewURL: URL?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ZoomDocumentPicker") else {
      return
    }
    FlutterMethodChannel(name: "zoomcrm/documents", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        self?.openDocumentPicker(call: call, result: result)
      }
  }

  private func openDocumentPicker(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard documentResult == nil else {
      result(FlutterError(code: "busy", message: "A document picker is already open.", details: nil))
      return
    }
    guard var presenter = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow })?.rootViewController else {
      result(FlutterError(code: "picker", message: "Unable to open the document picker.", details: nil))
      return
    }
    while let top = presenter.presentedViewController {
      presenter = top
    }
    let picker: UIDocumentPickerViewController
    switch call.method {
    case "pick":
      picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
    case "save", "preview":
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
      if call.method == "preview" {
        let controller = QLPreviewController()
        previewURL = file
        documentResult = result
        controller.dataSource = self
        controller.delegate = self
        presenter.present(controller, animated: true)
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

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
    previewURL == nil ? 0 : 1
  }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    (previewURL ?? FileManager.default.temporaryDirectory) as NSURL
  }

  func previewControllerDidDismiss(_ controller: QLPreviewController) {
    if let file = previewURL {
      try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
    previewURL = nil
    let result = documentResult
    documentResult = nil
    result?(true)
  }
}
