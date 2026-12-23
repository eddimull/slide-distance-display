import 'dart:typed_data';

import 'sound_uri_stub.dart' if (dart.library.io) 'sound_uri_io.dart' as impl;

/// A URI a player can load [wav] from. iOS's player won't play a `data:`
/// URI (it's silent, with no error), so on a phone it's a file in the
/// temporary folder, named [name] (kept for the app's run: the same name
/// is the same sound). On the web, a `data:` URI.
Future<Uri> wavUri(Uint8List wav, String name) => impl.wavUri(wav, name);
