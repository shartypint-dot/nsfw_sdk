import 'dart:io';

import 'package:nsfw_sdk_core/nsfw_sdk_core.dart';

import 'image_guard.dart';

/// Adds `checkFile` to [ImageGuard].
extension ImageGuardFiles on ImageGuard {
  /// Checks an image file. Never throws.
  Future<ModerationResult> checkFile(String path) async {
    try {
      final file = File(path);
      if (await file.length() > limits.maxBytes) {
        return ModerationResult.failure(
          'image file is too large',
          code: ScanErrorCode.unsupported,
        );
      }
      return await checkBytes(await file.readAsBytes());
    } on FileSystemException {
      return ModerationResult.failure('the file could not be read');
    }
  }
}
