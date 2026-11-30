import Flutter
import UIKit

/// The native half of `ouo11y_flutter`. The Dart side asks it, over the `ouo11y_flutter`
/// channel, for what Dart cannot reach on its own.
public class Ouo11yFlutterPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "ouo11y_flutter", binaryMessenger: registrar.messenger())
    let instance = Ouo11yFlutterPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "storageDirectory":
      // Disk work off the main thread (spec ERR-4); Flutter takes the answer on the main thread.
      DispatchQueue.global(qos: .utility).async {
        let path = Self.storageDirectory()?.path
        DispatchQueue.main.async { result(path) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// `Library/Application Support/ouo/flutter`, created and excluded from backups: a restored
  /// backup must not carry this device's queued requests or session to another device. `OuoSDK`
  /// keeps its files in `ouo/sdk` the same way.
  static func storageDirectory() -> URL? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return nil
    }
    var dir = base.appendingPathComponent("ouo/flutter", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? dir.setResourceValues(values)
    return dir
  }
}
