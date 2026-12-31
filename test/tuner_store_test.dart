import 'package:afinador/models/music_theory.dart';
import 'package:afinador/models/tuner_settings.dart';
import 'package:afinador/models/tuning.dart';
import 'package:afinador/services/tuner_store.dart';
import 'package:afinador/state/tuner_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TunerSnapshot _sampleSnapshot() {
  return TunerSnapshot(
    settings: const TunerSettings(
      a4Hz: 442,
      toleranceCents: 8,
      notation: Notation.solfege,
      showHz: false,
      showActionHint: false,
      hapticsEnabled: false,
      feedbackSoundEnabled: true,
    ),
    activeTuningId: 'drop-d',
    favoriteIds: {'drop-d', 'custom-1'},
    customTunings: const [
      Tuning(
        id: 'custom-1',
        name: 'Minha',
        stringMidis: [38, 45, 50, 55],
        isCustom: true,
      ),
    ],
  );
}

class _MemoryStore implements TunerStore {
  TunerSnapshot? saved;

  @override
  Future<TunerSnapshot?> load() async => saved;

  @override
  Future<void> save(TunerSnapshot snapshot) {
    saved = snapshot;
    return Future.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('codec', () {
    test('malformed notes and duplicate IDs cannot shadow a valid tuning', () {
      Map<String, Object> tuning(String id, List<Object> notes) => {
        'id': id,
        'name': 'Local',
        'stringMidis': notes,
      };
      const valid = [38, 45, 50, 55];
      final snapshot = TunerSnapshotCodec.decode({
        'settings': {'toleranceCents': double.infinity},
        'customTunings': [
          tuning('standard-e', valid),
          tuning('bad', [38, 'D', 45, 50, 55]),
          tuning('far', [38, 45, 50, 999]),
          tuning('local', valid),
          tuning('local', valid),
        ],
      });
      expect(snapshot.settings.toleranceCents, 5);
      expect(snapshot.customTunings.single.id, 'local');
      expect(snapshot.customTunings.single.stringMidis, valid);
    });

    test('round-trips every field', () {
      final encoded = TunerSnapshotCodec.encode(_sampleSnapshot());
      final decoded = TunerSnapshotCodec.decode(encoded);
      expect(decoded.settings.a4Hz, 442);
      expect(decoded.settings.toleranceCents, 8);
      expect(decoded.settings.notation, Notation.solfege);
      expect(decoded.settings.showHz, isFalse);
      expect(decoded.settings.showActionHint, isFalse);
      expect(decoded.settings.hapticsEnabled, isFalse);
      expect(decoded.settings.feedbackSoundEnabled, isTrue);
      expect(decoded.activeTuningId, 'drop-d');
      expect(decoded.favoriteIds, {'drop-d', 'custom-1'});
      expect(decoded.customTunings.single.name, 'Minha');
      expect(decoded.customTunings.single.stringMidis, [38, 45, 50, 55]);
      expect(decoded.customTunings.single.isCustom, isTrue);
    });

    test('falls back to defaults on empty or invalid data', () {
      final decoded = TunerSnapshotCodec.decode({
        'settings': {'a4Hz': 'lixo', 'toleranceCents': 999, 'notation': 'x'},
        'customTunings': [
          {
            'id': 'bad',
            'name': 'Sem cordas',
            'stringMidis': [1, 2],
          },
        ],
      });
      expect(decoded.settings.a4Hz, 440);
      expect(decoded.settings.toleranceCents, 15);
      expect(decoded.settings.notation, Notation.letter);
      expect(decoded.settings.hapticsEnabled, isTrue);
      expect(decoded.settings.feedbackSoundEnabled, isFalse);
      expect(decoded.customTunings, isEmpty);
      expect(decoded.activeTuningId, 'standard-e');
    });
  });

  group('SharedPrefsTunerStore', () {
    test('a wrong preference type cannot block startup', () async {
      SharedPreferences.setMockInitialValues({'tuner_state_v1': false});
      expect(await SharedPrefsTunerStore().load(), isNull);
    });

    test('returns null when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final store = SharedPrefsTunerStore();
      expect(await store.load(), isNull);
    });

    test('save then load round-trips', () async {
      SharedPreferences.setMockInitialValues({});
      final store = SharedPrefsTunerStore();
      await store.save(_sampleSnapshot());
      final loaded = (await store.load())!;
      expect(loaded.activeTuningId, 'drop-d');
      expect(loaded.settings.a4Hz, 442);
      expect(loaded.customTunings.length, 1);
    });

    test('corrupted JSON is ignored', () async {
      SharedPreferences.setMockInitialValues({'tuner_state_v1': '{not json'});
      final store = SharedPrefsTunerStore();
      expect(await store.load(), isNull);
    });
  });

  group('controller persistence', () {
    test('changes survive a restart via restore()', () async {
      final store = _MemoryStore();

      final first = TunerController(store: store);
      first.setA4(444);
      first.toggleFavorite('drop-d');
      first.addCustomTuning(name: 'Minha', stringMidis: const [38, 45, 50, 55]);
      first.selectTuning('drop-d');
      first.dispose();

      final second = TunerController(store: store);
      await second.restore();
      expect(second.settings.a4Hz, 444);
      expect(second.activeTuning.id, 'drop-d');
      expect(
        second.tunings.firstWhere((t) => t.id == 'drop-d').isFavorite,
        isTrue,
      );
      final custom = second.tunings.where((t) => t.isCustom).toList();
      expect(custom.single.name, 'Minha');
      expect(custom.single.stringMidis, [38, 45, 50, 55]);
      second.dispose();
    });
  });
}
