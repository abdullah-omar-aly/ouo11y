import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'ouo11y_flutter_method_channel.dart';

abstract class Ouo11yFlutterPlatform extends PlatformInterface {
  /// Constructs a Ouo11yFlutterPlatform.
  Ouo11yFlutterPlatform() : super(token: _token);

  static final Object _token = Object();

  static Ouo11yFlutterPlatform _instance = MethodChannelOuo11yFlutter();

  /// The default instance of [Ouo11yFlutterPlatform] to use.
  ///
  /// Defaults to [MethodChannelOuo11yFlutter].
  static Ouo11yFlutterPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [Ouo11yFlutterPlatform] when
  /// they register themselves.
  static set instance(Ouo11yFlutterPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
