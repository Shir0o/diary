import 'package:diary/screens/backup_dialogs.dart';
import 'package:diary/services/backup_codec.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late NewBackupKey key;
  late Uint8List backup;

  setUpAll(() async {
    key = await BackupCodec.createKey(
      'correct horse battery',
      params: const KdfParams(memoryKib: KdfParams.minMemoryKib, iterations: 1),
    );
    backup = BackupCodec.encode(key.material, '');
  });

  Future<T?> open<T>(
    WidgetTester tester,
    Future<T?> Function(BuildContext context) show,
  ) async {
    T? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await show(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('a new passphrase needs 12 characters, typed twice', (
    tester,
  ) async {
    String? result;
    await open<String>(
      tester,
      (context) async => result = await showNewPassphraseDialog(context),
    );
    expect(find.textContaining('nobody can recover'), findsOneWidget);

    final first = find.byKey(const Key('backup-passphrase'));
    final second = find.byKey(const Key('backup-passphrase-confirm'));
    await tester.enterText(first, '12345678901');
    await tester.enterText(second, '12345678901');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 12 characters.'), findsOneWidget);

    await tester.enterText(first, 'twelve chars');
    await tester.enterText(second, 'twelve charz');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text("The passphrases don't match."), findsOneWidget);

    await tester.enterText(second, 'twelve chars');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(result, 'twelve chars');
  });

  testWidgets('the recovery code must be confirmed as saved', (tester) async {
    bool? saved;
    await open<bool>(
      tester,
      (context) async =>
          saved = await showRecoveryCodeDialog(context, key.recoveryCode),
    );
    expect(find.text(key.recoveryCode), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Save your recovery code'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(saved, isTrue);
  });

  testWidgets('unlocking with a recovery code rejects a wrong one', (
    tester,
  ) async {
    UnlockResult? result;
    await open<UnlockResult>(
      tester,
      (context) async => result = await showUnlockBackupDialog(context, backup),
    );

    await tester.tap(find.text('Use a recovery code instead'));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('backup-unlock-secret'));
    await tester.enterText(field, 'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA');
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect recovery code.'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(field, key.recoveryCode);
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(result!.usedRecoveryCode, isTrue);
    expect(result!.material!.keyId, key.material.keyId);
  });

  testWidgets('forgot both offers to replace the cloud backup', (tester) async {
    UnlockResult? result;
    await open<UnlockResult>(
      tester,
      (context) async => result = await showUnlockBackupDialog(context, backup),
    );

    await tester.tap(find.text('Forgot both? Replace the cloud backup'));
    await tester.pumpAndSettle();
    expect(result!.replaceRequested, isTrue);
    expect(result!.material, isNull);
  });

  testWidgets('a copied recovery code is cleared, other text is kept', (
    tester,
  ) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        } else if (call.method == 'Clipboard.getData') {
          return {'text': clipboard};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    clipboard = key.recoveryCode;
    await clearRecoveryCodeFromClipboard(key.recoveryCode)();
    expect(clipboard, isEmpty);

    clipboard = 'something else';
    await clearRecoveryCodeFromClipboard(key.recoveryCode)();
    expect(clipboard, 'something else');
  });
}
