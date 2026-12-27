import 'package:flutter_test/flutter_test.dart';
import 'package:diary/helpers/age_gate.dart';

void main() {
  group('meetsDiaryAgeRequirement', () {
    test('rejects ages below 13', () {
      expect(meetsDiaryAgeRequirement(0), isFalse);
      expect(meetsDiaryAgeRequirement(12), isFalse);
    });

    test('accepts age 13 and older', () {
      expect(meetsDiaryAgeRequirement(13), isTrue);
      expect(meetsDiaryAgeRequirement(42), isTrue);
    });
  });

  group('ageGateValidationError', () {
    test('asks for input when age is missing or not a positive number', () {
      expect(ageGateValidationError(''), 'Enter your age to continue.');
      expect(ageGateValidationError('abc'), 'Enter your age to continue.');
      expect(ageGateValidationError('0'), 'Enter your age to continue.');
    });

    test('blocks ages below 13', () {
      expect(ageGateValidationError('12'), underMinimumAgeMessage);
    });

    test('passes ages 13 and older', () {
      expect(ageGateValidationError('13'), isNull);
      expect(ageGateValidationError(' 42 '), isNull);
    });
  });
}
