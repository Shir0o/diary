import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'drive_service.dart';

import '../config/app_config.dart';
import '../helpers/age_gate.dart';

class AuthService {
  static const String autoSyncPreferenceKey = 'auto_sync';

  final GoogleSignIn _googleSignIn;
  final String? _encryptionKey;
  GoogleSignInAccount? _currentUser;
  final StreamController<GoogleSignInAccount?> _userController =
      StreamController<GoogleSignInAccount?>.broadcast();

  AuthService({
    GoogleSignIn? googleSignIn,
    GoogleSignInAccount? initialUser,
    String? encryptionKey,
  }) : _googleSignIn = googleSignIn ?? GoogleSignIn.instance,
       _currentUser = initialUser,
       _encryptionKey = encryptionKey {
    _googleSignIn.authenticationEvents.listen((event) {
      if (event is GoogleSignInAuthenticationEventSignIn) {
        if (_currentUser != event.user) {
          _currentUser = event.user;
          _userController.add(event.user);
        }
      } else if (event is GoogleSignInAuthenticationEventSignOut) {
        if (_currentUser != null) {
          _currentUser = null;
          _userController.add(null);
        }
      }
    });
  }

  Stream<GoogleSignInAccount?> get onCurrentUserChanged =>
      _userController.stream;

  GoogleSignInAccount? get currentUser => _currentUser;

  /// One instance, so a manual sync and auto-sync share the in-flight run
  /// instead of racing to create the first backup.
  late final DriveService driveService = DriveService(
    _googleSignIn,
    currentUserProvider: () => currentUser,
    encryptionKey: _encryptionKey,
  );

  Future<void> initialize() async {
    try {
      final webClientId = AppConfig.googleWebClientId.isEmpty
          ? null
          : AppConfig.googleWebClientId;
      String? clientId;
      if (kIsWeb) {
        clientId = webClientId;
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        clientId = AppConfig.googleAndroidClientId.isEmpty
            ? null
            : AppConfig.googleAndroidClientId;
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        clientId = AppConfig.googleIosClientId.isEmpty
            ? null
            : AppConfig.googleIosClientId;
      }

      await _googleSignIn.initialize(
        clientId: clientId,
        serverClientId: webClientId,
      );
    } catch (e) {
      debugPrint('Error initializing GoogleSignIn: $e');
    }
  }

  Future<bool> _isAgeVerified() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(ageVerifiedPreferenceKey) ?? false;
  }

  Future<GoogleSignInAccount?> signIn() async {
    if (!await _isAgeVerified()) return null;
    try {
      final user = await _googleSignIn.authenticate();
      if (_currentUser != user) {
        _currentUser = user;
        _userController.add(user);
      }
      return user;
    } catch (e) {
      debugPrint('Error signing in with Google: $e');
      return null;
    }
  }

  Future<GoogleSignInAccount?> silentSignIn() async {
    try {
      final user = await _googleSignIn.attemptLightweightAuthentication();
      if (_currentUser != user) {
        _currentUser = user;
        _userController.add(user);
      }
      return user;
    } catch (e) {
      debugPrint('Error silent signing in: $e');
      return null;
    }
  }

  /// Only attempts lightweight Google sign-in when the user has opted into
  /// cloud sync and passed the age gate, avoiding silent account access on
  /// first launch.
  Future<GoogleSignInAccount?> silentSignInIfOptedIn() async {
    final prefs = await SharedPreferences.getInstance();
    final optedIn = prefs.getBool(autoSyncPreferenceKey) ?? false;
    final ageVerified = prefs.getBool(ageVerifiedPreferenceKey) ?? false;
    if (!optedIn || !ageVerified) return null;
    return silentSignIn();
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
      if (_currentUser != null) {
        _currentUser = null;
        _userController.add(null);
      }
    } catch (e) {
      debugPrint('Error signing out: $e');
    }
  }
}
