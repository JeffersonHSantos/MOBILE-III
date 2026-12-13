import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

enum PlatformPdfShareOutcome {
  shared,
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

_JsFile _createPdfJsFile(Uint8List bytes, String fileName) {
  final options = JSObject();
  options['type'] = 'application/pdf'.toJS;
  return _JsFile([bytes.toJS].toJS, fileName, options);
}

/// Verifica se o navegador suporta Web Share API com envio de arquivos PDF (`navigator.canShare({ files })`).
bool platformSupportsWebFileShare() {
  try {
    final navAny = _jsWindow['navigator'];
    if (navAny == null || !navAny.isA<JSObject>()) return false;
    final nav = navAny as JSObject;
    if (!nav.has('share') || !nav.has('canShare')) return false;

    final probeFile = _createPdfJsFile(Uint8List.fromList([0x25, 0x50, 0x44, 0x46]), 'probe.pdf');
    final data = JSObject();
    data['files'] = [probeFile].toJS;
    final canShareAny = nav.callMethod('canShare'.toJS, data);
    return canShareAny.isA<JSBoolean>() && (canShareAny as JSBoolean).toDart;
  } catch (_) {
    return false;
  }
}

/// Abre o menu nativo de compartilhamento do sistema (WhatsApp, Gmail, Telegram, Drive...)
/// enviando o arquivo `.pdf` via Web Share API Level 2.
Future<PlatformPdfShareOutcome> platformSharePdfFile({
  required Uint8List bytes,
  required String fileName,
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

    final file = _createPdfJsFile(bytes, fileName);

    final fullData = JSObject();
    fullData['files'] = [file].toJS;
    if (title != null && title.trim().isNotEmpty) {
      fullData['title'] = title.trim().toJS;
    }
    if (text != null && text.trim().isNotEmpty) {
      fullData['text'] = text.trim().toJS;
    }

    JSObject payloadToShare = fullData;
    if (nav.has('canShare')) {
      final canFull = nav.callMethod('canShare'.toJS, fullData);
      final supportsFull = canFull.isA<JSBoolean>() && (canFull as JSBoolean).toDart;
      if (!supportsFull) {
        final filesOnly = JSObject();
        filesOnly['files'] = [file].toJS;
        final canFiles = nav.callMethod('canShare'.toJS, filesOnly);
        final supportsFiles = canFiles.isA<JSBoolean>() && (canFiles as JSBoolean).toDart;
        if (!supportsFiles) {
          return PlatformPdfShareOutcome.unsupported;
        }
        payloadToShare = filesOnly;
      }
    }

    final promiseAny = nav.callMethod('share'.toJS, payloadToShare);
    if (promiseAny == null || !promiseAny.isA<JSPromise>()) {
      return PlatformPdfShareOutcome.unsupported;
    }
    await (promiseAny as JSPromise<JSAny?>).toDart;
    return PlatformPdfShareOutcome.shared;
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('abort') || msg.contains('cancel')) {
      return PlatformPdfShareOutcome.cancelled;
    }
    debugPrint('Aviso ao compartilhar PDF via Web Share API: $e');
    return PlatformPdfShareOutcome.unsupported;
  }
}

/// Faz o download direto do arquivo `.pdf` no navegador via `Blob` + `<a download>`.
Future<bool> platformDownloadPdfFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  String? objectUrl;
  try {
    final options = JSObject();
    options['type'] = 'application/pdf'.toJS;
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
    debugPrint('Aviso ao baixar PDF no navegador: $e');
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
