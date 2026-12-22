import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diary/screens/info_screen.dart';
import 'package:diary/screens/onboarding_screen.dart';
import 'package:diary/services/theme_service.dart';

class MockThemeService extends Mock implements ThemeService {}

void main() {
  testWidgets('Onboarding shows a Notice at Collection before name entry', (
    WidgetTester tester,
  ) async {
    final themeService = MockThemeService();
    when(() => themeService.themePalette).thenReturn('lilac');

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );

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
    final themeService = MockThemeService();
    when(() => themeService.themePalette).thenReturn('lilac');

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );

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
