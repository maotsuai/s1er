import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s1er/models/attendance_result.dart';
import 'package:s1er/services/formhash_service.dart';
import 'package:s1er/services/forum_tools_service.dart';
import 'package:s1er/services/http_client.dart';

void main() {
  final ready = File('test/fixtures/muanyun_sign_page_ready.html')
      .readAsStringSync();
  final signed = File('test/fixtures/muanyun_sign_page_signed.html')
      .readAsStringSync();
  final success = File('test/fixtures/muanyun_checkin_success.html')
      .readAsStringSync();

  test('fresh plugin form controls both POST tokens despite concurrent cache update', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(formhashProvider.notifier).update('stale');
    final adapter = _Adapter(page: ready, result: success);
    final dio = Dio()..httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'POST') {
            container.read(formhashProvider.notifier).update('concurrent');
          }
          handler.next(options);
        },
      ),
    );
    final client = S1HttpClient.test(container, dio, attachInterceptors: true);
    final result = await ForumToolsService(client).dailySign();
    expect(result.outcome, AttendanceOutcome.signedNow);
    expect(adapter.requests.map((r) => r.method), ['GET', 'POST']);
    final post = adapter.requests.last;
    expect(post.uri.queryParameters['formhash'], '2c27fe8a');
    expect(post.uri.queryParameters['mobile'], 'no');
    expect(post.data.toString(), contains('formhash=2c27fe8a'));
    expect(post.data.toString(), isNot(contains('concurrent')));
  });

  for (final entry in {
    'already signed': (signed, AttendanceOutcome.alreadySigned),
    'unrecognized page': ('<html>unexpected</html>', AttendanceOutcome.unknown),
    'missing token': (
      ready.replaceAll('name="formhash"', 'name="missing"'),
      AttendanceOutcome.failed,
    ),
    'login page': ('<form id="loginform">请登录</form>', AttendanceOutcome.failed),
  }.entries) {
    test('${entry.key} prevents POST', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final adapter = _Adapter(page: entry.value.$1, result: success);
      final client = S1HttpClient.test(
        container,
        Dio()..httpClientAdapter = adapter,
      );
      final result = await ForumToolsService(client).dailySign();
      expect(result.outcome, entry.value.$2);
      expect(adapter.requests.map((r) => r.method), ['GET']);
    });
  }

  test('plugin failure message is preserved', () {
    final result = ForumToolsService.parseAttendanceResponse('''
      <h2 class="muanyun-053-message-title">操作失败</h2>
      <div class="muanyun-053-message-text">表单验证失败，请刷新后重试</div>
    ''');
    expect(result.outcome, AttendanceOutcome.failed);
    expect(result.message, '表单验证失败，请刷新后重试');
  });

  test('plugin already-signed message is a signed result', () {
    final result = ForumToolsService.parseAttendanceResponse('''
      <h2 class="muanyun-053-message-title">操作提示</h2>
      <div class="muanyun-053-message-text">今日已签到，请明日再来</div>
    ''');
    expect(result.outcome, AttendanceOutcome.alreadySigned);
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter({required this.page, required this.result});
  final String page;
  final String result;
  final requests = <RequestOptions>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      options.method == 'GET' ? page : result,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }
}
