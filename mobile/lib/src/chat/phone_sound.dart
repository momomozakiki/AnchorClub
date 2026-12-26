import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// The phone's microphone. It gives the sound in small pieces, and the app writes them itself, so nothing is lost when the app stops.
class PhoneMic {
  AudioRecorder? _mic;

  /// Asks the member the first time. False: they said no.
  Future<bool> allowed() => (_mic ??= AudioRecorder()).hasPermission();

  /// AAC with a header for each frame, one channel, 24 kHz, 32 kbit a second: about 250 KB a minute.
  Future<Stream<Uint8List>> start() async {
    final sound = await (_mic ??= AudioRecorder())
        .startStream(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 32000, sampleRate: 24000, numChannels: 1, autoGain: true, noiseSuppress: true));
    unawaited(WakelockPlus.enable()); // or the screen goes dark after half a minute, and the recording ends
    return sound;
  }

  /// A call came, or another app took the microphone.
  Stream<void> get taken => _mic!.onStateChanged().where((s) => s == RecordState.pause);

  /// How loud it is, 0 to 1, ten times a second.
  Stream<double> get level => _mic!.onAmplitudeChanged(const Duration(milliseconds: 100)).map((a) => ((a.current + 50) / 50).clamp(0.0, 1.0));

  Future<void> stop() async {
    unawaited(WakelockPlus.disable());
    await _mic?.stop();
  }

  void dispose() {
    unawaited(_mic?.dispose());
    _mic = null;
  }
}

typedef Playing = ({Duration at, bool on, bool done});

/// The phone's speaker. One sound at a time. A call or another app's sound stops it.
class PhoneSpeaker {
  AudioPlayer? _p;
  final _out = StreamController<Playing>.broadcast();
  Stream<Playing> get state => _out.stream;

  Future<void> play(File file, {required Duration from, required double speed}) async {
    final p = _p ??= await _make();
    await p.stop();
    await p.setAudioSource(AudioSource.file(file.path, tag: null), initialPosition: from);
    await p.setSpeed(speed);
    unawaited(p.play());
  }

  Future<AudioPlayer> _make() async {
    await (await AudioSession.instance).configure(const AudioSessionConfiguration.speech());
    final p = AudioPlayer();
    void tell() => _out.add((at: p.position, on: p.playing && p.processingState != ProcessingState.completed, done: p.processingState == ProcessingState.completed));
    p.positionStream.listen((_) => tell());
    p.playerStateStream.listen((_) => tell(), onError: (Object _) => _out.add((at: Duration.zero, on: false, done: false)));
    return p;
  }

  Future<void> pause() async => _p?.pause();
  Future<void> resume() async => unawaited(_p?.play());
  Future<void> seek(Duration to) async => _p?.seek(to);
  Future<void> speed(double x) async => _p?.setSpeed(x);
  Future<void> stop() async => _p?.stop();

  void dispose() {
    unawaited(_p?.dispose());
    unawaited(_out.close());
  }
}
