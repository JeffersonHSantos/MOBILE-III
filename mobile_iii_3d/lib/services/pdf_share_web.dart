import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

enum PlatformPdfShareOutcome {
  shared,
  sharedFileOnly,
  cancelled,
  unsupported,
}

@JS('window')
external JSObject get _jsWindow;

@JS('document')
external JSObject get _jsDocument;

@JS('URL')
external JSObject get _jsUrl;

@JS('Blob')
extension type _JsBlob._(JSObject _) implements JSObject {
  external factory _JsBlob(JSArray<JSAny> parts, JSObject options);
}

@JS('File')
extension type _JsFile._(JSObject _) implements JSObject {
  external factory _JsFile(
    JSArray<JSAny> parts,
    String name,
    JSObject options,
  );
}

@JS('ClipboardItem')
extension type _JsClipboardItem._(JSObject _) implements JSObject {
  external factory _JsClipboardItem(JSObject items);
}

@JS('Image')
extension type _JsImage._(JSObject _) implements JSObject {
  external factory _JsImage();
  external set src(String value);
  external set onload(JSFunction? callback);
  external set onerror(JSFunction? callback);
  external int get naturalWidth;
  external int get naturalHeight;
}

_JsFile _createJsFile(Uint8List bytes, String fileName, String mimeType) {
  final options = JSObject();
  options['type'] = mimeType.toJS;
  return _JsFile([bytes.toJS].toJS, fileName, options);
}

bool _probeWebFileShare({
  required Uint8List sampleBytes,
  required String sampleName,
  required String mimeType,
}) {
  try {
    final navAny = _jsWindow['navigator'];
    if (navAny == null || !navAny.isA<JSObject>()) return false;
    final nav = navAny as JSObject;
    if (!nav.has('share') || !nav.has('canShare')) return false;

    final probeFile = _createJsFile(sampleBytes, sampleName, mimeType);
    final data = JSObject();
    data['files'] = [probeFile].toJS;
    final canShareAny = nav.callMethod('canShare'.toJS, data);
    return canShareAny.isA<JSBoolean>() && (canShareAny as JSBoolean).toDart;
  } catch (_) {
    return false;
  }
}

/// Verifica se o navegador suporta Web Share API com envio de arquivos PDF (`navigator.canShare({ files })`).
bool platformSupportsWebFileShare() {
  return _probeWebFileShare(
    sampleBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
    sampleName: 'probe.pdf',
    mimeType: 'application/pdf',
  );
}

/// Verifica se o navegador suporta Web Share API com envio de imagens (`navigator.canShare({ files })`).
bool platformSupportsWebImageShare() {
  return _probeWebFileShare(
    sampleBytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
    sampleName: 'probe.jpg',
    mimeType: 'image/jpeg',
  );
}

/// Verifica se o navegador suporta copiar imagem para a área de transferência (`ClipboardItem`).
bool platformSupportsClipboardImageWrite() {
  try {
    if (!_jsWindow.has('ClipboardItem')) return false;
    final navAny = _jsWindow['navigator'];
    if (navAny == null || !navAny.isA<JSObject>()) return false;
    final clipboardAny = (navAny as JSObject)['clipboard'];
    if (clipboardAny == null || !clipboardAny.isA<JSObject>()) return false;
    return (clipboardAny as JSObject).has('write');
  } catch (_) {
    return false;
  }
}

/// Abre o menu nativo de compartilhamento do sistema (WhatsApp, Gmail, Telegram, Drive...)
/// enviando qualquer arquivo (PDF ou imagem) + mensagem via Web Share API Level 2.
Future<PlatformPdfShareOutcome> platformShareFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  String? title,
  String? text,
}) async {
  try {
    final navAny = _jsWindow['navigator'];
    if (navAny == null || !navAny.isA<JSObject>()) {
      return PlatformPdfShareOutcome.unsupported;
    }
    final nav = navAny as JSObject;
    if (!nav.has('share')) return PlatformPdfShareOutcome.unsupported;

    final file = _createJsFile(bytes, fileName, mimeType);
    final trimmedTitle = title?.trim() ?? '';
    final trimmedText = text?.trim() ?? '';

    JSObject buildPayload({required bool includeTitle, required bool includeText}) {
      final obj = JSObject();
      obj['files'] = [file].toJS;
      if (includeTitle && trimmedTitle.isNotEmpty) {
        obj['title'] = trimmedTitle.toJS;
      }
      if (includeText && trimmedText.isNotEmpty) {
        obj['text'] = trimmedText.toJS;
      }
      return obj;
    }

    bool checkCanShare(JSObject payload) {
      if (!nav.has('canShare')) return true;
      final res = nav.callMethod('canShare'.toJS, payload);
      return res.isA<JSBoolean>() && (res as JSBoolean).toDart;
    }

    JSObject? payloadToShare;
    bool includedText = false;

    if (trimmedText.isNotEmpty) {
      if (trimmedTitle.isNotEmpty) {
        final full = buildPayload(includeTitle: true, includeText: true);
        if (checkCanShare(full)) {
          payloadToShare = full;
          includedText = true;
        }
      }
      if (payloadToShare == null) {
        final fileAndText = buildPayload(includeTitle: false, includeText: true);
        if (checkCanShare(fileAndText)) {
          payloadToShare = fileAndText;
          includedText = true;
        }
      }
    } else if (trimmedTitle.isNotEmpty) {
      final fileAndTitle = buildPayload(includeTitle: true, includeText: false);
      if (checkCanShare(fileAndTitle)) {
        payloadToShare = fileAndTitle;
      }
    }

    if (payloadToShare == null) {
      final filesOnly = buildPayload(includeTitle: false, includeText: false);
      if (!checkCanShare(filesOnly)) {
        return PlatformPdfShareOutcome.unsupported;
      }
      payloadToShare = filesOnly;
      includedText = false;
    }

    final promiseAny = nav.callMethod('share'.toJS, payloadToShare);
    if (promiseAny == null || !promiseAny.isA<JSPromise>()) {
      return PlatformPdfShareOutcome.unsupported;
    }
    await (promiseAny as JSPromise<JSAny?>).toDart;
    if (trimmedText.isNotEmpty && !includedText) {
      return PlatformPdfShareOutcome.sharedFileOnly;
    }
    return PlatformPdfShareOutcome.shared;
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('abort') || msg.contains('cancel')) {
      return PlatformPdfShareOutcome.cancelled;
    }
    debugPrint('Aviso ao compartilhar arquivo ($mimeType) via Web Share API: $e');
    return PlatformPdfShareOutcome.unsupported;
  }
}

/// Compatibilidade: compartilha PDF via Web Share API Level 2.
Future<PlatformPdfShareOutcome> platformSharePdfFile({
  required Uint8List bytes,
  required String fileName,
  String? title,
  String? text,
}) {
  return platformShareFile(
    bytes: bytes,
    fileName: fileName,
    mimeType: 'application/pdf',
    title: title,
    text: text,
  );
}

/// Faz o download direto de qualquer arquivo no navegador via `Blob` + `<a download>`.
Future<bool> platformDownloadFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  String? objectUrl;
  try {
    final options = JSObject();
    options['type'] = mimeType.toJS;
    final blob = _JsBlob([bytes.toJS].toJS, options);
    final urlAny = _jsUrl.callMethod('createObjectURL'.toJS, blob);
    if (urlAny == null || !urlAny.isA<JSString>()) return false;
    objectUrl = (urlAny as JSString).toDart;

    final anchorAny = _jsDocument.callMethod('createElement'.toJS, 'a'.toJS);
    if (anchorAny == null || !anchorAny.isA<JSObject>()) return false;
    final anchor = anchorAny as JSObject;
    anchor['href'] = objectUrl.toJS;
    anchor['download'] = fileName.toJS;
    final styleAny = anchor['style'];
    if (styleAny != null && styleAny.isA<JSObject>()) {
      (styleAny as JSObject)['display'] = 'none'.toJS;
    }

    final bodyAny = _jsDocument['body'];
    if (bodyAny != null && bodyAny.isA<JSObject>()) {
      (bodyAny as JSObject).callMethod('appendChild'.toJS, anchor);
    }
    anchor.callMethod('click'.toJS);
    anchor.callMethod('remove'.toJS);
    return true;
  } catch (e) {
    debugPrint('Aviso ao baixar arquivo ($mimeType) no navegador: $e');
    return false;
  } finally {
    if (objectUrl != null) {
      final urlToRevoke = objectUrl;
      Future<void>.delayed(const Duration(seconds: 30), () {
        try {
          _jsUrl.callMethod('revokeObjectURL'.toJS, urlToRevoke.toJS);
        } catch (_) {}
      });
    }
  }
}

/// Compatibilidade: baixa PDF no navegador via `Blob` + `<a download>`.
Future<bool> platformDownloadPdfFile({
  required Uint8List bytes,
  required String fileName,
}) {
  return platformDownloadFile(
    bytes: bytes,
    fileName: fileName,
    mimeType: 'application/pdf',
  );
}

Future<Uint8List?> _convertImageToPngBytes(Uint8List bytes, String mimeType) async {
  if (mimeType == 'image/png') return bytes;
  String? objectUrl;
  try {
    final blobOptions = JSObject();
    blobOptions['type'] = mimeType.toJS;
    final blob = _JsBlob([bytes.toJS].toJS, blobOptions);
    final urlAny = _jsUrl.callMethod('createObjectURL'.toJS, blob);
    if (urlAny == null || !urlAny.isA<JSString>()) return null;
    objectUrl = (urlAny as JSString).toDart;

    final completer = Completer<_JsImage?>();
    final img = _JsImage();
    img.onload = (() {
      if (!completer.isCompleted) completer.complete(img);
    }).toJS;
    img.onerror = (() {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;
    img.src = objectUrl;

    final loaded = await completer.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
    if (loaded == null || loaded.naturalWidth <= 0 || loaded.naturalHeight <= 0) {
      return null;
    }

    final canvasAny = _jsDocument.callMethod('createElement'.toJS, 'canvas'.toJS);
    if (canvasAny == null || !canvasAny.isA<JSObject>()) return null;
    final canvas = canvasAny as JSObject;
    canvas['width'] = loaded.naturalWidth.toJS;
    canvas['height'] = loaded.naturalHeight.toJS;

    final ctxAny = canvas.callMethod('getContext'.toJS, '2d'.toJS);
    if (ctxAny == null || !ctxAny.isA<JSObject>()) return null;
    (ctxAny as JSObject).callMethodVarArgs(
      'drawImage'.toJS,
      [loaded, 0.toJS, 0.toJS, loaded.naturalWidth.toJS, loaded.naturalHeight.toJS],
    );

    final dataUrlAny = canvas.callMethod('toDataURL'.toJS, 'image/png'.toJS);
    if (dataUrlAny == null || !dataUrlAny.isA<JSString>()) return null;
    final dataUrl = (dataUrlAny as JSString).toDart;
    final commaIdx = dataUrl.indexOf(',');
    if (commaIdx <= 0) return null;
    final pngBytes = base64Decode(dataUrl.substring(commaIdx + 1));
    return pngBytes.isEmpty ? null : pngBytes;
  } catch (e) {
    debugPrint('Aviso ao converter imagem para PNG (clipboard): $e');
    return null;
  } finally {
    if (objectUrl != null) {
      try {
        _jsUrl.callMethod('revokeObjectURL'.toJS, objectUrl.toJS);
      } catch (_) {}
    }
  }
}

/// Copia uma imagem para a área de transferência do navegador (ideal para colar com Ctrl+V no WhatsApp Web).
Future<bool> platformCopyImageToClipboard({
  required Uint8List bytes,
  required String mimeType,
}) async {
  if (!platformSupportsClipboardImageWrite()) return false;
  try {
    final pngBytes = await _convertImageToPngBytes(bytes, mimeType);
    if (pngBytes == null || pngBytes.isEmpty) return false;

    final nav = _jsWindow['navigator'] as JSObject;
    final clipboard = nav['clipboard'] as JSObject;

    final blobOptions = JSObject();
    blobOptions['type'] = 'image/png'.toJS;
    final pngBlob = _JsBlob([pngBytes.toJS].toJS, blobOptions);

    final itemMap = JSObject();
    itemMap['image/png'] = pngBlob;
    final item = _JsClipboardItem(itemMap);

    final promiseAny = clipboard.callMethod('write'.toJS, [item].toJS);
    if (promiseAny == null || !promiseAny.isA<JSPromise>()) return false;
    await (promiseAny as JSPromise<JSAny?>).toDart;
    return true;
  } catch (e) {
    debugPrint('Aviso ao copiar imagem para a área de transferência: $e');
    return false;
  }
}
