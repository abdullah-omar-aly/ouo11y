import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/ouo11y_flutter.dart';
import 'package:ouo11y_flutter/ouo11y_flutter_platform_interface.dart';
import 'package:ouo11y_flutter/ouo11y_flutter_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockOuo11yFlutterPlatform
    with MockPlatformInterfaceMixin
    implements Ouo11yFlutterPlatform {
  @override
  Future<String?> getPlatformVersion() => Future.value('42');
}

void main() {
  final Ouo11yFlutterPlatform initialPlatform = Ouo11yFlutterPlatform.instance;

  test('$MethodChannelOuo11yFlutter is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelOuo11yFlutter>());
  });

  test('getPlatformVersion', () async {
    Ouo11yFlutter ouo11yFlutterPlugin = Ouo11yFlutter();
    MockOuo11yFlutterPlatform fakePlatform = MockOuo11yFlutterPlatform();
    Ouo11yFlutterPlatform.instance = fakePlatform;

    expect(await ouo11yFlutterPlugin.getPlatformVersion(), '42');
  });
}
