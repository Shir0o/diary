/// Minimum age for Diary under COPPA. The app asks a neutral age question
/// before onboarding collects any personal information.
const int minimumDiaryAge = 13;

/// Message shown when the entered age is below [minimumDiaryAge].
const String underMinimumAgeMessage =
    'Diary is intended for users 13 and older.';

/// SharedPreferences key recording that the neutral age gate was passed.
const String ageVerifiedPreferenceKey = 'age_verified';

/// Whether [age] meets Diary's minimum age requirement.
bool meetsDiaryAgeRequirement(int age) => age >= minimumDiaryAge;

/// Returns the message to show for raw age input, or `null` when the input
/// passes the age gate.
String? ageGateValidationError(String input) {
  final age = int.tryParse(input.trim());
  if (age == null || age <= 0) return 'Enter your age to continue.';
  if (!meetsDiaryAgeRequirement(age)) return underMinimumAgeMessage;
  return null;
}
