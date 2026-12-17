import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/app_ui.dart';
import 'pdf_share_stub.dart' if (dart.library.js_interop) 'pdf_share_web.dart';

class ImageMediaInfo {
  final String mimeType;
  final String extension;

  const ImageMediaInfo({
    required this.mimeType,
    required this.extension,
  });
}

/// Serviço unificado de entrega de PDFs e imagens: permite **enviar o arquivo `.pdf` ou foto
/// junto com mensagem + link para outros apps** (WhatsApp, E-mail, Telegram, Drive via Web Share
/// API Level 2 no navegador/PWA ou Share Sheet nativo no Android/iOS), além de **Baixar**,
/// **Copiar** e **Imprimir / Visualizar**.
class PdfShareService {
  static const MethodChannel _nativeShareChannel =
      MethodChannel('br.com.bruejeff3d/share_media');

  /// Formata o tamanho do arquivo em KB/MB para exibir ao usuário.
  static String formatByteSize(int length) {
    if (length < 1024) return '$length B';
    final kb = length / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }

  /// Detecta o tipo MIME e extensão da foto a partir dos bytes mágicos (PNG, JPEG, WebP, GIF).
  static ImageMediaInfo detectImageMediaInfo(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return const ImageMediaInfo(mimeType: 'image/png', extension: 'png');
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return const ImageMediaInfo(mimeType: 'image/webp', extension: 'webp');
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return const ImageMediaInfo(mimeType: 'image/gif', extension: 'gif');
    }
    return const ImageMediaInfo(mimeType: 'image/jpeg', extension: 'jpg');
  }

  /// Indica se a plataforma atual suporta envio direto do `.pdf` para outros apps.
  static bool get supportsDirectAppShare =>
      !kIsWeb || platformSupportsWebFileShare();

  /// Indica se a plataforma atual suporta envio direto de imagem + texto para outros apps.
  static bool get supportsDirectImageShare => kIsWeb
      ? platformSupportsWebImageShare()
      : defaultTargetPlatform == TargetPlatform.android;

  /// Indica se o navegador suporta copiar imagem direto para a área de transferência (`Ctrl+V`).
  static bool get supportsClipboardImageWrite =>
      kIsWeb && platformSupportsClipboardImageWrite();

  /// Monta o `Uri` do WhatsApp com mensagem (e telefone do cliente, se disponível).
  static Uri buildWhatsAppMessageUri({
    required String message,
    String? whatsAppPhoneDigits,
  }) {
    final phone = (whatsAppPhoneDigits ?? '').replaceAll(RegExp(r'\D'), '');
    final encoded = Uri.encodeComponent(message);
    if (phone.isNotEmpty) {
      return Uri.parse('https://wa.me/$phone?text=$encoded');
    }
    return Uri.parse('https://wa.me/?text=$encoded');
  }

  /// Compartilha qualquer arquivo (foto ou `.pdf`) junto com título/mensagem para outros apps.
  static Future<PlatformPdfShareOutcome> shareMediaToApps({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? title,
    String? text,
  }) async {
    if (kIsWeb) {
      return platformShareFile(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        title: title,
        text: text,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final shared = await _nativeShareChannel.invokeMethod<bool>(
          'shareFile',
          <String, dynamic>{
            'bytes': bytes,
            'fileName': fileName,
            'mimeType': mimeType,
            'title': title,
            'text': text,
          },
        );
        if (shared == true) {
          return PlatformPdfShareOutcome.shared;
        }
      } on MissingPluginException {
        // Fallback em testes ou ambientes sem canal nativo registrado
      } on PlatformException catch (e) {
        debugPrint('Aviso no canal nativo de compartilhamento ($mimeType): $e');
      }
    }

    if (mimeType == 'application/pdf') {
      final ok = await Printing.sharePdf(
        bytes: bytes,
        filename: fileName,
        subject: title,
        body: text,
      );
      return ok ? PlatformPdfShareOutcome.shared : PlatformPdfShareOutcome.unsupported;
    }

    return PlatformPdfShareOutcome.unsupported;
  }

  /// Compartilha o `.pdf` diretamente com outros aplicativos (Share Sheet nativo ou Web Share API).
  static Future<PlatformPdfShareOutcome> shareToApps({
    required Uint8List bytes,
    required String fileName,
    String? title,
    String? text,
  }) {
    return shareMediaToApps(
      bytes: bytes,
      fileName: fileName,
      mimeType: 'application/pdf',
      title: title,
      text: text,
    );
  }

  /// Baixa qualquer arquivo (no Web faz download direto via Blob; no nativo usa share/save).
  static Future<bool> downloadFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    if (kIsWeb) {
      final downloaded = await platformDownloadFile(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
      );
      if (downloaded) return true;
    }
    if (mimeType == 'application/pdf') {
      return Printing.sharePdf(
        bytes: bytes,
        filename: fileName,
      );
    }
    final outcome = await shareMediaToApps(
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
    );
    return outcome == PlatformPdfShareOutcome.shared ||
        outcome == PlatformPdfShareOutcome.sharedFileOnly;
  }

  /// Baixa o `.pdf` (no Web faz download direto via Blob; no nativo usa share/save do sistema).
  static Future<void> downloadPdf({
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (kIsWeb) {
      final downloaded = await platformDownloadPdfFile(
        bytes: bytes,
        fileName: fileName,
      );
      if (downloaded) return;
    }
    await Printing.sharePdf(
      bytes: bytes,
      filename: fileName,
    );
  }

  /// Copia a imagem para a área de transferência (Web Desktop — ideal para colar no WhatsApp Web).
  static Future<bool> copyImageToClipboard({
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (!kIsWeb) return false;
    return platformCopyImageToClipboard(bytes: bytes, mimeType: mimeType);
  }

  /// Abre a visualização / diálogo de impressão do sistema para o `.pdf`.
  static Future<void> printPdf({
    required Uint8List bytes,
    required String fileName,
  }) async {
    await Printing.layoutPdf(
      name: fileName,
      onLayout: (_) async => bytes,
    );
  }

  /// Exibe um painel enxuto assim que o PDF está pronto, garantindo que o toque do usuário
  /// dispare `navigator.share({ files, text })` no gesto direto (requisito do Chrome/Safari mobile),
  /// permitindo **Enviar PDF + Mensagem para outro app**, **Baixar PDF** ou **Imprimir / Visualizar**.
  static Future<void> deliverPdf(
    BuildContext? context, {
    required Uint8List bytes,
    required String fileName,
    required String title,
    String? shareText,
    String? whatsAppPhoneDigits,
  }) async {
    if (context == null || !context.mounted) {
      final outcome = await shareToApps(
        bytes: bytes,
        fileName: fileName,
        title: title,
        text: shareText,
      );
      if (outcome == PlatformPdfShareOutcome.unsupported) {
        await downloadPdf(bytes: bytes, fileName: fileName);
      }
      return;
    }

    final sizeLabel = formatByteSize(bytes.length);
    final webShareSupported = supportsDirectAppShare;
    final cleanShareText = (shareText ?? '').trim();
    final hasRichMessage = cleanShareText.contains('\n');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;
        final previewBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
        final previewBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: AppColors.danger,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$fileName • $sizeLabel',
                            style: TextStyle(
                              fontSize: 12,
                              color: sheetCtx.appTextSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (hasRichMessage) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(
                        Icons.chat_rounded,
                        size: 14,
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Mensagem + Link que acompanham o .PDF:',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: sheetCtx.appTextSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 125),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: previewBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: previewBorder),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        cleanShareText,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  key: const Key('btn_pdf_enviar_app'),
                  onPressed: () async {
                    // IMPORTANTE: shareToApps DEVE ser o primeiro await no toque para manter
                    // o gesto de usuário exigido pelo Web Share API no Chrome/Safari mobile.
                    final outcome = await shareToApps(
                      bytes: bytes,
                      fileName: fileName,
                      title: title,
                      text: cleanShareText.isNotEmpty ? cleanShareText : null,
                    );
                    if (cleanShareText.isNotEmpty) {
                      try {
                        await Clipboard.setData(ClipboardData(text: cleanShareText));
                      } catch (_) {}
                    }
                    if (!sheetCtx.mounted) return;
                    if (outcome == PlatformPdfShareOutcome.shared) {
                      Navigator.pop(sheetCtx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              hasRichMessage
                                  ? 'PDF + mensagem com link enviados! (Texto também copiado)'
                                  : 'PDF enviado para o aplicativo selecionado!',
                            ),
                            backgroundColor: AppColors.success,
                          ),
                        );
                      }
                      return;
                    }
                    if (outcome == PlatformPdfShareOutcome.sharedFileOnly) {
                      Navigator.pop(sheetCtx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text(
                              'PDF enviado! A mensagem + link foram copiados — cole na conversa ou abra o WhatsApp.',
                            ),
                            backgroundColor: AppColors.info,
                            action: cleanShareText.isNotEmpty
                                ? SnackBarAction(
                                    label: 'Abrir WhatsApp',
                                    textColor: Colors.white,
                                    onPressed: () {
                                      final uri = buildWhatsAppMessageUri(
                                        message: cleanShareText,
                                        whatsAppPhoneDigits: whatsAppPhoneDigits,
                                      );
                                      launchUrl(uri, mode: LaunchMode.externalApplication);
                                    },
                                  )
                                : null,
                          ),
                        );
                      }
                      return;
                    }
                    if (outcome == PlatformPdfShareOutcome.cancelled) {
                      return;
                    }
                    // Fallback: navegador desktop sem suporte a Web Share de arquivos -> baixa o PDF
                    // e abre o WhatsApp com a mensagem + link já preenchidos!
                    await downloadPdf(bytes: bytes, fileName: fileName);
                    if (cleanShareText.isNotEmpty) {
                      final uri = buildWhatsAppMessageUri(
                        message: cleanShareText,
                        whatsAppPhoneDigits: whatsAppPhoneDigits,
                      );
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                    if (!sheetCtx.mounted) return;
                    Navigator.pop(sheetCtx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            cleanShareText.isNotEmpty
                                ? 'PDF baixado e WhatsApp aberto com a mensagem + link! Basta anexar o arquivo "$fileName".'
                                : 'Este navegador não permite enviar arquivos direto para outros apps. O PDF foi baixado para você anexar no WhatsApp ou E-mail!',
                          ),
                          backgroundColor: AppColors.info,
                          action: cleanShareText.isNotEmpty
                              ? SnackBarAction(
                                  label: 'Abrir WhatsApp',
                                  textColor: Colors.white,
                                  onPressed: () {
                                    final uri = buildWhatsAppMessageUri(
                                      message: cleanShareText,
                                      whatsAppPhoneDigits: whatsAppPhoneDigits,
                                    );
                                    launchUrl(uri, mode: LaunchMode.externalApplication);
                                  },
                                )
                              : null,
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.ios_share_rounded, size: 19),
                  label: Text(
                    webShareSupported
                        ? (hasRichMessage
                            ? 'Enviar no WhatsApp (.PDF + Mensagem + Link)'
                            : 'Enviar PDF para outro app (WhatsApp, E-mail...)')
                        : (hasRichMessage
                            ? 'Abrir WhatsApp + Baixar .PDF'
                            : 'Enviar / Baixar PDF para anexar'),
                    textAlign: TextAlign.center,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('btn_pdf_baixar'),
                        onPressed: () async {
                          await downloadPdf(bytes: bytes, fileName: fileName);
                          if (!sheetCtx.mounted) return;
                          Navigator.pop(sheetCtx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('PDF "$fileName" baixado!'),
                                backgroundColor: AppColors.primary,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Baixar PDF'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('btn_pdf_imprimir'),
                        onPressed: () async {
                          Navigator.pop(sheetCtx);
                          await printPdf(bytes: bytes, fileName: fileName);
                        },
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Imprimir'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
                if (hasRichMessage) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('btn_pdf_copiar_msg'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: cleanShareText));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Mensagem + link copiados!'),
                                backgroundColor: AppColors.primary,
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('Copiar Mensagem', style: TextStyle(fontSize: 12.5)),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('btn_pdf_abrir_wa'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: cleanShareText));
                            final uri = buildWhatsAppMessageUri(
                              message: cleanShareText,
                              whatsAppPhoneDigits: whatsAppPhoneDigits,
                            );
                            await launchUrl(uri, mode: LaunchMode.externalApplication);
                          },
                          icon: const Icon(Icons.chat_rounded, size: 16, color: AppColors.success),
                          label: const Text('Abrir WhatsApp', style: TextStyle(fontSize: 12.5)),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (kIsWeb && !webShareSupported) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Dica: no celular (Android/iOS), o botão verde envia o PDF + mensagem + link direto para o WhatsApp em um toque.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: sheetCtx.appTextSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
