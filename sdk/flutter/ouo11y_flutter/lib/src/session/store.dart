import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What the session file held when it was read.
sealed class StoredSession {
  const StoredSession();
}

/// No file, or one that is not a JSON object (it is replaced at the next save).
final class StoredMissing extends StoredSession {
  const StoredMissing();
}

/// The file is there and cannot be read: on iOS, before the first unlock after a reboot, during a
/// background launch (a push, a background fetch). Not the same as missing: the file still holds the
/// previous run's session, so nothing may be saved over it until it can be read.
final class StoredUnreadable extends StoredSession {
  const StoredUnreadable();
}

/// The JSON object the file holds.
final class StoredState extends StoredSession {
  const StoredState(this.json);

  final Map<String, Object?> json;
}

/// Where the session manager keeps its state across launches.
abstract interface class SessionStore {
  Future<StoredSession> load();

  /// Replaces the stored state with [state], a JSON object. Throws when the disk refuses.
  Future<void> save(Map<String, Object?> state);
}

/// `session.json` in the SDK's storage directory, the file `sdk/ios` keeps
/// (`{"session": {...}}`). A save writes `session.json.tmp`, then renames it, so a kill in the
/// middle of a write leaves the previous state whole. Loads and saves run one at a time, in the
/// order they were called.
class FileSessionStore implements SessionStore {
  FileSessionStore(this.file);

  final File file;

  Future<void> _last = Future.value();

  @override
  Future<StoredSession> load() => _serial(() async {
    if (await FileSystemEntity.type(file.path) ==
        FileSystemEntityType.notFound) {
      return const StoredMissing();
    }
    final List<int> bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      return const StoredUnreadable();
    }
    try {
      final value = jsonDecode(utf8.decode(bytes));
      return value is Map<String, Object?>
          ? StoredState(value)
          : const StoredMissing();
    } catch (_) {
      return const StoredMissing();
    }
  });

  @override
  Future<void> save(Map<String, Object?> state) => _serial(() async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(state), flush: true);
    await tmp.rename(file.path);
  });

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _last.then((_) => operation());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// A store known later: the storage directory comes from the native side, and `init` does not
/// wait for it (spec LIF-2). Loads and saves wait for [store], then reach it in the order they were
/// called. Without a store (no storage directory) there is nothing to load and nothing is saved.
class DeferredSessionStore implements SessionStore {
  DeferredSessionStore(this.store);

  final Future<SessionStore?> store;

  @override
  Future<StoredSession> load() async =>
      await (await store)?.load() ?? const StoredMissing();

  @override
  Future<void> save(Map<String, Object?> state) async {
    await (await store)?.save(state);
  }
}
