import 'dart:math' as math;
import 'dart:typed_data';

import '../models/pitch_reading.dart';
import 'dsp.dart';
import 'yin_pitch_detector.dart';

/// Rejects periodic background noise before raw detections reach the tuner.
///
/// YIN answers "what is the period of this window?", which is enough for a
/// clean pluck but not for a room: mains hum (50/60 Hz and their low
/// harmonics) is perfectly periodic, and voiced speech is quasi-periodic with
/// a rapidly moving pitch. Both produce high YIN confidence and used to drag
/// the needle or acquire a bogus reading.
///
/// The gate inspects each window alongside the detector:
///
/// * **Harmonic purity** — the fraction of window energy within a narrow band
///   around the harmonics of the detected fundamental. A clean string puts
///   nearly all its energy there; broadband noise and a second pitched source
///   lower the fraction. When mains hum is present the purity drops only by
///   the hum's share, so a mixed frame is still accepted when at least
///   [cleanUnionPurity] of the energy lies on the union of the candidate's
///   harmonic grid and the hum grid and the candidate's own fundamental holds
///   at least [cleanHumFundamentalShare] of its band (a real string with hum
///   on top; the slipped subharmonics of hum have no fundamental at all).
/// * **Near-mains low strings** — a low fundamental within
///   [nearMainsPurityCents] of 50/60 Hz (E1, F#1, A#1, B1) shares its
///   harmonic bins with the mains grid, so the Hann purity cannot tell hum
///   on top of it apart from the note. For those notes an exact harmonic
///   projection must also clear [nearMainsPurePurity] before a frame may
///   move the anchor; frames within [humMixedTrustCents] of the anchor keep
///   full confidence, farther hum-pulled ones hold the anchor instead of
///   walking toward the mains.
/// * **Chirp** — the difference between the period measured in the first and
///   second halves of the window. A string is steady over 128 ms; a voiced
///   syllable sweeps tens of cents, so its half-window periods disagree.
/// * **Envelope slope** — the RMS change across the window. A decaying note
///   changes slowly; speech syllables and handling thumps rise or fall
///   abruptly.
/// * **Mains hum** — detections within [humToleranceCents] of 50 or 60 Hz or
///   within [humHarmonicToleranceCents] of a low harmonic. The wide band
///   around 50/60 also catches hum whose apparent pitch is pulled tens of
///   cents by a decaying note. No preset string lives there (the closest are
///   A1 at 55 Hz, A#1 at 58.3 Hz and B1 at 61.7 Hz; only a custom G1 at
///   98/2 Hz falls inside the 50 Hz band).
/// * **Subharmonic slips** — adding hum to a ringing note can make YIN lock
///   onto a multiple of the true period (e.g. D3 becomes D3/3 ≈ 49 Hz or
///   E4 becomes E4/11 = 30 Hz). Those detections look pure and steady, so a
///   new candidate that is an integer submultiple of the held pitch (within
///   [subharmonicToleranceCents]) is only treated as a genuine string change
///   when it looks like its own note (most energy off the held string's
///   harmonic grid, little at the held fundamental, its own fundamental
///   present), or when it arrives with a fresh pluck onset. Without an onset,
///   a near-mains subharmonic is always treated as a slip.
/// * **Harmonic shape** — a new candidate must populate its lowest in-band
///   harmonics like a plucked string (second and third harmonic floors, or a
///   dominant fundamental far from mains for warm tones). A subharmonic slip
///   only fills multiples of the true note, leaving gaps at its own low
///   harmonics (e.g. a half-pitch slip has no third harmonic at all).
/// * **Onset and tail level** — a level rise marks a pluck onset. Far-pitch
///   candidates in a decaying tail without an onset (level well below the
///   anchor's peak) are slips, not string changes; a real switch arrives with
///   a pluck or after true silence clears the anchor.
///
/// Frames that pass all checks ("clean") are forwarded with their original
/// confidence, so clean plucks, tails and the controller's existing smoothing
/// contracts are unchanged. Hum-mixed frames near the anchor keep full
/// confidence only within [humMixedTrustCents]; farther ones are capped so
/// hum pulling the raw period nudges the damped needle instead of snapping it.
/// A clean frame at a new pitch (first note after silence, or a different
/// string) must be confirmed by consecutive clean frames within
/// [confirmToleranceCents]: [acquireFrames] frames from silence,
/// [switchFrames] frames when another string was already locked. While
/// waiting, the previous reading is held. The first note after silence must
/// also look like a real pluck (harmonic shape, and an onset or at least
/// [acquireMinFundamentalShare] of its band at its own fundamental), and a
/// near-mains candidate without an onset is rejected while hum owns most of
/// the window ([acquireMaxMainsHumShare]).
///
/// A frame that fails the checks never reaches the controller at full
/// confidence. While the last clean reading is recent enough:
///
/// * A non-clean detection within [newPitchGapCents] of the held pitch is
///   forwarded with confidence capped at [holdConfidence]. That keeps the
///   controller's damped path alive on a quiet tail whose signal-to-noise
///   ratio has slipped (the needle follows slowly and can still reach tune),
///   while the cap keeps it below acquire and trusted thresholds.
/// * Anything else (hum, a far pitch, an octave slip, silence) is replaced by
///   the held reading at [holdConfidence], so it only nudges the damped needle
///   toward the last clean value instead of dragging it or snapping strings.
///
/// After [maxHoldFrames] consecutive held/rejected frames without a near
/// reading, or [maxNearRejectFrames] consecutive near-but-not-clean frames,
/// the gate emits silence until a clean frame arrives again. While the level
/// is below [silenceLevelRatio] of the last clean frame the hold is cut to
/// [maxSilenceHoldFrames] so a muted string clears promptly. Only true quiet
/// (no usable detection at all) forgets the held pitch, so an idle tuner can
/// never acquire noise and a hum-dominated tail can never re-acquire as a
/// fresh lower pitch.
class PitchNoiseGate {
  PitchNoiseGate({int sampleRate = 8000, YinPitchDetector? detector})
    : _sampleRate = sampleRate,
      _detector = detector ?? YinPitchDetector(sampleRate: sampleRate);

  final int _sampleRate;
  final YinPitchDetector _detector;

  /// Detections below this confidence are treated like silence.
  static const double minDetectionConfidence = 0.6;

  /// Minimum fraction of window energy inside the detected harmonic bands.
  static const double cleanPurity = 0.95;

  /// Minimum fraction of window energy inside the union of the detected
  /// harmonic bands and the mains-hum harmonic bands, paired with at least
  /// [cleanHumFundamentalShare] of the candidate band at its fundamental and
  /// a real hum share: a clean note with hum on top.
  static const double cleanUnionPurity = 0.94;
  static const double cleanHumFundamentalShare = 0.28;

  /// Hum-mixed frames within this many cents of the anchor keep their original
  /// confidence; farther ones are capped at [holdConfidence] so hum pulling the
  /// raw period (or babble overlapping the note) only nudges the damped needle
  /// slowly instead of snapping it tens of cents off.
  static const double humMixedTrustCents = 6.0;

  /// Maximum first-half/second-half period disagreement, in cents.
  static const double cleanChirpCents = 12.0;

  /// Maximum relative RMS change across the window.
  static const double cleanEnvelopeSlope = 0.6;

  /// Mains hum bases rejected with a wide band so hum pulled tens of cents by
  /// a decaying note is still masked, plus low harmonics with a narrow band.
  static const List<double> humFrequencies = <double>[50, 60];
  static const double humToleranceCents = 40.0;
  static const List<double> humHarmonicFrequencies = <double>[
    100,
    120,
    150,
    180,
  ];
  static const double humHarmonicToleranceCents = 12.0;

  /// Highest frequency included in the harmonic and hum grids.
  static const double _maxHarmonicHz = 800.0;

  /// A clean frame this far from the last accepted reading is a new pitch.
  static const double newPitchGapCents = 50.0;

  /// Consecutive clean new-pitch frames must agree within this many cents.
  static const double confirmToleranceCents = 10.0;

  /// Consecutive clean frames needed to acquire from silence / switch away.
  static const int acquireFrames = 2;
  static const int switchFrames = 3;

  /// Confidence cap for held and damped near-anchor frames: inside the
  /// controller's damped range and below its acquire threshold of 0.8.
  static const double holdConfidence = 0.7;

  /// Consecutive held frames for non-clean detections (hum, far pitch,
  /// subharmonic slip, unconfirmed new pitch) before the gate emits silence.
  /// 64 frames ≈ 2.05 s at the 32 ms hop: bridges a passing hum/voice swell
  /// without dropping and re-chiming the reading, without holding a lost
  /// reading for long.
  static const int maxHoldFrames = 64;

  /// Consecutive held frames once the window level drops below this fraction
  /// of the level at the last clean frame. 6 frames ≈ 0.19 s at the 32 ms hop.
  static const int maxSilenceHoldFrames = 6;
  static const double silenceLevelRatio = 0.25;

  /// Consecutive near-anchor but not-clean frames forwarded damped before the
  /// gate emits silence. 48 frames ≈ 1.5 s at the 32 ms hop, long enough for
  /// a quiet decaying tail to finish a slow bend.
  static const int maxNearRejectFrames = 48;

  /// A new candidate within this many cents of anchor / k (k ≥ 2) is a
  /// subharmonic of the held pitch, not a new string.
  static const double subharmonicToleranceCents = 35.0;
  static const int maxSubharmonicFactor = 14;

  /// A far-pitch candidate without a fresh pluck onset while the window level
  /// has dropped below this fraction of the anchor's peak level is a decaying
  /// tail slipping into hum/noise, not a new string. Genuine string changes
  /// arrive with a pluck onset (or after true quiet clears the anchor).
  static const double tailLevelRatio = 0.5;

  /// A subharmonic candidate is only accepted as a genuine string change
  /// without a fresh pluck onset when at least [slipMinOffGridShare] of its
  /// harmonic energy lies off the held string's harmonic grid, at most
  /// [slipMaxAnchorShare] sits at the held fundamental, and at least
  /// [slipMinFundamentalShare] is its own fundamental. It is also rejected
  /// without an onset when it lies within [slipMainsProximityCents] of 50 or
  /// 60 Hz (hum pulled onto a subharmonic of the held note).
  static const double slipMinOffGridShare = 0.78;
  static const double slipMaxAnchorShare = 0.25;
  static const double slipMinFundamentalShare = 0.08;
  static const double slipMainsProximityCents = 60.0;

  /// First note after silence: a candidate without a fresh onset must carry
  /// at least [acquireMinFundamentalShare] of its band at its own fundamental;
  /// with an onset it still needs [acquireOnsetMinFundamentalShare] (a plucked
  /// string has a real fundamental, while a hum-locked subharmonic at onset
  /// has none). A candidate near 50/60 Hz without an onset must have at most
  /// [acquireMaxMainsHumShare] of the window energy on the hum grid (a real
  /// B1/G1 pluck, not a hum tail).
  static const double acquireMinFundamentalShare = 0.18;
  static const double acquireOnsetMinFundamentalShare = 0.08;
  static const double acquireMaxMainsHumShare = 0.35;

  /// Low strings whose pitch lives within [nearMainsPurityCents] of 50 or
  /// 60 Hz (e.g. E1 at 41.2 Hz, F#1 at 46.2 Hz, A#1 at 58.3 Hz, B1 at
  /// 61.7 Hz) share most of their DFT bins with the mains grid at 128 ms
  /// resolution, so the Hann band purity is blind to hum on top of them and
  /// hum pulls their raw period towards the mains as the note decays. For
  /// those notes an exact harmonic projection (rectangular window, harmonics
  /// at exact k·f0) must also clear [nearMainsPurePurity] before a frame may
  /// move the anchor or skip the near-mains hold; frames at the anchor keep
  /// full trust only within [humMixedTrustCents] and otherwise hold the
  /// anchor instead of following hum-pulled detections toward the mains.
  static const double nearMainsPurityCents = 350.0;
  static const double nearMainsPurePurity = 0.98;

  /// A new candidate must populate the lowest in-band harmonics like a plucked
  /// string: the second harmonic carries at least [minSecondHarmonicShare] of
  /// the candidate band, and the third (when below the analysis ceiling)
  /// carries at least [minThirdHarmonicShare]. A subharmonic slip of a real
  /// note with strong hum fills only the harmonics of the true note (e.g. a
  /// half-pitch slip has no third harmonic, a third-pitch slip no second), so
  /// its gaps sit far below these floors.
  static const double minSecondHarmonicShare = 0.20;
  static const double minThirdHarmonicShare = 0.05;

  /// Warm tones (bridge pickup rolled off, finger plucks) can put most of the
  /// energy in a dominant fundamental with a modest second and third harmonic.
  /// A frame whose fundamental holds at least [warmFundamentalShare] of its
  /// band passes the harmonic-shape check with relaxed upper floors
  /// ([warmSecondHarmonicShare], [warmThirdHarmonicShare]) as long as it is
  /// not near mains (where a strong "fundamental" can be 50/60 Hz leakage from
  /// a subharmonic slip).
  static const double warmFundamentalShare = 0.45;
  static const double warmSecondHarmonicShare = 0.08;
  static const double warmThirdHarmonicShare = 0.03;
  static const double warmMainsExclusionCents = 150.0;

  /// Pluck onset: the window level rises by [onsetRiseRatio] over the lowest
  /// of the last [onsetWindowFrames] frames (and above the previous frame),
  /// counted as fresh for [onsetHoldFrames] frames (≈ 0.38 s at the 32 ms
  /// hop). Slips only happen in steady or decaying tails, never on a pluck.
  static const double onsetRiseRatio = 1.5;
  static const double _onsetFloorLevel = 0.002;
  static const int onsetWindowFrames = 4;
  static const int onsetHoldFrames = 12;

  double? _anchorHz;
  double _anchorLevel = 0;
  double _peakLevel = 0;
  double? _candidateHz;
  int _candidateFrames = 0;
  int _holdRun = 0;
  int _nearRun = 0;
  bool _exhausted = false;

  final List<double> _recentLevels = <double>[];
  int _onsetFrames = 0;

  // Reusable analysis buffers sized for the current window length.
  int _tableLength = 0;
  Float64List _hann = Float64List(0);
  Float64List _cosine = Float64List(0);
  Float64List _sine = Float64List(0);
  Float64List _weighted = Float64List(0);
  Uint16List _candidateHarmonic = Uint16List(0);
  Uint8List _humMask = Uint8List(0);
  Float64List _lagValues = Float64List(0);

  /// Pitch of the last accepted clean reading, or null before the first one.
  double? get anchorHz => _anchorHz;

  /// Drops all temporal state (call when listening starts/stops).
  void reset() {
    _anchorHz = null;
    _anchorLevel = 0;
    _peakLevel = 0;
    _candidateHz = null;
    _candidateFrames = 0;
    _holdRun = 0;
    _nearRun = 0;
    _exhausted = false;
    _recentLevels.clear();
    _onsetFrames = 0;
  }

  /// Validates one analysis window and produces the frame for the controller.
  PitchFrame process(Float32List window, {DateTime? timestamp}) {
    final at = timestamp ?? DateTime.now();
    final level = rmsLevel(window);
    final freshOnset = _updateOnset(level);
    final detection = _detector.detect(window);
    if (detection == null ||
        !detection.frequencyHz.isFinite ||
        detection.frequencyHz <= 0 ||
        !detection.confidence.isFinite ||
        detection.confidence < minDetectionConfidence) {
      return _reject(level, at);
    }

    final frequency = detection.frequencyHz;
    final conf = detection.confidence;
    final anchor = _anchorHz;
    final hum = _isMainsHum(frequency);
    final subharmonicK = anchor == null
        ? 0
        : _subharmonicFactor(frequency, anchor);
    final spectrum = _harmonicAnalysis(
      window,
      frequency,
      anchorHz: subharmonicK > 0 ? anchor : null,
      subharmonicK: subharmonicK,
    );
    final steady =
        _chirpCents(window, frequency).abs() <= cleanChirpCents &&
        _envelopeSlope(window).abs() <= cleanEnvelopeSlope;
    final pureClean = !hum && steady && spectrum.purity >= cleanPurity;
    final humMixedClean =
        !hum &&
        steady &&
        spectrum.unionPurity >= cleanUnionPurity &&
        spectrum.fundamentalShare >= cleanHumFundamentalShare;
    if (!pureClean && !humMixedClean) {
      return _rejectDetection(
        frequency,
        conf,
        hum: hum,
        level: level,
        at: at,
      );
    }

    final nearMains =
        _nearMainsFundamental(frequency, nearMainsPurityCents) ||
        (anchor != null &&
            _nearMainsFundamental(anchor, nearMainsPurityCents));
    if (anchor != null &&
        _centsBetween(frequency, anchor).abs() <= newPitchGapCents) {
      // Pure frames are trusted and move the anchor with the string (slow
      // bends, tails). Hum-mixed frames are real notes with hum on top, but
      // hum pulls their raw period as the note decays; keep the anchor where
      // the last pure frame left it so the tail cannot walk the reference off
      // pitch, and only trust their full confidence right at the anchor.
      final deviation = _centsBetween(frequency, anchor).abs();
      final trustedPure =
          pureClean &&
          (!nearMains ||
              _exactPurity(window, frequency) >= nearMainsPurePurity);
      _accept(frequency, level, advanceAnchor: trustedPure);
      if (trustedPure || deviation <= humMixedTrustCents) {
        return _clean(frequency, conf, level, at);
      }
      if (nearMains) {
        return _hold(anchor, level, at);
      }
      return _clean(
        frequency,
        math.min(conf, holdConfidence),
        level,
        at,
      );
    }

    final hasOnset = freshOnset || _onsetFrames > 0;
    final hasHarmonicShape =
        (spectrum.secondShare >= minSecondHarmonicShare &&
            spectrum.thirdShare >= minThirdHarmonicShare) ||
        (spectrum.fundamentalShare >= warmFundamentalShare &&
            spectrum.secondShare >= warmSecondHarmonicShare &&
            spectrum.thirdShare >= warmThirdHarmonicShare &&
            !_nearMainsFundamental(frequency, warmMainsExclusionCents));
    if (anchor == null) {
      final plausible =
          hasHarmonicShape &&
          spectrum.fundamentalShare >=
              (hasOnset
                  ? acquireOnsetMinFundamentalShare
                  : acquireMinFundamentalShare);
      final humTail =
          !hasOnset &&
          _nearMainsFundamental(frequency) &&
          spectrum.humShare > acquireMaxMainsHumShare;
      if (!plausible || humTail) {
        _candidateHz = null;
        _candidateFrames = 0;
        return _silent(level, at);
      }
    } else if (!hasHarmonicShape) {
      _candidateHz = null;
      _candidateFrames = 0;
      return _holdOrSilence(anchor, level, at);
    } else if (!hasOnset &&
        _peakLevel > 0 &&
        level < _peakLevel * tailLevelRatio) {
      _candidateHz = null;
      _candidateFrames = 0;
      return _holdOrSilence(anchor, level, at);
    } else if (subharmonicK > 0 && !hasOnset) {
      final genuineLike =
          spectrum.offGridShare >= slipMinOffGridShare &&
          spectrum.anchorShare <= slipMaxAnchorShare &&
          spectrum.fundamentalShare >= slipMinFundamentalShare;
      if (!genuineLike || _nearMainsFundamental(frequency)) {
        _candidateHz = null;
        _candidateFrames = 0;
        return _holdOrSilence(anchor, level, at);
      }
    }

    final candidate = _candidateHz;
    if (candidate != null &&
        _centsBetween(frequency, candidate).abs() <=
            confirmToleranceCents) {
      _candidateFrames++;
    } else {
      _candidateHz = frequency;
      _candidateFrames = 1;
    }
    final required = anchor == null ? acquireFrames : switchFrames;
    if (_candidateFrames >= required) {
      _accept(frequency, level, newAnchor: true);
      return _clean(frequency, conf, level, at);
    }
    if (anchor == null) {
      return _silent(level, at);
    }
    return _holdOrSilence(anchor, level, at);
  }

  /// Feeds the onset tracker and returns true when this frame is a fresh
  /// pluck attack.
  bool _updateOnset(double level) {
    var onset = false;
    if (_recentLevels.isNotEmpty) {
      var lowest = double.infinity;
      for (final previous in _recentLevels) {
        lowest = math.min(lowest, previous);
      }
      final previous = _recentLevels.last;
      onset =
          level > previous &&
          level >=
              onsetRiseRatio * math.max(lowest, _onsetFloorLevel);
    } else {
      onset = level >= _onsetFloorLevel;
    }
    _recentLevels.add(level);
    if (_recentLevels.length > onsetWindowFrames) {
      _recentLevels.removeAt(0);
    }
    if (onset) {
      _onsetFrames = onsetHoldFrames;
    } else if (_onsetFrames > 0) {
      _onsetFrames--;
    }
    return onset;
  }

  PitchFrame _reject(double level, DateTime at) {
    _candidateHz = null;
    _candidateFrames = 0;
    final anchor = _anchorHz;
    if (anchor == null) {
      return _silent(level, at);
    }
    return _holdOrSilence(anchor, level, at, allowQuietReset: true);
  }

  PitchFrame _rejectDetection(
    double frequency,
    double confidence, {
    required bool hum,
    required double level,
    required DateTime at,
  }) {
    _candidateHz = null;
    _candidateFrames = 0;
    final anchor = _anchorHz;
    if (anchor == null) {
      return _silent(level, at);
    }
    if (!_exhausted &&
        !hum &&
        _centsBetween(frequency, anchor).abs() <= newPitchGapCents) {
      _nearRun++;
      if (_nearRun <= maxNearRejectFrames) {
        _holdRun = 0;
        if (_nearMainsFundamental(anchor, nearMainsPurityCents)) {
          return _hold(anchor, level, at);
        }
        return _clean(
          frequency,
          math.min(confidence, holdConfidence),
          level,
          at,
        );
      }
      _exhausted = true;
      return _silent(level, at);
    }
    return _holdOrSilence(anchor, level, at);
  }

  PitchFrame _holdOrSilence(
    double anchor,
    double level,
    DateTime at, {
    bool allowQuietReset = false,
  }) {
    final quiet =
        _anchorLevel > 0 && level <= _anchorLevel * silenceLevelRatio;
    if (_exhausted) {
      // A true quiet gap (no detectable pitch at all) means the old string
      // has stopped; forget it so the next note starts clean. Valid
      // detections never clear the anchor: hum-dominated tails and slips
      // would otherwise be re-acquired as a fresh lower pitch.
      if (allowQuietReset && quiet) reset();
      return _silent(level, at);
    }
    _holdRun++;
    final limit = quiet ? maxSilenceHoldFrames : maxHoldFrames;
    if (_holdRun <= limit) {
      return _hold(anchor, level, at);
    }
    _exhausted = true;
    if (allowQuietReset && quiet) reset();
    return _silent(level, at);
  }

  void _accept(
    double frequency,
    double level, {
    bool advanceAnchor = true,
    bool newAnchor = false,
  }) {
    if (newAnchor) {
      _anchorHz = frequency;
      _peakLevel = level;
      // The onset that introduced this note must not keep vouching for
      // far-pitch slips in its early tail.
      _onsetFrames = 0;
    } else if (advanceAnchor) {
      _anchorHz = frequency;
      if (level > _peakLevel) _peakLevel = level;
    }
    _anchorLevel = level;
    _candidateHz = null;
    _candidateFrames = 0;
    _holdRun = 0;
    _nearRun = 0;
    _exhausted = false;
  }

  PitchFrame _clean(
    double frequency,
    double confidence,
    double level,
    DateTime at,
  ) => PitchFrame(
    frequencyHz: frequency,
    confidence: confidence,
    level: level,
    timestamp: at,
  );

  PitchFrame _hold(double frequency, double level, DateTime at) => PitchFrame(
    frequencyHz: frequency,
    confidence: holdConfidence,
    level: level,
    timestamp: at,
  );

  PitchFrame _silent(double level, DateTime at) => PitchFrame(
    frequencyHz: null,
    confidence: 0,
    level: level,
    timestamp: at,
  );

  bool _isMainsHum(double frequency) {
    for (final hum in humFrequencies) {
      if (_centsBetween(frequency, hum).abs() <= humToleranceCents) {
        return true;
      }
    }
    for (final hum in humHarmonicFrequencies) {
      if (_centsBetween(frequency, hum).abs() <=
          humHarmonicToleranceCents) {
        return true;
      }
    }
    return false;
  }

  /// True when [frequency] lies within [toleranceCents] of a mains
  /// fundamental (50 or 60 Hz).
  bool _nearMainsFundamental(
    double frequency, [
    double toleranceCents = slipMainsProximityCents,
  ]) {
    for (final hum in humFrequencies) {
      if (_centsBetween(frequency, hum).abs() <= toleranceCents) {
        return true;
      }
    }
    return false;
  }

  /// Smallest k ≥ 2 with frequency·k within [subharmonicToleranceCents] of
  /// [anchorHz], or 0 when the candidate is not a subharmonic of the anchor.
  int _subharmonicFactor(double frequency, double anchorHz) {
    for (var k = 2; k <= maxSubharmonicFactor; k++) {
      if (_centsBetween(frequency * k, anchorHz).abs() <=
          subharmonicToleranceCents) {
        return k;
      }
    }
    return 0;
  }

  static double _centsBetween(double frequency, double reference) =>
      1200.0 * math.log(frequency / reference) / math.ln2;

  void _ensureTables(int length) {
    if (_tableLength == length) return;
    _tableLength = length;
    _hann = Float64List(length);
    _cosine = Float64List(length);
    _sine = Float64List(length);
    _weighted = Float64List(length);
    _candidateHarmonic = Uint16List(length ~/ 2 + 1);
    _humMask = Uint8List(length ~/ 2 + 1);
    _lagValues = Float64List(16);
    for (var i = 0; i < length; i++) {
      _hann[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (length - 1));
      final angle = 2 * math.pi * i / length;
      _cosine[i] = math.cos(angle);
      _sine[i] = math.sin(angle);
    }
  }

  /// Spectral fractions of a Hann-windowed candidate fundamental.
  ///
  /// * [purity] — AC energy within ±1 DFT bin of the candidate's harmonics
  ///   k·f0 divided by the total AC energy.
  /// * [unionPurity] — AC energy within ±1 bin of the candidate harmonics or
  ///   of the 50/60 Hz harmonic series, divided by the total AC energy.
  /// * [humShare] — AC energy within ±1 bin of the 50/60 Hz harmonic series
  ///   divided by the total AC energy.
  /// * [fundamentalShare] — part of the candidate band energy at k = 1.
  /// * [secondShare], [thirdShare] — parts at k = 2 and k = 3 (1.0 when that
  ///   harmonic lies above the analysis ceiling).
  /// * [anchorShare] — part of the candidate band energy within ±1 bin of
  ///   [anchorHz] (only meaningful for subharmonic candidates).
  /// * [offGridShare] — part of the candidate band energy at candidate
  ///   harmonics that are not multiples of [subharmonicK].
  ({
    double purity,
    double unionPurity,
    double humShare,
    double fundamentalShare,
    double secondShare,
    double thirdShare,
    double anchorShare,
    double offGridShare,
  })
  _harmonicAnalysis(
    Float32List samples,
    double frequencyHz, {
    double? anchorHz,
    int subharmonicK = 0,
  }) {
    const empty = (
      purity: 0.0,
      unionPurity: 0.0,
      humShare: 0.0,
      fundamentalShare: 0.0,
      secondShare: 0.0,
      thirdShare: 0.0,
      anchorShare: 0.0,
      offGridShare: 0.0,
    );
    final n = samples.length;
    if (n < 16) return empty;
    _ensureTables(n);
    var mean = 0.0;
    for (var i = 0; i < n; i++) {
      mean += samples[i];
    }
    mean /= n;
    var total = 0.0;
    for (var i = 0; i < n; i++) {
      final value = (samples[i] - mean) * _hann[i];
      _weighted[i] = value;
      total += value * value;
    }
    if (total <= 0) return empty;

    final maxBin = n ~/ 2;
    final harmonics = _candidateHarmonic;
    harmonics.fillRange(0, maxBin + 1, 0);
    final humMask = _humMask;
    humMask.fillRange(0, maxBin + 1, 0);
    final binSpacing = frequencyHz * n / _sampleRate;
    final kMax = (math.min(_sampleRate * 0.5, _maxHarmonicHz) / frequencyHz)
        .floor();
    for (var k = 1; k <= kMax; k++) {
      final bin = (k * frequencyHz * n / _sampleRate).round();
      for (var m = math.max(1, bin - 1); m <= math.min(maxBin, bin + 1); m++) {
        if (harmonics[m] == 0) harmonics[m] = k;
      }
    }
    for (final base in humFrequencies) {
      final hMax = (math.min(_sampleRate * 0.5, _maxHarmonicHz) / base).floor();
      for (var h = 1; h <= hMax; h++) {
        final bin = (base * h * n / _sampleRate).round();
        for (var m = math.max(1, bin - 1); m <= math.min(maxBin, bin + 1); m++) {
          humMask[m] = 1;
        }
      }
    }
    if (binSpacing < 1) return empty;

    final anchorCenter = anchorHz == null
        ? 0
        : (anchorHz * n / _sampleRate).round();
    final weighted = _weighted;
    final cosine = _cosine;
    final sine = _sine;
    var bandPower = 0.0;
    var unionPower = 0.0;
    var humPower = 0.0;
    var anchorPower = 0.0;
    var offGridPower = 0.0;
    var fundamentalPower = 0.0;
    var secondPower = 0.0;
    var thirdPower = 0.0;
    for (var m = 1; m <= maxBin; m++) {
      final k = harmonics[m];
      if (k == 0 && humMask[m] == 0) continue;
      var re = 0.0;
      var im = 0.0;
      var index = 0;
      for (var i = 0; i < n; i++) {
        final value = weighted[i];
        re += value * cosine[index];
        im -= value * sine[index];
        index += m;
        if (index >= n) index -= n;
      }
      final power = 2 * (re * re + im * im) / (n * total);
      unionPower += power;
      if (humMask[m] != 0) humPower += power;
      if (k == 0) continue;
      bandPower += power;
      if (k == 1) fundamentalPower += power;
      if (k == 2) secondPower += power;
      if (k == 3) thirdPower += power;
      if (anchorCenter > 0 && (m - anchorCenter).abs() <= 1) {
        anchorPower += power;
      }
      if (subharmonicK >= 2 && k % subharmonicK != 0) {
        offGridPower += power;
      }
    }
    if (bandPower <= 0) return empty;
    return (
      purity: bandPower.clamp(0.0, 1.0).toDouble(),
      unionPurity: unionPower.clamp(0.0, 1.0).toDouble(),
      humShare: humPower.clamp(0.0, 1.0).toDouble(),
      fundamentalShare: (fundamentalPower / bandPower).clamp(0.0, 1.0).toDouble(),
      secondShare: kMax >= 2
          ? (secondPower / bandPower).clamp(0.0, 1.0).toDouble()
          : 1.0,
      thirdShare: kMax >= 3
          ? (thirdPower / bandPower).clamp(0.0, 1.0).toDouble()
          : 1.0,
      anchorShare: (anchorPower / bandPower).clamp(0.0, 1.0).toDouble(),
      offGridShare: (offGridPower / bandPower).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Fraction of window AC energy captured by exact harmonics k·f0
  /// (rectangular window, direct projection for k = 1..kMax).
  ///
  /// The Hann band purity blurs adjacent bins, so a low fundamental within
  /// [nearMainsPurityCents] of 50/60 Hz shares its harmonic bins with the
  /// mains grid and hum mixed into a ringing low string stays invisible.
  /// Exact sinusoid projections separate the candidate harmonics from the
  /// hum lines once hum pulls the raw period: a clean low string keeps its
  /// energy at k·f0, while hum-pulled frames leave a growing share outside.
  /// Cross-terms between non-orthogonal low harmonics can push a perfectly
  /// clean frame slightly above 1.0.
  double _exactPurity(Float32List samples, double frequencyHz) {
    final n = samples.length;
    if (n < 16 || frequencyHz <= 0) return 0;
    _ensureTables(n);
    var mean = 0.0;
    for (var i = 0; i < n; i++) {
      mean += samples[i];
    }
    mean /= n;
    final centered = _weighted;
    var total = 0.0;
    for (var i = 0; i < n; i++) {
      final value = samples[i] - mean;
      centered[i] = value;
      total += value * value;
    }
    if (total <= 0) return 0;
    final kMax =
        (math.min(_sampleRate * 0.5, _maxHarmonicHz) / frequencyHz).floor();
    if (kMax < 1) return 0;
    var band = 0.0;
    for (var k = 1; k <= kMax; k++) {
      final step = 2 * math.pi * k * frequencyHz / _sampleRate;
      final dc = math.cos(step);
      final ds = math.sin(step);
      var cosine = 1.0;
      var sine = 0.0;
      var re = 0.0;
      var im = 0.0;
      for (var i = 0; i < n; i++) {
        final value = centered[i];
        re += value * cosine;
        im += value * sine;
        final next = cosine * dc - sine * ds;
        sine = sine * dc + cosine * ds;
        cosine = next;
      }
      band += 2 * (re * re + im * im) / n;
    }
    return band / total;
  }

  /// Period difference between the first and second half of the window, in
  /// cents. A steady string returns ~0; a pitch sweep returns tens of cents.
  double _chirpCents(Float32List samples, double frequencyHz) {
    final n = samples.length;
    final half = n ~/ 2;
    if (half < 8) return 0;
    final center = (_sampleRate / frequencyHz).round();
    const radius = 4;
    final lo = math.max(2, center - radius);
    final hi = math.min(half - 2, center + radius);
    if (hi <= lo) return 0;
    final first = _halfLag(samples, 0, lo, hi, half);
    final second = _halfLag(samples, n - half, lo, hi, half);
    if (first <= 0 || second <= 0) return 0;
    return 1200.0 * math.log(second / first) / math.ln2;
  }

  double _halfLag(
    Float32List samples,
    int start,
    int lo,
    int hi,
    int half,
  ) {
    var bestLag = lo;
    var bestValue = double.infinity;
    final values = _lagValues;
    final count = hi - lo + 1;
    for (var lag = lo; lag <= hi; lag++) {
      var sum = 0.0;
      final length = half - lag;
      for (var j = 0; j < length; j++) {
        final diff = samples[start + j] - samples[start + j + lag];
        sum += diff * diff;
      }
      final value = sum / length;
      values[lag - lo] = value;
      if (value < bestValue) {
        bestValue = value;
        bestLag = lag;
      }
    }
    var lag = bestLag.toDouble();
    final index = bestLag - lo;
    if (count >= 3 && index > 0 && index < count - 1) {
      final s0 = values[index - 1];
      final s1 = values[index];
      final s2 = values[index + 1];
      final denominator = s0 - 2 * s1 + s2;
      if (denominator != 0) {
        lag += 0.5 * (s0 - s2) / denominator;
      }
    }
    return lag;
  }

  /// Relative RMS change from the first to the last third of the window.
  double _envelopeSlope(Float32List samples) {
    final n = samples.length;
    final third = n ~/ 3;
    if (third < 1) return 0;
    double rms(int start, int end) {
      var sum = 0.0;
      for (var i = start; i < end; i++) {
        sum += samples[i] * samples[i];
      }
      return math.sqrt(sum / (end - start));
    }

    final first = rms(0, third);
    final last = rms(2 * third, n);
    final mean = (first + rms(third, 2 * third) + last) / 3;
    if (mean <= 0) return 0;
    return (last - first) / mean;
  }
}
