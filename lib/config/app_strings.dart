class AppStrings {
  const AppStrings._();

  // Speech Recognition & Dictation Localizable Strings
  static const String dictationListening = 'Listening...';
  static const String dictationSpeakPrompt = 'Speak now to dictate your entry';
  static const String dictationStopButton = 'Stop';
  static const String speechNotAvailable = 'Speech recognition not available';

  static String dictationError(String error) {
    return 'Dictation Error: $error';
  }

  static String dictationFailed(String exception) {
    return 'Failed to start dictation: $exception';
  }

  // Voice recordings
  static const String recordingTitle = 'Voice recording';
  static const String recordingUnavailable =
      "This recording can't be played on this device";
  static const String recordingPrompt = 'Record';
  static const String recordingHint = 'Keep your voice, no transcript';
  static const String recordingActive = 'Recording';
  static const String recordingStop = 'Stop recording';
  static const String recordingNoAccess =
      'Allow microphone access in your device settings to record';
  static const String recordingFailed = "Diary couldn't record. Try again.";
}
