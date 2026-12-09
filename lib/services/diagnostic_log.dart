import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'settings_store.dart';
import 'talker.dart';

/// Bounded, persistent diagnostic events. Request headers, bodies and token
/// values are deliberately excluded from the supported fields.
class DiagnosticLog {
  static const settingsKey = 'diagnostic_events_v1';
  static const maxEvents = 200;
  static const _allowedFields = {
    'automatic',
    'cached',
    'stage',
    'status',
    'contentType',
    'bodyLength',
    'hasPluginResult',
    'hasLoginForm',
    'hasCheckinForm',
    'hasInvalidRequest',
    'hasFormhashError',
    'tokenPresent',
    'tokenChanged',
    'outcome',
    'message',
    'errorType',
    'platform',
  };

  final List<Map<String, Object?>> _events = [];
  SettingsStore? _store;
  Future<void> _pending = Future.value();
  bool persistenceFailed = false;

  void attach(SettingsStore store) {
    _store = store;
    final saved = store.get<Object>(settingsKey);
    if (saved is List) {
      for (final entry in saved.whereType<Map>()) {
        final event = entry['event'];
        final time = entry['time'];
        final details = entry['details'];
        if (event is String && time is String && details is Map) {
          _events.add({
            'time': time,
            'event': sanitize(event),
            'details': _safeDetails({
              for (final entry in details.entries)
                if (entry.key is String) entry.key as String: entry.value,
            }),
          });
        }
      }
      _trim();
    }
  }

  void record(String event, {Map<String, Object?> details = const {}}) {
    _events.add({
      'time': DateTime.now().toUtc().toIso8601String(),
      'event': sanitize(event),
      'details': _safeDetails(details),
    });
    _trim();
    final store = _store;
    if (store == null) return;
    final snapshot = List<Map<String, Object?>>.of(_events);
    _pending = _pending.then((_) async {
      try {
        await store.putAsync(settingsKey, snapshot);
        persistenceFailed = false;
      } catch (error, stack) {
        persistenceFailed = true;
        talker.handle(error, stack, 'Persist diagnostic events failed');
      }
    });
  }

  Future<void> flush() => _pending;

  Uint8List bundle({required String version, required String platform}) {
    final archive = Archive();
    final files = {
      'manifest.json': {
        'formatVersion': 1,
        'appVersion': sanitize(version),
        'platform': sanitize(platform),
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'eventCount': _events.length,
        'persistenceFailed': persistenceFailed,
      },
      'events.json': _events,
    };
    for (final entry in files.entries) {
      final bytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(entry.value),
      );
      archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  void _trim() {
    if (_events.length > maxEvents) {
      _events.removeRange(0, _events.length - maxEvents);
    }
  }

  static Map<String, Object?> _safeDetails(Map<String, Object?> details) {
    return {
      for (final entry in details.entries)
        if (_allowedFields.contains(entry.key) &&
            (entry.value is String ||
                entry.value is bool ||
                entry.value is num))
          entry.key: entry.value is String
              ? sanitize(entry.value as String)
              : entry.value,
    };
  }

  static String sanitize(String text) {
    final cleaned = text
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'https?://\S+', caseSensitive: false), '[url]')
        .replaceAll(
          RegExp(
            r'''\b[A-Za-z0-9_]*(?:formhash|sid|password|passwd|auth|cookie|token|answer|u_asig)[A-Za-z0-9_]*["']?\s*[=:]\s*["']?[^\s,;<>"']+''',
            caseSensitive: false,
          ),
          '[credential]',
        )
        .replaceAll(
          RegExp(r'\b[a-f0-9]{8,}\b', caseSensitive: false),
          '[value]',
        )
        .replaceAll(RegExp(r'[A-Za-z0-9_+/=-]{24,}'), '[value]')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.length > 400 ? '${cleaned.substring(0, 400)}…' : cleaned;
  }
}

final diagnosticLog = DiagnosticLog();
