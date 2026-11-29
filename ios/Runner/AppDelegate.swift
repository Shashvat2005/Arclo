import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let tripFolderPicker = TripFolderPicker()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterEventChannel(
      name: "arclo/reduce_transparency",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setStreamHandler(ReduceTransparencyStream())
    FlutterMethodChannel(
      name: "arclo/trip_folder",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler(tripFolderPicker.handle)
  }
}

private final class TripFolderPicker: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  private var completion: FlutterResult?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "pickExportFolder" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard completion == nil else {
      result(FlutterError(code: "picker_busy", message: "A folder picker is already open.", details: nil))
      return
    }
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive && $0.keyWindow != nil }
    guard var presenter = scene?.keyWindow?.rootViewController else {
      result(FlutterError(code: "folder_picker", message: "The folder picker is unavailable.", details: nil))
      return
    }
    while let presented = presenter.presentedViewController {
      presenter = presented
    }

    completion = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
    picker.delegate = self
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let source = urls.first else {
      finish(nil)
      return
    }
    controller.presentationController?.delegate = nil
    DispatchQueue.global(qos: .userInitiated).async {
      let staged = Result { try Self.stageExportFolder(source) }
      DispatchQueue.main.async {
        switch staged {
        case .success(let folder):
          self.finish(folder.path)
        case .failure(let error):
          self.finish(FlutterError(code: "folder_read", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func finish(_ value: Any?) {
    let result = completion
    completion = nil
    result?(value)
  }

  private static func stageExportFolder(_ source: URL) throws -> URL {
    let accessing = source.startAccessingSecurityScopedResource()
    defer {
      if accessing { source.stopAccessingSecurityScopedResource() }
    }
    var coordinationError: NSError?
    var staged: Result<URL, Error>?
    NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { folder in
      staged = Result { try copyExportFolder(folder) }
    }
    if let coordinationError { throw coordinationError }
    guard let staged else { throw CocoaError(.fileReadUnknown) }
    return try staged.get()
  }

  private static func copyExportFolder(_ source: URL) throws -> URL {
    let manager = FileManager.default
    let staging = manager.temporaryDirectory
      .appendingPathComponent("trip-import-\(UUID().uuidString)", isDirectory: true)
    try manager.createDirectory(at: staging, withIntermediateDirectories: false)
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
    let preferredFiles = ["trip-backup.json", "trip.json", "trip.gpx"]
    do {
      let entries = try manager.contentsOfDirectory(at: source, includingPropertiesForKeys: Array(keys))
      for (index, entry) in entries.enumerated() {
        let info = try entry.resourceValues(forKeys: keys)
        if info.isSymbolicLink == true { continue }
        if info.isRegularFile == true && entry.lastPathComponent == "all_trips.csv" {
          try manager.copyItem(at: entry, to: staging.appendingPathComponent("all_trips.csv"))
        } else if info.isDirectory == true {
          for name in preferredFiles {
            let file = entry.appendingPathComponent(name)
            guard let details = try? file.resourceValues(forKeys: keys),
              details.isRegularFile == true, details.isSymbolicLink != true
            else { continue }
            let target = staging.appendingPathComponent("Trip_\(index)", isDirectory: true)
            try manager.createDirectory(at: target, withIntermediateDirectories: false)
            try manager.copyItem(at: file, to: target.appendingPathComponent(name))
            break
          }
        }
      }
      return staging
    } catch {
      try? manager.removeItem(at: staging)
      throw error
    }
  }
}

private final class ReduceTransparencyStream: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(preferenceChanged(_:)),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
      object: nil
    )
    events(UIAccessibility.isReduceTransparencyEnabled)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    NotificationCenter.default.removeObserver(self)
    sink = nil
    return nil
  }

  @objc private func preferenceChanged(_: Notification) {
    sink?(UIAccessibility.isReduceTransparencyEnabled)
  }
}
