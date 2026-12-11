import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'company_settings_service.dart';
import 'public_quote_service.dart';

class QuoteExportData {
  final String projeto;
  final String materiaisResumo;
  final int tempoMinutos;
  final double valorFinal;
  final String canalNome;
  final String formaPagamento;
  final int validadeDias;
  final int quantidadePecas;
  final double? valorUnitario;
  final double? alturaMm;
  final double? pesoGramas;
  final Uint8List? thumbnailBytes;
  final String? vendaId;
  final String? codigoOrcamento;
  final String? clienteNome;
  final String? publicQuoteId;
  final String statusOrcamento;

  const QuoteExportData({
    required this.projeto,
    required this.materiaisResumo,
    required this.tempoMinutos,
    required this.valorFinal,
    required this.canalNome,
    required this.formaPagamento,
    this.validadeDias = 15,
    this.quantidadePecas = 1,
    this.valorUnitario,
    this.alturaMm,
    this.pesoGramas,
    this.thumbnailBytes,
    this.vendaId,
    this.codigoOrcamento,
    this.clienteNome,
    this.publicQuoteId,
    this.statusOrcamento = 'PENDENTE',
  });

  QuoteExportData copyWith({
    String? vendaId,
    String? codigoOrcamento,
    String? publicQuoteId,
    String? clienteNome,
    Uint8List? thumbnailBytes,
  }) {
    return QuoteExportData(
      projeto: projeto,
      materiaisResumo: materiaisResumo,
      tempoMinutos: tempoMinutos,
      valorFinal: valorFinal,
      canalNome: canalNome,
      formaPagamento: formaPagamento,
      validadeDias: validadeDias,
      quantidadePecas: quantidadePecas,
      valorUnitario: valorUnitario,
      alturaMm: alturaMm,
      pesoGramas: pesoGramas,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      vendaId: vendaId ?? this.vendaId,
      codigoOrcamento: codigoOrcamento ?? this.codigoOrcamento,
      clienteNome: clienteNome ?? this.clienteNome,
      publicQuoteId: publicQuoteId ?? this.publicQuoteId,
      statusOrcamento: statusOrcamento,
    );
  }

  String? get alturaFormatadaCm {
    if (alturaMm == null || alturaMm! <= 0) return null;
    final cm = alturaMm! / 10.0;
    return '${cm.toStringAsFixed(1).replaceAll('.', ',')} cm';
  }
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
    final linhaQtd = data.quantidadePecas > 1
        ? '\n*Quantidade:* ${data.quantidadePecas} unidades'
            '${data.valorUnitario != null ? " (${_currency.format(data.valorUnitario!)} / un)" : ""}'
        : '';
    final alturaCm = data.alturaFormatadaCm;
    final linhaTamanho = alturaCm != null ? '\n*Tamanho aproximado (altura):* $alturaCm' : '';
    return '''*ORÇAMENTO DE IMPRESSÃO 3D*
━━━━━━━━━━━━━━━━━━━━
*Projeto:* ${data.projeto}$linhaQtd$linhaTamanho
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
      if (data.quantidadePecas > 1) 'q': data.quantidadePecas,
      if (data.valorUnitario != null && data.quantidadePecas > 1)
        'vu': double.parse(data.valorUnitario!.toStringAsFixed(2)),
      if (data.alturaMm != null && data.alturaMm! > 0)
        'h': double.parse(data.alturaMm!.toStringAsFixed(1)),
      if (data.pesoGramas != null && data.pesoGramas! > 0)
        'g': double.parse(data.pesoGramas!.toStringAsFixed(2)),
      'fp': data.formaPagamento,
      'val': data.validadeDias,
    };
    final encoded = base64Url.encode(utf8.encode(jsonEncode(payload)));
    return 'https://mobile-iii-3d.web.app/orcamento?q=$encoded';
  }

  /// Copia e exibe o link compartilhável do orçamento ao cliente.
  /// Quando conectado ao Firebase, publica uma proposta interativa curta (`/orcamento?id=...`)
  /// com foto da peça e botões Aprovar/Recusar sincronizados com o ERP.
  static Future<void> shareViaLink(
    BuildContext context,
    QuoteExportData data, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
  }) async {
    var effectiveData = data;
    if (onPrepareInteractiveLink != null) {
      try {
        effectiveData = await onPrepareInteractiveLink();
      } catch (_) {}
    }

    final published = await PublicQuoteService.publishInteractiveQuote(
      projeto: effectiveData.projeto,
      materiaisResumo: effectiveData.materiaisResumo,
      tempoMinutos: effectiveData.tempoMinutos,
      valorFinal: effectiveData.valorFinal,
      canalNome: effectiveData.canalNome,
      formaPagamento: effectiveData.formaPagamento,
      validadeDias: effectiveData.validadeDias,
      quantidadePecas: effectiveData.quantidadePecas,
      valorUnitario: effectiveData.valorUnitario,
      alturaMm: effectiveData.alturaMm,
      pesoGramas: effectiveData.pesoGramas,
      thumbnailBytes: effectiveData.thumbnailBytes,
      vendaId: effectiveData.vendaId,
      codigoOrcamento: effectiveData.codigoOrcamento,
      clienteNome: effectiveData.clienteNome,
      existingPublicQuoteId: effectiveData.publicQuoteId,
      initialStatus: effectiveData.statusOrcamento,
    );

    final isInteractive = published != null && published.isInteractiveCloud;
    final link = published?.url ?? buildShareableLink(effectiveData);
    await Clipboard.setData(ClipboardData(text: link));

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final subtitleColor = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
        final boxBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
        final boxBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
        final linkTextColor = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0F172A);
        final summaryColor = isDark ? Colors.white : const Color(0xFF1E1B4B);

        return AlertDialog(
          title: Row(
            children: [
              Icon(
                isInteractive ? Icons.verified_rounded : Icons.link_rounded,
                color: isInteractive ? const Color(0xFF10B981) : const Color(0xFF22D3EE),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(isInteractive ? 'Link Interativo do Orçamento' : 'Link do Orçamento'),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isInteractive) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.bolt_rounded, size: 16, color: Color(0xFF10B981)),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Com foto, marca do estúdio e botões Aprovar/Recusar sincronizados ao vivo!',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Link copiado para a área de transferência. Apenas os dados comerciais finais são exibidos ao cliente:',
                style: TextStyle(fontSize: 13, color: subtitleColor),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: boxBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: boxBorder),
                ),
                child: SelectableText(
                  link,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: linkTextColor,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Resumo: ${effectiveData.projeto} • ${_currency.format(effectiveData.valorFinal)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: summaryColor,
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
            ElevatedButton.icon(
              onPressed: () async {
                final waText =
                    'Olá! Segue a proposta interativa do seu orçamento de impressão 3D (*${effectiveData.projeto}* — ${_currency.format(effectiveData.valorFinal)}):\n$link\n\nVocê pode visualizar os detalhes e aprovar direto pelo link!';
                final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(waText)}');
                await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: const Icon(Icons.chat_rounded, size: 17),
              label: const Text('Enviar no WhatsApp'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Gera e abre/baixa o PDF comercial do orçamento para o cliente.
  static Future<void> exportPdf(
    BuildContext context,
    QuoteExportData data, {
    String? overrideCompanyName,
    Uint8List? overrideCompanyLogoBytes,
    List<Map<String, String>>? overrideSocials,
  }) async {
    final company = await CompanySettingsService.load();
    final empresaNome = (overrideCompanyName != null && overrideCompanyName.trim().isNotEmpty)
        ? overrideCompanyName.trim()
        : company.empresaNome;
    final logoBytes = overrideCompanyLogoBytes ?? company.logoBytes;
    final activeSocialsList = overrideSocials ??
        company.activeSocials
            .map((s) => {'key': s.key, 'label': s.label, 'handle': s.handle.trim()})
            .toList();

    final doc = pw.Document();
    final agora = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final validade = DateFormat('dd/MM/yyyy')
        .format(DateTime.now().add(Duration(days: data.validadeDias)));
    pw.MemoryImage? logoImage;
    if (logoBytes != null && logoBytes.isNotEmpty) {
      try {
        logoImage = pw.MemoryImage(logoBytes);
      } catch (_) {
        logoImage = null;
      }
    }
    pw.MemoryImage? thumbImage;
    if (data.thumbnailBytes != null && data.thumbnailBytes!.isNotEmpty) {
      try {
        thumbImage = pw.MemoryImage(data.thumbnailBytes!);
      } catch (_) {
        thumbImage = null;
      }
    }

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
                      opacity: 0.06,
                      child: pw.Image(
                        logoImage,
                        width: 280,
                        height: 280,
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
                                width: 44,
                                height: 44,
                                alignment: pw.Alignment.center,
                                decoration: pw.BoxDecoration(
                                  color: PdfColors.white,
                                  borderRadius: pw.BorderRadius.circular(8),
                                ),
                                padding: const pw.EdgeInsets.all(3),
                                child: pw.Center(
                                  child: pw.Image(
                                    logoImage,
                                    fit: pw.BoxFit.contain,
                                    alignment: pw.Alignment.center,
                                  ),
                                ),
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
                                  empresaNome,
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
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (thumbImage != null) ...[
                          pw.Container(
                            width: 96,
                            height: 96,
                            padding: const pw.EdgeInsets.all(4),
                            decoration: pw.BoxDecoration(
                              color: PdfColor.fromHex('#F8FAFC'),
                              borderRadius: pw.BorderRadius.circular(8),
                              border: pw.Border.all(color: PdfColor.fromHex('#E2E8F0')),
                            ),
                            child: pw.Center(
                              child: pw.Image(thumbImage, fit: pw.BoxFit.contain),
                            ),
                          ),
                          pw.SizedBox(width: 14),
                        ],
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              _pdfRow('Projeto / Peça:', data.projeto),
                              if (data.quantidadePecas > 1) ...[
                                pw.SizedBox(height: 8),
                                _pdfRow(
                                  'Quantidade / Unitário:',
                                  '${data.quantidadePecas} unidades'
                                      '${data.valorUnitario != null ? " • ${_currency.format(data.valorUnitario!)} / un" : ""}',
                                ),
                              ],
                              if (data.alturaFormatadaCm != null) ...[
                                pw.SizedBox(height: 8),
                                _pdfRow('Tamanho (altura):', data.alturaFormatadaCm!),
                              ],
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
                  pw.SizedBox(height: 8),
                  if (activeSocialsList.isNotEmpty) ...[
                    pw.Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: activeSocialsList.map((s) {
                        return pw.Row(
                          mainAxisSize: pw.MainAxisSize.min,
                          crossAxisAlignment: pw.CrossAxisAlignment.center,
                          children: [
                            pw.SvgImage(
                              svg: _socialSvgIcon(s['key'] ?? ''),
                              width: 12,
                              height: 12,
                            ),
                            pw.SizedBox(width: 4),
                            pw.Text(
                              (s['handle'] ?? '').trim(),
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColor.fromHex('#334155'),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                    pw.SizedBox(height: 6),
                  ],
                  pw.Text(
                    '$empresaNome • Orçamento válido por ${data.validadeDias} dias.',
                    style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#64748B')),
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
    final fileName = 'orcamento_${safeName.isEmpty ? "projeto_3d" : safeName}.pdf';
    final pdfBytes = await doc.save();

    await Printing.sharePdf(
      bytes: pdfBytes,
      filename: fileName,
    );
  }

  static String _socialSvgIcon(String key) {
    switch (key) {
      case 'instagram':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<rect x="2" y="2" width="20" height="20" rx="5" fill="none" stroke="#E1306C" stroke-width="2.2"/>'
            '<circle cx="12" cy="12" r="4.5" fill="none" stroke="#E1306C" stroke-width="2.2"/>'
            '<circle cx="17.5" cy="6.5" r="1.4" fill="#E1306C"/>'
            '</svg>';
      case 'whatsapp':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<path d="M12 2a10 10 0 0 0-8.6 15.1L2 22l5.1-1.3A10 10 0 1 0 12 2z" fill="#16A34A"/>'
            '<path d="M9.2 7.8c-.3-.6-.6-.6-.9-.6h-.7c-.2 0-.6.1-.9.4-.3.3-1.2 1.1-1.2 2.7s1.2 3.1 1.4 3.3c.2.2 2.4 3.8 5.9 5.2 2.9 1.1 3.5.9 4.1.8.6-.1 2-.8 2.3-1.6.3-.8.3-1.5.2-1.6-.1-.1-.3-.2-.7-.4l-2.1-1c-.3-.1-.5-.2-.7.2-.2.3-.9 1-1.1 1.3-.2.2-.4.3-.7.1-.3-.2-1.4-.5-2.6-1.6-1-.9-1.6-1.9-1.8-2.3-.2-.3 0-.5.1-.7.2-.2.3-.4.5-.6.2-.2.2-.3.3-.5.1-.2 0-.4 0-.6l-.8-1.9z" fill="#FFFFFF"/>'
            '</svg>';
      case 'facebook':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<circle cx="12" cy="12" r="10" fill="#1877F2"/>'
            '<path d="M13.5 21v-7.5h2.5l.4-3h-2.9V8.6c0-.9.3-1.5 1.5-1.5h1.5V4.4c-.3 0-1.2-.1-2.3-.1-2.2 0-3.7 1.3-3.7 3.8v2.4H8v3h2.5V21h3z" fill="#FFFFFF"/>'
            '</svg>';
      case 'discord':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<rect x="2" y="4" width="20" height="16" rx="5" fill="#5865F2"/>'
            '<circle cx="9" cy="12" r="1.8" fill="#FFFFFF"/>'
            '<circle cx="15" cy="12" r="1.8" fill="#FFFFFF"/>'
            '</svg>';
      case 'tiktok':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<circle cx="12" cy="12" r="10" fill="#111827"/>'
            '<path d="M14 6v7.5a2.8 2.8 0 1 1-2-2.7V8.6a5 5 0 1 0 4.2 4.9V9.7a5 5 0 0 0 2.8.9V8.4A3.2 3.2 0 0 1 16 6h-2z" fill="#FFFFFF"/>'
            '</svg>';
      default:
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<circle cx="12" cy="12" r="9.5" fill="none" stroke="#4F46E5" stroke-width="2"/>'
            '<path d="M2.5 12h19M12 2.5c2.8 2.8 2.8 16.2 0 19M12 2.5c-2.8 2.8-2.8 16.2 0 19" fill="none" stroke="#4F46E5" stroke-width="1.6"/>'
            '</svg>';
    }
  }

  /// Exibe o menu inferior de compartilhamento (WhatsApp, .PDF e Link).
  static Future<void> showExportBottomSheet(
    BuildContext context,
    QuoteExportData exportData, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
  }) async {
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Exportar Orçamento ao Cliente',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Envia apenas o projeto e o valor final (${_currency.format(exportData.valorFinal)}), sem expor seus custos.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        shareViaWhatsApp(context, exportData);
                      },
                      icon: const Icon(Icons.chat_rounded, size: 18),
                      label: const Text('WhatsApp'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        exportPdf(context, exportData);
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('.PDF'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        shareViaLink(
                          context,
                          exportData,
                          onPrepareInteractiveLink: onPrepareInteractiveLink,
                        );
                      },
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Link'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
