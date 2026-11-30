import 'dart:io';

/// One stored request: its file name and size in bytes.
typedef StoredRequest = ({String name, int size});

/// The outbox's requests on disk, one file per request in [directory], named as `sdk/ios`
/// `DiskQueue` names them: `<stamp, 13 digits>-<counter, 6 digits>.logs.json`, so the names sort
/// in queue order. A file is written as `<name>.tmp`, then renamed, so a kill in the middle of a
/// write leaves no half request to send.
///
/// Every call is asynchronous: `dart:io` does the disk work off the UI thread (spec TRN-15).
class OutboxFiles {
  OutboxFiles(this.directory);

  final Directory directory;

  static final _requestName = RegExp(r'^\d{13}-\d{6}\.logs\.json$');

  /// The file name of the request queued at [stamp] (milliseconds) with [counter].
  static String nameFor(int stamp, int counter) =>
      '${stamp.toString().padLeft(13, '0')}-'
      '${(counter % 1000000).toString().padLeft(6, '0')}.logs.json';

  /// The stamp of a request file name.
  static int stampOf(String name) => int.parse(name.substring(0, 13));

  /// The requests a previous run left, oldest first. Creates the directory; deletes the
  /// leftovers of writes a kill cut short.
  Future<List<StoredRequest>> list() async {
    await directory.create(recursive: true);
    final found = <StoredRequest>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (name.endsWith('.tmp')) {
        await _delete(entry);
      } else if (_requestName.hasMatch(name)) {
        found.add((name: name, size: await entry.length()));
      }
    }
    found.sort((a, b) => a.name.compareTo(b.name));
    return found;
  }

  /// Writes [bytes] as request [name]. Throws when the disk refuses.
  Future<void> write(String name, List<int> bytes) async {
    final tmp = File('${directory.path}/$name.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename('${directory.path}/$name');
  }

  /// The bytes of request [name]; null when its file is gone or unreadable.
  Future<List<int>?> read(String name) async {
    try {
      return await File('${directory.path}/$name').readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(String name) => _delete(File('${directory.path}/$name'));

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } catch (_) {
      // already gone
    }
  }
}
