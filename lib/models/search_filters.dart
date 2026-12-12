import 'package:flutter/material.dart';

import 'diary_entry.dart';

/// The active filters in diary search. Every filter combines with AND.
class SearchFilters {
  final String query;
  final String? mood;
  final String? tag;
  final DateTimeRange? dateRange;
  final bool hasImagesOnly;

  const SearchFilters({
    this.query = '',
    this.mood,
    this.tag,
    this.dateRange,
    this.hasImagesOnly = false,
  });

  bool get isActive =>
      query.isNotEmpty ||
      mood != null ||
      tag != null ||
      dateRange != null ||
      hasImagesOnly;

  bool matches(DiaryEntry entry) {
    final normalizedQuery = query.trim().toLowerCase();

    if (normalizedQuery.isNotEmpty) {
      final matchesText =
          entry.title.toLowerCase().contains(normalizedQuery) ||
          entry.content.toLowerCase().contains(normalizedQuery) ||
          (entry.location?.toLowerCase().contains(normalizedQuery) ?? false) ||
          entry.mood.contains(query.trim()) ||
          entry.tags.any((tag) => tag.toLowerCase().contains(normalizedQuery));
      if (!matchesText) {
        return false;
      }
    }

    if (mood != null && entry.mood != mood) {
      return false;
    }

    if (tag != null && !entry.tags.contains(tag)) {
      return false;
    }

    final range = dateRange;
    if (range != null) {
      final date = DateTime(entry.date.year, entry.date.month, entry.date.day);
      if (date.isBefore(range.start) || date.isAfter(range.end)) {
        return false;
      }
    }

    if (hasImagesOnly && entry.imageUrls.isEmpty) {
      return false;
    }

    return true;
  }

  List<DiaryEntry> apply(Iterable<DiaryEntry> entries) =>
      entries.where(matches).toList();
}
