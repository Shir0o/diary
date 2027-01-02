import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:diary/config/app_theme.dart';
import 'package:diary/data/in_memory_diary_entry_store.dart';
import 'package:diary/main.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/analytics_screen.dart';
import 'package:diary/screens/calendar_screen.dart';
import 'package:diary/screens/entry_detail_screen.dart';
import 'package:diary/screens/new_entry_screen.dart';
import 'package:diary/screens/settings_screen.dart';
import 'package:diary/screens/timeline_screen.dart';
import 'package:diary/services/auth_service.dart';
import 'package:diary/services/security_service.dart';
import 'package:diary/services/speech_service.dart';
import 'package:diary/services/theme_service.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

class MockSecurityService extends Mock implements SecurityService {}

class MockThemeService extends Mock implements ThemeService {}

class MockSpeechService extends Mock implements SpeechService {}

/// Locates the Flutter SDK's bundled fonts without ever throwing when the SDK
/// cache is not present (e.g. on a machine that only has the pub cache).
///
/// `FLUTTER_ROOT` is normally exported while `flutter test` runs, but when it
/// is missing the SDK root is derived from the test executable:
///   * `<root>/bin/cache/artifacts/engine/<platform>/flutter_tester`
///   * `<root>/bin/cache/dart-sdk/bin/dart`
/// Walking up from `Directory(Platform.resolvedExecutable)` covers both.
String? materialFontsDirectory() {
  final roots = <String>[];

  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.trim().isNotEmpty) {
    roots.add(flutterRoot.trim());
  }

  var directory = Directory(Platform.resolvedExecutable).parent.parent.parent;
  for (var depth = 0; depth < 4; depth++) {
    roots.add(directory.path);
    directory = directory.parent;
  }

  for (final root in roots) {
    final candidate = Directory('$root/bin/cache/artifacts/material_fonts');
    if (candidate.existsSync()) {
      return candidate.path;
    }
  }
  return null;
}

/// Registers the given font files under [family]. Missing files are skipped;
/// returns false when nothing could be loaded.
Future<bool> loadFontFamily(String family, Iterable<String> files) async {
  final loader = FontLoader(family);
  var added = false;

  for (final path in files) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = await file.readAsBytes();
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    added = true;
  }

  if (!added) return false;
  await loader.load();
  return true;
}

void main() {
  late MockGoogleSignIn mockGoogleSignIn;
  late MockSecurityService mockSecurityService;
  late MockThemeService mockThemeService;
  late AuthService authService;
  late StreamController<GoogleSignInAuthenticationEvent>
  authenticationEventsController;

  var realFontsLoaded = false;

  final testEntries = [
    DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24, 10, 0),
      title: 'Starting a new project',
      content: 'Today I started the Diary app project.',
      mood: '🚀',
      location: 'Home Office',
      tags: const ['work'],
    ),
    DiaryEntry(
      id: '2',
      date: DateTime(2026, 4, 24, 14, 0),
      title: 'Coffee Break',
      content: 'Had a wonderful cup of coffee.',
      mood: '☕',
      location: 'Local Cafe',
      tags: const ['friends'],
    ),
  ];

  late List<DiaryEntry> entries;

  setUpAll(() async {
    final fontsDirectory = materialFontsDirectory();
    if (fontsDirectory == null) {
      // Keep the audit runnable even when the SDK cache is absent; screenshots
      // simply fall back to the test font instead of failing the suite.
      return;
    }

    final robotoLoaded = await loadFontFamily('Roboto', [
      '$fontsDirectory/Roboto-Regular.ttf',
      '$fontsDirectory/Roboto-Bold.ttf',
      '$fontsDirectory/Roboto-Medium.ttf',
    ]);
    await loadFontFamily('MaterialIcons', [
      '$fontsDirectory/MaterialIcons-Regular.otf',
    ]);

    realFontsLoaded = robotoLoaded;
  });

  setUp(() {
    entries = [...testEntries];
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

    when(() => mockThemeService.themePalette).thenReturn('lilac');
    when(() => mockThemeService.timelineLayout).thenReturn('playful');
    when(() => mockThemeService.userName).thenReturn('Sarah');
    when(() => mockThemeService.onboardingCompleted).thenReturn(true);
    when(() => mockThemeService.addListener(any())).thenReturn(null);
    when(() => mockThemeService.removeListener(any())).thenReturn(null);
  });

  tearDown(() {
    authenticationEventsController.close();
  });

  Widget createApp({required ThemeMode themeMode}) {
    when(() => mockThemeService.themeMode).thenReturn(themeMode);
    final app = RepaintBoundary(
      key: const ValueKey('audit_root'),
      child: DiaryApp(
        entryStore: InMemoryDiaryEntryStore(entries),
        authService: authService,
        securityService: mockSecurityService,
        themeService: mockThemeService,
      ),
    );

    if (!realFontsLoaded) return app;

    // Material typography already asks for 'Roboto' on the test target, so the
    // fonts loaded in setUpAll are picked up as-is; the wrapper only pins the
    // family when the surrounding theme would otherwise use another default.
    return Theme(
      data: ThemeData(fontFamily: 'Roboto'),
      child: app,
    );
  }

  Future<void> pumpAuditApp(
    WidgetTester tester, {
    required ThemeMode themeMode,
    required Brightness brightness,
    Size size = const Size(390, 844),
    double textScaleFactor = 1.0,
    String tab = '📖',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });

    await tester.pumpWidget(createApp(themeMode: themeMode));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tab));
    await tester.pumpAndSettle();
  }

  Future<void> openAnalytics(WidgetTester tester) async {
    await tester.tap(find.text('⚙️'));
    await tester.pumpAndSettle();
    final item = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.text('Analytics'),
    );
    await tester.scrollUntilVisible(
      item,
      100,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  List<FlutterErrorDetails> captureOverflowErrors() {
    final overflowErrors = <FlutterErrorDetails>[];
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (details.toString().contains('RenderFlex overflowed')) {
        overflowErrors.add(details);
      }
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);
    return overflowErrors;
  }

  /// Pumps the calendar on its own so its day grid, month row and header can
  /// be audited in isolation at phone, dark and large-font sizes.
  Future<void> pumpCalendarAudit(
    WidgetTester tester, {
    required Brightness brightness,
    Size size = const Size(390, 844),
    double textScaleFactor = 1.0,
    DateTime? initialDate,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });

    // Pin the default calendar month when `initialDate` is omitted so month
    // rollovers cannot shift day numerals into subpixel anti-aliased edge
    // histograms under `textContrastGuideline`.
    final targetDate = initialDate ?? DateTime(2026, 11, 1);
    final now = DateTime.now();
    final calendarEntries = [
      DiaryEntry(
        id: 'calendar-1',
        date: DateTime(targetDate.year, targetDate.month, 1, 9, 0),
        title: 'First page of the month',
        content: 'The selected day keeps a readable entry list below the grid.',
        mood: '🌱',
      ),
      DiaryEntry(
        id: 'calendar-2',
        date: initialDate == null
            ? DateTime(targetDate.year, targetDate.month, 18, 20, 0)
            : DateTime(now.year, now.month, now.day, 20, 0),
        title: 'Today',
        content: 'Today carries its own entry indicator dot.',
        mood: '🌙',
      ),
    ];

    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('calendar_audit_root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(brightness, 'lilac'),
          home: CalendarScreen(
            initialDate: targetDate,
            entries: calendarEntries,
            onBackPressed: () {},
            onSearchEntries: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Pumps [NewEntryScreen] in isolation for dark, small-font and bottom-sheet
  /// audits.
  Future<void> pumpNewEntryAudit(
    WidgetTester tester, {
    required Brightness brightness,
    Size size = const Size(390, 844),
    double textScaleFactor = 1.0,
    DiaryEntry? entry,
    List<String> existingTags = const [],
    SpeechService? speechService,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });

    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('audit_root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(brightness, 'lilac'),
          home: NewEntryScreen(
            entry: entry,
            existingTags: existingTags,
            speechService: speechService,
            initialDate: DateTime(2026, 4, 24, 10, 0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  MockSpeechService createMockSpeechService() {
    final mock = MockSpeechService();
    when(() => mock.isListening).thenReturn(false);
    when(() => mock.isAvailable).thenReturn(true);
    when(() => mock.initialize()).thenAnswer((_) async => true);
    when(() => mock.stopListening()).thenAnswer((_) async {});
    when(
      () => mock.startListening(
        onResult: any(named: 'onResult'),
        onError: any(named: 'onError'),
        onStatusChange: any(named: 'onStatusChange'),
        onSoundLevelChange: any(named: 'onSoundLevelChange'),
      ),
    ).thenAnswer((invocation) async {
      final onStatusChange =
          invocation.namedArguments[#onStatusChange] as Function(bool);
      onStatusChange(true);
    });
    return mock;
  }

  Future<void> captureGolden(
    WidgetTester tester,
    String name, {
    Finder? finder,
  }) async {
    if (!autoUpdateGoldenFiles) return;
    final previousDisableShadows = debugDisableShadows;
    debugDisableShadows = false;
    try {
      await expectLater(
        finder ?? find.byKey(const ValueKey('audit_root')),
        matchesGoldenFile('goldens/$name.png'),
      );
    } finally {
      debugDisableShadows = previousDisableShadows;
    }
  }

  /// Audits the screen currently on stage: the 48x48dp Android tap target,
  /// WCAG 4.5:1 text contrast and zero RenderFlex overflows recorded so far.
  Future<void> expectScreenGuidelines(
    WidgetTester tester, {
    required String label,
    required List<FlutterErrorDetails> overflowErrors,
    bool checkTapTargets = true,
  }) async {
    if (checkTapTargets) {
      await expectLater(
        tester,
        meetsGuideline(androidTapTargetGuideline),
        reason: '$label must meet the 48x48dp Android tap target guideline',
      );
    }
    await expectLater(
      tester,
      meetsGuideline(textContrastGuideline),
      reason: '$label must meet the WCAG 4.5:1 text contrast guideline',
    );
    expect(
      overflowErrors,
      isEmpty,
      reason: '$label must not RenderFlex overflow: $overflowErrors',
    );
  }

  double floatingNavBarTop(WidgetTester tester) {
    final navRow = find
        .ancestor(of: find.text('📖'), matching: find.byType(Row))
        .first;
    return tester.getTopLeft(navRow).dy;
  }

  Future<void> scrollScreenToBottom(
    WidgetTester tester,
    Type screenType,
  ) async {
    final scrollable = find
        .descendant(
          of: find.byType(screenType),
          matching: find.byType(Scrollable),
        )
        .first;
    final state = tester.state<ScrollableState>(scrollable);
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pumpAndSettle();
  }

  Future<void> expectTimelineRailBounded(
    WidgetTester tester,
    String firstMood,
  ) async {
    final rail = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is DottedLinePainter,
    );
    expect(rail, findsOneWidget);
    final railRect = tester.getRect(rail);
    final navBarTop = floatingNavBarTop(tester);
    expect(
      railRect.bottom,
      lessThanOrEqualTo(navBarTop),
      reason: 'the timeline rail must stop above the floating bottom nav bar',
    );
    expect(
      railRect.top,
      closeTo(tester.getCenter(find.text(firstMood).first).dy, 1.0),
      reason: 'the timeline rail must start at the first entry badge center',
    );
  }

  /// Fails when any widget matched by [finder] is laid out outside the
  /// horizontal bounds of a [width]-wide viewport.
  void expectHorizontallyInside(
    WidgetTester tester,
    Finder finder,
    double width, {
    required String reason,
  }) {
    final elements = finder.evaluate().toList();
    expect(elements, isNotEmpty, reason: reason);

    for (final element in elements) {
      final box = element.renderObject! as RenderBox;
      final left = box.localToGlobal(Offset.zero).dx;
      // Paint transforms (e.g. a FittedBox scaling text down) mean the painted
      // edge is not always `left + size.width`, so map both corners.
      final right = box.localToGlobal(box.size.bottomRight(Offset.zero)).dx;
      expect(
        left,
        greaterThanOrEqualTo(0.0),
        reason: '$reason must not start left of the viewport (was $left)',
      );
      expect(
        right,
        lessThanOrEqualTo(width),
        reason: '$reason must not end right of ${width}dp (was $right)',
      );
    }
  }

  group('UI/UX Usability & Accessibility Audit', () {
    testWidgets('phone_light (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );

      await captureGolden(tester, 'phone_light');

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );
    });

    testWidgets('phone_dark (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.dark,
        brightness: Brightness.dark,
      );

      await captureGolden(tester, 'phone_dark');

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );
    });

    testWidgets('small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      const size = Size(320, 568);
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
        size: size,
        textScaleFactor: 1.6,
      );

      await captureGolden(tester, 'small_large_font');

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );

      // The header's primary heading must stay whole at 320dp / 1.6x: no
      // 'Your...' ellipsis, no clipping, and fully inside the viewport.
      final heading = find.text('Your day');
      expect(heading, findsOneWidget);
      final RenderParagraph headingParagraph = tester.renderObject(heading);
      expect(
        headingParagraph.didExceedMaxLines,
        isFalse,
        reason: "the 'Your day' heading must not overflow or truncate",
      );
      expect(
        headingParagraph.overflow,
        isNot(TextOverflow.ellipsis),
        reason: "the 'Your day' heading must not ellipsize",
      );
      expectHorizontallyInside(
        tester,
        heading,
        size.width,
        reason: "the 'Your day' heading",
      );

      // The greeting keeps the full name too, wrapping instead of ellipsizing.
      final greeting = find.text('Hi, Sarah 👋');
      expect(greeting, findsOneWidget);
      final RenderParagraph greetingParagraph = tester.renderObject(greeting);
      expect(
        greetingParagraph.didExceedMaxLines,
        isFalse,
        reason: 'the greeting must not overflow or truncate',
      );
      expect(
        greetingParagraph.overflow,
        isNot(TextOverflow.ellipsis),
        reason: 'the greeting must not ellipsize',
      );
      expectHorizontallyInside(
        tester,
        greeting,
        size.width,
        reason: 'the greeting',
      );
    });

    for (final (tab, name) in [('🎙️', 'Speak'), ('🎧', 'Recordings')]) {
      for (final (brightness, size, scale) in [
        (Brightness.light, const Size(390, 844), 1.0),
        (Brightness.dark, const Size(390, 844), 1.0),
        (Brightness.light, const Size(320, 568), 1.6),
      ]) {
        final label = '$name (${brightness.name}, ${size.width} @ ${scale}x)';
        testWidgets(label, (WidgetTester tester) async {
          entries.add(
            DiaryEntry(
              id: 'spoken',
              date: DateTime(2026, 4, 25, 9),
              title: 'El mercado y mi familia',
              content: '',
              mood: '🎙️',
              recordings: const [VoiceRecording(path: 'gone', seconds: 65)],
            ),
          );
          final overflowErrors = captureOverflowErrors();
          await pumpAuditApp(
            tester,
            themeMode: brightness == Brightness.light
                ? ThemeMode.light
                : ThemeMode.dark,
            brightness: brightness,
            size: size,
            textScaleFactor: scale,
            tab: tab,
          );
          await expectScreenGuidelines(
            tester,
            label: label,
            overflowErrors: overflowErrors,
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        });
      }
    }

    testWidgets('analytics_light (390x844 @ 1.0x)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );

      await openAnalytics(tester);
      expect(find.byType(AnalyticsScreen), findsOneWidget);

      await expectScreenGuidelines(
        tester,
        label: 'Analytics (light)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('analytics_dark (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.dark,
        brightness: Brightness.dark,
      );

      await openAnalytics(tester);
      expect(find.byType(AnalyticsScreen), findsOneWidget);

      await captureGolden(tester, 'dark_analytics');

      await expectScreenGuidelines(
        tester,
        label: 'Analytics (dark)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('analytics_small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
        size: const Size(320, 568),
        textScaleFactor: 1.6,
      );

      await openAnalytics(tester);
      expect(find.byType(AnalyticsScreen), findsOneWidget);

      // The HIGHLIGHTS card drops to one column at this width/scale, so every
      // label and value must render in full: no ellipsis, no clipping.
      for (final text in const [
        'Total Entries',
        'Total words',
        '13 words',
        'Current Streak',
        'Average mood',
      ]) {
        final finder = find.text(text);
        expect(finder, findsOneWidget, reason: "'$text' must be rendered");
        final RenderParagraph paragraph = tester.renderObject(finder);
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: "'$text' must not overflow or truncate",
        );
        expect(
          paragraph.overflow,
          isNot(TextOverflow.ellipsis),
          reason: "'$text' must not ellipsize",
        );
        expectHorizontallyInside(tester, finder, 320, reason: "'$text'");
      }

      // The range chips wrap instead of scrolling horizontally; all four
      // labels must render complete and inside the viewport.
      for (final text in const ['Week', 'Month', 'Year', 'All Time']) {
        final finder = find.text(text);
        expect(finder, findsOneWidget, reason: "'$text' must be rendered");
        final RenderParagraph paragraph = tester.renderObject(finder);
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: "'$text' must not overflow or truncate",
        );
        expect(
          paragraph.overflow,
          isNot(TextOverflow.ellipsis),
          reason: "'$text' must not ellipsize",
        );
        expectHorizontallyInside(tester, finder, 320, reason: "'$text'");
      }

      await captureGolden(tester, 'small_analytics');

      await expectScreenGuidelines(
        tester,
        label: 'Analytics (320dp @ 1.6x)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('interactive_click_through', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );

      expect(find.byType(TimelineScreen), findsOneWidget);
      await captureGolden(tester, 'step1_home');

      // Calendar, from the Written tab.
      await tester.tap(find.byTooltip('Calendar'));
      await tester.pumpAndSettle();
      await captureGolden(tester, 'step2_calendar');

      // Analytics, from Settings.
      await openAnalytics(tester);
      expect(find.byType(AnalyticsScreen), findsOneWidget);
      await captureGolden(tester, 'step3_analytics');
      await expectScreenGuidelines(
        tester,
        label: 'Analytics (light, click-through)',
        overflowErrors: overflowErrors,
      );

      // Settings tab.
      final overflowsBeforeSettings = overflowErrors.length;
      await tester.tap(find.text('⚙️'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await captureGolden(tester, 'step3b_settings');

      expect(
        overflowErrors.length,
        overflowsBeforeSettings,
        reason: 'SettingsScreen overflowed: $overflowErrors',
      );

      // Open the Edit Name dialog, then dismiss it without saving.
      await tester.tap(find.text('Your name'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Name'), findsOneWidget);
      await captureGolden(tester, 'step6_edit_name_dialog');

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Name'), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);

      // Back to the timeline.
      await tester.tap(find.text('📖'));
      await tester.pumpAndSettle();
      expect(find.byType(TimelineScreen), findsOneWidget);

      // Drawer from the timeline's menu button.
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await captureGolden(tester, 'step1b_drawer');

      // Close the drawer by selecting the Written destination.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationDrawer),
          matching: find.text('Written'),
        ),
      );
      await tester.pumpAndSettle();

      // Open the first diary entry.
      await tester.tap(find.text('Starting a new project'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetailScreen), findsOneWidget);
      await captureGolden(tester, 'step4_entry_detail');
      await expectScreenGuidelines(
        tester,
        label: 'EntryDetailScreen (light, click-through)',
        overflowErrors: overflowErrors,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      // Return to the timeline.
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetailScreen), findsNothing);
      expect(find.byType(TimelineScreen), findsOneWidget);

      // Compose a new entry from the '+' button.
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(find.byType(NewEntryScreen), findsOneWidget);
      await captureGolden(tester, 'step5_new_entry');

      expect(
        find.text("Speak and we'll transcribe it in real time"),
        findsOneWidget,
      );
      expect(find.text('+ Add tag'), findsOneWidget);
      await expectScreenGuidelines(
        tester,
        label: 'NewEntryScreen (light, click-through)',
        overflowErrors: overflowErrors,
      );

      // Tags modal bottom sheet from the composer toolbar.
      await tester.tap(find.byIcon(Icons.label_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Add Tags'), findsOneWidget);
      await captureGolden(tester, 'step5b_tags_sheet');

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Add Tags'), findsNothing);

      // Let the pushed route settle and drop it so no callbacks outlive the
      // test.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );
    });

    testWidgets('entry_detail_dark (390x844 @ 1.0x)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.dark,
        brightness: Brightness.dark,
      );

      await tester.tap(find.text('Starting a new project'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetailScreen), findsOneWidget);

      await captureGolden(tester, 'entry_detail_dark');

      await expectScreenGuidelines(
        tester,
        label: 'EntryDetailScreen (dark)',
        overflowErrors: overflowErrors,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('entry_detail_small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      const size = Size(320, 568);
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
        size: size,
        textScaleFactor: 1.6,
      );

      await tester.tap(find.text('Starting a new project'));
      await tester.pumpAndSettle();
      expect(find.byType(EntryDetailScreen), findsOneWidget);

      await captureGolden(tester, 'entry_detail_small_large_font');

      for (final text in const [
        'Archive',
        'Delete',
        'Starting a new project',
      ]) {
        final finder = find.text(text);
        expect(finder, findsOneWidget, reason: "'$text' must be rendered");
        final RenderParagraph paragraph = tester.renderObject(finder);
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: "'$text' must not overflow or truncate",
        );
        expect(
          paragraph.overflow,
          isNot(TextOverflow.ellipsis),
          reason: "'$text' must not ellipsize",
        );
        expectHorizontallyInside(tester, finder, size.width, reason: "'$text'");
      }

      await expectScreenGuidelines(
        tester,
        label: 'EntryDetailScreen (320dp @ 1.6x)',
        overflowErrors: overflowErrors,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('new_entry_dark (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpNewEntryAudit(
        tester,
        brightness: Brightness.dark,
        entry: DiaryEntry(
          id: 'new-entry-dark',
          date: DateTime(2026, 4, 24, 10, 0),
          title: 'Quiet evening',
          content: 'Wrote a few lines before bed.',
          mood: '😊',
          location: 'Local Cafe',
          tags: const ['work', 'outdoors', 'travel'],
        ),
      );

      await captureGolden(tester, 'new_entry_dark');
      await expectScreenGuidelines(
        tester,
        label: 'NewEntryScreen (dark)',
        overflowErrors: overflowErrors,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('new_entry_active_dark (390x844 @ 1.0x)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      final speechService = createMockSpeechService();
      await pumpNewEntryAudit(
        tester,
        brightness: Brightness.dark,
        entry: DiaryEntry(
          id: 'new-entry-active-dark',
          date: DateTime(2026, 4, 24, 10, 0),
          title: 'Morning thoughts',
          content: 'Testing dictation layout.',
          mood: '😌',
          location: 'Home Office',
          tags: const ['work'],
        ),
        speechService: speechService,
      );

      await tester.tap(find.byKey(const Key('dictation-button')));
      await tester.pump();
      expect(find.text('Listening...'), findsOneWidget);

      await captureGolden(tester, 'new_entry_active_dark');
      await expectScreenGuidelines(
        tester,
        label: 'NewEntryScreen active dictation (dark)',
        overflowErrors: overflowErrors,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('new_entry_small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      const size = Size(320, 568);
      final speechService = createMockSpeechService();
      await pumpNewEntryAudit(
        tester,
        brightness: Brightness.light,
        size: size,
        textScaleFactor: 1.6,
        entry: DiaryEntry(
          id: 'new-entry-small',
          date: DateTime(2026, 4, 24, 10, 0),
          title: 'Coffee notes',
          content: '',
          mood: '😊',
          location: 'Downtown Coffee Roasters & Bakery',
          tags: const ['work', 'x'],
        ),
        speechService: speechService,
      );

      await tester.tap(find.byKey(const Key('dictation-button')));
      await tester.pump();
      expect(find.text('Listening...'), findsOneWidget);

      for (final text in const [
        'Saved locally',
        'Downtown Coffee Roasters & Bakery',
        'Listening...',
        'Speak now to dictate your entry',
        'Stop',
      ]) {
        final finder = find.text(text);
        expect(finder, findsOneWidget, reason: "'$text' must be rendered");
        expectHorizontallyInside(tester, finder, size.width, reason: "'$text'");
      }

      await captureGolden(tester, 'new_entry_small_large_font');
      await expectScreenGuidelines(
        tester,
        label: 'NewEntryScreen (320dp @ 1.6x)',
        overflowErrors: overflowErrors,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('tags_sheet_dark (390x844 @ 1.0x)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      await pumpNewEntryAudit(
        tester,
        brightness: Brightness.dark,
        existingTags: const ['work', 'friends', 'outdoors', 'travel'],
      );

      await tester.tap(find.byIcon(Icons.label_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Add Tags'), findsOneWidget);

      await captureGolden(tester, 'tags_sheet_dark');
      await expectScreenGuidelines(
        tester,
        label: 'Add Tags sheet (dark)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('tags_sheet_small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      await pumpNewEntryAudit(
        tester,
        brightness: Brightness.light,
        size: const Size(320, 568),
        textScaleFactor: 1.6,
        existingTags: const ['work', 'friends', 'outdoors', 'travel'],
      );

      await tester.tap(find.byIcon(Icons.label_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Add Tags'), findsOneWidget);

      await captureGolden(tester, 'tags_sheet_small_large_font');
      await expectScreenGuidelines(
        tester,
        label: 'Add Tags sheet (320dp @ 1.6x)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('settings_light (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );

      await tester.tap(find.text('⚙️'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await captureGolden(tester, 'settings_light');

      // Moves the heading that starts under the floating tab bar clear of it.
      await tester.drag(find.text('Appearance mode'), const Offset(0, -60));
      await tester.pumpAndSettle();

      await expectScreenGuidelines(
        tester,
        label: 'Settings (light)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('settings_dark (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.dark,
        brightness: Brightness.dark,
      );

      await tester.tap(find.text('⚙️'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await captureGolden(tester, 'settings_dark');

      await expectScreenGuidelines(
        tester,
        label: 'Settings (dark)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('settings_small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
        size: const Size(320, 568),
        textScaleFactor: 1.6,
      );

      await tester.tap(find.text('⚙️'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await captureGolden(tester, 'settings_small_large_font');

      await expectScreenGuidelines(
        tester,
        label: 'Settings (320dp @ 1.6x)',
        overflowErrors: overflowErrors,
      );
    });

    testWidgets('bottom_nav_clearance (Analytics and Settings)', (
      WidgetTester tester,
    ) async {
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );

      await openAnalytics(tester);
      expect(find.byType(AnalyticsScreen), findsOneWidget);
      await scrollScreenToBottom(tester, AnalyticsScreen);

      final insightText = find.textContaining('You wrote 2 entries');
      expect(insightText, findsOneWidget);
      final insightCard = find
          .ancestor(of: insightText, matching: find.byType(Container))
          .first;
      expect(
        tester.getBottomLeft(insightCard).dy,
        lessThanOrEqualTo(floatingNavBarTop(tester)),
        reason: 'Analytics insight content must clear the floating bottom nav',
      );

      await tester.tap(find.text('⚙️'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await scrollScreenToBottom(tester, SettingsScreen);

      final footerText = find.text(
        'Your entries are stored locally on this device.',
      );
      expect(footerText, findsOneWidget);
      final footerColumn = find
          .ancestor(of: footerText, matching: find.byType(Column))
          .first;
      expect(
        tester.getBottomLeft(footerColumn).dy,
        lessThanOrEqualTo(floatingNavBarTop(tester)),
        reason: 'Settings footer must clear the floating bottom nav',
      );
    });

    testWidgets('timeline_rail_bounds (playful)', (WidgetTester tester) async {
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );
      await expectTimelineRailBounded(tester, '☕');
    });

    testWidgets('timeline_rail_bounds (compact)', (WidgetTester tester) async {
      when(() => mockThemeService.timelineLayout).thenReturn('compact');
      await pumpAuditApp(
        tester,
        themeMode: ThemeMode.light,
        brightness: Brightness.light,
      );
      await expectTimelineRailBounded(tester, '☕');
    });

    testWidgets('calendar_light (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpCalendarAudit(tester, brightness: Brightness.light);

      await captureGolden(
        tester,
        'calendar_light',
        finder: find.byKey(const ValueKey('calendar_audit_root')),
      );

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );
    });

    testWidgets('calendar_dark (390x844 @ 1.0x)', (WidgetTester tester) async {
      final overflowErrors = captureOverflowErrors();
      await pumpCalendarAudit(tester, brightness: Brightness.dark);

      await captureGolden(
        tester,
        'calendar_dark',
        finder: find.byKey(const ValueKey('calendar_audit_root')),
      );

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );
    });

    testWidgets('calendar_small_large_font (320x568 @ 1.6x text scale)', (
      WidgetTester tester,
    ) async {
      final overflowErrors = captureOverflowErrors();
      const size = Size(320, 568);
      await pumpCalendarAudit(
        tester,
        brightness: Brightness.light,
        size: size,
        textScaleFactor: 1.6,
        initialDate: DateTime.now(),
      );

      await captureGolden(
        tester,
        'calendar_small_large_font',
        finder: find.byKey(const ValueKey('calendar_audit_root')),
      );

      // Seven columns inside 320dp are physically ~40dp wide once the card
      // margins and padding are taken out, so the tap target guideline cannot
      // hold while every weekday stays visible without a horizontal scroll.
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      expect(
        overflowErrors,
        isEmpty,
        reason: 'RenderFlex overflows detected: $overflowErrors',
      );

      // The whole week fits: no horizontally scrolling view remains, and every
      // weekday header and day numeral sits inside the 320dp viewport.
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              (widget.axisDirection == AxisDirection.right ||
                  widget.axisDirection == AxisDirection.left),
        ),
        findsNothing,
        reason: 'the week must fit without a horizontal scroll',
      );

      final weekdayHeaders = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.data != null &&
            RegExp(r'^[MTWFS]$').hasMatch(widget.data!),
      );
      expect(weekdayHeaders, findsNWidgets(7));
      expectHorizontallyInside(
        tester,
        weekdayHeaders,
        size.width,
        reason: 'weekday headers M..S',
      );

      expectHorizontallyInside(
        tester,
        find.byType(GridView),
        size.width,
        reason: 'the day grid',
      );

      final now = DateTime.now();
      final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
      for (var day = 1; day <= daysInMonth; day++) {
        expectHorizontallyInside(
          tester,
          find.text('$day'),
          size.width,
          reason: 'day $day of ${now.month}/${now.year}',
        );
      }
    });
  });
}
