import 'package:flutter/material.dart';
import '../services/theme_service.dart';
import '../config/app_theme.dart';
import '../helpers/age_gate.dart';
import '../helpers/font_helper.dart';
import 'info_screen.dart';

class OnboardingScreen extends StatefulWidget {
  final ThemeService themeService;
  final VoidCallback onCompleted;

  const OnboardingScreen({
    super.key,
    required this.themeService,
    required this.onCompleted,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _nameController = TextEditingController(
    text: 'Sarah',
  );
  String _selectedLayout = 'playful';
  final TextEditingController _ageController = TextEditingController();
  bool _ageVerified = false;
  String? _ageError;

  @override
  void dispose() {
    _ageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _submitAge() {
    final error = ageGateValidationError(_ageController.text);
    if (error != null) {
      setState(() => _ageError = error);
      return;
    }

    widget.themeService.setAgeVerified(true);
    setState(() {
      _ageError = null;
      _ageVerified = true;
    });
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    widget.themeService.setUserName(name);
    widget.themeService.setTimelineLayout(_selectedLayout);
    widget.themeService.setOnboardingCompleted(true);
    widget.onCompleted();
  }

  void _openPrivacyPolicy() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => InfoScreen.privacy(
          onBackPressed: () => Navigator.of(routeContext).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final palette = widget.themeService.themePalette;

    if (!_ageVerified) {
      return _buildAgeGate(brightness, palette);
    }

    final bgGradient = AppTheme.getScreenBackground(brightness, palette);
    final cardBg = AppTheme.getCardBackground(brightness, palette);
    final headingColor = AppTheme.getHeadingColor(brightness);
    final bodyColor = AppTheme.getBodyColor(brightness);
    final primaryColor = AppTheme.getPrimaryColor(palette);

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: bgGradient),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(height: 24),
                // Logo/Icon
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    gradient: AppTheme.getAccentGradient(palette),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: primaryColor.withValues(alpha: 0.3),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Text('🌷', style: TextStyle(fontSize: 40)),
                  ),
                ),
                const SizedBox(height: 24),

                // Welcome Title
                Text(
                  "A diary you'll want to open",
                  textAlign: TextAlign.center,
                  style: safeGoogleFont(
                    'Quicksand',
                    color: headingColor,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  "Let's personalize your journal experience.",
                  textAlign: TextAlign.center,
                  style: safeGoogleFont(
                    'Quicksand',
                    color: bodyColor,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 32),

                // Notice at Collection shown before any personal data is entered.
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppTheme.getHairlineColor(brightness),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'NOTICE AT COLLECTION',
                        style: safeGoogleFont(
                          'Space Mono',
                          color: AppTheme.getFaintColor(brightness),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Diary stores the name you enter, your entries, and any photos and voice recordings you add locally on this device. Optional location lookup, dictation, and Google Drive sync send data to OpenStreetMap, your device speech service, or your own Google Drive only when you choose them. If you sign in with Google for Drive sync, we collect your Google profile name, email address, and profile photo. Your display name stays on this device until you change it or delete all data; Google profile details are used only while you are signed in and are not stored by the developer. Location search text and dictation audio are not kept by the developer; dictation audio is handled by your device operating system\'s speech-recognition service (such as Google on Android or Apple on iOS), which may process it on its cloud servers unless on-device recognition is configured or supported on your device. Entries stay on this device until you delete them; Trash auto-deletes after 7, 30, or 90 days when enabled. Cloud backups stay in your Google Drive until you delete all data or disconnect Diary. We do not sell or share your personal information and use no third-party ads, analytics, or cross-site trackers. You can export or delete all data in Settings.',
                        style: safeGoogleFont(
                          'Quicksand',
                          color: bodyColor,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _openPrivacyPolicy,
                        icon: Icon(
                          Icons.privacy_tip_outlined,
                          size: 16,
                          color: primaryColor,
                        ),
                        label: Text(
                          'View Privacy Policy',
                          style: safeGoogleFont(
                            'Quicksand',
                            color: primaryColor,
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(48, 40),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Name Input Section
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "WHAT IS YOUR NAME?",
                        style: safeGoogleFont(
                          'Space Mono',
                          color: AppTheme.getFaintColor(brightness),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _nameController,
                        style: safeGoogleFont(
                          'Quicksand',
                          color: headingColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Enter your name...',
                          hintStyle: TextStyle(
                            color: AppTheme.getFaintColor(brightness),
                          ),
                          border: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: AppTheme.getHairlineColor(brightness),
                            ),
                          ),
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: primaryColor,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Layout Selector Section
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6, bottom: 12),
                    child: Text(
                      "CHOOSE A STARTING LAYOUT",
                      style: safeGoogleFont(
                        'Space Mono',
                        color: AppTheme.getFaintColor(brightness),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),

                // Playful Layout Card
                _buildLayoutCard(
                  id: 'playful',
                  title: 'Cards',
                  description: 'Rounded cards on a dotted thread',
                  previewIcon: '🪁',
                  activeColor: primaryColor,
                  cardBg: cardBg,
                  headingColor: headingColor,
                  bodyColor: bodyColor,
                ),
                const SizedBox(height: 12),

                // Compact Layout Card
                _buildLayoutCard(
                  id: 'compact',
                  title: 'Compact',
                  description: 'Slim rows · scan more at once',
                  previewIcon: '📄',
                  activeColor: primaryColor,
                  cardBg: cardBg,
                  headingColor: headingColor,
                  bodyColor: bodyColor,
                ),
                const SizedBox(height: 12),

                // Hero Layout Card
                _buildLayoutCard(
                  id: 'hero',
                  title: 'Spacious',
                  description: 'One moment at a time · big card',
                  previewIcon: '🖼️',
                  activeColor: primaryColor,
                  cardBg: cardBg,
                  headingColor: headingColor,
                  bodyColor: bodyColor,
                ),
                const SizedBox(height: 12),

                // Feed Layout Card
                _buildLayoutCard(
                  id: 'feed',
                  title: 'Moments',
                  description: 'Two-column · photo-led feed',
                  previewIcon: '🧱',
                  activeColor: primaryColor,
                  cardBg: cardBg,
                  headingColor: headingColor,
                  bodyColor: bodyColor,
                ),
                const SizedBox(height: 40),

                // Continue button
                GestureDetector(
                  onTap: _submit,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      gradient: AppTheme.getAccentGradient(palette),
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                          color: primaryColor.withValues(alpha: 0.4),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'Get Started',
                        style: safeGoogleFont(
                          'Quicksand',
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAgeGate(Brightness brightness, String palette) {
    final bgGradient = AppTheme.getScreenBackground(brightness, palette);
    final cardBg = AppTheme.getCardBackground(brightness, palette);
    final headingColor = AppTheme.getHeadingColor(brightness);
    final bodyColor = AppTheme.getBodyColor(brightness);
    final primaryColor = AppTheme.getPrimaryColor(palette);

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: bgGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AGE CHECK',
                      style: safeGoogleFont(
                        'Space Mono',
                        color: AppTheme.getFaintColor(brightness),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'How old are you?',
                      style: safeGoogleFont(
                        'Quicksand',
                        color: headingColor,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'We ask before you start setting up Diary.',
                      style: safeGoogleFont(
                        'Quicksand',
                        color: bodyColor,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _ageController,
                      keyboardType: TextInputType.number,
                      style: safeGoogleFont(
                        'Quicksand',
                        color: headingColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Enter your age',
                        errorText: _ageError,
                        hintStyle: TextStyle(
                          color: AppTheme.getFaintColor(brightness),
                        ),
                        border: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: AppTheme.getHairlineColor(brightness),
                          ),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: primaryColor, width: 2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    GestureDetector(
                      onTap: _submitAge,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          gradient: AppTheme.getAccentGradient(palette),
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Center(
                          child: Text(
                            'Continue',
                            style: safeGoogleFont(
                              'Quicksand',
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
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

  Widget _buildLayoutCard({
    required String id,
    required String title,
    required String description,
    required String previewIcon,
    required Color activeColor,
    required Color cardBg,
    required Color headingColor,
    required Color bodyColor,
  }) {
    final isSelected = _selectedLayout == id;

    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedLayout = id;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? activeColor : Colors.transparent,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isSelected ? 0.08 : 0.03),
              blurRadius: 15,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            // Preview shape / icon
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: activeColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(previewIcon, style: const TextStyle(fontSize: 22)),
              ),
            ),
            const SizedBox(width: 16),
            // Text Details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: safeGoogleFont(
                      'Quicksand',
                      color: headingColor,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: safeGoogleFont(
                      'Quicksand',
                      color: bodyColor,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            // Custom Radio Circle
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? activeColor
                      : AppTheme.getHairlineColor(Theme.of(context).brightness),
                  width: 2,
                ),
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activeColor,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
