import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// A cached API response body and when it was fetched.
class CachedResponse {
  final String body;
  final DateTime fetchedAt;
  const CachedResponse(this.body, this.fetchedAt);
}

/// Keeps the last successful response per request so boards and trips can
/// still be shown, clearly marked as offline, when the network fails.
abstract class ResponseCache {
  Future<CachedResponse?> read(String key);
  Future<void> write(String key, String body);
  Future<void> clear();
}

/// No-op cache, used in tests and when the platform has no file storage.
class NoResponseCache implements ResponseCache {
  const NoResponseCache();
  @override
  Future<CachedResponse?> read(String key) async => null;
  @override
  Future<void> write(String key, String body) async {}
  @override
  Future<void> clear() async {}
}

class InMemoryResponseCache implements ResponseCache {
  final Map<String, CachedResponse> _entries = {};
  DateTime Function() now;
  InMemoryResponseCache({DateTime Function()? now}) : now = now ?? DateTime.now;

  @override
  Future<CachedResponse?> read(String key) async => _entries[key];
  @override
  Future<void> write(String key, String body) async => _entries[key] = CachedResponse(body, now());
  @override
  Future<void> clear() async => _entries.clear();
}

/// File-backed cache in the app support directory, bounded to [maxEntries]
/// files and [maxAge]; the oldest files are removed first.
class FileResponseCache implements ResponseCache {
  final int maxEntries;
  final Duration maxAge;
  Future<Directory>? _dir;

  FileResponseCache({this.maxEntries = 40, this.maxAge = const Duration(days: 2)});

  Future<Directory> _directory() => _dir ??= () async {
        final base = await getApplicationSupportDirectory();
        final dir = Directory('${base.path}/response_cache');
        await dir.create(recursive: true);
        return dir;
      }();

  /// Stable file name for a cache key (two 32-bit FNV-1a style hashes).
  static String fileNameFor(String key) {
    var h1 = 0x811c9dc5;
    var h2 = 0x050c5d1f;
    for (final c in utf8.encode(key)) {
      h1 = ((h1 ^ c) * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 ^ c) * 0x01000193 + 0x9e37) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}.json';
  }

  @override
  Future<CachedResponse?> read(String key) async {
    try {
      final file = File('${(await _directory()).path}/${fileNameFor(key)}');
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (DateTime.now().difference(stat.modified) > maxAge) {
        await file.delete();
        return null;
      }
      return CachedResponse(await file.readAsString(), stat.modified);
    } catch (e) {
      debugPrint('[ResponseCache] read failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(String key, String body) async {
    try {
      final dir = await _directory();
      await File('${dir.path}/${fileNameFor(key)}').writeAsString(body, flush: true);
      await _prune(dir);
    } catch (e) {
      debugPrint('[ResponseCache] write failed: $e');
    }
  }

  Future<void> _prune(Directory dir) async {
    final files = await dir.list().where((e) => e is File).cast<File>().toList();
    if (files.length <= maxEntries) return;
    final withTimes = [for (final f in files) (f, (await f.stat()).modified)];
    withTimes.sort((a, b) => a.$2.compareTo(b.$2));
    for (final (file, _) in withTimes.take(files.length - maxEntries)) {
      await file.delete();
    }
  }

  @override
  Future<void> clear() async {
    try {
      final dir = await _directory();
      if (await dir.exists()) await dir.delete(recursive: true);
      _dir = null;
    } catch (e) {
      debugPrint('[ResponseCache] clear failed: $e');
    }
  }
}
