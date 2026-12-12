import 'package:diary/models/diary_entry.dart';
import 'package:diary/models/search_filters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DiaryEntry entry({
  required String id,
  required DateTime date,
  String title = 'Entry',
  String content = '',
  String mood = '🙂',
  List<String> tags = const [],
  List<String> imageUrls = const [],
}) {
  return DiaryEntry(
    id: id,
    date: date,
    title: title,
    content: content,
    mood: mood,
    tags: tags,
    imageUrls: imageUrls,
  );
}

void main() {
  final entries = [
    entry(
      id: 'launch',
      date: DateTime(2026, 4, 24, 18),
      title: 'Project Launch',
      content: 'Shipped the release.',
      mood: '🚀',
      tags: const ['work', 'flutter'],
      imageUrls: const ['launch.png'],
    ),
    entry(
      id: 'coffee',
      date: DateTime(2026, 4, 23, 9),
      title: 'Relaxing coffee',
      content: 'Hot brew at the cafe.',
      mood: '☕',
      tags: const ['personal', 'coffee'],
      imageUrls: const ['coffee.png'],
    ),
    entry(
      id: 'notes',
      date: DateTime(2026, 4, 25, 23),
      title: 'Evening notes',
      content: 'Quiet reflection.',
      mood: '🌙',
      tags: const ['personal'],
    ),
    entry(
      id: 'garden',
      date: DateTime(2026, 5, 2, 7),
      title: 'Garden work',
      content: 'Planted the seedlings.',
      mood: '🌱',
      tags: const ['home'],
      imageUrls: const ['garden.png'],
    ),
  ];

  List<String> ids(SearchFilters filters) =>
      filters.apply(entries).map((e) => e.id).toList();

  test('no filters keeps every entry', () {
    expect(ids(const SearchFilters()), ['launch', 'coffee', 'notes', 'garden']);
  });

  test('query and mood combine with AND', () {
    const filters = SearchFilters(query: 'coffee', mood: '☕');
    expect(ids(filters), ['coffee']);

    const mismatch = SearchFilters(query: 'coffee', mood: '🚀');
    expect(ids(mismatch), isEmpty);
  });

  test('mood and tag combine with AND', () {
    const filters = SearchFilters(mood: '🌙', tag: 'personal');
    expect(ids(filters), ['notes']);

    const mismatch = SearchFilters(mood: '🌱', tag: 'personal');
    expect(ids(mismatch), isEmpty);
  });

  test('tag and date range combine with AND, inclusive of both days', () {
    final filters = SearchFilters(
      tag: 'personal',
      dateRange: DateTimeRange(
        start: DateTime(2026, 4, 23),
        end: DateTime(2026, 4, 25),
      ),
    );

    expect(ids(filters), ['coffee', 'notes']);
  });

  test('date range includes entries at any hour of the boundary days', () {
    final filters = SearchFilters(
      dateRange: DateTimeRange(
        start: DateTime(2026, 4, 23),
        end: DateTime(2026, 4, 24),
      ),
    );

    expect(ids(filters), ['launch', 'coffee']);
  });

  test('date range and has-images combine with AND', () {
    final filters = SearchFilters(
      dateRange: DateTimeRange(
        start: DateTime(2026, 4, 23),
        end: DateTime(2026, 4, 30),
      ),
      hasImagesOnly: true,
    );

    expect(ids(filters), ['launch', 'coffee']);
  });

  test('all filters combine with AND', () {
    final filters = SearchFilters(
      query: 'release',
      mood: '🚀',
      tag: 'work',
      dateRange: DateTimeRange(
        start: DateTime(2026, 4, 24),
        end: DateTime(2026, 4, 24),
      ),
      hasImagesOnly: true,
    );

    expect(ids(filters), ['launch']);

    final tooNarrow = SearchFilters(
      query: 'release',
      mood: '🚀',
      tag: 'personal',
      dateRange: DateTimeRange(
        start: DateTime(2026, 4, 24),
        end: DateTime(2026, 4, 24),
      ),
      hasImagesOnly: true,
    );
    expect(ids(tooNarrow), isEmpty);
  });

  test('tag and mood require exact equality', () {
    expect(ids(const SearchFilters(tag: 'work')), ['launch']);
    expect(ids(const SearchFilters(tag: 'wor')), isEmpty);
    expect(ids(const SearchFilters(mood: '☕')), ['coffee']);
  });

  test('text query is case insensitive across title, content and tags', () {
    expect(ids(const SearchFilters(query: 'RELAXING')), ['coffee']);
    expect(ids(const SearchFilters(query: 'seedlings')), ['garden']);
    expect(ids(const SearchFilters(query: 'flutter')), ['launch']);
  });

  test('clearing filters restores every entry', () {
    const filters = SearchFilters(
      query: 'nothing',
      mood: '🚀',
      tag: 'work',
      hasImagesOnly: true,
    );
    expect(ids(filters), isEmpty);
    expect(ids(const SearchFilters()), ['launch', 'coffee', 'notes', 'garden']);
  });
}
