import 'dart:typed_data';

/// What was said in a piece of audio.
final class Transcript {
  /// Creates a transcript.
  const Transcript(this.text, {this.language});

  /// The words, or an empty string if none were recognised.
  final String text;

  /// Two letter code of the spoken language, if the engine knows it.
  final String? language;
}

/// Turns speech into text. `SherpaTranscriber` of nsfw_sdk_audio_flutter is
/// one implementation; an app can also write its own.
abstract interface class Transcriber {
  /// Transcribes mono samples at 16 kHz, at most 30 seconds long.
  ///
  /// With a [language] the engine writes that language; without one it
  /// detects it. Throws if the audio could not be transcribed.
  Future<Transcript> transcribe(Float32List samples, {String? language});

  /// Frees what the engine holds.
  Future<void> close();
}
