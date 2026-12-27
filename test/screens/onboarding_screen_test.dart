import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diary/screens/info_screen.dart';
import 'package:diary/screens/onboarding_screen.dart';
import 'package:diary/services/theme_service.dart';

class MockThemeService extends Mock implements ThemeService {}

MockThemeService _mockThemeService() {
  final themeService = MockThemeService();
  when(() => themeService.themePalette).thenReturn('lilac');
  when(() => themeService.setAgeVerified(any())).thenAnswer((_) async {});
  when(() => themeService.setUserName(any())).thenAnswer((_) async {});
  when(() => themeService.setTimelineLayout(any())).thenAnswer((_) async {});
  when(
    () => themeService.setOnboardingCompleted(any()),
  ).thenAnswer((_) async {});
  return themeService;
}

Future<void> _passAgeGate(WidgetTester tester, {String age = '30'}) async {
  await tester.enterText(find.byType(TextField), age);
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Onboarding asks for age before collecting any name', (
    WidgetTester tester,
  ) async {
    final themeService = _mockThemeService();

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );

    expect(find.text('How old are you?'), findsOneWidget);
    expect(find.text('NOTICE AT COLLECTION'), findsNothing);
    expect(find.text('Get Started'), findsNothing);

    await _passAgeGate(tester);

    verify(() => themeService.setAgeVerified(true)).called(1);
    expect(find.text('NOTICE AT COLLECTION'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
  });

  testWidgets('Onboarding blocks ages under 13 without showing PII fields', (
    WidgetTester tester,
  ) async {
    final themeService = _mockThemeService();

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );

    await _passAgeGate(tester, age: '12');

    expect(
      find.text('Diary is intended for users 13 and older.'),
      findsOneWidget,
    );
    expect(find.text('NOTICE AT COLLECTION'), findsNothing);
    expect(find.text('Get Started'), findsNothing);
    verifyNever(() => themeService.setAgeVerified(any()));
  });

  testWidgets('Onboarding rejects an empty or invalid age', (
    WidgetTester tester,
  ) async {
    final themeService = _mockThemeService();

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Enter your age to continue.'), findsOneWidget);
    expect(find.text('NOTICE AT COLLECTION'), findsNothing);
    verifyNever(() => themeService.setAgeVerified(any()));
  });

  testWidgets('Onboarding shows a Notice at Collection before name entry', (
    WidgetTester tester,
  ) async {
    final themeService = _mockThemeService();

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );
    await _passAgeGate(tester);

    expect(find.text('NOTICE AT COLLECTION'), findsOneWidget);
    expect(find.textContaining('stores the name you enter'), findsOneWidget);
    expect(find.textContaining('7, 30, or 90 days'), findsOneWidget);
    expect(
      find.textContaining('do not sell or share your personal information'),
      findsOneWidget,
    );
    expect(
      find.textContaining('profile name, email address, and profile photo'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Your display name stays on this device'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Location search text and dictation audio are not kept by the developer',
      ),
      findsOneWidget,
    );
    expect(find.text('View Privacy Policy'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('NOTICE AT COLLECTION')).dy,
      lessThan(tester.getTopLeft(find.byType(TextField)).dy),
    );
  });

  testWidgets('Onboarding Notice opens the full Privacy Policy', (
    WidgetTester tester,
  ) async {
    final themeService = _mockThemeService();

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );
    await _passAgeGate(tester);

    await tester.tap(find.text('View Privacy Policy'));
    await tester.pumpAndSettle();

    expect(find.byType(InfoScreen), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Privacy Policy & Notice at Collection'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
  });
}
