import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

@JS('window')
external JSObject get _jsWindow;

@JS('document')
external JSObject get _jsDocument;

@JS('URL')
external JSObject get _jsUrl;

@JS('Blob')
extension type _JsBlob._(JSObject _) implements JSObject {
  external factory _JsBlob(JSArray<JSAny> parts, JSObject options);
  external JSPromise<JSArrayBuffer> arrayBuffer();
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

/// Registra listener global de `paste` (`Ctrl+V`) no navegador para capturar imagens.
VoidCallback registerPlatformPasteListener(void Function(Uint8List bytes) onImage) {
  final jsListener = ((JSObject event) {
    unawaited(_handlePasteEvent(event, onImage));
  }).toJS;

  _jsWindow.callMethod('addEventListener'.toJS, 'paste'.toJS, jsListener);
  return () {
    _jsWindow.callMethod('removeEventListener'.toJS, 'paste'.toJS, jsListener);
  };
}

Future<void> _handlePasteEvent(
  JSObject event,
  void Function(Uint8List bytes) onImage,
) async {
  try {
    final clipboardData = event['clipboardData'];
    if (clipboardData == null || !clipboardData.isA<JSObject>()) return;
    final items = (clipboardData as JSObject)['items'];
    if (items == null || !items.isA<JSObject>()) return;
    final itemsObj = items as JSObject;
    final lengthAny = itemsObj['length'];
    final length = lengthAny.isA<JSNumber>() ? (lengthAny as JSNumber).toDartInt : 0;

    for (int i = 0; i < length; i++) {
      final itemAny = itemsObj['$i'];
      if (itemAny == null || !itemAny.isA<JSObject>()) continue;
      final item = itemAny as JSObject;
      final typeAny = item['type'];
      final type = typeAny.isA<JSString>() ? (typeAny as JSString).toDart : '';
      if (!type.startsWith('image/')) continue;

      final fileAny = item.callMethod('getAsFile'.toJS);
      if (fileAny == null || !fileAny.isA<JSObject>()) continue;

      final blob = fileAny as _JsBlob;
      final buf = await blob.arrayBuffer().toDart;
      final rawBytes = buf.toDart.asUint8List();
      if (rawBytes.isEmpty) continue;

      final compressed = await compressPlatformImageBytes(rawBytes);
      onImage(compressed);
      return;
    }
  } catch (e) {
    debugPrint('Aviso ao colar imagem via Ctrl+V: $e');
  }
}

/// Abre a câmera do dispositivo no navegador/PWA (`<input type="file" accept="image/*" capture="environment">`).
Future<Uint8List?> capturePlatformCameraImage() async {
  try {
    final inputAny = _jsDocument.callMethod('createElement'.toJS, 'input'.toJS);
    if (inputAny == null || !inputAny.isA<JSObject>()) return null;
    final input = inputAny as JSObject;
    input['type'] = 'file'.toJS;
    input['accept'] = 'image/*'.toJS;
    input.callMethod('setAttribute'.toJS, 'capture'.toJS, 'environment'.toJS);
    final styleAny = input['style'];
    if (styleAny != null && styleAny.isA<JSObject>()) {
      (styleAny as JSObject)['display'] = 'none'.toJS;
    }

    final bodyAny = _jsDocument['body'];
    if (bodyAny != null && bodyAny.isA<JSObject>()) {
      (bodyAny as JSObject).callMethod('appendChild'.toJS, input);
    }

    final completer = Completer<Uint8List?>();
    void completeSafe(Uint8List? value) {
      if (!completer.isCompleted) {
        completer.complete(value);
      }
      try {
        input.callMethod('remove'.toJS);
      } catch (_) {}
    }

    final onChange = ((JSObject _) {
      unawaited(() async {
        try {
          final filesAny = input['files'];
          if (filesAny == null || !filesAny.isA<JSObject>()) {
            completeSafe(null);
            return;
          }
          final filesObj = filesAny as JSObject;
          final lenAny = filesObj['length'];
          final len = lenAny.isA<JSNumber>() ? (lenAny as JSNumber).toDartInt : 0;
          if (len <= 0) {
            completeSafe(null);
            return;
          }
          final fileAny = filesObj['0'];
          if (fileAny == null || !fileAny.isA<JSObject>()) {
            completeSafe(null);
            return;
          }
          final buf = await (fileAny as _JsBlob).arrayBuffer().toDart;
          final rawBytes = buf.toDart.asUint8List();
          if (rawBytes.isEmpty) {
            completeSafe(null);
            return;
          }
          completeSafe(await compressPlatformImageBytes(rawBytes));
        } catch (e) {
          debugPrint('Aviso ao capturar foto pela câmera Web: $e');
          completeSafe(null);
        }
      }());
    }).toJS;

    final onCancel = ((JSObject _) {
      completeSafe(null);
    }).toJS;

    input.callMethod('addEventListener'.toJS, 'change'.toJS, onChange);
    input.callMethod('addEventListener'.toJS, 'cancel'.toJS, onCancel);
    input.callMethod('click'.toJS);

    return await completer.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () {
        completeSafe(null);
        return null;
      },
    );
  } catch (e) {
    debugPrint('Aviso ao abrir câmera Web: $e');
    return null;
  }
}

/// Lê imagem diretamente da área de transferência via `navigator.clipboard.read()`.
Future<Uint8List?> readPlatformClipboardImage() async {
  try {
    final nav = _jsWindow['navigator'];
    if (nav == null || !nav.isA<JSObject>()) return null;
    final clipboard = (nav as JSObject)['clipboard'];
    if (clipboard == null || !clipboard.isA<JSObject>()) return null;
    final clipboardObj = clipboard as JSObject;
    if (!clipboardObj.has('read')) return null;

    final promiseAny = clipboardObj.callMethod('read'.toJS);
    if (promiseAny == null || !promiseAny.isA<JSPromise>()) return null;

    final itemsAny = await (promiseAny as JSPromise<JSAny?>).toDart;
    if (itemsAny == null || !itemsAny.isA<JSObject>()) return null;
    final itemsObj = itemsAny as JSObject;
    final lengthAny = itemsObj['length'];
    final length = lengthAny.isA<JSNumber>() ? (lengthAny as JSNumber).toDartInt : 0;

    for (int i = 0; i < length; i++) {
      final itemAny = itemsObj['$i'];
      if (itemAny == null || !itemAny.isA<JSObject>()) continue;
      final item = itemAny as JSObject;
      final typesAny = item['types'];
      if (typesAny == null || !typesAny.isA<JSObject>()) continue;
      final typesObj = typesAny as JSObject;
      final typesLenAny = typesObj['length'];
      final typesLen = typesLenAny.isA<JSNumber>() ? (typesLenAny as JSNumber).toDartInt : 0;

      for (int j = 0; j < typesLen; j++) {
        final tAny = typesObj['$j'];
        final mime = tAny.isA<JSString>() ? (tAny as JSString).toDart : '';
        if (!mime.startsWith('image/')) continue;

        final blobPromise = item.callMethod('getType'.toJS, mime.toJS);
        if (blobPromise == null || !blobPromise.isA<JSPromise>()) continue;
        final blobAny = await (blobPromise as JSPromise<JSAny?>).toDart;
        if (blobAny == null || !blobAny.isA<JSObject>()) continue;

        final buf = await (blobAny as _JsBlob).arrayBuffer().toDart;
        final rawBytes = buf.toDart.asUint8List();
        if (rawBytes.isEmpty) continue;
        return await compressPlatformImageBytes(rawBytes);
      }
    }
  } catch (e) {
    debugPrint('Aviso navigator.clipboard.read(): $e');
  }
  return null;
}

/// Redimensiona e comprime imagem no navegador via `<canvas>` para JPEG leve (~40-90 KB).
Future<Uint8List> compressPlatformImageBytes(
  Uint8List bytes, {
  int maxDimension = 720,
  double quality = 0.82,
}) async {
  String? objectUrl;
  try {
    final blobOptions = JSObject();
    final blob = _JsBlob([bytes.toJS].toJS, blobOptions);
    final urlAny = _jsUrl.callMethod('createObjectURL'.toJS, blob);
    if (urlAny == null || !urlAny.isA<JSString>()) return bytes;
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
      const Duration(seconds: 6),
      onTimeout: () => null,
    );
    if (loaded == null || loaded.naturalWidth <= 0 || loaded.naturalHeight <= 0) {
      return bytes;
    }

    int targetW = loaded.naturalWidth;
    int targetH = loaded.naturalHeight;
    if (targetW > maxDimension || targetH > maxDimension) {
      if (targetW >= targetH) {
        targetH = (targetH * maxDimension / targetW).round().clamp(1, maxDimension);
        targetW = maxDimension;
      } else {
        targetW = (targetW * maxDimension / targetH).round().clamp(1, maxDimension);
        targetH = maxDimension;
      }
    }

    final canvasAny = _jsDocument.callMethod('createElement'.toJS, 'canvas'.toJS);
    if (canvasAny == null || !canvasAny.isA<JSObject>()) return bytes;
    final canvas = canvasAny as JSObject;
    canvas['width'] = targetW.toJS;
    canvas['height'] = targetH.toJS;

    final ctxAny = canvas.callMethod('getContext'.toJS, '2d'.toJS);
    if (ctxAny == null || !ctxAny.isA<JSObject>()) return bytes;
    final ctx = ctxAny as JSObject;

    // Fundo branco limpo para PNGs com transparência não ficarem com fundo preto no JPEG
    ctx['fillStyle'] = '#FFFFFF'.toJS;
    ctx.callMethodVarArgs('fillRect'.toJS, [0.toJS, 0.toJS, targetW.toJS, targetH.toJS]);
    ctx.callMethodVarArgs('drawImage'.toJS, [loaded, 0.toJS, 0.toJS, targetW.toJS, targetH.toJS]);

    final dataUrlAny = canvas.callMethod('toDataURL'.toJS, 'image/jpeg'.toJS, quality.toJS);
    if (dataUrlAny == null || !dataUrlAny.isA<JSString>()) return bytes;
    final dataUrl = (dataUrlAny as JSString).toDart;
    final commaIdx = dataUrl.indexOf(',');
    if (commaIdx <= 0) return bytes;

    final compressed = base64Decode(dataUrl.substring(commaIdx + 1));
    if (compressed.isEmpty) return bytes;

    // Se a imagem original já era menor e pequena em dimensões, preserva a menor
    if (bytes.length <= 120000 &&
        loaded.naturalWidth <= maxDimension &&
        loaded.naturalHeight <= maxDimension &&
        bytes.length < compressed.length) {
      return bytes;
    }
    return compressed;
  } catch (e) {
    debugPrint('Aviso na compressão de imagem Web: $e');
    return bytes;
  } finally {
    if (objectUrl != null) {
      try {
        _jsUrl.callMethod('revokeObjectURL'.toJS, objectUrl.toJS);
      } catch (_) {}
    }
  }
}
