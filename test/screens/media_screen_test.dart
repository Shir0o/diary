import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diary/models/diary_entry.dart';
import 'package:diary/screens/media_screen.dart';
import 'package:diary/screens/timeline_screen.dart';
import 'package:diary/services/attachment_vault.dart';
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
        MediaScreen(
          entries: const [],
          onBackPressed: () => backPressed = true,
          onEntryTap: (_) {},
        ),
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
      wrap(
        MediaScreen(entries: [entry], onBackPressed: () {}, onEntryTap: (_) {}),
      ),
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
      wrap(
        MediaScreen(entries: [entry], onBackPressed: () {}, onEntryTap: (_) {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GridTile), findsOneWidget);
    expect(find.text('Beach day'), findsOneWidget);
    expect(find.text('No media yet'), findsNothing);

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<NetworkImage>());
  });

  testWidgets(
    'MediaScreen renders a locally stored attachment from decrypted bytes',
    (tester) async {
      final file = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'diary_media_test',
        );
        addTearDown(() => directory.delete(recursive: true));
        final created = File('${directory.path}/local.png');
        await created.writeAsBytes(_transparentPng);
        return created;
      });

      final entry = DiaryEntry(
        id: '1',
        date: DateTime(2026, 4, 24),
        title: 'Local snap',
        content: 'Taken on device.',
        mood: '📷',
        imageUrls: [file!.path],
      );

      await tester.pumpWidget(
        wrap(
          MediaScreen(
            entries: [entry],
            onBackPressed: () {},
            onEntryTap: (_) {},
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<MemoryImage>());
    },
  );

  testWidgets('MediaScreen decrypts an encrypted local attachment', (
    tester,
  ) async {
    AttachmentVault.configuredKey = base64.encode(
      List<int>.generate(32, (i) => i + 1),
    );
    addTearDown(() => AttachmentVault.configuredKey = null);
    final file = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'diary_media_encrypted_test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final created = File('${directory.path}/local.png');
      await AttachmentVault.shared.writeEncrypted(
        created.path,
        _transparentPng,
      );
      return created;
    });

    final entry = DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24),
      title: 'Encrypted snap',
      content: 'Taken on device.',
      mood: '📷',
      imageUrls: [file!.path],
    );

    await tester.pumpWidget(
      wrap(
        MediaScreen(entries: [entry], onBackPressed: () {}, onEntryTap: (_) {}),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<MemoryImage>());
    expect(
      AttachmentCipher.isEncryptedPayload(File(file.path).readAsBytesSync()),
      isTrue,
    );
  });

  testWidgets(
    'MediaScreen falls back to the striped placeholder for a missing file',
    (tester) async {
      final entry = DiaryEntry(
        id: '1',
        date: DateTime(2026, 4, 24),
        title: 'Gone',
        content: 'File was removed.',
        mood: '📷',
        imageUrls: const ['/does/not/exist.png'],
      );

      await tester.pumpWidget(
        wrap(
          MediaScreen(
            entries: [entry],
            onBackPressed: () {},
            onEntryTap: (_) {},
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.painter is DiagonalStripesPainter,
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('MediaScreen opens the owning entry when a tile is tapped', (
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
    DiaryEntry? opened;

    await tester.pumpWidget(
      wrap(
        MediaScreen(
          entries: [entry],
          onBackPressed: () {},
          onEntryTap: (tapped) => opened = tapped,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(GridTile));
    await tester.pump();

    expect(opened?.id, entry.id);
  });

  testWidgets('MediaScreen shows the skeleton while loading', (tester) async {
    await tester.pumpWidget(
      wrap(
        MediaScreen(
          entries: const [],
          onBackPressed: () {},
          onEntryTap: (_) {},
          isLoading: true,
        ),
      ),
    );

    expect(find.byType(MediaScreenSkeleton), findsOneWidget);
    expect(find.text('No media yet'), findsNothing);
  });
}
