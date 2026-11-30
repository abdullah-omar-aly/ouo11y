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

/// Resource attributes, set once per process (docs/specs/mobile-sdk.md rule 3).
/// `os.version` and `device.*` are not here yet: Dart cannot read them (on Android
/// `Platform.operatingSystemVersion` is the Linux kernel's), so they come from the native side.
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
