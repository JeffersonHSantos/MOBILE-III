import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'image_paste_stub.dart' if (dart.library.js_interop) 'image_paste_web.dart';

/// Serviço centralizado para colar (`Ctrl+V`), escolher da galeria e comprimir fotos de projetos 3D.
class ImagePasteService {
  static final List<void Function(Uint8List bytes)> _pasteStack = [];
  static VoidCallback? _platformDisposer;

  static bool get supportsClipboardPaste => kIsWeb;

  /// Registra um receptor de `Ctrl+V` em pilha LIFO (somente a tela/modal mais no topo recebe).
  static VoidCallback addPasteListener(void Function(Uint8List bytes) onImage) {
    if (_pasteStack.isEmpty) {
      _platformDisposer = registerPlatformPasteListener((bytes) {
        if (_pasteStack.isNotEmpty) {
          _pasteStack.last(bytes);
        }
      });
    }
    _pasteStack.add(onImage);

    return () {
      _pasteStack.remove(onImage);
      if (_pasteStack.isEmpty) {
        _platformDisposer?.call();
        _platformDisposer = null;
      }
    };
  }

  /// Tenta ler uma imagem diretamente da área de transferência (clique no botão "Colar Foto").
  static Future<Uint8List?> pasteImageFromClipboard() async {
    final bytes = await readPlatformClipboardImage();
    if (bytes == null || bytes.isEmpty) return null;
    return compressForStorage(bytes);
  }

  /// Abre a câmera do dispositivo (PWA/Web via capture="environment", com fallback seguro para seletor de imagem).
  static Future<Uint8List?> captureImageFromCamera() async {
    if (kIsWeb) {
      final bytes = await capturePlatformCameraImage();
      if (bytes == null || bytes.isEmpty) return null;
      return compressForStorage(bytes);
    }
    return pickImageFromGallery();
  }

  /// Abre seletor de imagem do dispositivo/galeria e comprime automaticamente.
  static Future<Uint8List?> pickImageFromGallery() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return null;
    final bytes = await files.first.xFile.readAsBytes();
    if (bytes.isEmpty) return null;
    return compressForStorage(bytes);
  }

  /// Comprime bytes de imagem para caber com folga no SQLite, backup JSON e Firestore.
  static Future<Uint8List> compressForStorage(
    Uint8List bytes, {
    int maxDimension = 720,
    double quality = 0.82,
  }) async {
    if (bytes.isEmpty) return bytes;
    var out = await compressPlatformImageBytes(
      bytes,
      maxDimension: maxDimension,
      quality: quality,
    );
    // Se ainda ficar acima de 300 KB, faz uma segunda passagem um pouco mais enxuta
    if (out.length > 300000) {
      out = await compressPlatformImageBytes(
        out,
        maxDimension: 520,
        quality: 0.70,
      );
    }
    return out;
  }

  static Uint8List? decodeBase64Safe(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = base64Decode(raw.trim());
      return decoded.isEmpty ? null : decoded;
    } catch (_) {
      return null;
    }
  }

  static String? encodeBase64IfValid(Uint8List? bytes, {int maxBytes = 420000}) {
    if (bytes == null || bytes.isEmpty) return null;
    if (bytes.length > maxBytes) return null;
    return base64Encode(bytes);
  }
}
