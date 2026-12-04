import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/session/store.dart';

void main() {
  late Directory dir;
  late FileSessionStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ouo_session_');
    store = FileSessionStore(File('${dir.path}/sdk/session.json'));
  });
  tearDown(() => dir.delete(recursive: true));

  Future<Map<String, Object?>> loaded() async =>
      ((await store.load()) as StoredState).json;

  test('no file is missing', () async {
    expect(await store.load(), isA<StoredMissing>());
  });

  test(
    'a save is read back; it creates the folder and leaves no temporary file',
    () async {
      await store.save({
        'session': {'id': 'a', 'startedAt': 1},
      });

      expect(await loaded(), {
        'session': {'id': 'a', 'startedAt': 1},
      });
      expect(
        Directory('${dir.path}/sdk')
            .listSync()
            .map((e) => e.uri.pathSegments.last),
        ['session.json'],
      );
    },
  );

  test('a save replaces the state before it', () async {
    await store.save({'n': 1});
    await store.save({'n': 2});

    expect(await loaded(), {'n': 2});
  });

  test(
    'a file that is not a JSON object is missing, so the next save replaces it',
    () async {
      await store.file.parent.create(recursive: true);
      for (final bytes in [
        'not json'.codeUnits,
        '[1, 2]'.codeUnits,
        '"text"'.codeUnits,
        [0xff, 0xfe], // not UTF-8
      ]) {
        await store.file.writeAsBytes(bytes);
        expect(await store.load(), isA<StoredMissing>(), reason: '$bytes');
      }
    },
  );

  test(
    'a file that is there but cannot be read is unreadable, not missing',
    () async {
      // A folder where the file should be: it exists and reading it fails.
      await Directory(store.file.path).create(recursive: true);

      expect(await store.load(), isA<StoredUnreadable>());
    },
  );

  test('loads and saves run in the order they were called', () async {
    final first = store.load();
    final saving = store.save({'n': 1});
    final second = store.load();

    expect(await first, isA<StoredMissing>());
    await saving;
    expect(((await second) as StoredState).json, {'n': 1});
  });

  test('a failed save fails only itself', () async {
    await Directory(store.file.path)
        .create(recursive: true); // the rename fails
    await expectLater(
      store.save({'n': 1}),
      throwsA(isA<FileSystemException>()),
    );
    await Directory(store.file.path).delete();

    await store.save({'n': 2});
    expect(await loaded(), {'n': 2});
  });
}
