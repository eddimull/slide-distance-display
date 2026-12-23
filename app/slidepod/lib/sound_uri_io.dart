import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<Uri> wavUri(Uint8List wav, String name) async {
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/sounds/$name.wav');
    await file.create(recursive: true);
    await file.writeAsBytes(wav, flush: true);
    return Uri.file(file.path);
  } catch (_) {
    // No temporary folder (tests): Android plays this as well.
    return Uri.dataFromBytes(wav, mimeType: 'audio/wav');
  }
}
