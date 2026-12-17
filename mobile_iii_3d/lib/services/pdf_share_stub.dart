import 'dart:typed_data';

enum PlatformPdfShareOutcome {
  shared,
  sharedFileOnly,
  cancelled,
  unsupported,
}

bool platformSupportsWebFileShare() => false;

bool platformSupportsWebImageShare() => false;

bool platformSupportsClipboardImageWrite() => false;

Future<PlatformPdfShareOutcome> platformShareFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  String? title,
  String? text,
}) async {
  return PlatformPdfShareOutcome.unsupported;
}

Future<PlatformPdfShareOutcome> platformSharePdfFile({
  required Uint8List bytes,
  required String fileName,
  String? title,
  String? text,
}) async {
  return platformShareFile(
    bytes: bytes,
    fileName: fileName,
    mimeType: 'application/pdf',
    title: title,
    text: text,
  );
}

Future<bool> platformDownloadFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  return false;
}

Future<bool> platformDownloadPdfFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  return platformDownloadFile(
    bytes: bytes,
    fileName: fileName,
    mimeType: 'application/pdf',
  );
}

Future<bool> platformCopyImageToClipboard({
  required Uint8List bytes,
  required String mimeType,
}) async {
  return false;
}
