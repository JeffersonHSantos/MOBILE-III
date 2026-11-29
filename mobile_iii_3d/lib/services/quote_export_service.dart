import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'company_settings_service.dart';

class QuoteExportData {
  final String projeto;
  final String materiaisResumo;
  final int tempoMinutos;
  final double valorFinal;
  final String canalNome;
  final String formaPagamento;
  final int validadeDias;

  const QuoteExportData({
    required this.projeto,
    required this.materiaisResumo,
    required this.tempoMinutos,
    required this.valorFinal,
    required this.canalNome,
    required this.formaPagamento,
    this.validadeDias = 15,
  });
}

class QuoteExportService {
  static final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  static String _formatTempo(int minutos) {
    final h = minutos ~/ 60;
    final m = minutos % 60;
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}min';
  }

  /// Gera mensagem comercial para o cliente (sem expor custos internos/margem).
  static String buildWhatsAppMessage(QuoteExportData data) {
    final tempo = _formatTempo(data.tempoMinutos);
    final valor = _currency.format(data.valorFinal);
    return '''*ORÇAMENTO DE IMPRESSÃO 3D*
━━━━━━━━━━━━━━━━━━━━
*Projeto:* ${data.projeto}
*Material/Cores:* ${data.materiaisResumo.isEmpty ? 'Conforme especificação' : data.materiaisResumo}
*Tempo estimado de produção:* $tempo
*Forma de pagamento:* ${data.formaPagamento} (${data.canalNome})
━━━━━━━━━━━━━━━━━━━━
*Valor Final:* $valor
_Validade do orçamento: ${data.validadeDias} dias._''';
  }

  /// Abre WhatsApp Web/App com a mensagem pronta e copia para área de transferência como fallback.
  static Future<void> shareViaWhatsApp(
    BuildContext context,
    QuoteExportData data,
  ) async {
    final msg = buildWhatsAppMessage(data);
    await Clipboard.setData(ClipboardData(text: msg));

    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          launched
              ? 'WhatsApp aberto com o orçamento (texto também copiado)!'
              : 'Orçamento copiado! Cole no WhatsApp para enviar ao cliente.',
        ),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
  }

  /// Gera link compartilhável com os dados públicos do orçamento.
  static String buildShareableLink(QuoteExportData data) {
    final payload = {
      'p': data.projeto,
      'm': data.materiaisResumo,
      't': data.tempoMinutos,
      'v': double.parse(data.valorFinal.toStringAsFixed(2)),
      'fp': data.formaPagamento,
      'val': data.validadeDias,
    };
    final encoded = base64Url.encode(utf8.encode(jsonEncode(payload)));
    return 'https://mobile-iii-3d.web.app/orcamento?q=$encoded';
  }

  /// Copia e exibe o link compartilhável do orçamento ao cliente.
  static Future<void> shareViaLink(
    BuildContext context,
    QuoteExportData data,
  ) async {
    final link = buildShareableLink(data);
    await Clipboard.setData(ClipboardData(text: link));

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.link_rounded, color: Color(0xFF0284C7)),
            SizedBox(width: 8),
            Text('Link do Orçamento'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Link copiado para a área de transferência. Apenas os dados comerciais finais são incluídos:',
              style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: SelectableText(
                link,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Resumo: ${data.projeto} • ${_currency.format(data.valorFinal)}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E1B4B),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Link copiado novamente!'),
                    backgroundColor: Color(0xFF0284C7),
                  ),
                );
              }
            },
            child: const Text('Copiar & Fechar'),
          ),
        ],
      ),
    );
  }

  /// Gera e abre/baixa o PDF comercial do orçamento para o cliente.
  static Future<void> exportPdf(
    BuildContext context,
    QuoteExportData data,
  ) async {
    final company = await CompanySettingsService.load();
    final doc = pw.Document();
    final agora = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final validade = DateFormat('dd/MM/yyyy')
        .format(DateTime.now().add(Duration(days: data.validadeDias)));
    final pw.MemoryImage? logoImage =
        company.logoBytes != null ? pw.MemoryImage(company.logoBytes!) : null;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context ctx) {
          return pw.Stack(
            children: [
              if (logoImage != null)
                pw.Positioned.fill(
                  child: pw.Center(
                    child: pw.Opacity(
                      opacity: 0.08,
                      child: pw.Image(
                        logoImage,
                        width: 340,
                        height: 340,
                        fit: pw.BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.all(18),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#4F46E5'),
                      borderRadius: pw.BorderRadius.circular(10),
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Row(
                          children: [
                            if (logoImage != null) ...[
                              pw.Container(
                                width: 40,
                                height: 40,
                                decoration: pw.BoxDecoration(
                                  color: PdfColors.white,
                                  borderRadius: pw.BorderRadius.circular(8),
                                ),
                                padding: const pw.EdgeInsets.all(3),
                                child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                              ),
                              pw.SizedBox(width: 12),
                            ],
                            pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  'ORÇAMENTO DE IMPRESSÃO 3D',
                                  style: pw.TextStyle(
                                    color: PdfColors.white,
                                    fontSize: 16,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text(
                                  company.empresaNome,
                                  style: pw.TextStyle(
                                    color: PdfColor.fromHex('#E0E7FF'),
                                    fontSize: 12,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.end,
                          children: [
                            pw.Text(
                              'Emissão: $agora',
                              style: const pw.TextStyle(color: PdfColors.white, fontSize: 10),
                            ),
                            pw.Text(
                              'Válido até: $validade',
                              style: const pw.TextStyle(color: PdfColors.white, fontSize: 10),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: 24),
                  pw.Text(
                    'Detalhes do Projeto',
                    style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.all(16),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1')),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        _pdfRow('Projeto / Peça:', data.projeto),
                        pw.SizedBox(height: 8),
                        _pdfRow(
                          'Material / Cores:',
                          data.materiaisResumo.isEmpty
                              ? 'Conforme especificação'
                              : data.materiaisResumo,
                        ),
                        pw.SizedBox(height: 8),
                        _pdfRow('Tempo estimado:', _formatTempo(data.tempoMinutos)),
                        pw.SizedBox(height: 8),
                        _pdfRow('Pagamento / Canal:', '${data.formaPagamento} (${data.canalNome})'),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: 24),
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.all(20),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromHex('#EEF2FF'),
                      borderRadius: pw.BorderRadius.circular(10),
                      border: pw.Border.all(color: PdfColor.fromHex('#A5B4FC')),
                    ),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'VALOR TOTAL DO ORÇAMENTO',
                          style: pw.TextStyle(
                            fontSize: 13,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#1E1B4B'),
                          ),
                        ),
                        pw.Text(
                          _currency.format(data.valorFinal),
                          style: pw.TextStyle(
                            fontSize: 22,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColor.fromHex('#4F46E5'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.Spacer(),
                  pw.Divider(color: PdfColor.fromHex('#E2E8F0')),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    '${company.empresaNome} • Orçamento válido por ${data.validadeDias} dias.',
                    style: pw.TextStyle(fontSize: 10, color: PdfColor.fromHex('#64748B')),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    final safeName = data.projeto
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    await Printing.layoutPdf(
      onLayout: (_) async => doc.save(),
      name: 'orcamento_${safeName.isEmpty ? "projeto_3d" : safeName}.pdf',
    );
  }

  static pw.Widget _pdfRow(String label, String value) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: 140,
          child: pw.Text(
            label,
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColor.fromHex('#475569'),
              fontSize: 11,
            ),
          ),
        ),
        pw.Expanded(
          child: pw.Text(
            value,
            style: const pw.TextStyle(fontSize: 11),
          ),
        ),
      ],
    );
  }
}
