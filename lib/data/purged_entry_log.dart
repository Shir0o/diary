import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ids of entries removed for good on this device (emptied from the trash or
/// purged) since the last upload. Sync drops them from the downloaded backup
/// so a merge can't bring them back.
class PurgedEntryLog {
  static const prefsKey = 'purged_entry_ids';

  /// Best effort: a failure here must not block the delete itself.
  static Future<void> record(Iterable<String> ids) async {
    if (ids.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getStringList(prefsKey) ?? const <String>[];
      await prefs.setStringList(prefsKey, {...current, ...ids}.toList());
    } catch (error) {
      debugPrint('Could not record purged entry ids: $error');
    }
  }

  static Set<String> load(SharedPreferences prefs) =>
      (prefs.getStringList(prefsKey) ?? const <String>[]).toSet();

  /// Forgets [ids] once an upload without them has succeeded. Ids recorded
  /// while that upload ran are kept.
  static Future<void> clear(SharedPreferences prefs, Set<String> ids) async {
    if (ids.isEmpty) return;
    final remaining = load(prefs).difference(ids);
    if (remaining.isEmpty) {
      await prefs.remove(prefsKey);
    } else {
      await prefs.setStringList(prefsKey, remaining.toList());
    }
  }
}
