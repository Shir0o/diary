import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  const AppConfig._();

  /// Keep in sync with the version in `pubspec.yaml`.
  static const String appVersion = '0.6.0';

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
