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
