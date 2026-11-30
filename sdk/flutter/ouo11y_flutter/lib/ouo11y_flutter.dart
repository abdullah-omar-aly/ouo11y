
import 'ouo11y_flutter_platform_interface.dart';

class Ouo11yFlutter {
  Future<String?> getPlatformVersion() {
    return Ouo11yFlutterPlatform.instance.getPlatformVersion();
  }
}
