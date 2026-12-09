import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s1er/services/app_database.dart';
import 'package:s1er/services/diagnostic_log.dart';
import 'package:s1er/services/settings_store.dart';

void main() {
  test(
    'bundle uses supported fields and removes credentials before persistence',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final store = SettingsStore(db);
      final log = DiagnosticLog()..attach(store);
      log.record(
        'attendance.result',
        details: {
          'outcome': 'failed',
          'message': '验证失败 formhash=secret123 sid=verysecret https://example.com/?token=hidden',
          'cookie': 'B7Y9_auth=never-export',
          'responseBody': 'private html',
          'tokenChanged': true,
        },
      );
      await log.flush();
      final persisted = jsonEncode(
        store.get<Object>(DiagnosticLog.settingsKey),
      );
      expect(persisted, isNot(contains('secret123')));
      expect(persisted, isNot(contains('verysecret')));
      expect(persisted, isNot(contains('never-export')));
      expect(persisted, isNot(contains('private html')));
      expect(persisted, isNot(contains('token=hidden')));
      final archive = ZipDecoder().decodeBytes(
        log.bundle(version: '0.17.2+31', platform: 'android'),
      );
      expect(archive.files.map((f) => f.name), [
        'manifest.json',
        'events.json',
      ]);
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content),
      ) as Map;
      expect(manifest['eventCount'], 1);
      expect(manifest['appVersion'], '0.17.2+31');

      final restoredStore = SettingsStore(db);
      await restoredStore.load();
      final restored = DiagnosticLog()..attach(restoredStore);
      final restoredArchive = ZipDecoder().decodeBytes(
        restored.bundle(version: 'v', platform: 'android'),
      );
      final restoredEvents = jsonDecode(
        utf8.decode(restoredArchive.findFile('events.json')!.content),
      ) as List;
      expect(restoredEvents, hasLength(1));
    },
  );

  test('keeps the newest bounded history across restart', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = SettingsStore(db);
    final log = DiagnosticLog()..attach(store);
    for (var i = 0; i < DiagnosticLog.maxEvents + 3; i++) {
      log.record('attendance.response', details: {'status': i});
    }
    await log.flush();
    final events = store.get<List>(DiagnosticLog.settingsKey)!;
    expect(events, hasLength(DiagnosticLog.maxEvents));
    expect((events.first as Map)['details'], {'status': 3});
  });
}
