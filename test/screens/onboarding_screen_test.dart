import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diary/screens/onboarding_screen.dart';
import 'package:diary/services/theme_service.dart';

class MockThemeService extends Mock implements ThemeService {}

void main() {
  testWidgets('Onboarding shows a Notice at Collection before name entry', (
    WidgetTester tester,
  ) async {
    final themeService = MockThemeService();
    when(() => themeService.themePalette).thenReturn('lilac');

    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(themeService: themeService, onCompleted: () {}),
      ),
    );

    expect(find.text('NOTICE AT COLLECTION'), findsOneWidget);
    expect(find.textContaining('stores the name you enter'), findsOneWidget);
    expect(find.textContaining('Privacy Policy'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('NOTICE AT COLLECTION')).dy,
      lessThan(tester.getTopLeft(find.byType(TextField)).dy),
    );
  });
}
