import 'dart:io';
import 'package:flutter/foundation.dart';

/// Resolves the active writable local persistence directory across primary Android users,
/// Android Work Profiles (`/data/data/...`), desktop/local environments, and test overrides.
class StorageDirectoryResolver {
  StorageDirectoryResolver._();

  static const String _packageId = 'com.spentee.spentee';

  static Future<Directory?> resolve({Directory? overrideDir}) async {
    try {
      if (overrideDir != null) {
        if (!await overrideDir.exists()) {
          await overrideDir.create(recursive: true);
        }
        return overrideDir;
      }

      const androidCandidates = [
        '/data/user/0/$_packageId/files',
        '/data/user/0/$_packageId/app_flutter',
        '/data/data/$_packageId/files',
        '/data/data/$_packageId/app_flutter',
      ];
      for (final path in androidCandidates) {
        final dir = Directory(path);
        if (await dir.exists()) {
          return dir;
        }
      }

      final localDir = Directory('.spentee_storage');
      if (!await localDir.exists()) {
        await localDir.create(recursive: true);
      }
      return localDir;
    } catch (e) {
      debugPrint('App storage directory lookup error: $e');
      return null;
    }
  }
}
