import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SecurityService {
  final LocalAuthentication _auth = LocalAuthentication();
  static const String _biometricLockKey = 'biometric_lock_enabled';

  /// Android-only: `setSecure` toggles FLAG_SECURE on the activity window, and
  /// `setKeepScreenOn` keeps the screen on during a voice recording.
  static const MethodChannel windowChannel = MethodChannel(
    'com.shir0o.diary/window',
  );

  Future<bool> get isBiometricLockEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_biometricLockKey) ?? false;
  }

  Future<void> setBiometricLockEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_biometricLockKey, enabled);
    await applySecureWindow(enabled);
  }

  /// Applies the stored lock setting to the window. Call before `runApp`, so
  /// the window is flagged before the first recents snapshot can be taken.
  Future<void> applyStoredSecureWindow() async =>
      applySecureWindow(await isBiometricLockEnabled);

  /// While the lock is on, FLAG_SECURE keeps entries out of the recents
  /// thumbnail, screenshots, screen recording and casting.
  Future<void> applySecureWindow(bool secure) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await windowChannel.invokeMethod<void>('setSecure', {'secure': secure});
    } on PlatformException catch (e) {
      debugPrint('Could not set FLAG_SECURE: ${e.code}');
    } on MissingPluginException {
      debugPrint('FLAG_SECURE channel unavailable.');
    }
  }

  Future<bool> canAuthenticate() async {
    final bool canAuthenticateWithBiometrics = await _auth.canCheckBiometrics;
    final bool canAuthenticate =
        canAuthenticateWithBiometrics || await _auth.isDeviceSupported();
    return canAuthenticate;
  }

  Future<bool> authenticate() async {
    try {
      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: 'Please authenticate to unlock your diary',
        persistAcrossBackgrounding: true,
        biometricOnly: false,
      );
      return didAuthenticate;
    } catch (e) {
      return false;
    }
  }
}
