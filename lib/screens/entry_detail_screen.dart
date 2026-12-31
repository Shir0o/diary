import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/diary_entry.dart';
import '../models/mood.dart';
import '../services/theme_service.dart';
import '../config/app_theme.dart';
import '../helpers/font_helper.dart';
import '../widgets/recording_tile.dart';
import 'timeline_screen.dart'; // To reuse DiagonalStripesPainter

class EntryDetailScreen extends StatelessWidget {
  final DiaryEntry entry;
  final ThemeService themeService;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onArchive;

  const EntryDetailScreen({
    super.key,
    required this.entry,
    required this.themeService,
    required this.onEdit,
    required this.onDelete,
    required this.onArchive,
  });

  static Route<void> route({
    required DiaryEntry entry,
    required ThemeService themeService,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
    required VoidCallback onArchive,
  }) {
    return MaterialPageRoute(
      builder: (context) => EntryDetailScreen(
        entry: entry,
        themeService: themeService,
        onEdit: onEdit,
        onDelete: onDelete,
        onArchive: onArchive,
      ),
    );
  }

  Color _getArchiveForeground(Brightness brightness, String palette) {
    if (brightness == Brightness.dark) {
      return AppTheme.getHeadingColor(brightness);
    }
    switch (palette) {
      case 'rose':
        return const Color(0xFF96294E);
      case 'sky':
        return const Color(0xFF1E5B9E);
      case 'sage':
        return const Color(0xFF286A37);
      case 'lilac':
      default:
        return const Color(0xFF4E34B2);
    }
  }

  Color _getArchiveBackground(Brightness brightness, String palette) {
    return brightness == Brightness.dark
        ? AppTheme.getPrimaryColor(palette).withValues(alpha: 0.22)
        : AppTheme.getSoftBg(palette);
  }

  Color _getDeleteBackground(Brightness brightness) {
    return brightness == Brightness.dark
        ? const Color(0xFFE06C88).withValues(alpha: 0.22)
        : const Color(0xFFFBE9F0);
  }

  Color _getDeleteForeground(Brightness brightness) {
    return brightness == Brightness.dark
        ? const Color(0xFFFFC2D1)
        : const Color(0xFF9E254C);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final palette = themeService.themePalette;

    final bgGradient = AppTheme.getScreenBackground(brightness, palette);
    final cardBg = AppTheme.getCardBackground(brightness, palette);
    final headingColor = AppTheme.getHeadingColor(brightness);
    final bodyColor = AppTheme.getBodyColor(brightness);
    final faintColor = AppTheme.getFaintColor(brightness);

    final showPhoto = entry.imageUrls.isNotEmpty;

    return Scaffold(
      backgroundColor: bgGradient.colors.first,
      body: Container(
        decoration: BoxDecoration(gradient: bgGradient),
        child: SafeArea(
          child: Column(
            children: [
              // Custom Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Semantics(
                      button: true,
                      label: 'Back',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(context).pop(),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: cardBg,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.arrow_back_ios_new,
                                  size: 16,
                                  color: headingColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: 'Edit entry',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onEdit,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: cardBg,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: headingColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Detail Scroll View
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Photo Header / Category Badge Container
                      if (showPhoto)
                        Container(
                          height: 210,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: DiagonalStripesPainter(
                                    color1: brightness == Brightness.dark
                                        ? AppTheme.getCardBackground(
                                            brightness,
                                            palette,
                                          )
                                        : const Color(0xFFE7E0F7),
                                    color2: brightness == Brightness.dark
                                        ? AppTheme.getCardBackground2(
                                            brightness,
                                            palette,
                                          )
                                        : const Color(0xFFEFE9FB),
                                    stripeWidth: 10,
                                  ),
                                ),
                              ),
                              // Floating category emoji
                              Positioned(
                                top: 16,
                                left: 16,
                                child: Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(18),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.1,
                                        ),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: ExcludeSemantics(
                                      // Decorative: the entry mood labels it.
                                      child: Text(
                                        entry.mood,
                                        style: const TextStyle(fontSize: 27),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 14,
                                left: 16,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.85),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    entry.imageUrls.first,
                                    style: safeGoogleFont(
                                      'Space Mono',
                                      fontSize: 10,
                                      color: AppTheme.getPhotoLabelColor(),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Container(
                          height: 120,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: brightness == Brightness.dark
                                ? AppTheme.getCardBackground(
                                    brightness,
                                    palette,
                                  )
                                : AppTheme.getSoftBg(palette),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: AppTheme.getHairlineColor(brightness),
                            ),
                          ),
                          child: Center(
                            child: ExcludeSemantics(
                              // Decorative: the mood pill below labels it.
                              child: Text(
                                entry.mood,
                                style: const TextStyle(fontSize: 46),
                              ),
                            ),
                          ),
                        ),

                      // Meta row
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            DateFormat(
                              'EEEE, MMM d · HH:mm',
                            ).format(entry.date),
                            style: safeGoogleFont(
                              'Quicksand',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: faintColor,
                            ),
                          ),
                          if (entry.tags.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.getTagChipColor(
                                  entry.tags.first,
                                  brightness,
                                ),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '#${entry.tags.first}',
                                style: safeGoogleFont(
                                  'Quicksand',
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.getTagColor(
                                    entry.tags.first,
                                    brightness,
                                  ),
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.05),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ExcludeSemantics(
                                  // Decorative: MoodCatalog's label follows it.
                                  child: Text(
                                    entry.mood,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                ),
                                if (MoodCatalog.labelFor(entry.mood) !=
                                    null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    MoodCatalog.labelFor(entry.mood)!,
                                    style: safeGoogleFont(
                                      'Quicksand',
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.getMutedColor(brightness),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Title
                      Text(
                        entry.title,
                        style: safeGoogleFont(
                          'Quicksand',
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: headingColor,
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Location row
                      if (entry.location != null &&
                          entry.location!.isNotEmpty) ...[
                        Row(
                          children: [
                            const ExcludeSemantics(
                              // Decorative: the location text labels the row.
                              child: Text('📍', style: TextStyle(fontSize: 13)),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                entry.location!,
                                style: safeGoogleFont(
                                  'Quicksand',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: faintColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],

                      // Content Body
                      Text(
                        entry.content,
                        style: safeGoogleFont(
                          'Quicksand',
                          fontSize: 15,
                          color: bodyColor,
                          height: 1.65,
                        ),
                      ),
                      for (final recording in entry.recordings)
                        RecordingTile(
                          key: ValueKey(recording.path),
                          recording: recording,
                          onShare: shareRecording,
                        ),
                      const SizedBox(height: 32),

                      // Action Buttons
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              button: true,
                              child: Material(
                                color: _getArchiveBackground(
                                  brightness,
                                  palette,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    onArchive();
                                    Navigator.of(context).pop();
                                  },
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      child: Center(
                                        child: Text(
                                          entry.isArchived
                                              ? 'Unarchive'
                                              : 'Archive',
                                          textAlign: TextAlign.center,
                                          style: safeGoogleFont(
                                            'Quicksand',
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.bold,
                                            color: _getArchiveForeground(
                                              brightness,
                                              palette,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Semantics(
                              button: true,
                              child: Material(
                                color: _getDeleteBackground(brightness),
                                borderRadius: BorderRadius.circular(16),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    onDelete();
                                    Navigator.of(context).pop();
                                  },
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      child: Center(
                                        child: Text(
                                          'Delete',
                                          textAlign: TextAlign.center,
                                          style: safeGoogleFont(
                                            'Quicksand',
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.bold,
                                            color: _getDeleteForeground(
                                              brightness,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
