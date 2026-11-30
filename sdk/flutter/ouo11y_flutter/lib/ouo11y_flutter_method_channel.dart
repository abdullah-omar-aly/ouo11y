import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ouo11y_flutter_platform_interface.dart';

/// An implementation of [Ouo11yFlutterPlatform] that uses method channels.
class MethodChannelOuo11yFlutter extends Ouo11yFlutterPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('ouo11y_flutter');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>(
      'getPlatformVersion',
    );
    return version;
  }
}
