import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'multitrack_store.dart';

Future<MultitrackStore> openMultitrackStore() async {
  final docs = await getApplicationDocumentsDirectory();
  return FileMultitrackStore(Directory('${docs.path}/multitrack'));
}

/// Each mix is `<id>.wav` and `<id>.json`.
class FileMultitrackStore implements MultitrackStore {
  final Directory dir;
  FileMultitrackStore(this.dir);

  // Ids are TakeStore.newId's; refuse anything that could reach outside
  // the folder.
  static bool _safe(String id) =>
      RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id);

  @override
  Future<void> save(MixSummary mix, Uint8List wav) async {
    if (!_safe(mix.id)) throw ArgumentError.value(mix.id, 'mix.id');
    await dir.create(recursive: true);
    await File('${dir.path}/${mix.id}.wav').writeAsBytes(wav, flush: true);
    // JSON last: a mix is listed only once its audio is on disk.
    final tmp = File('${dir.path}/${mix.id}.json.tmp');
    await tmp.writeAsString(mixToJson(mix), flush: true);
    await tmp.rename('${dir.path}/${mix.id}.json');
  }

  @override
  Future<List<MixSummary>> list() async {
    if (!await dir.exists()) return [];
    final out = <MixSummary>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        out.add(mixFromJson(await f.readAsString()));
      } catch (_) {
        // A damaged file: left out rather than the whole list failing.
      }
    }
    out.sort((a, b) => b.made.compareTo(a.made));
    return out;
  }

  @override
  Future<Uint8List?> wav(String id) async {
    if (!_safe(id)) return null;
    final f = File('${dir.path}/$id.wav');
    return await f.exists() ? f.readAsBytes() : null;
  }
}
