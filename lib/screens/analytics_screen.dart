import 'package:flutter/material.dart';
import '../models/diary_entry.dart';
import '../models/mood.dart';
import '../services/theme_service.dart';
import '../config/app_theme.dart';
import '../helpers/font_helper.dart';
import '../helpers/analytics_helper.dart';
import '../widgets/skeleton_loader.dart';

class AnalyticsScreen extends StatefulWidget {
  final ThemeService? themeService;
  final List<DiaryEntry> entries;
  final DateTime? referenceDate;
  final VoidCallback onBackPressed;
  final bool isLoading;

  const AnalyticsScreen({
    super.key,
    this.themeService,
    required this.entries,
    this.referenceDate,
    required this.onBackPressed,
    this.isLoading = false,
  });

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  static const double _statSpacing = 16;

  /// Minimum width a HIGHLIGHTS tile needs at 1.0x text scale before its
  /// label and value start to truncate.
  static const double _minStatTileWidth = 130;

  AnalyticsRange _selectedRange = AnalyticsRange.allTime;

  List<DiaryEntry> get _filteredEntries =>
      _selectedRange.filter(widget.entries, relativeTo: widget.referenceDate);

  int _calculateTotalWords(List<DiaryEntry> entries) {
    return entries.fold<int>(0, (sum, entry) {
      final words = entry.content
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty);
      return sum + words.length;
    });
  }

  String _calculateAverageMood(List<DiaryEntry> entries) {
    if (entries.isEmpty) return '📝';
    final Map<String, int> counts = {};
    for (var entry in entries) {
      counts[entry.mood] = (counts[entry.mood] ?? 0) + 1;
    }
    String bestMood = '📝';
    int maxCount = 0;
    counts.forEach((mood, count) {
      if (count > maxCount) {
        maxCount = count;
        bestMood = mood;
      }
    });
    return bestMood;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    String palette = 'lilac';
    try {
      palette = widget.themeService?.themePalette ?? 'lilac';
    } catch (_) {}

    final bgGradient = AppTheme.getScreenBackground(brightness, palette);
    final headingColor = AppTheme.getHeadingColor(brightness);

    final filtered = _filteredEntries;
    final totalEntries = AnalyticsHelper.calculateTotalEntries(filtered);
    final streak = AnalyticsHelper.calculateCurrentStreak(
      filtered,
      relativeTo: widget.referenceDate,
    );
    final totalWords = _calculateTotalWords(filtered);
    final avgMood = _calculateAverageMood(filtered);
    final avgMoodLabel = MoodCatalog.labelFor(avgMood);

    final moodDist = AnalyticsHelper.calculateMoodDistribution(filtered);
    final tagDist = AnalyticsHelper.calculateTagDistribution(filtered);
    final weeklyActivity = AnalyticsHelper.getWeeklyActivity(
      filtered,
      relativeTo: widget.referenceDate,
    );
    final insight = AnalyticsHelper.describeInsight(
      widget.entries,
      range: _selectedRange,
      relativeTo: widget.referenceDate,
    );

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
                    Semantics(
                      button: true,
                      label: 'Back',
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onBackPressed,
                          child: Center(
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppTheme.getCardBackground(
                                  brightness,
                                  palette,
                                ),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Center(
                                child: Icon(Icons.arrow_back, size: 18),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Text(
                      'Analytics',
                      style: safeGoogleFont(
                        'Quicksand',
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: headingColor,
                      ),
                    ),
                  ],
                ),
              ),

              // Scrollable Body
              Expanded(
                child: widget.isLoading
                    ? const AnalyticsScreenSkeleton()
                    : ListView(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          8,
                          20,
                          24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        children: [
                          _buildRangeSelector(brightness, palette),
                          const SizedBox(height: 8),

                          _buildSectionHeader('HIGHLIGHTS', brightness),
                          const SizedBox(height: 6),
                          _buildHighlightsCard(
                            brightness,
                            palette,
                            totalEntries,
                            totalWords,
                            streak,
                            avgMood,
                            avgMoodLabel,
                          ),
                          const SizedBox(height: 12),

                          _buildSectionHeader('Mood Distribution', brightness),
                          const SizedBox(height: 6),
                          _buildMoodDistributionCard(
                            brightness,
                            palette,
                            moodDist,
                          ),
                          const SizedBox(height: 12),

                          _buildSectionHeader('POPULAR TAGS', brightness),
                          const SizedBox(height: 6),
                          _buildPopularTagsCard(
                            brightness,
                            palette,
                            tagDist,
                            totalEntries,
                          ),
                          const SizedBox(height: 12),

                          _buildSectionHeader('Weekly Activity', brightness),
                          const SizedBox(height: 6),
                          _buildWeeklyActivityCard(
                            brightness,
                            palette,
                            weeklyActivity,
                          ),
                          const SizedBox(height: 12),

                          _buildSectionHeader('Insight', brightness),
                          const SizedBox(height: 6),
                          _buildInsightCard(brightness, palette, insight),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// WCAG AA (>= 4.5:1) selection fill for the filter chips. White ink on the
  /// raw lilac accent gradient only reaches ~3.8:1, so the selected chip uses
  /// the same palette hue deepened toward black; in both themes it then keeps
  /// the lilac identity while clearing 4.5:1 white text contrast.
  LinearGradient _selectedChipGradient(String palette) {
    Color deepen(Color color) => Color.lerp(color, Colors.black, 0.35)!;
    return LinearGradient(
      colors: [
        deepen(AppTheme.getPrimaryColor(palette)),
        deepen(AppTheme.getSecondaryColor(palette)),
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }

  Widget _buildSectionHeader(String title, Brightness brightness) {
    return Text(
      title,
      style: safeGoogleFont(
        'Space Mono',
        color: AppTheme.getFaintColor(brightness),
        fontSize: 12,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildRangeSelector(Brightness brightness, String palette) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: AnalyticsRange.values.map((range) {
        final isSelected = _selectedRange == range;
        return Semantics(
          button: true,
          selected: isSelected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() {
                _selectedRange = range;
              });
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  gradient: isSelected ? _selectedChipGradient(palette) : null,
                  color: isSelected
                      ? null
                      : AppTheme.getCardBackground(brightness, palette),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: AppTheme.getPrimaryColor(
                              palette,
                            ).withValues(alpha: 0.25),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : [],
                  border: isSelected
                      ? null
                      : Border.all(
                          color: AppTheme.getHairlineColor(brightness),
                        ),
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    range.label,
                    style: safeGoogleFont(
                      'Quicksand',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isSelected
                          ? Colors.white
                          : AppTheme.getMutedColor(brightness),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildHighlightsCard(
    Brightness brightness,
    String palette,
    int totalEntries,
    int totalWords,
    int streak,
    String avgMood,
    String? avgMoodLabel,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScaler = MediaQuery.textScalerOf(context);
          final columnWidth = (constraints.maxWidth - _statSpacing) / 2;

          // 'Current Streak' and '13 words' need roughly 130dp at 1.0x, so the
          // 2x2 grid only holds while the scaled text still fits one column.
          // Below that (e.g. 320dp @ 1.6x) stack the tiles instead of
          // ellipsizing labels and values mid-word.
          final singleColumn =
              columnWidth < _minStatTileWidth * textScaler.scale(1);

          final tiles = <Widget>[
            _buildStatItem(brightness, 'Total Entries', '$totalEntries', '📝'),
            _buildStatItem(
              brightness,
              'Total words',
              '$totalWords words',
              '✍️',
            ),
            _buildStatItem(brightness, 'Current Streak', '$streak days', '🔥'),
            _buildStatItem(
              brightness,
              'Average mood',
              avgMoodLabel == null ? avgMood : '$avgMoodLabel $avgMood',
              '🎭',
            ),
          ];

          if (singleColumn) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: _statSpacing),
                  tiles[i],
                ],
              ],
            );
          }

          return Column(
            children: [
              _buildStatRow(tiles[0], tiles[1]),
              const SizedBox(height: _statSpacing),
              _buildStatRow(tiles[2], tiles[3]),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatRow(Widget first, Widget second) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: first),
          const SizedBox(width: _statSpacing),
          Expanded(child: second),
        ],
      ),
    );
  }

  Widget _buildStatItem(
    Brightness brightness,
    String label,
    String value,
    String emoji,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Text(emoji, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                softWrap: true,
                style: safeGoogleFont(
                  'Quicksand',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.getFaintColor(brightness),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value,
          softWrap: true,
          style: safeGoogleFont(
            'Quicksand',
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: AppTheme.getHeadingColor(brightness),
          ),
        ),
      ],
    );
  }

  Widget _buildMoodDistributionCard(
    Brightness brightness,
    String palette,
    Map<String, int> moodDist,
  ) {
    final themePrimary = AppTheme.getPrimaryColor(palette);
    final moods = moodDist.keys.where((k) => (moodDist[k] ?? 0) > 0).toList();
    final total = moodDist.values.fold<int>(0, (sum, count) => sum + count);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
      ),
      child: moods.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  _selectedRange.periodLabel == null
                      ? 'No moods logged yet.'
                      : 'No moods logged ${_selectedRange.periodLabel}.',
                  style: safeGoogleFont(
                    'Quicksand',
                    fontSize: 13,
                    color: AppTheme.getFaintColor(brightness),
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Column(
              children: moods.map((mood) {
                final count = moodDist[mood] ?? 0;
                final double pct = total == 0 ? 0.0 : count / total;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 32,
                        child: Text(mood, style: const TextStyle(fontSize: 20)),
                      ),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: LinearProgressIndicator(
                            value: pct,
                            backgroundColor: AppTheme.getChipColor(brightness),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              themePrimary,
                            ),
                            minHeight: 10,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 32,
                        child: Text(
                          '${(pct * 100).toInt()}%',
                          style: safeGoogleFont(
                            'Space Mono',
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.getMutedColor(brightness),
                          ),
                          textAlign: Alignment.centerRight.x == 1.0
                              ? TextAlign.right
                              : TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildWeeklyActivityCard(
    Brightness brightness,
    String palette,
    List<DayActivity> activity,
  ) {
    final total = activity.fold<int>(0, (sum, day) => sum + day.count);
    final maxCount = activity.fold<int>(
      0,
      (max, day) => day.count > max ? day.count : max,
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
      ),
      child: total == 0
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'No entries in the last 7 days.',
                  style: safeGoogleFont(
                    'Quicksand',
                    fontSize: 13,
                    color: AppTheme.getFaintColor(brightness),
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : SizedBox(
              height: 130,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: activity.map((day) {
                  final ratio = maxCount == 0 ? 0.0 : day.count / maxCount;
                  final weekdayName = weekdayNames[day.date.weekday - 1];
                  return Semantics(
                    label:
                        '$weekdayName: ${day.count} '
                        '${day.count == 1 ? 'entry' : 'entries'}',
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          width: 22,
                          height: 8 + 80 * ratio,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                AppTheme.getPrimaryColor(palette),
                                AppTheme.getSecondaryColor(palette),
                              ],
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                            ),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(8),
                              bottom: Radius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          weekdayName.substring(0, 1),
                          style: safeGoogleFont(
                            'Space Mono',
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.getFaintColor(brightness),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
    );
  }

  Widget _buildInsightCard(
    Brightness brightness,
    String palette,
    String insight,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('💡', style: TextStyle(fontSize: 20)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              insight,
              style: safeGoogleFont(
                'Quicksand',
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.getMutedColor(brightness),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPopularTagsCard(
    Brightness brightness,
    String palette,
    Map<String, int> tagDist,
    int total,
  ) {
    final sortedTags = tagDist.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    if (sortedTags.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.getCardBackground(brightness, palette),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTheme.getHairlineColor(brightness)),
        ),
        child: Center(
          child: Text(
            _selectedRange.periodLabel == null
                ? 'No tags yet. Add tags to an entry to see them here.'
                : 'No tags on entries ${_selectedRange.periodLabel}.',
            style: safeGoogleFont(
              'Quicksand',
              color: AppTheme.getFaintColor(brightness),
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final maxCount = sortedTags.first.value;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.getCardBackground(brightness, palette),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(color: AppTheme.getHairlineColor(brightness)),
      ),
      child: Column(
        children: sortedTags.take(5).map((entry) {
          final tag = entry.key;
          final count = entry.value;
          final double pct = maxCount == 0 ? 0.0 : count / maxCount;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(
                    '#$tag',
                    style: safeGoogleFont(
                      'Quicksand',
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.getMutedColor(brightness),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LinearProgressIndicator(
                      value: pct,
                      backgroundColor: AppTheme.getChipColor(brightness),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF7A63C9),
                      ),
                      minHeight: 10,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 24,
                  child: Text(
                    '$count',
                    style: safeGoogleFont(
                      'Space Mono',
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.getFaintColor(brightness),
                    ),
                    textAlign: Alignment.centerRight.x == 1.0
                        ? TextAlign.right
                        : TextAlign.center,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}
