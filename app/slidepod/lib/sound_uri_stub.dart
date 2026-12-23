import 'dart:typed_data';

Future<Uri> wavUri(Uint8List wav, String name) async =>
    Uri.dataFromBytes(wav, mimeType: 'audio/wav');
