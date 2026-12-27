import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:diary/helpers/age_gate.dart';
import 'package:diary/services/theme_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('age verification is persisted and loaded', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ThemeService();
    await pumpEventQueue();
    expect(service.ageVerified, isFalse);

    await service.setAgeVerified(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(ageVerifiedPreferenceKey), isTrue);

    final reloaded = ThemeService();
    await pumpEventQueue();
    expect(reloaded.ageVerified, isTrue);
  });
}
