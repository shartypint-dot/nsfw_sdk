import 'dart:math' as math;
import 'dart:typed_data';

/// Samples per second of all audio given to a transcriber (mono).
const audioSampleRate = 16000;

/// Opened audio, as mono samples from -1 to 1 at [audioSampleRate].
abstract interface class AudioSource {
  /// Length of the audio.
  Duration get duration;

  /// The samples from [start], at most [length] long. Shorter at the end.
  Future<Float32List> read(Duration start, Duration length);

  /// Frees what the source holds.
  Future<void> close();
}

/// Thrown by an [AudioOpener] for a file that has no sound track.
class NoSoundException implements Exception {
  /// Creates an exception.
  const NoSoundException();

  @override
  String toString() => 'NoSoundException: the file has no sound track';
}

/// Opens the audio of a file. Video files are fine: their sound is read.
typedef AudioOpener = Future<AudioSource> Function(String path);

/// Audio that is already decoded: mono samples at [audioSampleRate].
final class PcmAudioSource implements AudioSource {
  /// Creates a source over [samples].
  PcmAudioSource(this.samples);

  /// The whole audio.
  final Float32List samples;

  @override
  Duration get duration =>
      Duration(microseconds: samples.length * 1000000 ~/ audioSampleRate);

  @override
  Future<Float32List> read(Duration start, Duration length) async {
    int index(Duration d) => (d.inMicroseconds * audioSampleRate ~/ 1000000)
        .clamp(0, samples.length);
    final from = index(start);
    final to = math.max(from, index(start + length));
    return Float32List.sublistView(samples, from, to);
  }

  @override
  Future<void> close() async {}
}
