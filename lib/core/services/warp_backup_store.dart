import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../features/workspace/domain/warp_codec.dart';
import 'app_config_dir.dart';
import 'atomic_file.dart';

/// The raw table block read from a warp memory before the app first wrote to
/// it, kept so the memory can be put back exactly.
class WarpBackup {
  WarpBackup({
    required this.projectorKey,
    required this.modelId,
    required this.slot,
    required this.takenAt,
    required this.type,
    required this.method,
    required this.block,
    this.gridColumns,
    this.gridRows,
    this.storedAt,
    this.writeUnfinished = false,
  });

  /// Opaque to the store: the caller decides what identifies a projector.
  final String projectorKey;

  /// Parameter id of the model, such as `001c_00_26`.
  final String modelId;

  final WarpSlot slot;

  /// UTC.
  final DateTime takenAt;

  /// Table type code and method byte the block was read with.
  final int type;
  final int method;

  /// Control point counts read with the block.
  final int? gridColumns;
  final int? gridRows;

  /// The memory's last store time as read with the block, UTC.
  final DateTime? storedAt;

  /// The bytes exactly as read.
  final Uint8List block;

  /// The last write to the memory did not finish: what it holds now may be
  /// half written, so this backup must not be replaced by it.
  final bool writeUnfinished;

  WarpBackup withWriteUnfinished(bool value) => WarpBackup(
    projectorKey: projectorKey,
    modelId: modelId,
    slot: slot,
    takenAt: takenAt,
    type: type,
    method: method,
    block: block,
    gridColumns: gridColumns,
    gridRows: gridRows,
    storedAt: storedAt,
    writeUnfinished: value,
  );
}

/// One JSON file per projector key and memory in [root].
class WarpBackupStore {
  WarpBackupStore(this.root);

  /// `<config dir>/warp_backups`.
  factory WarpBackupStore.inConfigDir() =>
      WarpBackupStore(Directory(appConfigFilePath('warp_backups')));

  final Directory root;

  static const _version = 1;

  /// Null when there is no backup, and when the file is there but cannot be
  /// used. Such a file stays: it may still be recoverable by hand, and it is
  /// the only copy of what the memory held. [save] moves it aside first.
  Future<WarpBackup?> load(String projectorKey, WarpSlot slot) async =>
      readJsonConfigOrQuarantine<WarpBackup?>(
        _file(projectorKey, slot).path,
        'Warp backup',
        (json) => _parse(json as Map<String, Object?>, projectorKey, slot),
        keepInPlace: true,
      );

  static WarpBackup? _parse(
    Map<String, Object?> json,
    String projectorKey,
    WarpSlot slot,
  ) {
    if (json['version'] != _version) {
      throw const FormatException('unsupported version');
    }
    // Two keys can sanitise to one file name; the file belongs to whoever
    // wrote it.
    if (json['projectorKey'] != projectorKey) return null;
    if (json['slot'] as String != slot.name) {
      throw const FormatException('the file holds another memory');
    }
    return WarpBackup(
      projectorKey: projectorKey,
      modelId: json['modelId'] as String,
      slot: slot,
      takenAt: DateTime.parse(json['takenAt'] as String).toUtc(),
      type: json['type'] as int,
      method: json['method'] as int,
      gridColumns: _optional<int>(json, 'gridColumns'),
      gridRows: _optional<int>(json, 'gridRows'),
      storedAt: _optional<String>(json, 'storedAt') == null
          ? null
          : DateTime.parse(json['storedAt'] as String).toUtc(),
      block: base64Decode(json['block'] as String),
      // Absent in files written before the mark existed.
      writeUnfinished: json['writeUnfinished'] as bool? ?? false,
    );
  }

  /// Replaces an existing backup of the same key and memory. Throws when it
  /// cannot be written, also when a file that [load] could not use cannot be
  /// moved aside.
  Future<void> save(WarpBackup backup) async {
    if (backup.slot == WarpSlot.ram) {
      throw ArgumentError.value(backup.slot, 'slot', 'RAM has no backup');
    }
    final json = <String, Object?>{
      'version': _version,
      'projectorKey': backup.projectorKey,
      'modelId': backup.modelId,
      'slot': backup.slot.name,
      'takenAt': backup.takenAt.toUtc().toIso8601String(),
      'type': backup.type,
      'method': backup.method,
      'gridColumns': backup.gridColumns,
      'gridRows': backup.gridRows,
      'storedAt': backup.storedAt?.toUtc().toIso8601String(),
      'block': base64Encode(backup.block),
      'writeUnfinished': backup.writeUnfinished,
    };
    await writeFileAtomic(
      _file(backup.projectorKey, backup.slot).path,
      jsonEncode(json),
    );
  }

  Future<void> delete(String projectorKey, WarpSlot slot) async {
    final file = _file(projectorKey, slot);
    if (await file.exists()) await file.delete();
  }

  /// A key that is present but null is fine; a key that is absent is not.
  static T? _optional<T>(Map<String, Object?> json, String key) {
    if (!json.containsKey(key)) throw FormatException('missing $key');
    return json[key] as T?;
  }

  File _file(String projectorKey, WarpSlot slot) {
    final safe = projectorKey.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9._-]'),
      '_',
    );
    return File(
      '${root.path}${Platform.pathSeparator}${safe}_${slot.name}.json',
    );
  }
}
