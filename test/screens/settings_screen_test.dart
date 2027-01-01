import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diary/screens/settings_screen.dart';
import 'package:diary/services/backup_codec.dart';
import 'package:diary/services/auth_service.dart';
import 'package:diary/services/data_rights_service.dart';
import 'package:diary/services/drive_service.dart';
import 'package:diary/services/security_service.dart';
import 'package:diary/services/theme_service.dart';
import 'package:diary/config/app_theme.dart';
import 'package:diary/helpers/age_gate.dart';
import 'package:diary/data/diary_entry_store.dart';
import 'package:diary/data/sqlite_diary_entry_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_drive.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

class MockGoogleSignInAccount extends Mock implements GoogleSignInAccount {}

class MockSecurityService extends Mock implements SecurityService {}

class MockThemeService extends Mock implements ThemeService {}

class MockDiaryEntryStore extends Mock implements DiaryEntryStore {}

class MockDataRightsService extends Mock implements DataRightsService {}

class MockDriveService extends Mock implements DriveService {}

class _FallbackStore extends SqliteDiaryEntryStore {
  @override
  bool get usingPlaintextFallback => true;
}

void main() {
  late NewBackupKey fallbackKey;
  setUpAll(() async {
    registerFallbackValue(ThemeMode.system);
    fallbackKey = await BackupCodec.createKey(
      'correct horse battery',
      params: const KdfParams(memoryKib: KdfParams.minMemoryKib, iterations: 1),
    );
    registerFallbackValue(fallbackKey.material);
  });

  late MockGoogleSignIn mockGoogleSignIn;
  late MockGoogleSignInAccount mockAccount;
  late MockSecurityService mockSecurityService;
  late MockThemeService mockThemeService;
  late MockDiaryEntryStore mockEntryStore;
  late MockDataRightsService mockDataRightsService;
  late AuthService authService;
  late StreamController<GoogleSignInAuthenticationEvent>
  authenticationEventsController;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    mockGoogleSignIn = MockGoogleSignIn();
    mockAccount = MockGoogleSignInAccount();
    mockSecurityService = MockSecurityService();
    mockThemeService = MockThemeService();
    mockEntryStore = MockDiaryEntryStore();
    mockDataRightsService = MockDataRightsService();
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

    authService = AuthService(googleSignIn: mockGoogleSignIn);

    when(() => mockAccount.email).thenReturn('bob@example.com');
    when(() => mockAccount.displayName).thenReturn('Bob');
    when(() => mockAccount.photoUrl).thenReturn('');

    when(
      () => mockSecurityService.isBiometricLockEnabled,
    ).thenAnswer((_) async => false);
    when(
      () => mockSecurityService.canAuthenticate(),
    ).thenAnswer((_) async => true);
    when(
      () => mockSecurityService.authenticate(),
    ).thenAnswer((_) async => true);
    when(
      () => mockSecurityService.setBiometricLockEnabled(any()),
    ).thenAnswer((_) async => {});

    when(() => mockThemeService.themeMode).thenReturn(ThemeMode.system);
    when(() => mockThemeService.ageVerified).thenReturn(false);
    when(() => mockThemeService.setAgeVerified(any())).thenAnswer((_) async {});
    when(() => mockThemeService.clearUserName()).thenAnswer((_) async {});
    when(() => mockThemeService.setThemeMode(any())).thenAnswer((_) async {});
    when(() => mockThemeService.addListener(any())).thenReturn(null);
    when(() => mockThemeService.removeListener(any())).thenReturn(null);
    when(() => mockEntryStore.close()).thenAnswer((_) async => {});
  });

  tearDown(() {
    authenticationEventsController.close();
  });

  Widget createWidgetUnderTest({
    ValueChanged<String>? onNavigateToScreen,
    ValueChanged<bool>? onLockChanged,
    DriveService? driveService,
  }) {
    return MaterialApp(
      home: SettingsScreen(
        onBackPressed: () {},
        authService: authService,
        securityService: mockSecurityService,
        themeService: mockThemeService,
        entryStore: mockEntryStore,
        dataRightsService: mockDataRightsService,
        driveService: driveService,
        onNavigateToScreen: onNavigateToScreen,
        onLockChanged: onLockChanged,
      ),
    );
  }

  testWidgets('SettingsScreen should display all required sections and items', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createWidgetUnderTest());

    // Top App Bar
    expect(find.text('Settings'), findsOneWidget);

    // Section Headers
    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('SECURITY & APPEARANCE'), findsOneWidget);
    expect(find.text('TRASH & ARCHIVE'), findsOneWidget);
    expect(find.text('CLOUD SYNC'), findsOneWidget);

    // Account Section
    expect(find.text('Sign in with Google'), findsOneWidget);

    // Trash & Archive Items
    expect(find.text('Auto-delete Trash'), findsOneWidget);
    expect(find.text('Retention Period'), findsOneWidget);

    // Cloud Sync Items
    expect(find.text('Auto-sync'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
  });

  testWidgets('SettingsScreen blocks under-13 Google sign-in', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.tap(find.text('Sign in with Google'));
    await tester.pumpAndSettle();

    expect(find.text('How old are you?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(
      find.text('Diary is intended for users 13 and older.'),
      findsOneWidget,
    );
    verifyNever(() => mockThemeService.setAgeVerified(any()));
    verifyNever(() => mockGoogleSignIn.authenticate());
  });

  testWidgets('SettingsScreen verifies 13+ before Google sign-in', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    when(() => mockThemeService.setAgeVerified(true)).thenAnswer((_) async {
      SharedPreferences.setMockInitialValues({ageVerifiedPreferenceKey: true});
    });
    when(
      () => mockGoogleSignIn.authenticate(),
    ).thenAnswer((_) async => mockAccount);

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.tap(find.text('Sign in with Google'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '13');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    verify(() => mockThemeService.setAgeVerified(true)).called(1);
    verify(() => mockGoogleSignIn.authenticate()).called(1);
  });

  testWidgets('SettingsScreen skips age dialog once age is verified', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    when(() => mockThemeService.ageVerified).thenReturn(true);
    SharedPreferences.setMockInitialValues({ageVerifiedPreferenceKey: true});
    when(
      () => mockGoogleSignIn.authenticate(),
    ).thenAnswer((_) async => mockAccount);

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.tap(find.text('Sign in with Google'));
    await tester.pumpAndSettle();

    expect(find.text('How old are you?'), findsNothing);
    verifyNever(() => mockThemeService.setAgeVerified(any()));
    verify(() => mockGoogleSignIn.authenticate()).called(1);
  });

  testWidgets('SettingsScreen shows user info when signed in', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    authService = AuthService(
      googleSignIn: mockGoogleSignIn,
      initialUser: mockAccount,
    );

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    expect(find.text('bob@example.com'), findsOneWidget);
    expect(find.text('Sign Out'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsNothing);
  });

  testWidgets('Toggling switches and dropdown should update state (UI check)', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    authService = AuthService(
      googleSignIn: mockGoogleSignIn,
      initialUser: mockAccount,
    );

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    final switches = find.byType(Switch);
    expect(switches, findsNWidgets(3));

    // Toggle biometric lock
    await tester.tap(switches.at(0));
    await tester.pump();

    // Toggle auto-delete trash
    expect(find.text('Retention Period'), findsOneWidget);
    await tester.tap(switches.at(1));
    await tester.pumpAndSettle();
    expect(find.text('Retention Period'), findsNothing);

    // Toggle auto-backup
    final switchesAfterHide = find.byType(Switch);
    await tester.tap(switchesAfterHide.at(2));
    await tester.pump();

    // Check for Theme dropdown
    expect(find.byType(DropdownButton<ThemeModeOption>), findsOneWidget);
    // Check for Retention Period dropdown is hidden now
    expect(find.byType(DropdownButton<int>), findsNothing);
  });

  testWidgets('Selecting an appearance mode updates the theme service', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButton<ThemeModeOption>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark').last);
    await tester.pumpAndSettle();

    verify(() => mockThemeService.setThemeMode(ThemeMode.dark)).called(1);
  });

  testWidgets('Sync now reports sync status and failure', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    authService = AuthService(
      googleSignIn: mockGoogleSignIn,
      initialUser: mockAccount,
    );

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();

    expect(find.text('Never'), findsOneWidget);

    // DriveService builds its own HTTP client, so an unstubbed mock account
    // fails authentication here; that exercises the sync failure path.
    await tester.tap(find.text('Sync now'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sync failed:'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Syncing…'), findsNothing);
  });

  testWidgets('Replace cloud backup asks before doing anything', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    authService = AuthService(
      googleSignIn: mockGoogleSignIn,
      initialUser: mockAccount,
    );

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();
    // No backup key on this device yet: no passphrase to change.
    expect(find.text('Change passphrase and rotate key'), findsNothing);

    await tester.tap(find.text('Replace cloud backup with this device'));
    await tester.pumpAndSettle();
    expect(find.text('Replace cloud backup?'), findsOneWidget);
    expect(find.textContaining("can't be undone"), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Replace cloud backup?'), findsNothing);
    expect(find.text('Set a backup passphrase'), findsNothing);
  });

  testWidgets(
    'Change passphrase and rotate key uploads and shows the new code',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      authService = AuthService(
        googleSignIn: mockGoogleSignIn,
        initialUser: mockAccount,
      );
      final initial = fallbackKey;
      final keyStore = InMemoryBackupKeyStore(initial.material);
      final mockDrive = MockDriveService();
      BackupKeyMaterial? uploaded;
      when(() => mockDrive.keyStore).thenReturn(keyStore);
      when(() => mockDrive.rotateBackupKey(mockEntryStore, any())).thenAnswer((
        invocation,
      ) async {
        uploaded = invocation.positionalArguments[1] as BackupKeyMaterial;
        await keyStore.write(uploaded!);
        return SyncResult(SyncOutcome.uploaded, DateTime.utc(2026, 12, 17));
      });

      await tester.pumpWidget(createWidgetUnderTest(driveService: mockDrive));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change passphrase and rotate key'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('backup-passphrase')),
        'a rotated passphrase',
      );
      await tester.enterText(
        find.byKey(const Key('backup-passphrase-confirm')),
        'a rotated passphrase',
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      for (
        var i = 0;
        i < 40 && find.text('Save your recovery code').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Save your recovery code'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(uploaded, isNotNull);
      expect(keyStore.material!.keyId, uploaded!.keyId);
      expect(keyStore.material!.keyId, isNot(initial.material.keyId));
      expect(
        find.textContaining('Passphrase changed and backup key rotated'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Privacy & data section exposes policy, export, and deletion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    String? navigated;
    await tester.pumpWidget(
      createWidgetUnderTest(onNavigateToScreen: (screen) => navigated = screen),
    );
    await tester.pumpAndSettle();

    expect(find.text('PRIVACY & DATA'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Export data'), findsOneWidget);
    expect(find.text('Delete all data'), findsOneWidget);

    await tester.tap(find.text('Privacy Policy'));
    await tester.pump();
    expect(navigated, 'privacy');
  });

  testWidgets('Export data writes and shares the export file', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final exportFile = File('/tmp/diary_export_test.jsonl');
    when(
      () => mockDataRightsService.exportEntries(mockEntryStore),
    ).thenAnswer((_) async => exportFile);
    when(
      () => mockDataRightsService.shareFile(exportFile),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(createWidgetUnderTest());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export data'));
    await tester.pumpAndSettle();

    verify(() => mockDataRightsService.exportEntries(mockEntryStore)).called(1);
    verify(() => mockDataRightsService.shareFile(exportFile)).called(1);
    expect(find.text('Data export ready.'), findsOneWidget);
  });

  testWidgets('Delete all data confirms then deletes local and cloud data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    var syncCompleted = false;
    when(
      () => mockDataRightsService.deleteAllData(
        store: mockEntryStore,
        driveService: null,
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          onBackPressed: () {},
          authService: authService,
          securityService: mockSecurityService,
          themeService: mockThemeService,
          entryStore: mockEntryStore,
          dataRightsService: mockDataRightsService,
          onSyncCompleted: () => syncCompleted = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete all data'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all data?'), findsOneWidget);
    // Signed out: the Drive backup stays and a later sync restores it.
    expect(find.textContaining('Google Drive backup is kept'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    verify(
      () => mockDataRightsService.deleteAllData(
        store: mockEntryStore,
        driveService: null,
      ),
    ).called(1);
    verify(() => mockThemeService.clearUserName()).called(1);
    expect(syncCompleted, isTrue);
    // Signed out: the user is told the cloud copy is still there.
    expect(
      find.textContaining('Google Drive backup was not removed'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Delete all data offers local-only deletion when remote delete fails',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      authService = AuthService(
        googleSignIn: mockGoogleSignIn,
        initialUser: mockAccount,
      );
      final drive = MockDriveService();
      when(() => drive.keyStore).thenReturn(InMemoryBackupKeyStore());
      when(
        () => mockDataRightsService.deleteAllData(
          store: mockEntryStore,
          driveService: drive,
        ),
      ).thenAnswer(
        (_) async => throw RemoteBackupDeleteException(Exception('offline')),
      );
      when(
        () => mockDataRightsService.deleteAllData(
          store: mockEntryStore,
          driveService: drive,
          deleteRemote: false,
        ),
      ).thenAnswer((_) async {});

      var syncCompleted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            onBackPressed: () {},
            authService: authService,
            securityService: mockSecurityService,
            themeService: mockThemeService,
            entryStore: mockEntryStore,
            dataRightsService: mockDataRightsService,
            driveService: drive,
            onSyncCompleted: () => syncCompleted = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete all data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Google Drive backup not deleted'), findsOneWidget);
      expect(find.textContaining('reconnect'), findsOneWidget);
      expect(find.textContaining('Delete local data only'), findsOneWidget);
      verifyNever(() => mockThemeService.clearUserName());

      await tester.tap(find.text('Delete local data only'));
      await tester.pumpAndSettle();

      verify(
        () => mockDataRightsService.deleteAllData(
          store: mockEntryStore,
          driveService: drive,
          deleteRemote: false,
        ),
      ).called(1);
      verify(() => mockThemeService.clearUserName()).called(1);
      expect(syncCompleted, isTrue);
      expect(
        find.textContaining('All data on this device deleted'),
        findsOneWidget,
      );
    },
  );

  testWidgets('cancelling local-only deletion keeps local data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    authService = AuthService(
      googleSignIn: mockGoogleSignIn,
      initialUser: mockAccount,
    );
    final drive = MockDriveService();
    when(() => drive.keyStore).thenReturn(InMemoryBackupKeyStore());
    when(
      () => mockDataRightsService.deleteAllData(
        store: mockEntryStore,
        driveService: drive,
      ),
    ).thenAnswer(
      (_) async => throw RemoteBackupDeleteException(Exception('offline')),
    );

    await tester.pumpWidget(createWidgetUnderTest(driveService: drive));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Google Drive backup not deleted'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    verifyNever(
      () => mockDataRightsService.deleteAllData(
        store: mockEntryStore,
        driveService: drive,
        deleteRemote: false,
      ),
    );
    verifyNever(() => mockThemeService.clearUserName());
  });

  testWidgets('other delete failures do not offer local-only deletion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    authService = AuthService(
      googleSignIn: mockGoogleSignIn,
      initialUser: mockAccount,
    );
    final drive = MockDriveService();
    when(() => drive.keyStore).thenReturn(InMemoryBackupKeyStore());
    when(
      () => mockDataRightsService.deleteAllData(
        store: mockEntryStore,
        driveService: drive,
      ),
    ).thenAnswer((_) async => throw Exception('local failure'));

    await tester.pumpWidget(createWidgetUnderTest(driveService: drive));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete all data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Google Drive backup not deleted'), findsNothing);
    expect(
      find.text('Could not delete all data. Please try again.'),
      findsOneWidget,
    );
    verifyNever(() => mockThemeService.clearUserName());
  });

  for (final failures in [2, 3]) {
    testWidgets('plaintext fallback notice after $failures failures', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        SqliteDiaryEntryStore.fallbackCountPrefsKey: failures,
      });
      // The notice sits below the cloud card, past the default viewport.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            onBackPressed: () {},
            authService: authService,
            securityService: mockSecurityService,
            themeService: mockThemeService,
            entryStore: _FallbackStore(),
            dataRightsService: mockDataRightsService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining("Encryption isn't active", skipOffstage: false),
        failures >= 3 ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('toggling the biometric lock reports the new state', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final changes = <bool>[];
    await tester.pumpWidget(createWidgetUnderTest(onLockChanged: changes.add));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch).at(0));
    await tester.pumpAndSettle();

    expect(changes, [true]);
  });

  testWidgets(
    'dropdowns align labels to the trailing icon and share typography',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: SettingsScreen(
            onBackPressed: () {},
            authService: authService,
            securityService: mockSecurityService,
            themeService: mockThemeService,
            entryStore: mockEntryStore,
            dataRightsService: mockDataRightsService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final themeDropdown = tester.widget<DropdownButton<ThemeModeOption>>(
        find.byType(DropdownButton<ThemeModeOption>),
      );
      expect(themeDropdown.alignment, AlignmentDirectional.centerEnd);
      expect(themeDropdown.value, ThemeModeOption.system);
      expect(find.text('System Default'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(DropdownButton<int>),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final retentionDropdown = tester.widget<DropdownButton<int>>(
        find.byType(DropdownButton<int>),
      );
      expect(retentionDropdown.alignment, AlignmentDirectional.centerEnd);

      final retentionText = tester.widget<Text>(find.text('30 days').first);
      expect(retentionText.style!.fontWeight, FontWeight.w600);
      expect(retentionText.style!.fontSize, 14);
    },
  );
}
