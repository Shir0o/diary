import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:diary/services/drive_service.dart';
import 'package:diary/models/diary_entry.dart';
import 'package:diary/data/diary_entry_store.dart';
import 'package:diary/data/in_memory_diary_entry_store.dart';
import 'package:diary/data/sqlite_diary_entry_store.dart';
import 'package:diary/data/purged_entry_log.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

void main() {
  group('Sync Integration Test (HTTP Mock)', () {
    late MockGoogleSignIn mockGoogleSignIn;
    late MockClient mockClient;

    // Remote in-memory state representing Google Drive
    String? remoteJsonl;
    String remoteEtag = 'etag-0';
    String remoteVersion = '0';
    DateTime remoteModifiedTime = DateTime(2026, 5, 19, 12, 0);
    bool remoteExists = false;
    bool legacyExists = false;
    List<int> legacyBytes = const [];

    // A counter to inject failures for testing optimistic concurrency retry
    int inject412Count = 0;

    String extractMediaFromMultipart(String body) {
      final encodingMarker = 'Content-Transfer-Encoding: base64';
      final markerIndex = body.indexOf(encodingMarker);
      if (markerIndex == -1) {
        return body;
      }

      final startOfContent = body.indexOf('\r\n\r\n', markerIndex);
      final isCRLF = startOfContent != -1;
      final bodyStartIndex = isCRLF
          ? startOfContent + 4
          : body.indexOf('\n\n', markerIndex) + 2;

      if (bodyStartIndex < 2) return body;

      final contentPart = body.substring(bodyStartIndex);
      final boundaryIndex = contentPart.indexOf(isCRLF ? '\r\n--' : '\n--');
      if (boundaryIndex == -1) {
        return utf8.decode(base64.decode(contentPart.trim()));
      }

      final base64Content = contentPart.substring(0, boundaryIndex).trim();
      return utf8.decode(base64.decode(base64Content));
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockGoogleSignIn = MockGoogleSignIn();

      remoteJsonl = null;
      remoteEtag = 'etag-0';
      remoteVersion = '0';
      remoteModifiedTime = DateTime(2026, 5, 19, 12, 0);
      remoteExists = false;
      legacyExists = false;
      legacyBytes = const [];
      inject412Count = 0;

      mockClient = MockClient((request) async {
        final uri = request.url;
        final path = uri.path;
        final method = request.method;

        if (method == 'GET' && path == '/drive/v3/files') {
          final q = uri.queryParameters['q'] ?? '';
          if (q.contains('diary_backup.db')) {
            return http.Response(
              json.encode({
                'kind': 'drive#fileList',
                'files': legacyExists
                    ? [
                        {
                          'id': 'file-legacy-id',
                          'name': 'diary_backup.db',
                          'modifiedTime': remoteModifiedTime.toIso8601String(),
                        },
                      ]
                    : [],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (q.contains('diary.jsonl')) {
            if (remoteExists) {
              return http.Response(
                json.encode({
                  'kind': 'drive#fileList',
                  'files': [
                    {
                      'id': 'file-jsonl-id',
                      'name': 'diary.jsonl',
                      'mimeType': 'text/plain',
                      'version': remoteVersion,
                      'modifiedTime': remoteModifiedTime.toIso8601String(),
                    },
                  ],
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            } else {
              return http.Response(
                json.encode({'kind': 'drive#fileList', 'files': []}),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
          }
          return http.Response(
            '{"files":[]}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        if (method == 'GET' && path == '/drive/v3/files/file-legacy-id') {
          final alt = uri.queryParameters['alt'];
          if (alt == 'media') {
            return http.Response.bytes(
              legacyBytes,
              200,
              headers: {'content-type': 'application/octet-stream'},
            );
          }
          return http.Response(
            json.encode({
              'id': 'file-legacy-id',
              'name': 'diary_backup.db',
              'modifiedTime': remoteModifiedTime.toIso8601String(),
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        if (method == 'DELETE' && path == '/drive/v3/files/file-legacy-id') {
          legacyExists = false;
          legacyBytes = const [];
          return http.Response('', 204);
        }

        if (method == 'GET' && path == '/drive/v3/files/file-jsonl-id') {
          final alt = uri.queryParameters['alt'];
          if (alt == 'media') {
            return http.Response(
              remoteJsonl ?? '',
              200,
              headers: {
                'content-type': 'text/plain; charset=utf-8',
                'etag': remoteEtag,
              },
            );
          }
          return http.Response(
            json.encode({
              'id': 'file-jsonl-id',
              'name': 'diary.jsonl',
              'version': remoteVersion,
              'modifiedTime': remoteModifiedTime.toIso8601String(),
            }),
            200,
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'etag': remoteEtag,
            },
          );
        }

        if (method == 'POST' && path == '/upload/drive/v3/files') {
          remoteJsonl = extractMediaFromMultipart(request.body);
          remoteExists = true;
          remoteVersion = '1';
          remoteEtag = 'etag-1';
          remoteModifiedTime = DateTime.now().toUtc();
          return http.Response(
            json.encode({
              'id': 'file-jsonl-id',
              'name': 'diary.jsonl',
              'version': remoteVersion,
              'modifiedTime': remoteModifiedTime.toIso8601String(),
            }),
            200,
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'etag': remoteEtag,
            },
          );
        }

        if (method == 'PATCH' &&
            path == '/upload/drive/v3/files/file-jsonl-id') {
          if (inject412Count > 0) {
            inject412Count--;
            return http.Response('Precondition Failed', 412);
          }
          final ifMatch = request.headers['If-Match'];
          if (ifMatch != null && ifMatch != remoteEtag) {
            return http.Response('Precondition Failed', 412);
          }
          remoteJsonl = extractMediaFromMultipart(request.body);
          final currentVer = int.parse(remoteVersion);
          remoteVersion = '${currentVer + 1}';
          remoteEtag = 'etag-$remoteVersion';
          remoteModifiedTime = DateTime.now().toUtc();
          return http.Response(
            json.encode({
              'id': 'file-jsonl-id',
              'name': 'diary.jsonl',
              'version': remoteVersion,
              'modifiedTime': remoteModifiedTime.toIso8601String(),
            }),
            200,
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'etag': remoteEtag,
            },
          );
        }

        if (method == 'DELETE' && path == '/drive/v3/files/file-jsonl-id') {
          remoteExists = false;
          remoteJsonl = null;
          return http.Response('', 204);
        }

        return http.Response('Not Found', 404);
      });
    });

    test('interleaved multi-device writes should converge successfully', () async {
      final storeA = InMemoryDiaryEntryStore();
      final storeB = InMemoryDiaryEntryStore();

      final serviceA = DriveService(
        mockGoogleSignIn,
        testClient: mockClient,
        preferencePrefix: 'a_',
      );
      final serviceB = DriveService(
        mockGoogleSignIn,
        testClient: mockClient,
        preferencePrefix: 'b_',
      );

      // --- Time T0: Device A writes Entry 1 ---
      final entry1 = DiaryEntry(
        id: 'entry-1',
        date: DateTime(2026, 5, 19, 10, 0),
        title: 'Entry 1 - A',
        content: 'Content from A',
        mood: '😊',
        updatedAt: DateTime.now().toUtc(),
      );
      await storeA.upsertEntry(entry1);

      await Future.delayed(const Duration(milliseconds: 2));

      // Sync A -> Uploads Entry 1
      final resA1 = await serviceA.sync(storeA);
      expect(resA1.outcome, SyncOutcome.uploaded);
      expect(remoteExists, true);

      await Future.delayed(const Duration(milliseconds: 2));

      // --- Time T1: Device B syncs ---
      // Sync B -> Downloads Entry 1
      final resB1 = await serviceB.sync(storeB);
      expect(
        resB1.outcome,
        SyncOutcome.uploaded,
      ); // Initial upload of B's empty store merged with remote
      final entriesB1 = await storeB.loadEntries();
      expect(entriesB1.length, 1);
      expect(entriesB1.first.title, 'Entry 1 - A');

      await Future.delayed(const Duration(milliseconds: 2));

      // --- Time T2: Device B writes Entry 2, Device A writes newer Entry 1 ---
      final entry2 = DiaryEntry(
        id: 'entry-2',
        date: DateTime(2026, 5, 19, 10, 5),
        title: 'Entry 2 - B',
        content: 'Content from B',
        mood: '🚀',
        updatedAt: DateTime.now().toUtc(),
      );
      await storeB.upsertEntry(entry2);

      final entry1Newer = entry1.copyWith(
        title: 'Entry 1 - A (Edited)',
        updatedAt: DateTime.now().toUtc(),
      );
      await storeA.upsertEntry(entry1Newer);

      await Future.delayed(const Duration(milliseconds: 2));

      // Sync B -> uploads Entry 1 (original) + Entry 2
      final resB2 = await serviceB.sync(storeB);
      expect(resB2.outcome, SyncOutcome.uploaded);

      await Future.delayed(const Duration(milliseconds: 2));

      // Sync A -> downloads remote, merges (local newer entry 1 wins over remote old entry 1, remote entry 2 imported), uploads merged.
      final resA2 = await serviceA.sync(storeA);
      expect(resA2.outcome, SyncOutcome.uploaded);

      final entriesA2 = await storeA.loadEntries();
      expect(entriesA2.length, 2);
      expect(
        entriesA2.firstWhere((e) => e.id == 'entry-1').title,
        'Entry 1 - A (Edited)',
      );
      expect(
        entriesA2.firstWhere((e) => e.id == 'entry-2').title,
        'Entry 2 - B',
      );

      await Future.delayed(const Duration(milliseconds: 2));

      // --- Time T3: Device B syncs again to catch up ---
      final resB3 = await serviceB.sync(storeB);
      expect(resB3.outcome, SyncOutcome.uploaded);

      final entriesB3 = await storeB.loadEntries();
      expect(entriesB3.length, 2);
      expect(
        entriesB3.firstWhere((e) => e.id == 'entry-1').title,
        'Entry 1 - A (Edited)',
      );
      expect(
        entriesB3.firstWhere((e) => e.id == 'entry-2').title,
        'Entry 2 - B',
      );
    });

    test('optimistic concurrency failure should retry and succeed', () async {
      final store = InMemoryDiaryEntryStore();
      final service = DriveService(mockGoogleSignIn, testClient: mockClient);

      final entry = DiaryEntry(
        id: 'entry-1',
        date: DateTime(2026, 5, 19, 10, 0),
        title: 'Title',
        content: 'Content',
        mood: '😊',
        updatedAt: DateTime.now().toUtc(),
      );
      await store.upsertEntry(entry);

      // First sync works fine
      await service.sync(store);

      await Future.delayed(const Duration(milliseconds: 2));

      // Make a local change
      final updated = entry.copyWith(
        title: 'Updated',
        updatedAt: DateTime.now().toUtc(),
      );
      await store.upsertEntry(updated);

      // Force 1 retry during the update call
      inject412Count = 1;

      // Sync should succeed eventually due to retry loop
      final res = await service.sync(store);
      expect(res.outcome, SyncOutcome.uploaded);
      expect(
        inject412Count,
        0,
      ); // verify the failure was injected and caught/retried
    });

    test(
      'encrypted backups hide plaintext and round-trip across devices',
      () async {
        final key = base64Encode(List<int>.generate(32, (index) => index));
        final otherKey = base64Encode(List<int>.generate(32, (_) => 7));
        final storeA = InMemoryDiaryEntryStore();
        final storeB = InMemoryDiaryEntryStore();
        final storeC = InMemoryDiaryEntryStore();
        final serviceA = DriveService(
          mockGoogleSignIn,
          testClient: mockClient,
          preferencePrefix: 'a_',
          encryptionKey: key,
        );
        final serviceB = DriveService(
          mockGoogleSignIn,
          testClient: mockClient,
          preferencePrefix: 'b_',
          encryptionKey: key,
        );
        final serviceC = DriveService(
          mockGoogleSignIn,
          testClient: mockClient,
          preferencePrefix: 'c_',
          encryptionKey: otherKey,
        );

        await storeA.upsertEntry(
          DiaryEntry(
            id: 'secret-1',
            date: DateTime(2026, 5, 19, 10),
            title: 'Secret title',
            content: 'Secret content',
            mood: '🔒',
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        await serviceA.sync(storeA);

        expect(remoteJsonl, contains('AES-256-GCM'));
        expect(remoteJsonl, isNot(contains('Secret content')));

        await storeB.upsertEntry(
          DiaryEntry(
            id: 'other',
            date: DateTime(2026, 5, 20, 10),
            title: 'Other',
            content: 'Other content',
            mood: '📝',
          ),
        );
        await serviceB.sync(storeB);
        final entriesB = await storeB.loadEntries();
        expect(entriesB.map((e) => e.id), contains('secret-1'));

        await expectLater(serviceC.sync(storeC), throwsA(anything));
      },
    );

    test('legacy diary_backup.db is migrated and deleted from Drive', () async {
      final tempDir = await Directory.systemTemp.createTemp('legacy_sync');
      addTearDown(() => tempDir.delete(recursive: true));
      final legacyPath = '${tempDir.path}/legacy.db';
      sqfliteFfiInit();
      final legacyDb = await databaseFactoryFfi.openDatabase(
        legacyPath,
        options: OpenDatabaseOptions(
          version: 5,
          onCreate: (db, version) async {
            await db.execute('''
                CREATE TABLE entries (
                  id TEXT PRIMARY KEY,
                  date TEXT NOT NULL,
                  title TEXT NOT NULL,
                  content TEXT NOT NULL,
                  mood TEXT NOT NULL,
                  location TEXT,
                  image_urls TEXT NOT NULL,
                  tags TEXT NOT NULL,
                  is_archived INTEGER NOT NULL,
                  is_deleted INTEGER NOT NULL,
                  updated_at TEXT
                )
              ''');
          },
        ),
      );
      await legacyDb.insert('entries', {
        'id': 'legacy-entry',
        'date': DateTime(2026, 5, 1, 9).toIso8601String(),
        'title': 'Legacy',
        'content': 'Legacy secret content',
        'mood': '📝',
        'image_urls': '[]',
        'tags': '[]',
        'is_archived': 0,
        'is_deleted': 0,
        'updated_at': DateTime(2026, 5, 1, 9).toIso8601String(),
      });
      await legacyDb.close();
      legacyBytes = await File(legacyPath).readAsBytes();
      legacyExists = true;

      final key = base64Encode(List<int>.generate(32, (index) => index));
      final store = SqliteDiaryEntryStore(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      final service = DriveService(
        mockGoogleSignIn,
        testClient: mockClient,
        encryptionKey: key,
        tempDatabaseDirectory: () async => tempDir.path,
      );

      final result = await service.sync(store);

      expect(result.outcome, SyncOutcome.uploaded);
      expect((await store.loadEntries()).map((e) => e.id), ['legacy-entry']);
      expect(legacyExists, isFalse);
      expect(remoteExists, isTrue);
      expect(remoteJsonl, contains('AES-256-GCM'));
      expect(remoteJsonl, isNot(contains('Legacy secret content')));
      expect(File('${tempDir.path}/temp_import.db').existsSync(), isFalse);
    });

    test('a failed legacy import still deletes temp_import.db', () async {
      final tempDir = await Directory.systemTemp.createTemp('legacy_sync_fail');
      addTearDown(() => tempDir.delete(recursive: true));
      legacyBytes = utf8.encode('not a sqlite database');
      legacyExists = true;
      final store = SqliteDiaryEntryStore(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(store.close);
      final service = DriveService(
        mockGoogleSignIn,
        testClient: mockClient,
        tempDatabaseDirectory: () async => tempDir.path,
      );

      await expectLater(service.sync(store), throwsA(anything));

      expect(File('${tempDir.path}/temp_import.db').existsSync(), isFalse);
      expect(legacyExists, isTrue);
    });

    test(
      'a stray legacy diary_backup.db is removed when diary.jsonl exists',
      () async {
        remoteExists = true;
        remoteVersion = '2';
        remoteJsonl = DiaryEntryStore.toJSONL([
          DiaryEntry(
            id: 'remote-1',
            date: DateTime(2026, 5, 1, 9),
            title: 'Remote',
            content: 'Remote content',
            mood: '📝',
          ),
        ]);
        legacyExists = true;
        legacyBytes = [1, 2, 3];
        final store = InMemoryDiaryEntryStore();
        final service = DriveService(mockGoogleSignIn, testClient: mockClient);

        await service.sync(store);

        expect(legacyExists, isFalse);
        expect((await store.loadEntries()).map((e) => e.id), ['remote-1']);
      },
    );

    test(
      'plaintext diary.jsonl is re-encrypted even when the remote version is unchanged',
      () async {
        final key = base64Encode(List<int>.generate(32, (_) => 3));
        final entry = DiaryEntry(
          id: 'legacy-1',
          date: DateTime(2026, 5, 1, 9),
          title: 'Legacy',
          content: 'Legacy plaintext content',
          mood: '📝',
        );
        remoteExists = true;
        remoteVersion = '5';
        remoteJsonl = DiaryEntryStore.toJSONL([entry]);
        SharedPreferences.setMockInitialValues({
          'last_remote_version': '5',
          'last_remote_count': 1,
          'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        });
        final store = InMemoryDiaryEntryStore([entry]);
        final service = DriveService(
          mockGoogleSignIn,
          testClient: mockClient,
          encryptionKey: key,
        );

        final result = await service.sync(store);

        expect(result.outcome, SyncOutcome.uploaded);
        expect(remoteJsonl, contains('AES-256-GCM'));
        expect(remoteJsonl, isNot(contains('Legacy plaintext content')));
      },
    );

    test(
      'legacy plaintext backup remains readable and is re-encrypted',
      () async {
        final key = base64Encode(List<int>.generate(32, (index) => index));
        remoteExists = true;
        remoteVersion = '5';
        remoteJsonl = DiaryEntryStore.toJSONL([
          DiaryEntry(
            id: 'legacy-1',
            date: DateTime(2026, 5, 1, 9),
            title: 'Legacy',
            content: 'Legacy content',
            mood: '📝',
          ),
        ]);
        final store = InMemoryDiaryEntryStore();
        final service = DriveService(
          mockGoogleSignIn,
          testClient: mockClient,
          encryptionKey: key,
        );

        await service.sync(store);

        expect((await store.loadEntries()).single.id, 'legacy-1');
        expect(remoteJsonl, contains('AES-256-GCM'));
        expect(remoteJsonl, isNot(contains('Legacy content')));
      },
    );

    group('local count guard', () {
      DiaryEntry entry(String id, {bool isDeleted = false}) => DiaryEntry(
        id: id,
        date: DateTime(2026, 5, 1, 9),
        title: 'Entry $id',
        content: 'Content $id',
        mood: '📝',
        isDeleted: isDeleted,
        updatedAt: DateTime.utc(2026, 5, 1, 9),
      );

      test(
        'a shrunken local set is merged, not uploaded over the backup',
        () async {
          final service = DriveService(
            mockGoogleSignIn,
            testClient: mockClient,
          );
          await service.sync(
            InMemoryDiaryEntryStore([entry('1'), entry('2'), entry('3')]),
          );
          final prefs = await SharedPreferences.getInstance();
          expect(prefs.getInt('last_remote_count'), 3);

          // Local data was lost (e.g. an interrupted migration) and the user
          // then wrote one new entry, which counts as a local change.
          final emptied = InMemoryDiaryEntryStore();
          await emptied.upsertEntry(
            entry('new').copyWith(updatedAt: DateTime.now().toUtc()),
          );
          await service.sync(emptied);

          final remoteIds = DiaryEntryStore.fromJSONL(
            remoteJsonl!,
          ).map((e) => e.id).toSet();
          expect(remoteIds, {'1', '2', '3', 'new'});
          expect((await emptied.loadEntries()).map((e) => e.id).toSet(), {
            '1',
            '2',
            '3',
            'new',
          });
          expect(prefs.getInt('last_remote_count'), 4);
        },
      );

      test('a shrunken local set without local changes is restored', () async {
        final service = DriveService(mockGoogleSignIn, testClient: mockClient);
        await service.sync(InMemoryDiaryEntryStore([entry('1'), entry('2')]));

        final emptied = InMemoryDiaryEntryStore();
        await service.sync(emptied);

        expect((await emptied.loadEntries()).map((e) => e.id).toSet(), {
          '1',
          '2',
        });
      });

      test('entries emptied from the trash stay deleted', () async {
        final store = InMemoryDiaryEntryStore([
          entry('kept'),
          entry('trashed', isDeleted: true),
        ]);
        final service = DriveService(mockGoogleSignIn, testClient: mockClient);
        await service.sync(store);

        await store.permanentlyDeleteEntries(['trashed']);
        await service.sync(store);

        expect((await store.loadEntries()).map((e) => e.id), ['kept']);
        expect(DiaryEntryStore.fromJSONL(remoteJsonl!).map((e) => e.id), [
          'kept',
        ]);
      });

      test('trashed and purged with no sync in between stays gone', () async {
        final store = InMemoryDiaryEntryStore([entry('kept'), entry('gone')]);
        final service = DriveService(mockGoogleSignIn, testClient: mockClient);
        await service.sync(store);

        // The backup still has 'gone' as a live entry.
        await store.trashEntry('gone', true);
        await store.permanentlyDeleteEntry('gone');
        final prefs = await SharedPreferences.getInstance();
        expect(PurgedEntryLog.load(prefs), {'gone'});

        await service.sync(store);

        expect((await store.loadEntries()).map((e) => e.id), ['kept']);
        expect(DiaryEntryStore.fromJSONL(remoteJsonl!).map((e) => e.id), [
          'kept',
        ]);
        expect(PurgedEntryLog.load(prefs), isEmpty);
      });

      test('no recorded count (first sync after update) merges', () async {
        remoteExists = true;
        remoteVersion = '7';
        remoteJsonl = DiaryEntryStore.toJSONL([entry('remote-only')]);
        SharedPreferences.setMockInitialValues({
          'last_remote_version': '7',
          'last_synced_at': DateTime.utc(2026, 5, 2).toIso8601String(),
        });
        final store = InMemoryDiaryEntryStore([
          entry('local').copyWith(updatedAt: DateTime.now().toUtc()),
        ]);
        final service = DriveService(mockGoogleSignIn, testClient: mockClient);

        await service.sync(store);

        expect(
          DiaryEntryStore.fromJSONL(remoteJsonl!).map((e) => e.id).toSet(),
          {'remote-only', 'local'},
        );
      });
    });

    test(
      'deleteRemoteBackup removes Drive backup and clears sync state',
      () async {
        final store = InMemoryDiaryEntryStore([
          DiaryEntry(
            id: 'entry-1',
            date: DateTime(2026, 5, 1, 9),
            title: 'Entry',
            content: 'Content',
            mood: '😊',
          ),
        ]);
        final service = DriveService(mockGoogleSignIn, testClient: mockClient);
        await service.sync(store);
        expect(remoteExists, isTrue);

        await service.deleteRemoteBackup();

        expect(remoteExists, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('last_synced_at'), isNull);
        expect(prefs.getString('last_remote_etag'), isNull);
        expect(prefs.getString('last_remote_version'), isNull);
        expect(prefs.getInt('last_remote_count'), isNull);
      },
    );
  });
}
