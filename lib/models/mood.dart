/// The moods the composer can store, and the label each one shows. Kept in one
/// place so analytics, entry detail, and any future surface agree on wording.
class Mood {
  final String emoji;
  final String label;

  const Mood(this.emoji, this.label);
}

class MoodCatalog {
  static const List<Mood> moods = [
    Mood('😊', 'Happy'),
    Mood('😌', 'Calm'),
    Mood('😍', 'Love'),
    Mood('😔', 'Down'),
    Mood('😴', 'Tired'),
    Mood('🥳', 'Proud'),
  ];

  /// Label for a stored mood, or null when the value is not in the catalog
  /// (seeded entries and older data can hold emojis the composer never offers).
  static String? labelFor(String mood) {
    final trimmed = mood.trim();
    if (trimmed.isEmpty) return null;
    for (final entry in moods) {
      if (entry.emoji == trimmed) return entry.label;
    }
    return null;
  }
}
