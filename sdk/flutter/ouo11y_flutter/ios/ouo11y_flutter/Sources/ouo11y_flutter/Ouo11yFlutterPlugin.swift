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

  /// Background tasks begun and not yet ended. Main thread only: channel calls and the expiration
  /// handler both run there.
  private var backgroundTasks = Set<Int>()

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "storageDirectory":
      // Disk work off the main thread (spec ERR-4); Flutter takes the answer on the main thread.
      DispatchQueue.global(qos: .utility).async {
        let path = Self.storageDirectory()?.path
        DispatchQueue.main.async { result(path) }
      }
    case "beginBackgroundTask":
      result(beginBackgroundTask())
    case "endBackgroundTask":
      if let id = call.arguments as? Int { endBackgroundTask(id) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Asks iOS for time to finish sending after the app left the foreground (spec LIF-11): the
  /// task's id, or nil when iOS refuses. When iOS runs out of patience, the expiration handler
  /// ends the task at once, as iOS requires (it kills an app that holds an expired task); what
  /// was not sent stays in the outbox on disk.
  func beginBackgroundTask() -> Int? {
    var id = UIBackgroundTaskIdentifier.invalid
    id = UIApplication.shared.beginBackgroundTask(withName: "ouo.flush") { [weak self] in
      self?.endBackgroundTask(id.rawValue)
    }
    guard id != .invalid else { return nil }
    backgroundTasks.insert(id.rawValue)
    return id.rawValue
  }

  /// Ends a task [beginBackgroundTask] began; a task already ended (expired) is left alone.
  func endBackgroundTask(_ id: Int) {
    guard backgroundTasks.remove(id) != nil else { return }
    UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: id))
  }

  /// Background tasks still running; for tests.
  var runningBackgroundTasks: Int { backgroundTasks.count }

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
