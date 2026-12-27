import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:diary/helpers/age_gate.dart';
import 'package:diary/services/auth_service.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

class MockGoogleSignInAccount extends Mock implements GoogleSignInAccount {}

void main() {
  late MockGoogleSignIn mockGoogleSignIn;
  late MockGoogleSignInAccount mockAccount;
  late AuthService authService;
  late StreamController<GoogleSignInAuthenticationEvent>
  authenticationEventsController;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockGoogleSignIn = MockGoogleSignIn();
    mockAccount = MockGoogleSignInAccount();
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

    when(() => mockAccount.email).thenReturn('test@example.com');
    when(() => mockAccount.displayName).thenReturn('Test User');
    when(
      () => mockAccount.photoUrl,
    ).thenReturn('https://example.com/photo.png');
  });

  tearDown(() {
    authenticationEventsController.close();
  });

  group('AuthService', () {
    test('signIn signs in successfully once age is verified', () async {
      SharedPreferences.setMockInitialValues({ageVerifiedPreferenceKey: true});
      when(
        () => mockGoogleSignIn.authenticate(),
      ).thenAnswer((_) async => mockAccount);

      final user = await authService.signIn();

      expect(user, isNotNull);
      expect(user?.email, 'test@example.com');
      verify(() => mockGoogleSignIn.authenticate()).called(1);
    });

    test(
      'signIn refuses to collect profile data without age verification',
      () async {
        when(
          () => mockGoogleSignIn.authenticate(),
        ).thenAnswer((_) async => mockAccount);

        final user = await authService.signIn();

        expect(user, isNull);
        verifyNever(() => mockGoogleSignIn.authenticate());
      },
    );

    test('signOut signs out successfully', () async {
      when(() => mockGoogleSignIn.signOut()).thenAnswer((_) async {});

      await authService.signOut();

      verify(() => mockGoogleSignIn.signOut()).called(1);
    });

    test('silentSignIn signs in if possible', () async {
      when(
        () => mockGoogleSignIn.attemptLightweightAuthentication(),
      ).thenAnswer((_) async => mockAccount);

      final user = await authService.silentSignIn();

      expect(user, isNotNull);
      expect(user?.email, 'test@example.com');
      verify(
        () => mockGoogleSignIn.attemptLightweightAuthentication(),
      ).called(1);
    });

    test('silentSignInIfOptedIn skips sign-in without opt-in', () async {
      SharedPreferences.setMockInitialValues({});

      final user = await authService.silentSignInIfOptedIn();

      expect(user, isNull);
      verifyNever(() => mockGoogleSignIn.attemptLightweightAuthentication());
    });

    test(
      'silentSignInIfOptedIn signs in when auto_sync is enabled and age is verified',
      () async {
        SharedPreferences.setMockInitialValues({
          'auto_sync': true,
          ageVerifiedPreferenceKey: true,
        });
        when(
          () => mockGoogleSignIn.attemptLightweightAuthentication(),
        ).thenAnswer((_) async => mockAccount);

        final user = await authService.silentSignInIfOptedIn();

        expect(user, mockAccount);
        verify(
          () => mockGoogleSignIn.attemptLightweightAuthentication(),
        ).called(1);
      },
    );

    test(
      'silentSignInIfOptedIn skips sign-in without age verification',
      () async {
        SharedPreferences.setMockInitialValues({'auto_sync': true});

        final user = await authService.silentSignInIfOptedIn();

        expect(user, isNull);
        verifyNever(() => mockGoogleSignIn.attemptLightweightAuthentication());
      },
    );

    test('onCurrentUserChanged emits user changes', () async {
      expect(
        authService.onCurrentUserChanged,
        emitsInOrder([mockAccount, null]),
      );

      authenticationEventsController.add(
        GoogleSignInAuthenticationEventSignIn(user: mockAccount),
      );
      authenticationEventsController.add(
        GoogleSignInAuthenticationEventSignOut(),
      );
    });

    test(
      'initialize configures GoogleSignIn with client IDs from dotenv',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
        });

        await authService.initialize();

        verify(
          () => mockGoogleSignIn.initialize(
            clientId: 'test-android-client-id',
            serverClientId: 'test-web-client-id',
          ),
        ).called(1);
      },
    );
  });
}
