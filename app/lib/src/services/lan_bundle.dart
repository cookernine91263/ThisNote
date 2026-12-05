import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import '../data/repository.dart';

/// 局域网互传的整包格式。
///
/// 一个 zip 里只有一个 `manifest.json` 和 `assets/` 下的图片。manifest 直接
/// 保存笔记的 JSON（和磁盘上的格式一致），接收端为每篇笔记重新生成 id，
/// 再把图片重新落盘，所以两台设备上已有的同名笔记不会被覆盖。
const String lanBundleApp = 'ThisNote';
const int lanBundleFormat = 1;

/// 发送和接收都限制在 512 MB，避免对方发来一个解压炸弹把磁盘写满。
const int lanBundleMaxBytes = 512 * 1024 * 1024;

const int lanBundleMaxNotes = 500;

class LanBundleException implements Exception {
  LanBundleException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 把选中的笔记连同正文里引用的图片打成一个 zip。
Future<Uint8List> buildLanBundle(
  NoteStore store,
  List<Note> notes, {
  required String from,
}) async {
  if (notes.isEmpty) {
    throw LanBundleException('No notes to send');
  }
  final archive = Archive();
  final assets = <String, List<int>>{};
  final payload = <Map<String, dynamic>>[];
  final uuid = const Uuid();

  for (final note in notes) {
    final json = note.toJson();
    // 收件人没有相同的文件夹结构，文件夹信息不跟着走。
    json['folderId'] = null;
    json['sortOrder'] = 0;
    json['pinned'] = false;
    json['fixed'] = false;
    json['delta'] = await _collectAssets(
      (json['delta'] as List?) ?? const [],
      store,
      assets,
    );
    payload.add(json);
  }

  for (final entry in assets.entries) {
    final bytes = entry.value;
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  final manifest = utf8.encode(
    jsonEncode({
      'app': lanBundleApp,
      'format': lanBundleFormat,
      'from': from,
      'createdAt': DateTime.now().toIso8601String(),
      'bundleId': uuid.v4(),
      'notes': payload,
    }),
  );
  archive.addFile(ArchiveFile('manifest.json', manifest.length, manifest));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// 解析收到的 zip，把笔记写成新笔记并返回它们。
///
/// 每篇笔记都会得到新的 id；正文里指向 `assets/...` 的图片会重新保存成
/// 本机资产，避免和发送端的文件互相覆盖。
Future<List<Note>> importLanBundle(NoteStore store, Uint8List bytes) async {
  if (bytes.isEmpty) {
    throw LanBundleException('Empty bundle');
  }
  if (bytes.length > lanBundleMaxBytes) {
    throw LanBundleException('Bundle is too large');
  }
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (_) {
    throw LanBundleException('Not a ThisNote bundle');
  }

  Map<String, dynamic>? manifest;
  final assets = <String, List<int>>{};
  var total = 0;
  for (final entry in archive.files) {
    if (!entry.isFile) continue;
    total += entry.size;
    if (total > lanBundleMaxBytes) {
      throw LanBundleException('Bundle is too large');
    }
    final name = entry.name.replaceAll('\\', '/');
    if (name == 'manifest.json') {
      try {
        final decoded = jsonDecode(
          utf8.decode(entry.content as List<int>, allowMalformed: true),
        );
        if (decoded is Map) manifest = decoded.cast<String, dynamic>();
      } catch (_) {
        throw LanBundleException('Invalid manifest');
      }
      continue;
    }
    // 只接受 assets/<文件名> 这一层，防止 zip 里的路径跳出目录。
    final base = p.posix.basename(name);
    if (name != 'assets/$base' || base.isEmpty || base == '.' || base == '..') {
      throw LanBundleException('Invalid asset path');
    }
    assets[base] = entry.content as List<int>;
  }

  final data = manifest;
  if (data == null || data['app'] != lanBundleApp) {
    throw LanBundleException('Not a ThisNote bundle');
  }
  if (data['format'] is! int || (data['format'] as int) > lanBundleFormat) {
    throw LanBundleException('Unsupported bundle format');
  }
  final rawNotes = data['notes'];
  if (rawNotes is! List || rawNotes.isEmpty) {
    throw LanBundleException('Bundle has no notes');
  }
  if (rawNotes.length > lanBundleMaxNotes) {
    throw LanBundleException('Too many notes');
  }

  final uuid = const Uuid();
  final restored = <String, String>{};
  final result = <Note>[];
  for (final item in rawNotes) {
    if (item is! Map) continue;
    try {
      final json = item.cast<String, dynamic>();
      final delta = await _restoreAssets(
        (json['delta'] as List?) ?? const [],
        assets,
        store,
        restored,
      );
      final note = Note.fromJson({
        ...json,
        'id': uuid.v4(),
        'delta': delta,
        'folderId': null,
        'sortOrder': 0,
        'pinned': false,
        'fixed': false,
        'deletedAt': null,
        'cursorOffset': 0,
        'scrollOffset': 0,
      });
      await store.saveNote(note);
      result.add(note);
    } catch (_) {
      // 单篇格式不对时跳过，其余笔记仍然可以落盘。
    }
  }
  if (result.isEmpty) {
    throw LanBundleException('Bundle has no valid notes');
  }
  return result;
}

/// 把 delta 里引用到的资产收集起来，并统一成 `assets/<文件名>`。
Future<List<dynamic>> _collectAssets(
  List<dynamic> delta,
  NoteStore store,
  Map<String, List<int>> assets,
) async {
  final result = <dynamic>[];
  for (final op in delta) {
    if (op is! Map) {
      result.add(op);
      continue;
    }
    final map = <String, dynamic>{...op.cast<String, dynamic>()};
    final insert = map['insert'];
    if (insert is Map) {
      final image = insert['image'];
      if (image is String && image.startsWith('assets/')) {
        final name = p.posix.basename(image);
        final archivePath = 'assets/$name';
        if (!assets.containsKey(archivePath)) {
          try {
            final file = File(store.resolveAsset(image));
            if (await file.exists()) {
              assets[archivePath] = await file.readAsBytes();
            }
          } catch (_) {
            // 图片已经丢失时保留原引用，至少正文还能打开。
          }
        }
        map['insert'] = <String, dynamic>{
          ...insert.cast<String, dynamic>(),
          'image': archivePath,
        };
      }
    }
    result.add(map);
  }
  return result;
}

/// 把包里的图片重新写进本机 assets，并改写 delta 里的引用。
Future<List<dynamic>> _restoreAssets(
  List<dynamic> delta,
  Map<String, List<int>> assets,
  NoteStore store,
  Map<String, String> restored,
) async {
  final result = <dynamic>[];
  for (final op in delta) {
    if (op is! Map) {
      result.add(op);
      continue;
    }
    final map = <String, dynamic>{...op.cast<String, dynamic>()};
    final insert = map['insert'];
    if (insert is Map) {
      final image = insert['image'];
      if (image is String && image.startsWith('assets/')) {
        final name = p.posix.basename(image);
        var saved = restored[name];
        final data = assets[name];
        if (saved == null && data != null) {
          final extension = p.posix.extension(name);
          saved = await store.saveAsset(
            Uint8List.fromList(data),
            extension.isEmpty ? 'png' : extension.substring(1),
          );
          restored[name] = saved;
        }
        if (saved != null) {
          map['insert'] = <String, dynamic>{
            ...insert.cast<String, dynamic>(),
            'image': saved,
          };
        }
      }
    }
    result.add(map);
  }
  return result;
}
