import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AppConfig {
  const AppConfig._();

  static String _appVersion = '0.0.0';

  /// The app version reported by the platform; loaded by [loadAppVersion]
  /// before the UI starts so About and Settings follow release bumps.
  static String get appVersion => _appVersion;

  static Future<void> loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) _appVersion = info.version;
    } catch (_) {
      // Keep the fallback when platform metadata is unavailable (tests).
    }
  }

  static String get googleAndroidClientId {
    return dotenv.maybeGet('GOOGLE_ANDROID_CLIENT_ID') ?? '';
  }

  static String get googleIosClientId {
    return dotenv.maybeGet('GOOGLE_IOS_CLIENT_ID') ?? '';
  }

  static String get googleWebClientId {
    return dotenv.maybeGet('GOOGLE_WEB_CLIENT_ID') ?? '';
  }
}
