import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/preset_tunings.dart';
import '../models/music_theory.dart';
import '../models/tuner_settings.dart';
import '../models/tuning.dart';

/// Everything worth keeping between app launches.
class TunerSnapshot {
  const TunerSnapshot({
    required this.settings,
    required this.activeTuningId,
    required this.favoriteIds,
    required this.customTunings,
  });

  final TunerSettings settings;
  final String activeTuningId;
  final Set<String> favoriteIds;
  final List<Tuning> customTunings;
}

/// Small persistence port so the controller stays testable.
abstract interface class TunerStore {
  Future<TunerSnapshot?> load();
  Future<void> save(TunerSnapshot snapshot);
}

/// Stores one JSON blob in shared preferences.
class SharedPrefsTunerStore implements TunerStore {
  static const _key = 'tuner_state_v1';

  @override
  Future<TunerSnapshot?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.get(_key);
    if (raw is! String) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      return TunerSnapshotCodec.decode(map.cast<String, dynamic>());
    } catch (_) {
      // Corrupted blob: start fresh rather than crash.
      return null;
    }
  }

  @override
  Future<void> save(TunerSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(TunerSnapshotCodec.encode(snapshot)),
    );
  }
}

/// JSON (de)serialisation with defensive defaults for every field.
abstract final class TunerSnapshotCodec {
  static Map<String, dynamic> encode(TunerSnapshot snapshot) {
    final settings = snapshot.settings;
    return <String, dynamic>{
      'settings': <String, dynamic>{
        'a4Hz': settings.a4Hz,
        'toleranceCents': settings.toleranceCents,
        'notation': settings.notation.name,
        'showHz': settings.showHz,
        'showActionHint': settings.showActionHint,
        'hapticsEnabled': settings.hapticsEnabled,
        'feedbackSoundEnabled': settings.feedbackSoundEnabled,
      },
      'activeTuningId': snapshot.activeTuningId,
      'favoriteIds': snapshot.favoriteIds.toList(),
      'customTunings': [
        for (final tuning in snapshot.customTunings)
          <String, dynamic>{
            'id': tuning.id,
            'name': tuning.name,
            'stringMidis': tuning.stringMidis,
            'isBass': tuning.isBass,
          },
      ],
    };
  }

  static TunerSnapshot decode(Map<String, dynamic> map) {
    final rawSettings = map['settings'] is Map
        ? (map['settings'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};

    double asDouble(Object? value, double fallback) =>
        value is num && value.isFinite ? value.toDouble() : fallback;
    bool asBool(Object? value, bool fallback) =>
        value is bool ? value : fallback;

    final notationName = rawSettings['notation'];
    final notation = Notation.values.firstWhere(
      (n) => n.name == notationName,
      orElse: () => Notation.letter,
    );
    final settings = TunerSettings(
      a4Hz: asDouble(rawSettings['a4Hz'], 440).clamp(430, 450).toDouble(),
      toleranceCents: asDouble(
        rawSettings['toleranceCents'],
        5,
      ).round().clamp(1, 15),
      notation: notation,
      showHz: asBool(rawSettings['showHz'], true),
      showActionHint: asBool(rawSettings['showActionHint'], true),
      hapticsEnabled: asBool(rawSettings['hapticsEnabled'], true),
      feedbackSoundEnabled: asBool(rawSettings['feedbackSoundEnabled'], false),
    );

    final favoriteIds = <String>{
      if (map['favoriteIds'] is List)
        ...(map['favoriteIds'] as List).whereType<String>(),
    };

    final customTunings = <Tuning>[];
    final ids = {for (final preset in PresetTunings.all) preset.id};
    if (map['customTunings'] is List) {
      for (final item in map['customTunings'] as List) {
        if (item is! Map) continue;
        final id = item['id'];
        final name = item['name'];
        final midis = item['stringMidis'];
        if (id is! String || name is! String || midis is! List) continue;
        if (id.trim().isEmpty ||
            name.trim().isEmpty ||
            midis.length < 4 ||
            midis.length > 9) {
          continue;
        }
        // Never drop just one bad note: that would silently renumber strings.
        if (midis.any(
          (n) => n is! num || !n.isFinite || n < 0 || n > 127 || n != n.round(),
        )) {
          continue;
        }
        if (!ids.add(id)) continue;
        final parsed = midis.cast<num>().map((n) => n.toInt());
        customTunings.add(
          Tuning(
            id: id,
            name: name,
            stringMidis: List<int>.unmodifiable(parsed),
            isCustom: true,
            isBass: item['isBass'] == true,
          ),
        );
      }
    }

    final activeTuningId = map['activeTuningId'] is String
        ? map['activeTuningId'] as String
        : PresetTunings.standardEId;

    return TunerSnapshot(
      settings: settings,
      activeTuningId: activeTuningId,
      favoriteIds: favoriteIds,
      customTunings: customTunings,
    );
  }
}
