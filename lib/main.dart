import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/diary_entry_store.dart';
import 'data/sqlite_diary_entry_store.dart';
import 'screens/timeline_screen.dart';
import 'screens/recordings_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/speak_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/analytics_screen.dart';
import 'screens/new_entry_screen.dart';
import 'screens/media_screen.dart';
import 'screens/info_screen.dart';
import 'screens/entry_search_delegate.dart';
import 'screens/archive_screen.dart';
import 'screens/trash_screen.dart';
import 'screens/biometric_lock_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/storage_recovery_screen.dart';
import 'screens/entry_detail_screen.dart';
import 'models/diary_entry.dart';
import 'widgets/side_drawer.dart';
import 'services/auth_service.dart';
import 'services/attachment_vault.dart';
import 'services/data_rights_service.dart';
import 'services/drive_service.dart';
import 'services/encryption_service.dart';
import 'services/security_service.dart';
import 'services/theme_service.dart';
import 'widgets/privacy_cover.dart';
import 'config/app_config.dart';
import 'config/app_theme.dart';
import 'helpers/font_helper.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await dotenv.load(fileName: '.env', isOptional: true);
  await AppConfig.loadAppVersion();
  await _launch();
}

/// Consecutive launches where secure storage failed; after a few, the
/// recovery screen offers a storage reset.
int _unlockFailures = 0;

Future<void> _launch() async {
  // Before any runApp, including the storage recovery screens.
  final securityService = SecurityService();
  await securityService.applyStoredSecureWindow();
  // Best-effort removal of stale plaintext exports/imports from prior runs.
  await DataRightsService().cleanupStaleTemporaryFiles();
  final keyService = EncryptionKeyService();
  final String encryptionKey;
  final SqliteDiaryEntryStore entryStore;
  try {
    encryptionKey = await keyService.getOrCreateKey(
      encryptedDatabaseExists:
          await SqliteDiaryEntryStore.encryptedDatabaseExists(),
    );
    AttachmentVault.configuredKey = encryptionKey;
    _unlockFailures = 0;
    entryStore = SqliteDiaryEntryStore(encryptionKey: encryptionKey);
    // Open (and migrate) before the UI starts, so a database that can't be
    // read shows the recovery screen instead of an endless spinner.
    if (SqliteDiaryEntryStore.supportsSqlCipher) await entryStore.open();
    try {
      await AttachmentVault.shared.migrateLegacyAttachments();
    } catch (error) {
      debugPrint('Could not migrate legacy attachments: $error');
    }
  } on KeyLostException {
    runApp(
      StorageRecoveryApp(
        problem: StorageProblem.keyLost,
        olderCopyAvailable: await SqliteDiaryEntryStore.plaintextBackupExists(),
        onRetry: _launch,
        onStartFresh: _startFresh,
      ),
    );
    return;
  } on KeyUnavailableException catch (error) {
    _unlockFailures++;
    debugPrint('Secure storage unavailable ($_unlockFailures): $error');
    runApp(
      StorageRecoveryApp(
        problem: StorageProblem.keyUnavailable,
        failedAttempts: _unlockFailures,
        onRetry: _launch,
        onResetStorage: () => _resetStorageAndStartFresh(keyService),
      ),
    );
    return;
  } on DatabaseUnreadableException catch (error) {
    debugPrint('Diary database unreadable: $error');
    runApp(
      const StorageRecoveryApp(
        problem: StorageProblem.databaseUnreadable,
        onRetry: _launch,
        onStartFresh: _startFresh,
      ),
    );
    return;
  } catch (error, stackTrace) {
    debugPrint('Diary could not open its storage: $error\n$stackTrace');
    runApp(
      const StorageRecoveryApp(
        problem: StorageProblem.openFailed,
        onRetry: _launch,
      ),
    );
    return;
  }

  final authService = AuthService(encryptionKey: encryptionKey);
  await authService.initialize();
  await authService.silentSignInIfOptedIn();

  final themeService = ThemeService();

  runApp(
    DiaryApp(
      entryStore: entryStore,
      authService: authService,
      securityService: securityService,
      themeService: themeService,
      encryptionKey: encryptionKey,
    ),
  );
}

/// Moves the unreadable database aside (it is kept, not deleted) and opens
/// an empty diary.
Future<void> _startFresh() async {
  await SqliteDiaryEntryStore.moveUnreadableDatabaseAside();
  await _launch();
}

/// For a Keystore key that stays unusable (for example after a
/// device-to-device transfer). Storage is reset first: if the app is killed
/// before the database is moved, the next launch sees "key lost" and still
/// offers Start fresh, so nothing is overwritten.
Future<void> _resetStorageAndStartFresh(EncryptionKeyService keyService) async {
  await keyService.resetStorage();
  if (await SqliteDiaryEntryStore.encryptedDatabaseExists()) {
    await SqliteDiaryEntryStore.moveUnreadableDatabaseAside();
  }
  await _launch();
}

class DiaryApp extends StatefulWidget {
  final DiaryEntryStore? entryStore;
  final AuthService authService;
  final SecurityService securityService;
  final ThemeService themeService;
  final String? encryptionKey;

  const DiaryApp({
    super.key,
    this.entryStore,
    required this.authService,
    required this.securityService,
    required this.themeService,
    this.encryptionKey,
  });

  @override
  State<DiaryApp> createState() => _DiaryAppState();
}

class _DiaryAppState extends State<DiaryApp> with WidgetsBindingObserver {
  bool _lockEnabled = false;
  bool _privacyCoverVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLockEnabled();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadLockEnabled() async {
    final enabled = await widget.securityService.isBiometricLockEnabled;
    if (!mounted) return;
    _lockEnabled = enabled;
    if (!enabled && _privacyCoverVisible) {
      setState(() {
        _privacyCoverVisible = false;
      });
    }
  }

  void _onLockChanged(bool enabled) {
    _lockEnabled = enabled;
    if (!enabled && _privacyCoverVisible) {
      setState(() {
        _privacyCoverVisible = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_privacyCoverVisible) {
        setState(() {
          _privacyCoverVisible = false;
        });
      }
      return;
    }
    if (_lockEnabled && !_privacyCoverVisible) {
      setState(() {
        _privacyCoverVisible = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeService = widget.themeService;
    return ListenableBuilder(
      listenable: themeService,
      builder: (context, _) {
        String palette = 'lilac';
        try {
          palette = themeService.themePalette;
        } catch (_) {}

        ThemeMode mode = ThemeMode.system;
        try {
          mode = themeService.themeMode;
        } catch (_) {}

        bool isOnboardingDone = true;
        try {
          isOnboardingDone =
              themeService.onboardingCompleted && themeService.ageVerified;
        } catch (_) {}

        return MaterialApp(
          title: 'Diary',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.buildTheme(Brightness.light, palette),
          darkTheme: AppTheme.buildTheme(Brightness.dark, palette),
          themeMode: mode,
          builder: (context, child) {
            if (!_privacyCoverVisible) {
              return child ?? const SizedBox.shrink();
            }
            return Stack(
              fit: StackFit.expand,
              children: [?child, const PrivacyCover()],
            );
          },
          home: isOnboardingDone
              ? MainScreen(
                  entryStore:
                      widget.entryStore ??
                      SqliteDiaryEntryStore(
                        encryptionKey: widget.encryptionKey,
                      ),
                  authService: widget.authService,
                  securityService: widget.securityService,
                  themeService: widget.themeService,
                  onLockChanged: _onLockChanged,
                )
              : OnboardingScreen(
                  themeService: widget.themeService,
                  onCompleted: () {},
                ),
        );
      },
    );
  }
}

class MainScreen extends StatefulWidget {
  final DiaryEntryStore entryStore;
  final AuthService authService;
  final SecurityService securityService;
  final ThemeService themeService;
  final bool seedDemoData;
  final ValueChanged<bool>? onLockChanged;

  const MainScreen({
    super.key,
    required this.entryStore,
    required this.authService,
    required this.securityService,
    required this.themeService,
    this.seedDemoData = false,
    this.onLockChanged,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isAuthenticated = false;
  bool _isAuthenticating = false;

  static const List<_MainDestination> _destinations = [
    _MainDestination(drawerIndex: 0, screen: _MainScreen.speak),
    _MainDestination(drawerIndex: 1, screen: _MainScreen.recordings),
    _MainDestination(drawerIndex: 2, screen: _MainScreen.written),
    _MainDestination(drawerIndex: 3, screen: _MainScreen.calendar),
    _MainDestination(drawerIndex: 4, screen: _MainScreen.archive),
    _MainDestination(drawerIndex: 5, screen: _MainScreen.trash),
    _MainDestination(drawerIndex: 6, screen: _MainScreen.media),
    _MainDestination(drawerIndex: 7, screen: _MainScreen.analytics),
    _MainDestination(drawerIndex: 8, screen: _MainScreen.settings),
    _MainDestination(drawerIndex: 9, screen: _MainScreen.help),
    _MainDestination(drawerIndex: 10, screen: _MainScreen.about),
  ];

  _MainScreen _currentScreen = _MainScreen.speak;
  List<DiaryEntry> _entries = [];
  bool _isLoadingEntries = true;
  Timer? _autoSyncTimer;
  bool _autoDeleteTrash = true;
  int _trashRetentionDays = 30;

  void _triggerAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 5), () async {
      final prefs = await SharedPreferences.getInstance();
      final autoSync = prefs.getBool('auto_sync') ?? false;
      final isSignedIn = widget.authService.currentUser != null;
      if (autoSync && isSignedIn) {
        try {
          await widget.authService.driveService.sync(widget.entryStore);
          await _loadEntries();
        } catch (error) {
          debugPrint('Auto-sync failed (${error.runtimeType}).');
        }
      }
    });
  }

  Future<void> _triggerImmediateSync() async {
    final prefs = await SharedPreferences.getInstance();
    final autoSync = prefs.getBool('auto_sync') ?? false;
    final isSignedIn = widget.authService.currentUser != null;
    if (autoSync && isSignedIn) {
      try {
        await widget.authService.driveService.sync(widget.entryStore);
        await _loadEntries();
      } catch (error) {
        debugPrint('Immediate sync failed (${error.runtimeType}).');
      }
    }
  }

  static final List<DiaryEntry> _defaultEntries = [
    DiaryEntry(
      id: '1',
      date: DateTime(2026, 4, 24, 10, 0),
      title: 'Starting a new project',
      content: 'Today I started the Diary app project.',
      mood: '🚀',
      location: 'Home Office',
    ),
    DiaryEntry(
      id: '2',
      date: DateTime(2026, 4, 24, 14, 0),
      title: 'Coffee Break',
      content: 'Had a wonderful cup of coffee.',
      mood: '☕',
      location: 'Local Cafe',
    ),
    DiaryEntry(
      id: '3',
      date: DateTime(2026, 4, 23, 11, 0),
      title: 'Planning phase',
      content: 'Spent the day planning.',
      mood: '📝',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAuthentication();
    _loadEntries();
    _showPlaintextFallbackWarning();
  }

  /// Says so at launch whenever this session fell back to an unencrypted
  /// database, instead of waiting for Settings to mention it.
  void _showPlaintextFallbackWarning() {
    final store = widget.entryStore;
    if (store is! SqliteDiaryEntryStore || !store.usingPlaintextFallback) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final viewPolicy = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Encryption is not active'),
          content: const Text(
            'Diary could not set up encrypted storage on this device, so your '
            'entries are stored unencrypted for this session. Diary tries '
            'again each time it starts. See the Privacy Policy for details.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('View Privacy Policy'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (viewPolicy == true && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (routeContext) => InfoScreen.privacy(
              onBackPressed: () => Navigator.of(routeContext).pop(),
            ),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSyncTimer?.cancel();
    widget.entryStore.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAuthentication();
      _triggerImmediateSync();
    } else if (state == AppLifecycleState.paused) {
      if (_isAuthenticating) return;
      setState(() {
        _isAuthenticated = false;
      });
    }
  }

  Future<void> _checkAuthentication() async {
    final isLocked = await widget.securityService.isBiometricLockEnabled;
    if (!isLocked) {
      final wasAuthenticated = _isAuthenticated;
      setState(() {
        _isAuthenticated = true;
      });
      if (!wasAuthenticated) _showBackupPausedOnce();
      return;
    }

    if (_isAuthenticated || _isAuthenticating) return;

    setState(() {
      _isAuthenticating = true;
    });

    final authenticated = await widget.securityService.authenticate();

    if (mounted) {
      setState(() {
        _isAuthenticated = authenticated;
        _isAuthenticating = false;
      });
      if (authenticated) _showBackupPausedOnce();
    }
  }

  static const _backupPausedNoticeKey = 'backup_v2_paused_notice_shown';

  /// After the update from v0.5.0, sync pauses until the user sets a backup
  /// passphrase. Say so once, if auto-sync was on.
  Future<void> _showBackupPausedOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(AuthService.autoSyncPreferenceKey) ?? false) ||
        (prefs.getBool(_backupPausedNoticeKey) ?? false)) {
      return;
    }
    try {
      if (await widget.authService.driveService.keyStore.read() != null) {
        return;
      }
    } catch (_) {
      return;
    }
    await prefs.setBool(_backupPausedNoticeKey, true);
    if (!mounted) return;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Drive backup is paused'),
        content: const Text(
          'Diary now encrypts your Google Drive backup with a passphrase that '
          'only you know, and keeps it in a hidden app folder. Set up a '
          'passphrase in Settings to resume syncing. Your entries on this '
          'phone are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Later'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
    if (openSettings == true && mounted) {
      setState(() => _currentScreen = _MainScreen.settings);
    }
  }

  Future<void> _loadEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final autoDelete = prefs.getBool('auto_delete_trash') ?? true;
    final retentionDays = prefs.getInt('trash_retention_days') ?? 30;

    if (mounted &&
        (_autoDeleteTrash != autoDelete ||
            _trashRetentionDays != retentionDays)) {
      setState(() {
        _autoDeleteTrash = autoDelete;
        _trashRetentionDays = retentionDays;
      });
    }

    if (autoDelete) {
      final cutoff = DateTime.now().toUtc().subtract(
        Duration(days: retentionDays),
      );
      await widget.entryStore.deleteEntriesDeletedBefore(cutoff);
    }

    if (widget.seedDemoData) {
      await widget.entryStore.seedEntriesIfEmpty(_defaultEntries);
    }
    final entries = await widget.entryStore.loadEntries();

    if (!mounted) return;
    setState(() {
      _entries = entries;
      _isLoadingEntries = false;
    });
  }

  void _openDrawer() {
    _scaffoldKey.currentState?.openDrawer();
  }

  Future<void> _createEntry() async {
    final existingTags = _entries.expand((e) => e.tags).toSet().toList();
    final entry = await Navigator.of(
      context,
    ).push<DiaryEntry>(NewEntryScreen.route(existingTags: existingTags));
    if (entry == null) return;

    await widget.entryStore.upsertEntry(entry);

    setState(() {
      _entries.insert(0, entry);
      _sortEntries();
    });
    _triggerAutoSync();
  }

  Future<void> _editEntry(DiaryEntry entry) async {
    final existingTags = _entries.expand((e) => e.tags).toSet().toList();
    final updatedEntry = await Navigator.of(context).push<DiaryEntry>(
      NewEntryScreen.route(entry: entry, existingTags: existingTags),
    );
    if (updatedEntry == null) return;

    await widget.entryStore.upsertEntry(updatedEntry);

    setState(() {
      final index = _entries.indexWhere((item) => item.id == updatedEntry.id);
      if (index == -1) return;
      _entries[index] = updatedEntry;
      _sortEntries();
    });
    _triggerAutoSync();
  }

  void _showUndoSnackBar({
    required String message,
    required Future<void> Function() onUndo,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await onUndo();
            } catch (_) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Failed to undo action. Please try again.'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            }
          },
        ),
      ),
    );
  }

  Future<void> _deleteEntry(String id) async {
    final index = _entries.indexWhere((item) => item.id == id);
    if (index == -1) return;
    await widget.entryStore.trashEntry(id, true);
    if (!mounted) return;
    setState(() {
      _entries[index] = _entries[index].copyWith(isDeleted: true);
    });
    _triggerAutoSync();

    _showUndoSnackBar(
      message: 'Entry moved to Trash',
      onUndo: () async {
        await widget.entryStore.trashEntry(id, false);
        if (!mounted) return;
        setState(() {
          final idx = _entries.indexWhere((item) => item.id == id);
          if (idx != -1) {
            _entries[idx] = _entries[idx].copyWith(isDeleted: false);
          }
        });
        _triggerAutoSync();
      },
    );
  }

  Future<void> _archiveEntry(String id, bool archived) async {
    final index = _entries.indexWhere((item) => item.id == id);
    if (index == -1) return;
    await widget.entryStore.archiveEntry(id, archived);
    if (!mounted) return;
    setState(() {
      _entries[index] = _entries[index].copyWith(isArchived: archived);
    });
    _triggerAutoSync();

    _showUndoSnackBar(
      message: archived ? 'Entry archived' : 'Entry unarchived',
      onUndo: () async {
        await widget.entryStore.archiveEntry(id, !archived);
        if (!mounted) return;
        setState(() {
          final idx = _entries.indexWhere((item) => item.id == id);
          if (idx != -1) {
            _entries[idx] = _entries[idx].copyWith(isArchived: !archived);
          }
        });
        _triggerAutoSync();
      },
    );
  }

  Future<void> _restoreEntry(String id) async {
    final index = _entries.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final entry = _entries[index];
    final wasArchived = entry.isArchived;
    final wasDeleted = entry.isDeleted;

    await widget.entryStore.archiveEntry(id, false);
    await widget.entryStore.trashEntry(id, false);
    if (!mounted) return;
    setState(() {
      _entries[index] = _entries[index].copyWith(
        isArchived: false,
        isDeleted: false,
      );
    });
    _triggerAutoSync();

    _showUndoSnackBar(
      message: 'Entry restored',
      onUndo: () async {
        if (wasArchived) {
          await widget.entryStore.archiveEntry(id, true);
        }
        if (wasDeleted) {
          await widget.entryStore.trashEntry(id, true);
        }
        if (!mounted) return;
        setState(() {
          final idx = _entries.indexWhere((item) => item.id == id);
          if (idx != -1) {
            _entries[idx] = _entries[idx].copyWith(
              isArchived: wasArchived,
              isDeleted: wasDeleted,
            );
          }
        });
        _triggerAutoSync();
      },
    );
  }

  Future<void> _permanentlyDeleteEntry(String id) async {
    await widget.entryStore.permanentlyDeleteEntry(id);
    if (!mounted) return;
    setState(() {
      _entries.removeWhere((item) => item.id == id);
    });
    _triggerAutoSync();
  }

  Future<void> _emptyTrash() async {
    final deletedIds = _entries
        .where((e) => e.isDeleted)
        .map((e) => e.id)
        .toList();
    if (deletedIds.isEmpty) return;

    await widget.entryStore.permanentlyDeleteEntries(deletedIds);

    if (!mounted) return;
    setState(() {
      _entries.removeWhere((e) => deletedIds.contains(e.id));
    });
    _triggerAutoSync();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Trash emptied successfully'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Adds a new recording, or updates the one that just got a name. The screen
  /// may be gone by now, such as behind the lock screen.
  Future<void> _saveRecording(DiaryEntry entry) async {
    await widget.entryStore.upsertEntry(entry);
    if (!mounted) return;
    setState(() {
      _entries.removeWhere((item) => item.id == entry.id);
      _entries.add(entry);
      _sortEntries();
    });
    _triggerAutoSync();
  }

  void _sortEntries() {
    _entries.sort((a, b) => b.date.compareTo(a.date));
  }

  Future<void> _searchEntries() async {
    final selectedEntry = await showSearch<DiaryEntry?>(
      context: context,
      delegate: EntrySearchDelegate(_entries),
    );
    if (selectedEntry == null) return;
    if (!selectedEntry.isWritten) return _showEntryDetail(selectedEntry);
    await _editEntry(selectedEntry);
  }

  void _showCalendar() {
    setState(() {
      _currentScreen = _MainScreen.calendar;
    });
  }

  void _onItemSelected(int index) {
    final destination = _destinationForDrawerIndex(index);
    if (destination == null) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _currentScreen = destination.screen;
    });
    Navigator.of(context).pop(); // Close drawer
  }

  _MainDestination? _destinationForDrawerIndex(int drawerIndex) {
    final destinationIndex = _destinations.indexWhere(
      (destination) => destination.drawerIndex == drawerIndex,
    );
    return destinationIndex == -1 ? null : _destinations[destinationIndex];
  }

  int get _selectedDrawerIndex {
    final screen = _currentScreen == _MainScreen.privacy
        ? _MainScreen.settings
        : _currentScreen;
    return _destinations
        .firstWhere((destination) => destination.screen == screen)
        .drawerIndex;
  }

  List<DiaryEntry> get _activeEntries =>
      _entries.where((e) => !e.isArchived && !e.isDeleted).toList();

  List<DiaryEntry> get _activeRecordings =>
      _activeEntries.where((e) => e.recordings.isNotEmpty).toList();

  void _goTo(_MainScreen screen) => setState(() => _currentScreen = screen);

  void _goBackToWritten() => _goTo(_MainScreen.written);

  void _goBackToSettings() => _goTo(_MainScreen.settings);

  /// The tab that stays lit on [_currentScreen], which back returns to.
  _MainScreen get _currentTab => switch (_currentScreen) {
    _MainScreen.calendar ||
    _MainScreen.archive ||
    _MainScreen.trash ||
    _MainScreen.media => _MainScreen.written,
    _MainScreen.analytics ||
    _MainScreen.help ||
    _MainScreen.about ||
    _MainScreen.privacy => _MainScreen.settings,
    final tab => tab,
  };

  @override
  Widget build(BuildContext context) {
    if (!_isAuthenticated) {
      return BiometricLockScreen(
        onUnlock: _checkAuthentication,
        isAuthenticating: _isAuthenticating,
        themeService: widget.themeService,
      );
    }

    return PopScope(
      canPop: _currentScreen == _MainScreen.speak,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _goTo(_currentScreen == _currentTab ? _MainScreen.speak : _currentTab);
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: SideDrawer(
          onItemSelected: _onItemSelected,
          selectedIndex: _selectedDrawerIndex,
          authService: widget.authService,
        ),
        bottomNavigationBar: _showTabBar ? _buildFloatingTabBar(context) : null,
        extendBody: true,
        body: AnimatedSwitcher(
          duration: AppTheme.transitionDuration,
          reverseDuration: AppTheme.reverseTransitionDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (Widget child, Animation<double> animation) {
            return FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(
                  begin: AppTheme.scaleSwitcherTransition,
                  end: 1.0,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: KeyedSubtree(
            key: ValueKey<int>(_currentScreen.index),
            child: _buildCurrentScreen(),
          ),
        ),
      ),
    );
  }

  void _showEntryDetail(DiaryEntry entry) {
    Navigator.of(context).push(
      EntryDetailScreen.route(
        entry: entry,
        themeService: widget.themeService,
        onEdit: () {
          Navigator.of(context).pop();
          _editEntry(entry);
        },
        onDelete: () {
          _deleteEntry(entry.id);
        },
        onArchive: () {
          _archiveEntry(entry.id, !entry.isArchived);
        },
      ),
    );
  }

  Widget _buildCurrentScreen() {
    final isLoading = _isLoadingEntries;

    return switch (_currentScreen) {
      _MainScreen.speak => SpeakScreen(
        themeService: widget.themeService,
        onMenuPressed: _openDrawer,
        lastRecording: _activeRecordings.firstOrNull,
        onOpenEntry: _showEntryDetail,
        onSaveEntry: _saveRecording,
      ),
      _MainScreen.recordings => RecordingsScreen(
        entries: _activeRecordings,
        themeService: widget.themeService,
        onMenuPressed: _openDrawer,
        onSearchEntries: _searchEntries,
        onOpenEntry: _showEntryDetail,
      ),
      _MainScreen.written => TimelineScreen(
        isLoading: isLoading,
        entries: _activeEntries.where((e) => e.isWritten).toList(),
        themeService: widget.themeService,
        onMenuPressed: _openDrawer,
        onAddEntry: _createEntry,
        onSearchEntries: _searchEntries,
        onCalendarPressed: _showCalendar,
        onEditEntry: _showEntryDetail,
        onDeleteEntry: _deleteEntry,
        onArchiveEntry: (id) => _archiveEntry(id, true),
        onRefresh: () async {
          final isSignedIn = widget.authService.currentUser != null;
          if (isSignedIn) {
            try {
              await widget.authService.driveService.sync(
                widget.entryStore,
                interactive: true,
              );
              await _loadEntries();
            } catch (error) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(describeSyncError(error)),
                  backgroundColor: Theme.of(context).colorScheme.error,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          }
        },
      ),
      _MainScreen.calendar => CalendarScreen(
        themeService: widget.themeService,
        isLoading: isLoading,
        entries: _entries.where((e) => !e.isDeleted).toList(),
        onBackPressed: _goBackToWritten,
        onSearchEntries: _searchEntries,
        onEditEntry: _showEntryDetail,
      ),
      _MainScreen.archive => ArchiveScreen(
        isLoading: isLoading,
        archivedEntries: _entries
            .where((e) => e.isArchived && !e.isDeleted)
            .toList(),
        onBackPressed: _goBackToWritten,
        onUnarchiveEntry: _restoreEntry,
        onDeleteEntry: _deleteEntry,
      ),
      _MainScreen.trash => TrashScreen(
        isLoading: isLoading,
        deletedEntries: _entries.where((e) => e.isDeleted).toList(),
        onBackPressed: _goBackToWritten,
        onRestoreEntry: _restoreEntry,
        onPermanentlyDeleteEntry: _permanentlyDeleteEntry,
        onEmptyTrash: _emptyTrash,
        autoDeleteEnabled: _autoDeleteTrash,
        retentionDays: _trashRetentionDays,
      ),
      _MainScreen.media => MediaScreen(
        isLoading: isLoading,
        entries: _entries.where((e) => !e.isDeleted).toList(),
        onBackPressed: _goBackToWritten,
        onEntryTap: _showEntryDetail,
      ),
      _MainScreen.analytics => AnalyticsScreen(
        themeService: widget.themeService,
        isLoading: isLoading,
        entries: _entries.where((e) => !e.isDeleted && e.isWritten).toList(),
        onBackPressed: _goBackToSettings,
      ),
      _MainScreen.settings => SettingsScreen(
        isLoading: isLoading,
        onBackPressed: () => _goTo(_MainScreen.speak),
        authService: widget.authService,
        securityService: widget.securityService,
        themeService: widget.themeService,
        entryStore: widget.entryStore,
        onSyncCompleted: _loadEntries,
        onLockChanged: widget.onLockChanged,
        onNavigateToScreen: (screen) {
          setState(() {
            _currentScreen = screen == 'archive'
                ? _MainScreen.archive
                : screen == 'trash'
                ? _MainScreen.trash
                : screen == 'media'
                ? _MainScreen.media
                : screen == 'analytics'
                ? _MainScreen.analytics
                : screen == 'privacy'
                ? _MainScreen.privacy
                : _MainScreen.settings;
          });
        },
      ),
      _MainScreen.help => InfoScreen.help(
        isLoading: isLoading,
        onBackPressed: _goBackToSettings,
      ),
      _MainScreen.about => InfoScreen.about(
        isLoading: isLoading,
        onBackPressed: _goBackToSettings,
      ),
      _MainScreen.privacy => InfoScreen.privacy(
        isLoading: isLoading,
        onBackPressed: _goBackToSettings,
      ),
    };
  }

  bool get _showTabBar {
    return [
      _MainScreen.speak,
      _MainScreen.recordings,
      _MainScreen.written,
      _MainScreen.calendar,
      _MainScreen.analytics,
      _MainScreen.settings,
    ].contains(_currentScreen);
  }

  String _safePalette() {
    try {
      return widget.themeService.themePalette;
    } catch (_) {
      return 'lilac';
    }
  }

  Widget _buildFloatingTabBar(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _safePalette();
    final cardBg = AppTheme.getCardBackground(theme.brightness, palette);

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.only(left: 12, right: 12, bottom: 20),
        height: 64,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
          border: Border.all(
            color: AppTheme.getHairlineColor(theme.brightness),
          ),
        ),
        // Like system tab bars, the labels keep one size; screen readers still
        // read them.
        child: MediaQuery.withNoTextScaling(
          child: Row(
            children: [
              _buildTab('🎙️', _MainScreen.speak, 'Speak'),
              _buildTab('🎧', _MainScreen.recordings, 'Recordings'),
              _buildTab('📖', _MainScreen.written, 'Written'),
              _buildTab('⚙️', _MainScreen.settings, 'Settings'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab(String emoji, _MainScreen screen, String label) {
    final isActive = _currentTab == screen;
    final brightness = Theme.of(context).brightness;
    return Expanded(
      child: Semantics(
        button: true,
        selected: isActive,
        label: label,
        excludeSemantics: true,
        onTap: () => _goTo(screen),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _goTo(screen),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              // Shrinks a long label on a narrow phone.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Opacity(
                      opacity: isActive ? 1.0 : 0.65,
                      child: Text(emoji, style: const TextStyle(fontSize: 20)),
                    ),
                    Text(
                      label,
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 12,
                        fontWeight: isActive
                            ? FontWeight.bold
                            : FontWeight.w600,
                        color: isActive
                            ? AppTheme.getHeadingColor(brightness)
                            : AppTheme.getMutedColor(brightness),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MainDestination {
  final int drawerIndex;
  final _MainScreen screen;

  const _MainDestination({required this.drawerIndex, required this.screen});
}

enum _MainScreen {
  speak,
  recordings,
  written,
  calendar,
  archive,
  trash,
  media,
  analytics,
  settings,
  help,
  about,
  privacy,
}
