import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/app_ui.dart';
import 'pdf_share_stub.dart' if (dart.library.js_interop) 'pdf_share_web.dart';

/// Serviço unificado de entrega de PDFs: permite **enviar o arquivo `.pdf` para outros apps**
/// (WhatsApp, E-mail, Telegram, Drive via Web Share API Level 2 no navegador/PWA ou Share Sheet
/// nativo no Android/iOS), além de **Baixar** e **Imprimir / Visualizar**.
class PdfShareService {
  /// Formata o tamanho do arquivo PDF em KB/MB para exibir ao usuário.
  static String formatByteSize(int length) {
    if (length < 1024) return '$length B';
    final kb = length / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }

  /// Indica se a plataforma atual suporta envio direto do `.pdf` para outros apps.
  static bool get supportsDirectAppShare =>
      !kIsWeb || platformSupportsWebFileShare();

  /// Compartilha o `.pdf` diretamente com outros aplicativos (Share Sheet nativo ou Web Share API).
  /// Retorna `true` se o compartilhamento foi concluído (ou disparado com sucesso).
  static Future<PlatformPdfShareOutcome> shareToApps({
    required Uint8List bytes,
    required String fileName,
    String? title,
    String? text,
  }) async {
    if (kIsWeb) {
      return platformSharePdfFile(
        bytes: bytes,
        fileName: fileName,
        title: title,
        text: text,
      );
    }
    final ok = await Printing.sharePdf(
      bytes: bytes,
      filename: fileName,
      subject: title,
      body: text,
    );
    return ok ? PlatformPdfShareOutcome.shared : PlatformPdfShareOutcome.unsupported;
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
  /// dispare `navigator.share({ files })` no gesto direto (requisito do Chrome/Safari mobile),
  /// permitindo **Enviar para outro app**, **Baixar PDF** ou **Imprimir / Visualizar**.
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

    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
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
              const SizedBox(height: 16),
              ElevatedButton.icon(
                key: const Key('btn_pdf_enviar_app'),
                onPressed: () async {
                  final outcome = await shareToApps(
                    bytes: bytes,
                    fileName: fileName,
                    title: title,
                    text: shareText,
                  );
                  if (!sheetCtx.mounted) return;
                  if (outcome == PlatformPdfShareOutcome.shared) {
                    Navigator.pop(sheetCtx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('PDF enviado para o aplicativo selecionado!'),
                          backgroundColor: AppColors.success,
                        ),
                      );
                    }
                    return;
                  }
                  if (outcome == PlatformPdfShareOutcome.cancelled) {
                    return;
                  }
                  // Fallback: navegador desktop sem suporte a Web Share de arquivos -> baixa o arquivo
                  await downloadPdf(bytes: bytes, fileName: fileName);
                  if (!sheetCtx.mounted) return;
                  Navigator.pop(sheetCtx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text(
                          'Este navegador não permite enviar arquivos direto para outros apps. O PDF foi baixado para você anexar no WhatsApp ou E-mail!',
                        ),
                        backgroundColor: AppColors.info,
                        action: shareText != null && shareText.trim().isNotEmpty
                            ? SnackBarAction(
                                label: 'Abrir WhatsApp',
                                textColor: Colors.white,
                                onPressed: () {
                                  final phone = (whatsAppPhoneDigits ?? '').trim();
                                  final uri = Uri.parse(
                                    phone.isNotEmpty
                                        ? 'https://wa.me/$phone?text=${Uri.encodeComponent(shareText)}'
                                        : 'https://wa.me/?text=${Uri.encodeComponent(shareText)}',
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
                      ? 'Enviar PDF para outro app (WhatsApp, E-mail...)'
                      : 'Enviar / Baixar PDF para anexar',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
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
              if (kIsWeb && !webShareSupported) ...[
                const SizedBox(height: 10),
                Text(
                  'Dica: no celular (Android/iOS), o botão verde abre diretamente WhatsApp, Gmail, Drive e outros apps com o PDF anexado.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: sheetCtx.appTextSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
