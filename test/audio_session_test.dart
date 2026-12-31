import 'package:afinador/services/audio_pitch_source.dart';
import 'package:afinador/services/tone_player.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

void main() {
  test('microphone capture does not depend on audio focus', () {
    final config = buildPitchRecordConfig(sampleRate: 48000);
    expect(config.encoder, AudioEncoder.pcm16bits);
    expect(config.sampleRate, 48000);
    expect(config.numChannels, 1);
    // Any of these would let device processing distort or duck the pluck.
    expect(config.autoGain, isFalse);
    expect(config.echoCancel, isFalse);
    expect(config.noiseSuppress, isFalse);
    // Flipping this back to `pause` makes record_android request focus and
    // pause capture whenever the reference tone or chime plays.
    expect(config.audioInterruption, AudioInterruptionMode.none);
    // Ask Android for the raw microphone path instead of AudioSource.DEFAULT,
    // which OEMs may route through platform noise suppression / AGC.
    expect(config.androidConfig.audioSource, AndroidAudioSource.unprocessed);
    expect(config.androidConfig.useLegacy, isFalse);
    expect(config.androidConfig.muteAudio, isFalse);
  });

  test('tone playback never requests Android audio focus', () {
    final context = TonePlayer.playbackContext;
    expect(context.android.audioFocus, AndroidAudioFocus.none);
    expect(context.android.audioMode, AndroidAudioMode.normal);
    expect(context.iOS.category, AVAudioSessionCategory.playAndRecord);
    expect(
      context.iOS.options,
      containsAll({
        AVAudioSessionOptions.mixWithOthers,
        AVAudioSessionOptions.defaultToSpeaker,
      }),
    );
  });
}
