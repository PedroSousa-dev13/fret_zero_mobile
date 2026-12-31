import 'dart:typed_data';

import 'package:afinador/services/tone_synth.dart';
import 'package:flutter_test/flutter_test.dart';

String _ascii(Uint8List bytes, int offset, int length) {
  return String.fromCharCodes(bytes.sublist(offset, offset + length));
}

void main() {
  group('reference tone WAV', () {
    test('has a valid 16-bit mono RIFF header', () {
      final wav = buildReferenceToneWav(110);
      final data = ByteData.sublistView(wav);
      expect(_ascii(wav, 0, 4), 'RIFF');
      expect(_ascii(wav, 8, 4), 'WAVE');
      expect(_ascii(wav, 12, 4), 'fmt ');
      expect(_ascii(wav, 36, 4), 'data');
      expect(data.getUint16(20, Endian.little), 1); // PCM
      expect(data.getUint16(22, Endian.little), 1); // mono
      expect(data.getUint32(24, Endian.little), 44100);
      expect(data.getUint16(34, Endian.little), 16);
      final dataSize = data.getUint32(40, Endian.little);
      expect(wav.length, 44 + dataSize);
      expect(dataSize, (2.2 * 44100).round() * 2);
    });

    test('produces audible, unclipped signal for low strings', () {
      for (final hz in [34.65, 82.41, 329.63]) {
        final wav = buildReferenceToneWav(hz, durationSeconds: 0.5);
        final data = ByteData.sublistView(wav);
        final samples = wav.length ~/ 2 - 22;
        var peak = 0;
        for (var i = 0; i < samples; i++) {
          final value = data.getInt16(44 + i * 2, Endian.little).abs();
          if (value > peak) peak = value;
        }
        expect(peak, greaterThan(2000), reason: '$hz Hz too quiet');
        expect(peak, lessThanOrEqualTo(32767), reason: '$hz Hz clipped');
      }
    });
  });

  test('chime WAV has a valid header and audible signal', () {
    final wav = buildChimeWav();
    final data = ByteData.sublistView(wav);
    expect(_ascii(wav, 0, 4), 'RIFF');
    final dataSize = data.getUint32(40, Endian.little);
    expect(wav.length, 44 + dataSize);
    var peak = 0;
    for (var offset = 44; offset + 1 < wav.length; offset += 2) {
      final value = data.getInt16(offset, Endian.little).abs();
      if (value > peak) peak = value;
    }
    expect(peak, greaterThan(2000));
  });
}
