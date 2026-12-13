import 'dart:typed_data';

enum PlatformPdfShareOutcome {
  shared,
  cancelled,
  unsupported,
}

bool platformSupportsWebFileShare() => false;

Future<PlatformPdfShareOutcome> platformSharePdfFile({
  required Uint8List bytes,
  required String fileName,
  String? title,
  String? text,
}) async {
  return PlatformPdfShareOutcome.unsupported;
}

Future<bool> platformDownloadPdfFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  return false;
}
