import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'commercial_tools_service.dart';
import 'company_settings_service.dart';
import 'order_workflow_service.dart';
import 'pdf_share_service.dart';
import 'public_quote_service.dart';

class DeliveryLabelData {
  final String codigoPedido;
  final String tituloProjeto;
  final int quantidadePecas;
  final String clienteNome;
  final String? clienteTelefone;
  final String? clienteEndereco;
  final String? materiaisResumo;
  final String? impressoraNome;
  final String? observacoes;
  final String statusPagamento;
  final double valorTotal;
  final double valorRestante;
  final String? publicQuoteUrl;
  final DateTime dataEmissao;

  DeliveryLabelData({
    required this.codigoPedido,
    required this.tituloProjeto,
    this.quantidadePecas = 1,
    required this.clienteNome,
    this.clienteTelefone,
    this.clienteEndereco,
    this.materiaisResumo,
    this.impressoraNome,
    this.observacoes,
    this.statusPagamento = 'PENDENTE',
    this.valorTotal = 0.0,
    this.valorRestante = 0.0,
    this.publicQuoteUrl,
    DateTime? dataEmissao,
  }) : dataEmissao = dataEmissao ?? DateTime.now();

  /// Constrói os dados da etiqueta diretamente a partir dos registros de venda, produção e cliente.
  factory DeliveryLabelData.fromRecords({
    Map<String, dynamic>? venda,
    Map<String, dynamic>? producao,
    Map<String, dynamic>? cliente,
    String? impressoraNome,
  }) {
    final vendaMap = venda ?? const <String, dynamic>{};
    final prodMap = producao ?? const <String, dynamic>{};

    final codigo = (vendaMap['codigoOrcamento'] ?? prodMap['id'] ?? 'PED-3D').toString().trim();
    final titulo = venda != null
        ? OrderWorkflowService.extractTituloItem(vendaMap)
        : _extractTitleFromObs((prodMap['observacoes'] ?? 'Pedido 3D').toString());
    final qtd = venda != null
        ? OrderWorkflowService.extractQuantidadePecas(vendaMap)
        : ((prodMap['quantidadeProduzida'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final materiais = venda != null
        ? OrderWorkflowService.extractMateriaisResumo(vendaMap)
        : '';

    final clienteNome = (cliente?['nome'] ?? '').toString().trim().isNotEmpty
        ? cliente!['nome'].toString().trim()
        : 'Cliente Avulso';
    final clienteTel = (cliente?['telefoneWhatsapp'] ?? '').toString().trim();
    final endereco = _formatAddress(cliente);

    final publicId = (vendaMap['publicQuoteId'] ?? '').toString().trim();
    final publicUrl = publicId.isNotEmpty
        ? PublicQuoteService.buildInteractiveUrl(publicId)
        : null;

    final statusPag = venda != null
        ? OrderWorkflowService.statusPagamento(vendaMap)
        : 'PENDENTE';
    final valorTotal = venda != null ? OrderWorkflowService.valorTotal(vendaMap) : 0.0;
    final valorRestante = venda != null ? OrderWorkflowService.valorRestante(vendaMap) : 0.0;

    final obsRaw = (prodMap['observacoes'] ?? vendaMap['observacoes'] ?? '').toString().trim();

    return DeliveryLabelData(
      codigoPedido: codigo.isEmpty ? 'PED-3D' : codigo,
      tituloProjeto: titulo,
      quantidadePecas: qtd,
      clienteNome: clienteNome,
      clienteTelefone: clienteTel.isEmpty ? null : clienteTel,
      clienteEndereco: endereco,
      materiaisResumo: materiais.isEmpty ? null : materiais,
      impressoraNome: (impressoraNome ?? '').trim().isEmpty ? null : impressoraNome!.trim(),
      observacoes: obsRaw.isEmpty ? null : obsRaw,
      statusPagamento: statusPag,
      valorTotal: valorTotal,
      valorRestante: valorRestante,
      publicQuoteUrl: publicUrl,
    );
  }

  static String _extractTitleFromObs(String obs) {
    final match = RegExp(r'Item:\s*([^|]+)').firstMatch(obs);
    if (match != null && match.group(1)!.trim().isNotEmpty) {
      return match.group(1)!.trim();
    }
    final cleaned = obs.trim();
    if (cleaned.isEmpty) return 'Pedido 3D';
    return cleaned.length > 60 ? '${cleaned.substring(0, 60)}...' : cleaned;
  }

  static String? _formatAddress(Map<String, dynamic>? cliente) {
    if (cliente == null) return null;
    final rua = (cliente['endereco'] ?? '').toString().trim();
    final num = (cliente['numero'] ?? '').toString().trim();
    final comp = (cliente['complemento'] ?? '').toString().trim();
    final bairro = (cliente['bairro'] ?? '').toString().trim();
    final cidade = (cliente['cidade'] ?? '').toString().trim();
    final uf = (cliente['estado'] ?? '').toString().trim();
    final cep = (cliente['cep'] ?? '').toString().trim();

    final linha1 = [
      rua,
      if (num.isNotEmpty) 'nº $num',
      if (comp.isNotEmpty) comp,
    ].where((s) => s.isNotEmpty).join(', ');

    final cidadeUf = [cidade, uf].where((s) => s.isNotEmpty).join('/');
    final linha2 = [
      bairro,
      cidadeUf,
      if (cep.isNotEmpty) 'CEP $cep',
    ].where((s) => s.isNotEmpty).join(' • ');

    final full = [linha1, linha2].where((s) => s.isNotEmpty).join('\n');
    return full.isEmpty ? null : full;
  }
}

/// Gera etiquetas de entrega / identificação de pedido em PDF (formato A6 105×148mm,
/// ideal para impressora térmica 100×150mm ou impressão em folha A4) com QR Code.
class DeliveryLabelService {
  static final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  static final _dateFmt = DateFormat('dd/MM/yyyy HH:mm');

  static String _pdfSafe(String text) {
    final buf = StringBuffer();
    for (final rune in text.runes) {
      if (rune == 0x2022) {
        buf.write('-');
      } else if (rune == 0x2013 || rune == 0x2014) {
        buf.write('-');
      } else if (rune == 0x2018 || rune == 0x2019) {
        buf.write("'");
      } else if (rune == 0x201C || rune == 0x201D) {
        buf.write('"');
      } else if (rune <= 0xFF) {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString();
  }

  /// Gera os bytes do `.pdf` da etiqueta de entrega (A6).
  static Future<Uint8List> buildLabelPdfBytes(
    DeliveryLabelData data, {
    String? overrideCompanyName,
    Uint8List? overrideCompanyLogoBytes,
    String? overrideCompanyWhatsApp,
  }) async {
    CompanySettings? loaded;
    if (overrideCompanyName == null ||
        overrideCompanyLogoBytes == null ||
        overrideCompanyWhatsApp == null) {
      loaded = await CompanySettingsService.load();
    }

    final companyName = (overrideCompanyName ?? loaded?.empresaNome ?? 'Estúdio 3D').trim();
    final logoBytes = overrideCompanyLogoBytes ?? loaded?.logoBytes;
    final studioWa = overrideCompanyWhatsApp ??
        ((loaded?.socials['whatsapp']?.enabled ?? false)
            ? loaded?.socials['whatsapp']?.handle
            : null);
    final studioWaDigits = CommercialToolsService.normalizeWhatsAppPhone(studioWa);

    final qrData = (data.publicQuoteUrl != null && data.publicQuoteUrl!.trim().isNotEmpty)
        ? data.publicQuoteUrl!.trim()
        : (studioWaDigits != null
            ? 'https://wa.me/$studioWaDigits'
            : data.codigoPedido);

    final qrCaption = (data.publicQuoteUrl != null && data.publicQuoteUrl!.trim().isNotEmpty)
        ? 'Escaneie para ver o pedido'
        : (studioWaDigits != null
            ? 'Escaneie para falar no WhatsApp'
            : 'Código do pedido');

    pw.MemoryImage? logoImg;
    if (logoBytes != null && logoBytes.isNotEmpty) {
      try {
        logoImg = pw.MemoryImage(logoBytes);
      } catch (_) {}
    }

    final navy = PdfColor.fromHex('#0F172A');
    final slate = PdfColor.fromHex('#475569');
    final border = PdfColor.fromHex('#CBD5E1');
    final bgLight = PdfColor.fromHex('#F8FAFC');
    final green = PdfColor.fromHex('#15803D');
    final greenBg = PdfColor.fromHex('#DCFCE7');
    final amber = PdfColor.fromHex('#B45309');
    final amberBg = PdfColor.fromHex('#FEF3C7');

    final isPaid = data.statusPagamento == 'PAGO' ||
        (data.valorTotal > 0 && data.valorRestante <= 0.009);
    final paymentText = isPaid
        ? 'PAGO INTEGRALMENTE'
        : (data.valorRestante > 0
            ? 'COBRAR NA ENTREGA: ${_currency.format(data.valorRestante)}'
            : (data.valorTotal > 0
                ? 'VALOR DO PEDIDO: ${_currency.format(data.valorTotal)}'
                : 'PAGAMENTO PENDENTE'));

    final pdf = pw.Document(
      title: 'Etiqueta ${data.codigoPedido}',
      author: companyName,
    );

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a6,
        margin: const pw.EdgeInsets.all(12),
        build: (ctx) {
          return pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: navy, width: 1.5),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // Cabeçalho escuro
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: pw.BoxDecoration(
                    color: navy,
                    borderRadius: const pw.BorderRadius.only(
                      topLeft: pw.Radius.circular(6),
                      topRight: pw.Radius.circular(6),
                    ),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Row(
                          children: [
                            if (logoImg != null) ...[
                              pw.Container(
                                width: 24,
                                height: 24,
                                decoration: pw.BoxDecoration(
                                  color: PdfColors.white,
                                  borderRadius: pw.BorderRadius.circular(4),
                                ),
                                padding: const pw.EdgeInsets.all(2),
                                child: pw.Image(logoImg, fit: pw.BoxFit.contain),
                              ),
                              pw.SizedBox(width: 7),
                            ],
                            pw.Expanded(
                              child: pw.Column(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text(
                                    _pdfSafe(companyName),
                                    style: pw.TextStyle(
                                      color: PdfColors.white,
                                      fontSize: 10.5,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                    maxLines: 1,
                                  ),
                                  pw.Text(
                                    'ETIQUETA DE ENTREGA 3D',
                                    style: pw.TextStyle(
                                      color: PdfColor.fromHex('#38BDF8'),
                                      fontSize: 6.5,
                                      fontWeight: pw.FontWeight.bold,
                                      letterSpacing: 0.7,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          _pdfSafe(data.codigoPedido),
                          style: pw.TextStyle(
                            color: navy,
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Corpo
                pw.Expanded(
                  child: pw.Padding(
                    padding: const pw.EdgeInsets.all(10),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                      children: [
                        // Destinatário
                        pw.Container(
                          padding: const pw.EdgeInsets.all(8),
                          decoration: pw.BoxDecoration(
                            color: bgLight,
                            border: pw.Border.all(color: border),
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                'DESTINATARIO',
                                style: pw.TextStyle(
                                  fontSize: 6.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: slate,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              pw.SizedBox(height: 2),
                              pw.Text(
                                _pdfSafe(data.clienteNome),
                                style: pw.TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: navy,
                                ),
                                maxLines: 2,
                              ),
                              if (data.clienteTelefone != null) ...[
                                pw.SizedBox(height: 2),
                                pw.Text(
                                  _pdfSafe('WhatsApp: ${data.clienteTelefone!}'),
                                  style: pw.TextStyle(fontSize: 8, color: slate),
                                ),
                              ],
                              if (data.clienteEndereco != null) ...[
                                pw.SizedBox(height: 3),
                                pw.Text(
                                  _pdfSafe(data.clienteEndereco!),
                                  style: pw.TextStyle(fontSize: 7.5, color: navy),
                                  maxLines: 3,
                                ),
                              ],
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 8),

                        // Conteúdo do pedido
                        pw.Container(
                          padding: const pw.EdgeInsets.all(8),
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(color: border),
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Row(
                                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text(
                                    'ITEM / PROJETO',
                                    style: pw.TextStyle(
                                      fontSize: 6.5,
                                      fontWeight: pw.FontWeight.bold,
                                      color: slate,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  pw.Container(
                                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: pw.BoxDecoration(
                                      color: navy,
                                      borderRadius: pw.BorderRadius.circular(4),
                                    ),
                                    child: pw.Text(
                                      'QTD: ${data.quantidadePecas} UN',
                                      style: pw.TextStyle(
                                        color: PdfColors.white,
                                        fontSize: 7,
                                        fontWeight: pw.FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              pw.SizedBox(height: 3),
                              pw.Text(
                                _pdfSafe(data.tituloProjeto),
                                style: pw.TextStyle(
                                  fontSize: 10,
                                  fontWeight: pw.FontWeight.bold,
                                  color: navy,
                                ),
                                maxLines: 2,
                              ),
                              if (data.materiaisResumo != null) ...[
                                pw.SizedBox(height: 3),
                                pw.Text(
                                  _pdfSafe('Material: ${data.materiaisResumo!}'),
                                  style: pw.TextStyle(fontSize: 7.5, color: slate),
                                  maxLines: 2,
                                ),
                              ],
                              if (data.impressoraNome != null) ...[
                                pw.SizedBox(height: 2),
                                pw.Text(
                                  _pdfSafe('Impressora: ${data.impressoraNome!}'),
                                  style: pw.TextStyle(fontSize: 7, color: slate),
                                  maxLines: 1,
                                ),
                              ],
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 8),

                        // Status financeiro
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: pw.BoxDecoration(
                            color: isPaid ? greenBg : amberBg,
                            borderRadius: pw.BorderRadius.circular(5),
                            border: pw.Border.all(color: isPaid ? green : amber, width: 0.8),
                          ),
                          child: pw.Text(
                            _pdfSafe(paymentText),
                            textAlign: pw.TextAlign.center,
                            style: pw.TextStyle(
                              fontSize: 8.5,
                              fontWeight: pw.FontWeight.bold,
                              color: isPaid ? green : amber,
                            ),
                          ),
                        ),

                        pw.Spacer(),

                        // Rodapé com QR Code + informações do estúdio
                        pw.Divider(color: border, thickness: 0.7),
                        pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.center,
                          children: [
                            pw.Container(
                              padding: const pw.EdgeInsets.all(3),
                              decoration: pw.BoxDecoration(
                                color: PdfColors.white,
                                border: pw.Border.all(color: border),
                                borderRadius: pw.BorderRadius.circular(4),
                              ),
                              child: pw.BarcodeWidget(
                                barcode: pw.Barcode.qrCode(),
                                data: qrData,
                                width: 54,
                                height: 54,
                                drawText: false,
                              ),
                            ),
                            pw.SizedBox(width: 8),
                            pw.Expanded(
                              child: pw.Column(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text(
                                    _pdfSafe(qrCaption),
                                    style: pw.TextStyle(
                                      fontSize: 7.5,
                                      fontWeight: pw.FontWeight.bold,
                                      color: navy,
                                    ),
                                  ),
                                  if (studioWa != null && studioWa.trim().isNotEmpty) ...[
                                    pw.SizedBox(height: 2),
                                    pw.Text(
                                      _pdfSafe('Contato: ${studioWa.trim()}'),
                                      style: pw.TextStyle(fontSize: 7, color: slate),
                                    ),
                                  ],
                                  pw.SizedBox(height: 2),
                                  pw.Text(
                                    'Emitido em ${_dateFmt.format(data.dataEmissao)}',
                                    style: pw.TextStyle(fontSize: 6.5, color: slate),
                                  ),
                                  pw.SizedBox(height: 2),
                                  pw.Text(
                                    'Obrigado pela preferencia!',
                                    style: pw.TextStyle(
                                      fontSize: 7,
                                      fontWeight: pw.FontWeight.bold,
                                      color: navy,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Gera e abre o painel de entrega do PDF (Enviar para outro app / Baixar / Imprimir).
  static Future<void> exportLabelPdf(
    BuildContext context,
    DeliveryLabelData data,
  ) async {
    final safeCode = data.codigoPedido
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final fileName = 'etiqueta_${safeCode.isEmpty ? "pedido" : safeCode}.pdf';
    final bytes = await buildLabelPdfBytes(data);
    if (!context.mounted) return;
    await PdfShareService.deliverPdf(
      context,
      bytes: bytes,
      fileName: fileName,
      title: 'Etiqueta — ${data.codigoPedido}',
      shareText: 'Etiqueta de entrega do pedido ${data.codigoPedido} (${data.clienteNome}).',
      whatsAppPhoneDigits: CommercialToolsService.normalizeWhatsAppPhone(data.clienteTelefone),
    );
  }
}
