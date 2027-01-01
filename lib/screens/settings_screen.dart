import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/age_gate.dart';
import '../helpers/font_helper.dart';
import '../services/auth_service.dart';
import '../services/backup_codec.dart';
import '../services/backup_key_store.dart';
import '../services/data_rights_service.dart';
import '../services/drive_service.dart';
import '../services/security_service.dart';
import '../services/theme_service.dart';
import '../config/app_theme.dart';
import '../config/app_config.dart';
import '../data/diary_entry_store.dart';
import '../data/sqlite_diary_entry_store.dart';
import '../widgets/skeleton_loader.dart';
import 'backup_dialogs.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback onBackPressed;
  final AuthService authService;
  final SecurityService securityService;
  final ThemeService themeService;
  final DiaryEntryStore entryStore;
  final VoidCallback? onSyncCompleted;
  final ValueChanged<String>? onNavigateToScreen;
  final DataRightsService? dataRightsService;
  final DriveService? driveService;
  final bool isLoading;
  final ValueChanged<bool>? onLockChanged;

  const SettingsScreen({
    super.key,
    required this.onBackPressed,
    required this.authService,
    required this.securityService,
    required this.themeService,
    required this.entryStore,
    this.onSyncCompleted,
    this.onNavigateToScreen,
    this.dataRightsService,
    this.driveService,
    this.isLoading = false,
    this.onLockChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin {
  static const _lastSyncAtKey = 'last_sync_at';

  bool _biometricLock = false;
  bool _autoBackup = true;
  bool _isSyncing = false;
  DateTime? _lastSyncAt;
  late AnimationController _syncAnimationController;
  bool _autoDeleteTrash = true;
  int _trashRetentionDays = 30;
  bool _isExporting = false;
  bool _isDeletingData = false;
  int _encryptionFallbackCount = 0;
  bool _backupKeyReady = false;
  bool _foreignLegacyKept = false;
  bool _isReplacing = false;
  late final TextEditingController _nameController;
  late final DataRightsService _dataRightsService;

  String _safeUserName() {
    try {
      return widget.themeService.userName;
    } catch (_) {
      return 'User';
    }
  }

  String _safePalette() {
    try {
      return widget.themeService.themePalette;
    } catch (_) {
      return 'lilac';
    }
  }

  ThemeMode _safeThemeMode() {
    try {
      return widget.themeService.themeMode;
    } catch (_) {
      return ThemeMode.system;
    }
  }

  StreamSubscription<GoogleSignInAccount?>? _userSub;

  @override
  void initState() {
    super.initState();
    _syncAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    _nameController = TextEditingController(text: _safeUserName());
    _dataRightsService = widget.dataRightsService ?? DataRightsService();
    _loadSettings();
    _userSub = widget.authService.onCurrentUserChanged.listen((user) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _syncAnimationController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final enabled = await widget.securityService.isBiometricLockEnabled;
    final prefs = await SharedPreferences.getInstance();
    final lastSyncIso = prefs.getString(_lastSyncAtKey);
    final autoSyncEnabled =
        prefs.getBool(AuthService.autoSyncPreferenceKey) ?? false;
    final autoDelete = prefs.getBool('auto_delete_trash') ?? true;
    final retentionDays = prefs.getInt('trash_retention_days') ?? 30;
    final fallbackCount =
        prefs.getInt(SqliteDiaryEntryStore.fallbackCountPrefsKey) ?? 0;
    final foreignLegacyKept =
        prefs.getBool(DriveService.legacyForeignKeptKey) ?? false;
    final backupKeyReady = await _hasBackupKey();
    if (mounted) {
      setState(() {
        _backupKeyReady = backupKeyReady;
        _foreignLegacyKept = foreignLegacyKept;
        _encryptionFallbackCount = fallbackCount;
        _biometricLock = enabled;
        _autoBackup = autoSyncEnabled;
        _lastSyncAt = lastSyncIso != null
            ? DateTime.tryParse(lastSyncIso)
            : null;
        _autoDeleteTrash = autoDelete;
        _trashRetentionDays = retentionDays;
      });
    }
  }

  Future<void> _saveLastSyncAt(DateTime value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastSyncAtKey, value.toUtc().toIso8601String());
  }

  Future<void> _toggleBiometricLock(bool enabled) async {
    if (enabled) {
      final canAuth = await widget.securityService.canAuthenticate();
      if (!canAuth) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Biometric authentication is not available'),
            ),
          );
        }
        return;
      }

      final authenticated = await widget.securityService.authenticate();
      if (!authenticated) return;
    }

    await widget.securityService.setBiometricLockEnabled(enabled);
    widget.onLockChanged?.call(enabled);
    if (mounted) {
      setState(() {
        _biometricLock = enabled;
      });
    }
  }

  Future<void> _signInWithAgeGate() async {
    if (!widget.themeService.ageVerified && !await _showAgeGateDialog()) {
      return;
    }
    await widget.authService.signIn();
  }

  Future<bool> _showAgeGateDialog() async {
    final verified = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => const _AgeGateDialog(),
    );
    if (verified != true) return false;
    await widget.themeService.setAgeVerified(true);
    return true;
  }

  void _showNameEditDialog() {
    _nameController.text = widget.themeService.userName;
    showDialog(
      context: context,
      builder: (context) {
        final brightness = Theme.of(context).brightness;
        return AlertDialog(
          backgroundColor: AppTheme.getCardBackground(
            brightness,
            widget.themeService.themePalette,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Edit Name',
            style: safeGoogleFont(
              'Quicksand',
              fontWeight: FontWeight.bold,
              color: AppTheme.getHeadingColor(brightness),
            ),
          ),
          content: TextField(
            controller: _nameController,
            autofocus: true,
            style: safeGoogleFont(
              'Quicksand',
              color: AppTheme.getHeadingColor(brightness),
            ),
            decoration: InputDecoration(
              hintText: 'Enter your name',
              hintStyle: TextStyle(color: AppTheme.getFaintColor(brightness)),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: safeGoogleFont('Quicksand', fontWeight: FontWeight.bold),
              ),
            ),
            TextButton(
              onPressed: () {
                final name = _nameController.text.trim();
                if (name.isNotEmpty) {
                  widget.themeService.setUserName(name);
                  setState(() {});
                }
                Navigator.of(context).pop();
              },
              child: Text(
                'Save',
                style: safeGoogleFont('Quicksand', fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final palette = _safePalette();

    final bgGradient = AppTheme.getScreenBackground(brightness, palette);
    final headingColor = AppTheme.getHeadingColor(brightness);
    final mutedColor = AppTheme.getMutedColor(brightness);

    return Scaffold(
      backgroundColor: bgGradient.colors.first,
      body: Container(
        decoration: BoxDecoration(gradient: bgGradient),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Custom Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Back',
                      onPressed: widget.onBackPressed,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Settings',
                        style: safeGoogleFont(
                          'Quicksand',
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: headingColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Settings scroll list
              Expanded(
                child: widget.isLoading
                    ? const SettingsScreenSkeleton()
                    : Builder(
                        builder: (context) {
                          final user = widget.authService.currentUser;

                          return ListView(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              8,
                              20,
                              24 + MediaQuery.paddingOf(context).bottom,
                            ),
                            children: [
                              _buildSectionHeader('ACCOUNT'),
                              _buildSettingsCard(brightness, palette, [
                                if (user == null)
                                  _buildActionItem(
                                    brightness,
                                    palette,
                                    icon: Icons.login,
                                    title: 'Sign in with Google',
                                    onTap: _signInWithAgeGate,
                                  )
                                else
                                  _buildAccountItem(brightness, palette, user),
                                const Divider(height: 1),
                                Material(
                                  color: Colors.transparent,
                                  child: ListTile(
                                    onTap: _showNameEditDialog,
                                    leading: const Text(
                                      '👋',
                                      style: TextStyle(fontSize: 18),
                                    ),
                                    title: Text(
                                      'Your name',
                                      style: safeGoogleFont(
                                        'Quicksand',
                                        fontWeight: FontWeight.bold,
                                        color: headingColor,
                                      ),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _safeUserName(),
                                          style: safeGoogleFont(
                                            'Quicksand',
                                            color: mutedColor,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.chevron_right,
                                          size: 16,
                                          color: AppTheme.getFaintColor(
                                            brightness,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ]),
                              const SizedBox(height: 10),

                              _buildSectionHeader('SECURITY & APPEARANCE'),
                              _buildSettingsCard(brightness, palette, [
                                _buildToggleItem(
                                  brightness,
                                  palette,
                                  icon: Icons.fingerprint,
                                  title: 'Biometric Lock',
                                  value: _biometricLock,
                                  onChanged: _toggleBiometricLock,
                                ),
                                const Divider(height: 1),
                                _buildDropdownItem(
                                  brightness,
                                  palette,
                                  icon: Icons.palette_outlined,
                                  title: 'Appearance mode',
                                  value: ThemeModeOption.fromMode(
                                    _safeThemeMode(),
                                  ),
                                  items: ThemeModeOption.values,
                                  labelBuilder: (option) => option.label,
                                  onChanged: (ThemeModeOption? newValue) {
                                    if (newValue != null) {
                                      widget.themeService.setThemeMode(
                                        newValue.mode,
                                      );
                                    }
                                  },
                                ),
                              ]),
                              const SizedBox(height: 10),

                              _buildSectionHeader('TRASH & ARCHIVE'),
                              _buildSettingsCard(brightness, palette, [
                                _buildToggleItem(
                                  brightness,
                                  palette,
                                  icon: Icons.auto_delete_outlined,
                                  title: 'Auto-delete Trash',
                                  value: _autoDeleteTrash,
                                  onChanged: (val) async {
                                    final prefs =
                                        await SharedPreferences.getInstance();
                                    await prefs.setBool(
                                      'auto_delete_trash',
                                      val,
                                    );
                                    setState(() {
                                      _autoDeleteTrash = val;
                                    });
                                    widget.onSyncCompleted?.call();
                                  },
                                ),
                                if (_autoDeleteTrash) ...[
                                  const Divider(height: 1),
                                  _buildRetentionPeriodItem(
                                    brightness,
                                    palette,
                                  ),
                                ],
                                const Divider(height: 1),
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.analytics_outlined,
                                  title: 'Analytics',
                                  onTap: () => widget.onNavigateToScreen?.call(
                                    'analytics',
                                  ),
                                ),
                                const Divider(height: 1),
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.photo_library_outlined,
                                  title: 'Media Gallery',
                                  onTap: () =>
                                      widget.onNavigateToScreen?.call('media'),
                                ),
                                const Divider(height: 1),
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.archive_outlined,
                                  title: 'View Archive',
                                  onTap: () => widget.onNavigateToScreen?.call(
                                    'archive',
                                  ),
                                ),
                                const Divider(height: 1),
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.delete_outline,
                                  title: 'View Trash',
                                  onTap: () =>
                                      widget.onNavigateToScreen?.call('trash'),
                                ),
                              ]),
                              const SizedBox(height: 10),

                              _buildSectionHeader('CLOUD SYNC'),
                              _buildCloudBackupCard(
                                brightness,
                                palette,
                                user != null,
                              ),
                              const SizedBox(height: 10),

                              _buildSectionHeader('PRIVACY & DATA'),
                              _buildSettingsCard(brightness, palette, [
                                if (_showEncryptionFallback) ...[
                                  _buildEncryptionFallbackNotice(brightness),
                                  const Divider(height: 1),
                                ],
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.privacy_tip_outlined,
                                  title: 'Privacy Policy',
                                  onTap: () => widget.onNavigateToScreen?.call(
                                    'privacy',
                                  ),
                                ),
                                const Divider(height: 1),
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.download_outlined,
                                  title: 'Export data',
                                  onTap: _exportData,
                                ),
                                const Divider(height: 1),
                                _buildActionItem(
                                  brightness,
                                  palette,
                                  icon: Icons.delete_forever_outlined,
                                  title: 'Delete all data',
                                  onTap: _confirmDeleteAllData,
                                  textColor: Colors.red[600],
                                  iconColor: Colors.red[600],
                                ),
                              ]),
                              const SizedBox(height: 32),
                              _buildFooter(brightness),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRetentionPeriodItem(Brightness brightness, String palette) {
    return _buildDropdownItem<int>(
      brightness,
      palette,
      icon: Icons.timer_outlined,
      title: 'Retention Period',
      value: _trashRetentionDays,
      items: const [7, 30, 90],
      labelBuilder: (days) => '$days days',
      onChanged: (int? newValue) async {
        if (newValue != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('trash_retention_days', newValue);
          setState(() {
            _trashRetentionDays = newValue;
          });
          widget.onSyncCompleted?.call();
        }
      },
    );
  }

  Widget _buildDropdownItem<T>(
    Brightness brightness,
    String palette, {
    required IconData icon,
    required String title,
    required T value,
    required List<T> items,
    required String Function(T) labelBuilder,
    required ValueChanged<T?> onChanged,
  }) {
    final headingColor = AppTheme.getHeadingColor(brightness);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final valueStyle = safeGoogleFont(
      'Quicksand',
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: headingColor,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.getMutedColor(brightness), size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              title,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: headingColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: compact ? 1 : 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<T>(
                  value: value,
                  isExpanded: compact,
                  alignment: AlignmentDirectional.centerEnd,
                  selectedItemBuilder: (context) => items
                      .map(
                        (item) => Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            labelBuilder(item),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: valueStyle,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: onChanged,
                  icon: Icon(Icons.arrow_drop_down, color: headingColor),
                  dropdownColor: AppTheme.getCardBackground(
                    brightness,
                    palette,
                  ),
                  items: items.map((item) {
                    return DropdownMenuItem<T>(
                      value: item,
                      child: Text(
                        labelBuilder(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    final brightness = Theme.of(context).brightness;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Text(
        title,
        style: safeGoogleFont(
          'Space Mono',
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          color: AppTheme.getFaintColor(brightness),
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _buildSettingsCard(
    Brightness brightness,
    String palette,
    List<Widget> children,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  Widget _buildAccountItem(
    Brightness brightness,
    String palette,
    GoogleSignInAccount user,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundImage:
                    (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                    ? NetworkImage(user.photoUrl!)
                    : null,
                child: (user.photoUrl == null || user.photoUrl!.isEmpty)
                    ? const Icon(Icons.person)
                    : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.displayName ?? 'Google User',
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.getHeadingColor(brightness),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email,
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 13,
                        color: AppTheme.getMutedColor(brightness),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        _buildActionItem(
          brightness,
          palette,
          icon: Icons.logout,
          title: 'Sign Out',
          onTap: () async {
            await widget.authService.signOut();
          },
          textColor: Colors.red[600],
          iconColor: Colors.red[600],
        ),
      ],
    );
  }

  /// Encryption has failed this many launches in a row before Settings says so.
  static const _fallbackNoticeThreshold = 3;

  bool get _showEncryptionFallback {
    final store = widget.entryStore;
    return store is SqliteDiaryEntryStore &&
        store.usingPlaintextFallback &&
        _encryptionFallbackCount >= _fallbackNoticeThreshold;
  }

  Widget _buildEncryptionFallbackNotice(Brightness brightness) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_open_outlined, color: Colors.orange[700], size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              "Encryption isn't active yet. Setting it up has failed "
              '$_encryptionFallbackCount times, so your entries are stored '
              'unencrypted on this device for now. Diary tries again each '
              'time it starts.',
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 13,
                color: AppTheme.getHeadingColor(brightness),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionItem(
    Brightness brightness,
    String palette, {
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    Color? textColor,
    Color? iconColor,
  }) {
    final effectiveIconColor = iconColor ?? AppTheme.getMutedColor(brightness);
    final effectiveTextColor =
        textColor ?? AppTheme.getHeadingColor(brightness);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: ConstrainedBox(
        // Keep the 12dp visual padding but guarantee the 48dp minimum tap
        // target (22dp icon + 2x12dp padding is only 46dp).
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: effectiveIconColor, size: 22),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  title,
                  style: safeGoogleFont(
                    'Quicksand',
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: effectiveTextColor,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: AppTheme.getFaintColor(brightness),
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToggleItem(
    Brightness brightness,
    String palette, {
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final headingColor = AppTheme.getHeadingColor(brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.getMutedColor(brightness), size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              title,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: headingColor,
              ),
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppTheme.getPrimaryColor(palette),
          ),
        ],
      ),
    );
  }

  Widget _buildCloudBackupCard(
    Brightness brightness,
    String palette,
    bool isSignedIn,
  ) {
    final headingColor = AppTheme.getHeadingColor(brightness);
    final mutedColor = AppTheme.getMutedColor(brightness);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.getSoftBg(palette),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(
                    Icons.cloud_sync,
                    color: AppTheme.getPrimaryColor(palette),
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Auto-sync',
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: headingColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSignedIn
                          ? 'Keep your diary entries in sync with Google Drive.'
                          : 'Sign in to sync your entries with Google Drive.',
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 13,
                        color: mutedColor,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _autoBackup && isSignedIn,
                onChanged: isSignedIn ? _setAutoSync : null,
                activeThumbColor: AppTheme.getPrimaryColor(palette),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Divider(color: AppTheme.getHairlineColor(brightness), height: 1),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(Icons.history, size: 16, color: mutedColor),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: [
                    Text(
                      'Last sync: ',
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 13.5,
                        color: mutedColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        isSignedIn ? _formatLastSync() : 'Not available',
                        style: safeGoogleFont(
                          'Quicksand',
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: headingColor,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isSignedIn
                  ? () {
                      if (!_isSyncing) _runSync();
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.getPrimaryColor(palette),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9999),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  RotationTransition(
                    turns: _syncAnimationController,
                    child: const Icon(
                      Icons.sync,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isSyncing ? 'Syncing…' : 'Sync now',
                    style: safeGoogleFont(
                      'Quicksand',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isSignedIn && _autoBackup && !_backupKeyReady)
            _buildBackupNotice(
              'Backup is paused. Tap Sync now to set up your backup '
              'passphrase.',
              mutedColor,
            ),
          if (isSignedIn && _foreignLegacyKept)
            _buildBackupNotice(
              'An older backup made by another phone on Diary 0.5.0 is still '
              "in your Google Drive. This phone can't read it. Replace cloud "
              'backup removes it.',
              mutedColor,
            ),
          if (isSignedIn && _backupKeyReady)
            TextButton.icon(
              onPressed: _changePassphrase,
              icon: const Icon(Icons.key_outlined, size: 18),
              label: const Text('Change passphrase and rotate key'),
            ),
          if (isSignedIn)
            TextButton.icon(
              onPressed: _isReplacing || _isSyncing
                  ? null
                  : _confirmReplaceCloudBackup,
              icon: Icon(
                Icons.cloud_upload_outlined,
                size: 18,
                color: Colors.red[600],
              ),
              label: Text(
                'Replace cloud backup with this device',
                style: TextStyle(color: Colors.red[600]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBackupNotice(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        text,
        style: safeGoogleFont('Quicksand', fontSize: 13, color: color),
      ),
    );
  }

  Widget _buildFooter(Brightness brightness) {
    return Column(
      children: [
        Icon(
          Icons.lock_outline,
          size: 22,
          color: AppTheme.getFaintColor(brightness),
        ),
        const SizedBox(height: 8),
        Text(
          'Your entries are stored locally on this device.',
          style: safeGoogleFont(
            'Quicksand',
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: AppTheme.getFaintColor(brightness),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Version ${AppConfig.appVersion}',
          style: safeGoogleFont(
            'Space Mono',
            fontSize: 10,
            color: AppTheme.getFaintColor(brightness),
          ),
        ),
      ],
    );
  }

  Future<void> _exportData() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final file = await _dataRightsService.exportEntries(widget.entryStore);
      await _dataRightsService.shareFile(file);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Data export ready.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Export failed. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _confirmDeleteAllData() async {
    if (_isDeletingData) return;
    final signedIn = widget.authService.currentUser != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete all data?'),
        content: Text(
          signedIn
              ? 'This permanently deletes all diary entries and attachments '
                    'on this device and your Google Drive backup. This cannot '
                    'be undone.'
              : 'This permanently deletes all diary entries and attachments '
                    'on this device. This cannot be undone.\n\nYou are signed '
                    'out, so your Google Drive backup is kept, but this '
                    "device's copy of the backup key is deleted. To restore "
                    'it, sign in and enter your backup passphrase or recovery '
                    'code. To remove it, sign in and delete all data again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red[600]),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final drive = signedIn ? _drive : null;
    var remoteRemains = false;
    setState(() => _isDeletingData = true);
    try {
      try {
        await _dataRightsService.deleteAllData(
          store: widget.entryStore,
          driveService: drive,
        );
      } catch (error) {
        if (!mounted) return;
        if (drive == null || error is! RemoteBackupDeleteException) rethrow;
        final localOnly = await _confirmLocalOnlyDelete();
        if (localOnly != true || !mounted) return;
        remoteRemains = true;
        await _dataRightsService.deleteAllData(
          store: widget.entryStore,
          driveService: drive,
          deleteRemote: false,
        );
      }
      await _finishDeleteAllData(
        signedIn: signedIn,
        remoteRemains: remoteRemains,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete all data. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isDeletingData = false);
    }
  }

  Future<bool?> _confirmLocalOnlyDelete() {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Google Drive backup not deleted'),
        content: const Text(
          "Diary couldn't delete your Google Drive backup. You may be offline "
          'or your Google access may have expired or been revoked.\n\n'
          'If you are offline, reconnect and choose Delete all data again to '
          'retry. If you delete only local data now, your encrypted Google '
          'Drive backup stays in your Google account. To remove it later, '
          'sign in and choose Delete all data again, or revoke Diary\'s '
          'access at Google Account → Security → Third-party apps with '
          'account access (myaccount.google.com/permissions), which removes '
          'its hidden Drive data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red[600]),
            child: const Text('Delete local data only'),
          ),
        ],
      ),
    );
  }

  Future<void> _finishDeleteAllData({
    required bool signedIn,
    required bool remoteRemains,
  }) async {
    await widget.themeService.clearUserName();
    if (mounted) {
      setState(() {
        _lastSyncAt = null;
        _backupKeyReady = false;
        _autoBackup = false;
        _foreignLegacyKept = false;
      });
    }
    widget.onSyncCompleted?.call();
    if (!mounted) return;
    final String message;
    if (!signedIn) {
      message =
          'All data on this device deleted. Your Google Drive backup was not '
          "removed because you're signed out. Sign in and delete again to "
          'remove it.';
    } else if (remoteRemains) {
      message =
          'All data on this device deleted. Your Google Drive backup was not '
          "removed. Sign in and delete all data again, or revoke Diary's "
          'access in your Google Account settings, to remove it.';
    } else {
      message = 'All data deleted.';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  DriveService get _drive =>
      widget.driveService ?? widget.authService.driveService;

  BackupKeyStore get _keyStore => _drive.keyStore;

  Future<bool> _hasBackupKey() async {
    try {
      return await _keyStore.read() != null;
    } catch (_) {
      return false;
    }
  }

  void _showMessage(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _setAutoSync(bool enabled) async {
    // Opt-in: the backup only starts once a passphrase is set or the
    // existing backup is unlocked.
    if (enabled && !await _ensureBackupKey()) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AuthService.autoSyncPreferenceKey, enabled);
    if (!mounted) return;
    setState(() => _autoBackup = enabled);
    if (enabled && !_isSyncing) await _runSync();
  }

  /// Makes sure this device holds the backup key: unlocks the existing cloud
  /// backup, or sets up a new one. Returns false if the user stops.
  Future<bool> _ensureBackupKey() async {
    try {
      if (await _keyStore.read() != null) return true;
      final backup = await _drive.fetchRemoteBackup();
      if (!mounted) return false;
      final ready = backup == null
          ? await _createBackupKey()
          : await _unlockBackup(backup);
      if (mounted) setState(() => _backupKeyReady = ready);
      return ready;
    } catch (error) {
      _showMessage(describeSyncError(error), error: true);
      return false;
    }
  }

  Future<bool> _createBackupKey() async {
    final passphrase = await showNewPassphraseDialog(context);
    if (passphrase == null || !mounted) return false;
    final created = await runWithProgress(
      context,
      'Protecting your backup key…',
      BackupCodec.createKey(passphrase),
    );
    if (!mounted ||
        !await showRecoveryCodeDialog(context, created.recoveryCode)) {
      return false;
    }
    // Stored only after the code was saved, in one write.
    await _keyStore.write(created.material);
    return true;
  }

  Future<bool> _unlockBackup(Uint8List backup) async {
    final result = await showUnlockBackupDialog(context, backup);
    if (result == null || !mounted) return false;
    if (result.replaceRequested) {
      await _confirmReplaceCloudBackup();
      return false;
    }
    var material = result.material!;
    if (result.usedRecoveryCode) {
      // The passphrase was forgotten, so offer to set a new one now.
      final passphrase = await showNewPassphraseDialog(
        context,
        title: 'Set a new backup passphrase',
      );
      if (passphrase != null && mounted) {
        material = await runWithProgress(
          context,
          'Protecting your backup key…',
          BackupCodec.changePassphrase(material, passphrase),
        );
      }
    }
    await _keyStore.write(material);
    return true;
  }

  Future<void> _changePassphrase() async {
    final security = widget.securityService;
    if (await security.canAuthenticate() && !await security.authenticate()) {
      return;
    }
    try {
      final material = await _keyStore.read();
      if (material == null || !mounted) return;
      final passphrase = await showNewPassphraseDialog(
        context,
        title: 'Change passphrase and rotate key',
      );
      if (passphrase == null || !mounted) return;
      final rotated = await runWithProgress(
        context,
        'Creating a new backup key…',
        BackupCodec.rotateKey(material, passphrase),
      );
      if (!mounted) return;

      setState(() => _isSyncing = true);
      _syncAnimationController.repeat();
      final SyncResult result;
      try {
        result = await _drive.rotateBackupKey(
          widget.entryStore,
          rotated.material,
        );
      } finally {
        _syncAnimationController.stop();
        if (mounted) setState(() => _isSyncing = false);
      }
      if (!mounted) return;
      await showRecoveryCodeDialog(
        context,
        rotated.recoveryCode,
        canCancel: false,
      );
      await _applySyncResult(result);
    } catch (error) {
      _showMessage(describeSyncError(error), error: true);
      return;
    }
    _showMessage(
      'Passphrase changed and backup key rotated. Your old passphrase and '
      'recovery code no longer unlock new backups. Other devices will ask '
      'for the new passphrase or recovery code on their next sync.',
    );
  }

  /// Records a completed sync and reminds the rest of the app to reload.
  Future<void> _applySyncResult(SyncResult result) async {
    final syncedAt = result.remoteModified ?? DateTime.now();
    await _saveLastSyncAt(syncedAt);
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _lastSyncAt = syncedAt;
      _foreignLegacyKept =
          prefs.getBool(DriveService.legacyForeignKeptKey) ?? false;
    });
    widget.onSyncCompleted?.call();
  }

  Future<void> _confirmReplaceCloudBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace cloud backup?'),
        content: const Text(
          "Use this when your cloud backup can't be opened: you forgot the "
          'passphrase and the recovery code, or this phone lost its key. '
          "If this phone can't read the cloud backup, it is overwritten with "
          'the entries on this device, and older backups this phone '
          "can't read are deleted once the new one is checked. Entries only "
          "in those backups are lost, and this can't be undone. If this "
          'phone can read the cloud backup, it is merged instead and nothing '
          'is lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red[600]),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isReplacing = true);
    try {
      if (await _keyStore.read() == null) {
        if (!await _createBackupKey()) return;
        if (mounted) setState(() => _backupKeyReady = true);
      }
      final result = await _drive.replaceCloudBackup(widget.entryStore);
      await _applySyncResult(result);
      _showMessage("Cloud backup replaced with this device's entries.");
    } catch (error) {
      _showMessage(describeSyncError(error), error: true);
    } finally {
      if (mounted) setState(() => _isReplacing = false);
    }
  }

  Future<void> _runSync({bool retriedAfterUnlock = false}) async {
    if (!await _ensureBackupKey()) return;
    if (!mounted) return;
    setState(() => _isSyncing = true);
    _syncAnimationController.repeat();
    var unlockAndRetry = false;
    try {
      final result = await _drive.sync(widget.entryStore, interactive: true);
      if (!mounted) return;
      final syncedAt = result.remoteModified ?? DateTime.now();
      await _saveLastSyncAt(syncedAt);
      if (!mounted) return;
      setState(() {
        _lastSyncAt = syncedAt;
      });
      final message = switch (result.outcome) {
        SyncOutcome.uploaded => 'Synced — local changes uploaded.',
        SyncOutcome.downloaded => 'Synced — remote changes downloaded.',
        SyncOutcome.alreadyInSync => 'Already up to date.',
      };

      if (result.outcome == SyncOutcome.downloaded &&
          widget.onSyncCompleted != null) {
        widget.onSyncCompleted!();
      }

      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(
          () => _foreignLegacyKept =
              prefs.getBool(DriveService.legacyForeignKeptKey) ?? false,
        );
      }
      _showMessage(message);
    } on BackupKeyMismatchException {
      // Another device set a new key (Replace cloud backup); unlock it.
      unlockAndRetry = !retriedAfterUnlock;
      if (!unlockAndRetry) {
        _showMessage(describeSyncError(const BackupKeyMismatchException()));
      }
    } catch (error) {
      _showMessage(describeSyncError(error), error: true);
    } finally {
      _syncAnimationController.stop();
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
    if (unlockAndRetry && mounted) {
      try {
        final backup = await _drive.fetchRemoteBackup();
        if (backup == null || !mounted || !await _unlockBackup(backup)) {
          return;
        }
      } catch (error) {
        _showMessage(describeSyncError(error), error: true);
        return;
      }
      await _runSync(retriedAfterUnlock: true);
    }
  }

  String _formatLastSync() {
    final syncAt = _lastSyncAt;
    if (syncAt == null) return 'Never';
    return DateFormat('MMM d, yyyy • h:mm a').format(syncAt);
  }
}

class _AgeGateDialog extends StatefulWidget {
  const _AgeGateDialog();

  @override
  State<_AgeGateDialog> createState() => _AgeGateDialogState();
}

class _AgeGateDialogState extends State<_AgeGateDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final error = ageGateValidationError(_controller.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('How old are you?'),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('We ask before you sign in with Google.'),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                hintText: 'Enter your age',
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _submit, child: const Text('Continue')),
      ],
    );
  }
}
