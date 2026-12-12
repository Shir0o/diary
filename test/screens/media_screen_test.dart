import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/media_screen.dart';
import 'package:diary/widgets/skeleton_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 1x1 transparent PNG used to satisfy [Image.network] without real IO.
final Uint8List _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQ'
  'DwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeHttpClient extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeHttpClientRequest();
}

class _FakeHttpClientRequest extends Fake implements HttpClientRequest {
  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _FakeHttpClientResponse();
}

class _FakeHttpHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _FakeHttpClientResponse extends Fake implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _transparentPng.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(_transparentPng).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

void main() {
  Widget wrap(Widget child) => MaterialApp(home: child);

  testWidgets('MediaScreen shows the empty state when no images exist', (
    tester,
  ) async {
    bool backPressed = false;

    await tester.pumpWidget(
      wrap(
        MediaScreen(entries: const [], onBackPressed: () => backPressed = true),
      ),
    );

    expect(find.text('Media'), findsOneWidget);
    expect(find.text('No media yet'), findsOneWidget);
    expect(
      find.text(
        'Create an entry and attach images to build your media library.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(backPressed, isTrue);
  });

  testWidgets('MediaScreen explains when entries have no image attachments', (
    tester,
  ) async {
    final entry = DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24),
      title: 'Text only',
      content: 'No pictures here.',
      mood: '📝',
    );

    await tester.pumpWidget(
      wrap(MediaScreen(entries: [entry], onBackPressed: () {})),
    );

    expect(find.text('No media yet'), findsOneWidget);
    expect(
      find.text('Your entries do not have image attachments yet.'),
      findsOneWidget,
    );
  });

  testWidgets('MediaScreen renders a grid tile per attached image', (
    tester,
  ) async {
    debugNetworkImageHttpClientProvider = () => _FakeHttpClient();
    addTearDown(() => debugNetworkImageHttpClientProvider = null);

    final entry = DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24),
      title: 'Beach day',
      content: 'Sun and sand.',
      mood: '😊',
      imageUrls: const ['https://example.com/beach.png'],
    );

    await tester.pumpWidget(
      wrap(MediaScreen(entries: [entry], onBackPressed: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GridTile), findsOneWidget);
    expect(find.text('Beach day'), findsOneWidget);
    expect(find.text('No media yet'), findsNothing);
  });

  testWidgets('MediaScreen shows the skeleton while loading', (tester) async {
    await tester.pumpWidget(
      wrap(
        MediaScreen(entries: const [], onBackPressed: () {}, isLoading: true),
      ),
    );

    expect(find.byType(MediaScreenSkeleton), findsOneWidget);
    expect(find.text('No media yet'), findsNothing);
  });
}
