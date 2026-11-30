import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The plugin's native half (`Ouo11yFlutterPlugin` in Swift and Kotlin).
const _channel = MethodChannel('ouo11y_flutter');

/// The directory the SDK keeps its files in, created by the native side and kept out of backups:
/// `Application Support/ouo/flutter` on iOS, `noBackupFilesDir/ouo/flutter` on Android. Null when
/// there is none: no native half (tests, an unsupported platform) or the call failed.
Future<String?> storageDirectory() async {
  try {
    // A channel needs Flutter's binding, and `Ouo.init` usually runs in `main()` before
    // `runApp` has started it.
    WidgetsFlutterBinding.ensureInitialized();
    return await _channel.invokeMethod<String>('storageDirectory');
  } catch (_) {
    return null;
  }
}

/// What the native side knows about the device and Dart does not (model, manufacturer, OS
/// version, simulator), as a map for `deviceAttributes`; null when there is no native side
/// (tests, an unsupported platform) or the call failed.
Future<Map<Object?, Object?>?> deviceInfo() async {
  if (!Platform.isIOS && !Platform.isAndroid) return null;
  try {
    WidgetsFlutterBinding.ensureInitialized();
    return await _channel.invokeMapMethod<Object?, Object?>('deviceInfo');
  } catch (_) {
    return null;
  }
}

/// Asks iOS for time to finish sending after the app left the foreground (spec LIF-11): the
/// background task's id, or null when there is none (not iOS, or iOS refused). Android keeps a
/// stopped app's process running for a while and needs none.
Future<int?> beginBackgroundTask() async {
  if (!Platform.isIOS) return null;
  try {
    return await _channel.invokeMethod<int>('beginBackgroundTask');
  } catch (_) {
    return null;
  }
}

/// Gives the time [beginBackgroundTask] got back to iOS.
Future<void> endBackgroundTask(int id) async {
  try {
    await _channel.invokeMethod<void>('endBackgroundTask', id);
  } catch (_) {
    // the task ended already (iOS expired it)
  }
}
