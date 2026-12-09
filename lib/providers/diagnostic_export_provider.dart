import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/backup/s1_backup_io.dart';
import '../services/diagnostic_log.dart';
import 'talker_provider.dart';

class DiagnosticExportNotifier extends AsyncNotifier<void> {
  @override
  void build() {}

  Future<void> export() async {
    if (state.isLoading) return;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final info = await ref.read(packageInfoProvider.future);
      await diagnosticLog.flush();
      final bytes = diagnosticLog.bundle(
        version: '${info.version}+${info.buildNumber}',
        platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
      );
      final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
        RegExp(r'[:.]'),
        '-',
      );
      await S1BackupIo.shareOrDownload(
        bytes: bytes,
        fileName: 's1er-diagnostics-$stamp.zip',
      );
    });
  }
}

final diagnosticExportProvider =
    AsyncNotifierProvider<DiagnosticExportNotifier, void>(
      DiagnosticExportNotifier.new,
    );
