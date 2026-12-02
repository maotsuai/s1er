import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s1er/config/login_security_questions.dart';
import 'package:s1er/models/app_exceptions.dart';
import 'package:s1er/providers/auth_provider.dart';
import 'package:s1er/providers/esa_verification_provider.dart';
import 'package:s1er/screens/login_screen.dart';
import 'package:s1er/theme/app_theme.dart';

void main() {
  testWidgets('login screen shows answer field after picking a question',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme('purple'),
          home: const LoginScreen(),
        ),
      ),
    );

    expect(find.text('安全提问'), findsOneWidget);
    expect(find.text('未设置'), findsOneWidget);
    expect(find.text('安全提问（未设置请忽略）'), findsNothing);
    expect(find.text('答案'), findsNothing);

    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();

    final dropdownWidth = tester.getSize(find.byType(DropdownMenu<int>)).width;
    final menuItems = tester.widgetList<MenuItemButton>(
      find.byType(MenuItemButton),
    );
    expect(menuItems, hasLength(LoginSecurityQuestions.all.length));
    for (final item in menuItems) {
      expect(
        tester.getSize(find.byWidget(item)).width,
        closeTo(dropdownWidth, 1),
        reason: '安全提问菜单项应占满下拉菜单宽度，保证整行 hover',
      );
    }

    await tester.tap(find.text(LoginSecurityQuestions.byId(1).label).last);
    await tester.pumpAndSettle();

    expect(find.text('答案'), findsOneWidget);
  });

  testWidgets('login requires answer when security question is set',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme('purple'),
          home: const LoginScreen(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'secret');

    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(LoginSecurityQuestions.byId(1).label).last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('登录'));
    await tester.pump();

    expect(find.text('请填写安全提问的答案'), findsOneWidget);
  });

  testWidgets('login offers ESA verification without resubmitting credentials',
      (tester) async {
    final auth = _ChallengedAuthNotifier();
    final coordinator = EsaVerificationCoordinator(
      onCookiesObtained: (_) async {},
    );
    var verificationCount = 0;
    coordinator.registerHandler((_) async {
      verificationCount++;
      if (verificationCount == 1) return null;
      return [Cookie('acw_sc__v3', 'test-pass')];
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => auth),
          esaVerificationCoordinatorProvider.overrideWithValue(coordinator),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme('purple'),
          home: const LoginScreen(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'secret');
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();

    expect(find.text('Stage1st 需要进行人机安全验证'), findsOneWidget);
    expect(verificationCount, 0);
    await tester.tap(find.text('前往验证'));
    await tester.pumpAndSettle();

    expect(verificationCount, 1);
    expect(auth.submissions, 1);
    expect(find.text('前往验证'), findsOneWidget);

    await tester.tap(find.text('前往验证'));
    await tester.pumpAndSettle();

    expect(verificationCount, 2);
    expect(auth.submissions, 1);
    expect(find.text('前往验证'), findsNothing);
    expect(find.text('Stage1st 需要进行人机安全验证'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      'secret',
    );
  });
}

class _ChallengedAuthNotifier extends AuthNotifier {
  int submissions = 0;

  @override
  AuthState build() => AuthState();

  @override
  Future<String?> login(
    String username,
    String password, {
    int questionId = 0,
    String answer = '',
  }) async {
    submissions++;
    throw const HumanVerificationRequiredException();
  }
}
