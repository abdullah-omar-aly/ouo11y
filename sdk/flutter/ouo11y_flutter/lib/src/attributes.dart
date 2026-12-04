/// Reserved prefixes (spec API-3): names the app may not set, apart from [appSettable].
const _reservedPrefixes = ['session.', 'ouo.'];

/// Reserved names the app may set.
const appSettable = {'ouo.exception.fingerprint'};

/// Whether [name] is in a reserved prefix and not app-settable (spec API-3).
bool isReservedName(String name) =>
    !appSettable.contains(name) && _reservedPrefixes.any(name.startsWith);

/// App-supplied attributes as the SDK records them: strings, bools, ints and finite doubles
/// (null, lists, maps, NaN and objects are left out, as in `@ouo11y/react-native`), without keys
/// in a reserved prefix (spec API-3). [onReserved] is told each reserved key it dropped.
Map<String, Object> appAttributes(
  Map<String, Object?>? input, {
  void Function(String key)? onReserved,
}) {
  final out = <String, Object>{};
  if (input == null) return out;
  for (final MapEntry(:key, :value) in input.entries) {
    if (isReservedName(key)) {
      onReserved?.call(key);
    } else if (_isPrimitive(value)) {
      out[key] = value!;
    }
  }
  return out;
}

bool _isPrimitive(Object? value) => switch (value) {
  String() || bool() || int() => true,
  double d => d.isFinite,
  _ => false,
};
