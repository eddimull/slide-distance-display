import 'dart:convert';
import 'dart:typed_data';

import 'multitrack_store_stub.dart'
    if (dart.library.io) 'multitrack_store_io.dart'
    as impl;

/// A finished multitrack: which chorale ([Chorale.id]; saved before
/// it was kept: the B♭, the only one then), when it was made, its score,
/// its tries, and each part's kept take as [MultitrackSession.log] gives
/// it (null: a mix saved before the notes were kept).
typedef MixSummary = ({
  String id,
  String chorale,
  DateTime made,
  int score,
  int tries,
  List<Object?>? parts,
});

String mixToJson(MixSummary m) => jsonEncode({
  'id': m.id,
  'chorale': m.chorale,
  'made': m.made.toUtc().toIso8601String(),
  'score': m.score,
  'tries': m.tries,
  if (m.parts != null) 'parts': m.parts,
});

MixSummary mixFromJson(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  return (
    id: m['id'] as String,
    chorale: m['chorale'] as String? ?? 'bflat',
    made: DateTime.parse(m['made'] as String).toLocal(),
    score: (m['score'] as num).toInt(),
    tries: (m['tries'] as num).toInt(),
    parts: m['parts'] as List<Object?>?,
  );
}

/// Finished multitracks, the mix of each as a WAV, newest first.
abstract class MultitrackStore {
  /// The app's own: files in the documents directory on the phone, or a
  /// [MemoryMultitrackStore] where files can't be written (web).
  static Future<MultitrackStore> open() => impl.openMultitrackStore();

  Future<void> save(MixSummary mix, Uint8List wav);
  Future<List<MixSummary>> list();
  Future<Uint8List?> wav(String id);
}

/// Kept for this run of the app only.
class MemoryMultitrackStore implements MultitrackStore {
  final _mixes = <String, (MixSummary, Uint8List)>{};

  @override
  Future<void> save(MixSummary mix, Uint8List wav) async =>
      _mixes[mix.id] = (mix, wav);

  @override
  Future<List<MixSummary>> list() async =>
      [for (final m in _mixes.values) m.$1]
        ..sort((a, b) => b.made.compareTo(a.made));

  @override
  Future<Uint8List?> wav(String id) async => _mixes[id]?.$2;
}
