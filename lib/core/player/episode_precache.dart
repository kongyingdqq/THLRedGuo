import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:THLRedLook/core/bridge/core_bridge.dart';
import 'package:THLRedLook/models/catalog/models.dart';
import 'package:THLRedLook/models/player/playback_plan.dart';

/// 一条已预存的剧集记录。视频保持源站原始字节（可能加密），
/// 播放时把 decryptionKey 交给 mpv，与在线播放完全一致的解密路径。
class EpisodePrecacheEntry {
  const EpisodePrecacheEntry({
    required this.number,
    required this.quality,
    required this.decryptionKey,
    required this.headers,
    required this.qualities,
    required this.danmakuId,
    required this.bytes,
    required this.createdAt,
  });

  final int number;
  final int quality;
  final String decryptionKey;
  final Map<String, String> headers;
  final List<int> qualities;
  final String danmakuId;
  final int bytes;
  final int createdAt;

  Map<String, dynamic> toJson() => {
    'number': number,
    'quality': quality,
    'decryptionKey': decryptionKey,
    'headers': headers,
    'qualities': qualities,
    'danmakuId': danmakuId,
    'bytes': bytes,
    'createdAt': createdAt,
  };

  factory EpisodePrecacheEntry.fromJson(Map<String, dynamic> json) {
    final headers = <String, String>{};
    (json['headers'] as Map? ?? {}).forEach((key, value) {
      if (key != null && value != null) {
        headers[key.toString()] = value.toString();
      }
    });
    final qualities = <int>[];
    for (final value in json['qualities'] as List? ?? const []) {
      if (value is num) {
        qualities.add(value.toInt());
      } else {
        final parsed = int.tryParse('$value');
        if (parsed != null) qualities.add(parsed);
      }
    }
    return EpisodePrecacheEntry(
      number: (json['number'] as num?)?.toInt() ?? 0,
      quality: (json['quality'] as num?)?.toInt() ?? 0,
      decryptionKey: json['decryptionKey']?.toString() ?? '',
      headers: headers,
      qualities: qualities,
      danmakuId: json['danmakuId']?.toString() ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Windows 播放预存：按当前清晰度预存后续三集，播放时优先命中本地文件，
/// 未命中或预存失败则照常使用在线地址。缓存随播放推进滚动清理。
class EpisodePrecache {
  static const int ahead = 3;
  static const int maxEpisodeBytes = 600 * 1024 * 1024;
  static const int maxTotalBytes = 1536 * 1024 * 1024;

  AppRepository? _repository;
  String _root = '';
  String _dramaKey = '';
  final Map<int, EpisodePrecacheEntry> _entries = <int, EpisodePrecacheEntry>{};
  int _generation = 0;
  bool _running = false;
  bool _closed = false;
  HttpClient? _client;
  Timer? _delay;

  String get _dramaDir => p.join(_root, _dramaKey);
  String _videoPath(int number, int quality) =>
      p.join(_dramaDir, 'ep_${number}_$quality.mp4');
  String _metaPath(int number, int quality) =>
      p.join(_dramaDir, 'ep_${number}_$quality.json');

  static String _clean(String id) {
    final cleaned = id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return cleaned.isEmpty ? 'drama' : cleaned;
  }

  /// 初始化缓存根目录。任何异常都吞掉，绝不影响正常播放。
  Future<void> ensureReady(AppRepository repository) async {
    if (_closed) return;
    _repository = repository;
    if (_root.isNotEmpty) return;
    try {
      final dir = await repository.downloadDirectory();
      if (dir.trim().isEmpty) return;
      _root = p.join(dir, 'playback_cache');
      await Directory(_root).create(recursive: true);
    } catch (_) {
      _root = '';
    }
  }

  /// 切换到当前剧集的缓存目录并重建内存索引。
  Future<void> switchDrama(Drama drama) async {
    if (_closed || _root.isEmpty) return;
    final key = _clean(drama.id);
    if (_dramaKey == key) return;
    _dramaKey = key;
    _entries.clear();
    // 只看当前这部剧：其它剧的旧预存直接回收，避免多部剧缓存叠加。
    try {
      await for (final entity in Directory(_root).list(followLinks: false)) {
        if (entity is Directory && entity.path != _dramaDir) {
          await entity.delete(recursive: true);
        }
      }
    } catch (_) {}
    try {
      final dir = Directory(_dramaDir);
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || p.extension(entity.path) != '.json') continue;
        try {
          final data = jsonDecode(await entity.readAsString());
          if (data is! Map) continue;
          final entry = EpisodePrecacheEntry.fromJson(
            Map<String, dynamic>.from(data),
          );
          final video = File(_videoPath(entry.number, entry.quality));
          if (entry.number <= 0 ||
              !await video.exists() ||
              await video.length() < 1024) {
            await entity.delete();
            continue;
          }
          _entries[entry.number] = entry;
        } catch (_) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// 同步命中查询。仅当清晰度一致且本地文件有效时才算命中。
  PlaybackPlan? lookup(
    Drama drama,
    Episode episode, {
    required int quality,
  }) {
    if (_closed || _root.isEmpty || _dramaKey != _clean(drama.id)) {
      return null;
    }
    final entry = _entries[episode.number];
    if (entry == null || entry.quality != quality) return null;
    final file = File(_videoPath(entry.number, entry.quality));
    if (!file.existsSync() || file.lengthSync() < 1024) return null;
    return PlaybackPlan(
      url: Uri.file(file.path).toString(),
      headers: const {},
      decryptionKey: entry.decryptionKey,
      quality: entry.quality,
      qualities: entry.qualities,
      session: '',
      danmakuId: entry.danmakuId,
      local: true,
      // 这是在线内容的本地缓存，不是用户离线下载；保留在线语义以便
      // 清晰度标签、错误恢复等逻辑按正常在线播放处理。
      onlineCache: true,
      prefetchedBytes: entry.bytes,
      expiresAt: 0,
    );
  }

  /// 播放成功后调度预存，延迟启动以免抢占首播带宽。
  void schedule({
    required Drama drama,
    required List<Episode> episodes,
    required int currentIndex,
    required int quality,
    required AppRepository repository,
  }) {
    if (_closed || _root.isEmpty) return;
    _delay?.cancel();
    final generation = ++_generation;
    _delay = Timer(const Duration(seconds: 3), () {
      _delay = null;
      if (_closed || generation != _generation) return;
      unawaited(
        _run(
          drama,
          episodes,
          currentIndex,
          quality,
          repository,
          generation,
        ),
      );
    });
  }

  Future<void> _run(
    Drama drama,
    List<Episode> episodes,
    int currentIndex,
    int quality,
    AppRepository repository,
    int generation,
  ) async {
    if (_running) return;
    _running = true;
    try {
      final end = currentIndex + ahead < episodes.length
          ? currentIndex + ahead
          : episodes.length - 1;
      for (var i = currentIndex + 1; i <= end; i++) {
        if (_closed || generation != _generation) return;
        final episode = episodes[i];
        final entry = _entries[episode.number];
        final video = File(_videoPath(episode.number, quality));
        if (entry != null &&
            entry.quality == quality &&
            await video.exists() &&
            await video.length() > 1024) {
          continue;
        }
        try {
          await _cacheOne(drama, episode, quality, repository, generation);
        } catch (_) {
          // 单集预存失败不影响当前播放，也不阻断后续集数。
        }
        if (_closed || generation != _generation) return;
      }
      trim(episodes, currentIndex, quality: quality);
    } finally {
      _running = false;
    }
  }

  Future<void> _cacheOne(
    Drama drama,
    Episode episode,
    int quality,
    AppRepository repository,
    int generation,
  ) async {
    final plan = await repository.resolveOnline(
      drama,
      episode,
      quality: quality,
    );
    try {
      if (_closed || generation != _generation) return;
      final uri = Uri.tryParse(plan.url);
      if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
      // m3u8 是分片清单，直接落盘没有意义，保持在线播放。
      if (uri.path.toLowerCase().endsWith('.m3u8')) return;
      if (_dramaDir.isEmpty || !await Directory(_dramaDir).exists()) {
        await Directory(_dramaDir).create(recursive: true);
      }

      final target = File(_videoPath(episode.number, quality));
      final part = File('${target.path}.part');
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      _client = client;
      try {
        var offset = 0;
        if (await part.exists()) {
          final length = await part.length();
          if (length > 0 && length < maxEpisodeBytes) offset = length;
        }
        final request = await client.getUrl(uri);
        plan.headers.forEach(request.headers.set);
        request.headers.set('Accept-Encoding', 'identity');
        if (offset > 0) request.headers.set('Range', 'bytes=$offset-');
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        if (response.statusCode != 200 && response.statusCode != 206) {
          throw StateError('预存请求失败: HTTP ${response.statusCode}');
        }
        final append = response.statusCode == 206 && offset > 0;
        if (!append) offset = 0;
        final prefix = <int>[];
        final sink = part.openWrite(
          mode: append ? FileMode.append : FileMode.write,
        );
        var received = offset;
        try {
          await sink.addStream(
            response.timeout(const Duration(seconds: 25)).map((chunk) {
              if (_closed || generation != _generation) {
                throw StateError('预存已取消');
              }
              received += chunk.length;
              if (received > maxEpisodeBytes) {
                throw StateError('预存文件超过上限');
              }
              if (prefix.length < 12) {
                prefix.addAll(chunk.take(12 - prefix.length));
              }
              return chunk;
            }),
          );
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (received < 1024 ||
            prefix.length < 12 ||
            !{'ftyp', 'styp'}.contains(
              String.fromCharCodes(prefix.sublist(4, 8)),
            )) {
          throw StateError('预存文件内容不完整');
        }
        // 文件名与命中查询统一使用请求清晰度，源站回退档位只记录到 qualities。
        final entry = EpisodePrecacheEntry(
          number: episode.number,
          quality: quality,
          decryptionKey: plan.decryptionKey,
          headers: const {},
          qualities: plan.qualities,
          danmakuId: plan.danmakuId,
          bytes: received,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        );
        if (await target.exists()) await target.delete();
        await part.rename(target.path);
        await _writeMeta(entry);
        _entries[episode.number] = entry;
      } finally {
        try {
          client.close(force: true);
        } catch (_) {}
        if (identical(_client, client)) _client = null;
      }
    } finally {
      await repository.release(plan.session);
    }
  }

  Future<void> _writeMeta(EpisodePrecacheEntry entry) async {
    final meta = File(_metaPath(entry.number, entry.quality));
    final tmp = File('${meta.path}.tmp');
    await tmp.writeAsString(jsonEncode(entry.toJson()), flush: true);
    if (await meta.exists()) await meta.delete();
    await tmp.rename(meta.path);
  }

  /// 只保留当前集及后续三集。已播放过的旧缓存立即删除。
  void trim(
    List<Episode> episodes,
    int currentIndex, {
    int? quality,
  }) {
    if (_closed || _root.isEmpty) return;
    final keepNumbers = <int>{};
    final end = currentIndex + ahead < episodes.length
        ? currentIndex + ahead
        : episodes.length - 1;
    for (var i = currentIndex; i <= end && i >= 0; i++) {
      keepNumbers.add(episodes[i].number);
    }
    for (final entry in _entries.values.toList()) {
      if (!keepNumbers.contains(entry.number) ||
          (quality != null && entry.quality != quality)) {
        unawaited(_delete(entry));
      }
    }
    unawaited(_enforceGlobalLimit());
  }

  Future<void> _delete(EpisodePrecacheEntry entry) async {
    _entries.remove(entry.number);
    final paths = [
      _videoPath(entry.number, entry.quality),
      _metaPath(entry.number, entry.quality),
      '${_videoPath(entry.number, entry.quality)}.part',
    ];
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  /// 兜底上限：即使异常留下历史缓存，也不会无限占用磁盘。
  Future<void> _enforceGlobalLimit() async {
    if (_closed || _root.isEmpty) return;
    try {
      final root = Directory(_root);
      if (!await root.exists()) return;
      final found = <Map<String, dynamic>>[];
      await for (final dramaDir in root.list(followLinks: false)) {
        if (dramaDir is! Directory) continue;
        await for (final entity in dramaDir.list(followLinks: false)) {
          if (entity is! File || p.extension(entity.path) != '.json') continue;
          try {
            final data = jsonDecode(await entity.readAsString());
            if (data is Map) {
              found.add({
                'entry': EpisodePrecacheEntry.fromJson(
                  Map<String, dynamic>.from(data),
                ),
                'dir': dramaDir.path,
              });
            }
          } catch (_) {}
        }
      }
      found.sort(
        (a, b) => (a['entry'] as EpisodePrecacheEntry).createdAt.compareTo(
          (b['entry'] as EpisodePrecacheEntry).createdAt,
        ),
      );
      var total = found.fold<int>(
        0,
        (sum, item) => sum + (item['entry'] as EpisodePrecacheEntry).bytes,
      );
      for (final item in found) {
        if (total <= maxTotalBytes) break;
        final entry = item['entry'] as EpisodePrecacheEntry;
        final dir = item['dir'] as String;
        for (final path in [
          p.join(dir, 'ep_${entry.number}_${entry.quality}.mp4'),
          p.join(dir, 'ep_${entry.number}_${entry.quality}.json'),
          p.join(dir, 'ep_${entry.number}_${entry.quality}.mp4.part'),
        ]) {
          try {
            final file = File(path);
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }
        if (dir == _dramaDir) _entries.remove(entry.number);
        total -= entry.bytes;
      }
    } catch (_) {}
  }

  void cancel() {
    _generation++;
    _delay?.cancel();
    _delay = null;
    try {
      _client?.close(force: true);
    } catch (_) {}
    _client = null;
  }

  void dispose() {
    _closed = true;
    cancel();
  }
}
