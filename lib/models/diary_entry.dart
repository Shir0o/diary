/// A voice recording on this device.
class VoiceRecording {
  final String path;
  final int seconds;

  const VoiceRecording({required this.path, required this.seconds});

  Map<String, dynamic> toJson() => {'path': path, 'seconds': seconds};

  factory VoiceRecording.fromJson(Map<String, dynamic> json) => VoiceRecording(
    path: json['path'] as String,
    seconds: json['seconds'] as int,
  );

  static List<VoiceRecording> listFromJson(Object? json) => [
    for (final item in json as List<dynamic>? ?? const [])
      VoiceRecording.fromJson(item as Map<String, dynamic>),
  ];
}

class DiaryEntry {
  final String id;
  final DateTime date;
  final String title;
  final String content;
  final String mood;
  final String? location;
  final List<String> imageUrls;
  final List<VoiceRecording> recordings;
  final List<String> tags;
  final bool isArchived;
  final bool isDeleted;
  final DateTime updatedAt;

  DiaryEntry({
    required this.id,
    required this.date,
    required this.title,
    required this.content,
    required this.mood,
    this.location,
    this.imageUrls = const [],
    this.recordings = const [],
    this.tags = const [],
    this.isArchived = false,
    this.isDeleted = false,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  /// Recordings without any text stay out of the written entries.
  bool get isWritten => recordings.isEmpty || content.isNotEmpty;

  DiaryEntry copyWith({
    String? id,
    DateTime? date,
    String? title,
    String? content,
    String? mood,
    String? location,
    List<String>? imageUrls,
    List<VoiceRecording>? recordings,
    List<String>? tags,
    bool? isArchived,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return DiaryEntry(
      id: id ?? this.id,
      date: date ?? this.date,
      title: title ?? this.title,
      content: content ?? this.content,
      mood: mood ?? this.mood,
      location: location ?? this.location,
      imageUrls: imageUrls ?? this.imageUrls,
      recordings: recordings ?? this.recordings,
      tags: tags ?? this.tags,
      isArchived: isArchived ?? this.isArchived,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date.toIso8601String(),
      'title': title,
      'content': content,
      'mood': mood,
      'location': location,
      'imageUrls': imageUrls,
      'recordings': recordings.map((e) => e.toJson()).toList(),
      'tags': tags,
      'isArchived': isArchived,
      'isDeleted': isDeleted,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory DiaryEntry.fromJson(Map<String, dynamic> json) {
    return DiaryEntry(
      id: json['id'] as String,
      date: DateTime.parse(json['date'] as String),
      title: json['title'] as String,
      content: json['content'] as String,
      mood: json['mood'] as String,
      location: json['location'] as String?,
      imageUrls:
          (json['imageUrls'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          [],
      recordings: VoiceRecording.listFromJson(json['recordings']),
      tags:
          (json['tags'] as List<dynamic>?)?.map((e) => e as String).toList() ??
          [],
      isArchived: json['isArchived'] as bool? ?? false,
      isDeleted: json['isDeleted'] as bool? ?? false,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : DateTime.parse(json['date'] as String),
    );
  }
}
