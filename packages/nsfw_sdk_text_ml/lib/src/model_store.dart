import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// One downloadable file with its pinned checksum.
final class ModelFile {
  /// Creates a description. [url] must use HTTPS.
  ModelFile({
    required this.name,
    required this.url,
    required String sha256,
    required this.bytes,
  }) : sha256 = sha256.toLowerCase() {
    if (url.scheme != 'https') {
      throw ArgumentError.value(url, 'url', 'must use https');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(this.sha256)) {
      throw ArgumentError.value(sha256, 'sha256', 'must be 64 hex digits');
    }
    if (!RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name', 'must be a plain file name');
    }
  }

  /// File name in the cache.
  final String name;

  /// Where to download it.
  final Uri url;

  /// Expected SHA-256 in hex.
  final String sha256;

  /// Expected size.
  final int bytes;
}

/// The download failed or the file did not match its checksum.
final class ModelException implements Exception {
  /// Creates an exception.
  ModelException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'ModelException: $message';
}

/// Opens a download.
typedef Fetch = Stream<List<int>> Function(Uri url);

/// Downloads model files once and verifies them every time they are used.
final class ModelStore {
  /// Creates a store that keeps files in [directory].
  ModelStore(this.directory, {Fetch? fetch}) : _fetch = fetch ?? httpsFetch;

  /// The cache folder, for example inside the app support directory.
  final Directory directory;

  final Fetch _fetch;

  /// Returns a verified local copy of [file]. [onProgress] gets the number of
  /// bytes received so far. Throws [ModelException] on a wrong size or
  /// checksum; a file that fails the check is never returned.
  Future<File> ensure(
    ModelFile file, {
    void Function(int received, int total)? onProgress,
  }) async {
    await directory.create(recursive: true);
    final target = File('${directory.path}/${file.name}');
    if (await target.exists()) {
      final digest = await sha256.bind(target.openRead()).first;
      if (digest.toString() == file.sha256) return target;
      await target.delete();
    }
    final part = File('${target.path}.part');
    final sink = part.openWrite();
    var received = 0;
    try {
      await sink.addStream(
        _fetch(file.url).map((chunk) {
          received += chunk.length;
          if (received > file.bytes) {
            throw ModelException('${file.name} is larger than expected');
          }
          onProgress?.call(received, file.bytes);
          return chunk;
        }),
      );
      await sink.close();
      final digest = await sha256.bind(part.openRead()).first;
      if (received != file.bytes || digest.toString() != file.sha256) {
        throw ModelException('${file.name} failed the checksum');
      }
      return await part.rename(target.path);
    } catch (_) {
      await sink.close().catchError((Object _) {});
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }

  /// The default download: HTTPS only, including after redirects.
  static Stream<List<int>> httpsFetch(Uri url) async* {
    const wait = Duration(seconds: 30);
    final client = HttpClient()..connectionTimeout = wait;
    try {
      var current = url;
      for (var hop = 0; hop < 6; hop++) {
        if (current.scheme != 'https') {
          throw ModelException('refusing a download without https');
        }
        final request = await client.getUrl(current).timeout(wait);
        request.followRedirects = false;
        final response = await request.close().timeout(wait);
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (response.isRedirect && location != null) {
          await response.drain<void>();
          current = current.resolve(location);
          continue;
        }
        if (response.statusCode != HttpStatus.ok) {
          throw ModelException('download failed: ${response.statusCode}');
        }
        yield* response.timeout(wait);
        return;
      }
      throw ModelException('too many redirects');
    } finally {
      client.close(force: true);
    }
  }
}
