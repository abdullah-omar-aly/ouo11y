import 'dart:io' show Platform;

import '../version.dart';

/// `ouo.platform` of every record and of the resource.
const platform = 'mobile';

/// `os.name` as the other ouo SDKs write it; null on a platform the SDK does not run on.
/// iPadOS needs the device model, which comes from the native side with `device.*`.
String? osName(String operatingSystem) => switch (operatingSystem) {
  'ios' => 'iOS',
  'android' => 'Android',
  _ => null,
};

/// What Dart knows of the resource (docs/specs/mobile-sdk.md rule 3), set once per process.
/// `os.version` and `device.*` come from the native side ([deviceAttributes]): Dart cannot read
/// them (on Android `Platform.operatingSystemVersion` is the Linux kernel's).
Map<String, Object> buildResource({
  required String serviceName,
  required String serviceVersion,
  required String environment,
  String? operatingSystem,
}) {
  final os = osName(operatingSystem ?? Platform.operatingSystem);
  return {
    'service.name': serviceName,
    'service.version': serviceVersion,
    'deployment.environment.name': environment,
    'ouo.platform': platform,
    'ouo.sdk.name': sdkName,
    'ouo.sdk.version': sdkVersion,
    'os.name': ?os,
  };
}

/// The resource attributes of the native side's device info (`native.deviceInfo`): `os.name`
/// (`iPadOS` on an iPad), `os.version`, `device.model.identifier`, `device.manufacturer`, and
/// `ouo.device.simulator` on a simulator or emulator. A value that is missing or not a
/// non-empty string is left out (rule 5: nothing made up); none for no info.
Map<String, Object> deviceAttributes(Map<Object?, Object?>? info) {
  String? text(String key) => switch (info?[key]) {
    String s when s.isNotEmpty => s,
    _ => null,
  };
  return {
    'os.name': ?text('osName'),
    'os.version': ?text('osVersion'),
    'device.model.identifier': ?text('model'),
    'device.manufacturer': ?text('manufacturer'),
    if (info?['simulator'] == true) 'ouo.device.simulator': true,
  };
}
