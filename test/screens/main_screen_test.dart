import 'dart:async';
import 'package:diary/data/in_memory_diary_entry_store.dart';
import 'package:diary/data/sqlite_diary_entry_store.dart';
import 'package:diary/main.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/calendar_screen.dart';
import 'package:diary/screens/entry_detail_screen.dart';
import 'package:diary/screens/info_screen.dart';
import 'package:diary/screens/media_screen.dart';
import 'package:diary/screens/recordings_screen.dart';
import 'package:diary/screens/settings_screen.dart';
import 'package:diary/screens/speak_screen.dart';
import 'package:diary/screens/timeline_screen.dart';
import 'package:diary/services/auth_service.dart';
import 'package:diary/services/security_service.dart';
import 'package:diary/services/theme_service.dart';
import 'package:diary/widgets/privacy_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

class MockGoogleSignInAccount extends Mock implements GoogleSignInAccount {}

class MockSecurityService extends Mock implements SecurityService {}

class MockThemeService extends Mock implements ThemeService {}

class _FallbackSqliteEntryStore extends SqliteDiaryEntryStore {
  @override
  bool get usingPlaintextFallback => true;

  @override
  Future<List<DiaryEntry>> loadEntries() async => [];

  @override
  Future<void> deleteEntriesDeletedBefore(DateTime cutoff) async {}

  @override
  Future<void> close() async {}
}

void main() {
  late MockGoogleSignIn mockGoogleSignIn;
  late MockSecurityService mockSecurityService;
  late MockThemeService mockThemeService;
  late AuthService authService;
  late StreamController<GoogleSignInAuthenticationEvent>
  authenticationEventsController;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockGoogleSignIn = MockGoogleSignIn();
    mockSecurityService = MockSecurityService();
    mockThemeService = MockThemeService();
    authenticationEventsController =
        StreamController<GoogleSignInAuthenticationEvent>.broadcast();

    when(
      () => mockGoogleSignIn.authenticationEvents,
    ).thenAnswer((_) => authenticationEventsController.stream);
    when(
      () => mockGoogleSignIn.initialize(
        clientId: any(named: 'clientId'),
        serverClientId: any(named: 'serverClientId'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => mockGoogleSignIn.attemptLightweightAuthentication(),
    ).thenAnswer((_) async => null);

    authService = AuthService(googleSignIn: mockGoogleSignIn);

    when(
      () => mockSecurityService.isBiometricLockEnabled,
    ).thenAnswer((_) async => false);
    when(
      () => mockSecurityService.authenticate(),
    ).thenAnswer((_) async => true);

    when(() => mockThemeService.themeMode).thenReturn(ThemeMode.system);
    when(() => mockThemeService.themePalette).thenReturn('lilac');
    when(() => mockThemeService.timelineLayout).thenReturn('playful');
    when(() => mockThemeService.userName).thenReturn('User');
    when(() => mockThemeService.addListener(any())).thenReturn(null);
    when(() => mockThemeService.removeListener(any())).thenReturn(null);
  });

  tearDown(() {
    authenticationEventsController.close();
  });

  final testEntries = [
    DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24, 10, 0),
      title: 'Starting a new project',
      content: 'Today I started the Diary app project.',
      mood: '🚀',
      location: 'Home Office',
    ),
    DiaryEntry(
      id: '2',
      date: DateTime(2026, 4, 24, 14, 0),
      title: 'Coffee Break',
      content: 'Had a wonderful cup of coffee.',
      mood: '☕',
      location: 'Local Cafe',
    ),
  ];

  Widget createApp() {
    return DiaryApp(
      entryStore: InMemoryDiaryEntryStore(testEntries),
      authService: authService,
      securityService: mockSecurityService,
      themeService: mockThemeService,
    );
  }

  Future<void> scrollDrawerTo(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      100,
      scrollable: find.descendant(
        of: find.byType(NavigationDrawer),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('drawer navigates to Media and back to Written', (tester) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Media').last);
    await tester.pumpAndSettle();

    expect(find.byType(MediaScreen), findsOneWidget);
    expect(find.text('No media yet'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.text('Diary'), findsOneWidget);
  });

  testWidgets('recordings and written entries stay in their own tabs', (
    tester,
  ) async {
    await tester.pumpWidget(
      DiaryApp(
        entryStore: InMemoryDiaryEntryStore([
          ...testEntries,
          DiaryEntry(
            id: 'spoken',
            date: DateTime(2026, 4, 25, 9),
            title: 'El mercado',
            content: '',
            mood: '🎙️',
            recordings: const [VoiceRecording(path: 'gone.m4a', seconds: 65)],
          ),
        ]),
        authService: authService,
        securityService: mockSecurityService,
        themeService: mockThemeService,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SpeakScreen), findsOneWidget);
    expect(find.text('El mercado'), findsOneWidget);

    await tester.tap(find.text('🎧'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordingsScreen), findsOneWidget);
    expect(find.text('El mercado'), findsOneWidget);
    expect(find.text('Coffee Break'), findsNothing);

    await tester.tap(find.text('📖'));
    await tester.pumpAndSettle();
    expect(find.byType(TimelineScreen), findsOneWidget);
    expect(find.text('El mercado'), findsNothing);
    expect(find.text('Coffee Break'), findsOneWidget);

    // Search covers both, and opens a recording to listen, not to edit.
    await tester.tap(find.text('🎧'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search entries'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'mercado');
    await tester.pumpAndSettle();
    await tester.tap(find.text('El mercado'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryDetailScreen), findsOneWidget);
  });

  testWidgets('drawer navigates to Help and About screens', (tester) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await scrollDrawerTo(tester, 'Help');
    await tester.tap(find.text('Help').last);
    await tester.pumpAndSettle();

    expect(find.byType(InfoScreen), findsOneWidget);
    expect(find.text('Help'), findsOneWidget);
    expect(find.text('Writing entries'), findsOneWidget);

    // Help and About return to Settings, not Speak (see main.dart).
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    // Back out of Settings to Speak so the drawer is reachable again.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(SpeakScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await scrollDrawerTo(tester, 'About');
    await tester.tap(find.text('About').last);
    await tester.pumpAndSettle();

    expect(find.byType(InfoScreen), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Privacy Declaration'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('menu button opens the main drawer', (tester) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    expect(find.text('Diary App'), findsOneWidget);
    expect(find.text('Speak'), findsWidgets);
    expect(find.text('Recordings'), findsWidgets);
    expect(find.text('Written'), findsWidgets);
    expect(find.text('Calendar'), findsWidgets);
    expect(find.text('Analytics'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
  });

  testWidgets('drawer destinations navigate to existing screens', (
    tester,
  ) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calendar').last);
    await tester.pumpAndSettle();

    expect(find.text('Calendar'), findsWidgets);
    expect(find.byType(CalendarScreen), findsOneWidget);

    // Tap back arrow to return to Written, then navigate to Analytics via drawer
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analytics').last);
    await tester.pumpAndSettle();

    expect(find.text('Analytics'), findsWidgets);
    expect(find.text('Total Entries'), findsOneWidget);
  });

  testWidgets(
    'pause during biometric auth does not re-lock or re-prompt on resume',
    (tester) async {
      when(
        () => mockSecurityService.isBiometricLockEnabled,
      ).thenAnswer((_) async => true);

      final authCompleter = Completer<bool>();
      when(
        () => mockSecurityService.authenticate(),
      ).thenAnswer((_) => authCompleter.future);

      await tester.pumpWidget(createApp());
      await tester.pump();

      expect(find.text('Diary is Locked'), findsOneWidget);

      // Simulate the OS biometric prompt backgrounding the app, then resuming
      // once the user has authenticated. Before the pause guard, the resumed
      // state would observe _isAuthenticated=false and call authenticate() a
      // second time.
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      authCompleter.complete(true);
      await tester.pumpAndSettle();

      expect(find.text('Diary is Locked'), findsNothing);
      verify(() => mockSecurityService.authenticate()).called(1);
    },
  );

  testWidgets('system back returns to the tab, then to Speak', (
    tester,
  ) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    // Navigate to Calendar
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Calendar').last);
    await tester.pumpAndSettle();
    expect(find.text('Calendar'), findsWidgets);

    // Simulate system back button
    final dynamic widgetsBinding = tester.binding;
    await widgetsBinding.handlePopRoute();
    await tester.pumpAndSettle();

    // Verify back on Written
    expect(find.text('Diary'), findsOneWidget);

    await widgetsBinding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SpeakScreen), findsOneWidget);
  });

  testWidgets('tapping the back arrow on Settings returns to Speak', (
    tester,
  ) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    // Navigate to Settings
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);

    // Tap back arrow
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // Verify back on Speak
    expect(find.byType(SpeakScreen), findsOneWidget);
  });

  testWidgets('shows a privacy cover while inactive when the lock is on', (
    tester,
  ) async {
    when(
      () => mockSecurityService.isBiometricLockEnabled,
    ).thenAnswer((_) async => true);
    when(
      () => mockSecurityService.authenticate(),
    ).thenAnswer((_) async => true);

    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyCover), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byType(PrivacyCover), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyCover), findsNothing);
  });

  testWidgets('does not show a privacy cover when the lock is off', (
    tester,
  ) async {
    await tester.pumpWidget(createApp());
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.byType(PrivacyCover), findsNothing);
  });

  testWidgets('warns at launch when the database fell back to plaintext', (
    tester,
  ) async {
    await tester.pumpWidget(
      DiaryApp(
        entryStore: _FallbackSqliteEntryStore(),
        authService: authService,
        securityService: mockSecurityService,
        themeService: mockThemeService,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Encryption is not active'), findsOneWidget);
    expect(
      find.textContaining('stored unencrypted for this session'),
      findsOneWidget,
    );

    await tester.tap(find.text('View Privacy Policy'));
    await tester.pumpAndSettle();

    expect(find.byType(InfoScreen), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
  });
}
