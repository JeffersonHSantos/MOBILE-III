import 'package:flutter/foundation.dart';

/// Implementação fallback (mobile/desktop/testes) sem APIs de DOM do navegador.
VoidCallback registerPlatformPasteListener(void Function(Uint8List bytes) onImage) {
  return () {};
}

Future<Uint8List?> readPlatformClipboardImage() async {
  return null;
}

Future<Uint8List?> capturePlatformCameraImage() async {
  return null;
}

Future<Uint8List> compressPlatformImageBytes(
  Uint8List bytes, {
  int maxDimension = 720,
  double quality = 0.82,
}) async {
  return bytes;
}
