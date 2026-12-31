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
  static const String speakTitle = 'Speak Spanish';
  static const String recordPrompt = 'Tap to record';
  static const String recordHint =
      'Talk about your day, for as long as you like';
  static const String recordStopHint = 'Tap to stop and save';
  static const String recordButton = 'Record in Spanish';
  static const String recordStopButton = 'Stop recording';
  static const String lastRecording = 'Last recording';
  static const String recordingsTitle = 'Recordings';
  static const String noRecordings = 'No recordings yet';
  static const String noRecordingsHint =
      'Record yourself on the Speak tab and it shows up here.';
  static const String nameRecording = 'What did you talk about?';
  static const String nameRecordingHint = 'El mercado, mi familia...';
  static const String recordingDefaultTitle = 'Voice recording';
  static const String recordingUnavailable =
      "This recording can't be played on this device";
  static const String recordingNoAccess =
      'Allow microphone access in your device settings to record';
  static const String recordingFailed = "Diary couldn't record. Try again.";
}
