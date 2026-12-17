import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'company_settings_service.dart';
import 'image_paste_service.dart';
import 'pdf_share_service.dart';

/// Gera o Catálogo de Cores de Filamentos em `.PDF` para envio aos clientes,
/// exibindo as fotos reais cadastradas (ou amostra visual da cor HEX) sem nunca
/// expor custos internos, preços pagos ou saldo em gramas.
class FilamentCatalogPdfService {
  static bool matchesMaterialFilter(Map<String, dynamic> f, String filtro) {
    if (filtro == 'Todos' || filtro.trim().isEmpty) return true;
    final mat = (f['material'] ?? '').toString().toUpperCase();
    if (filtro == 'Outros') {
      return !mat.contains('PLA') &&
          !mat.contains('PETG') &&
          !mat.contains('ABS') &&
          !mat.contains('TPU');
    }
    return mat.contains(filtro.toUpperCase());
  }

  static List<Map<String, dynamic>> filterFilamentsForCatalog({
    required List<Map<String, dynamic>> filamentos,
    String filtroMaterial = 'Todos',
    bool somenteDisponiveis = true,
  }) {
    final filtered = filamentos.where((f) {
      if (!matchesMaterialFilter(f, filtroMaterial)) return false;
      if (somenteDisponiveis) {
        final pesoAtual = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
        if (pesoAtual <= 0.0) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      final matA = (a['material'] ?? '').toString().toUpperCase();
      final matB = (b['material'] ?? '').toString().toUpperCase();
      final cmpMat = matA.compareTo(matB);
      if (cmpMat != 0) return cmpMat;
      final corA = (a['corNome'] ?? '').toString().toLowerCase();
      final corB = (b['corNome'] ?? '').toString().toLowerCase();
      return corA.compareTo(corB);
    });
    return filtered;
  }

  static PdfColor _safePdfHex(String? rawHex) {
    final cleaned = (rawHex ?? '').replaceAll('#', '').trim();
    if (cleaned.length == 6 && int.tryParse(cleaned, radix: 16) != null) {
      return PdfColor.fromHex('#$cleaned');
    }
    return PdfColor.fromHex('#4F46E5');
  }

  static String _pdfSafe(String text) {
    return text
        .replaceAll('•', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('…', '...')
        .replaceAll(RegExp(r'[^\x09\x0A\x0D\x20-\x7E\xA0-\xFF]'), '')
        .trim();
  }

  static Future<Uint8List> buildCatalogPdfBytes({
    required List<Map<String, dynamic>> filamentos,
    String filtroMaterial = 'Todos',
    bool somenteDisponiveis = true,
    bool mostrarMarca = false,
    String? tituloPersonalizado,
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

    final itens = filterFilamentsForCatalog(
      filamentos: filamentos,
      filtroMaterial: filtroMaterial,
      somenteDisponiveis: somenteDisponiveis,
    );

    pw.MemoryImage? logoImage;
    if (logoBytes != null && logoBytes.isNotEmpty) {
      try {
        logoImage = pw.MemoryImage(logoBytes);
      } catch (_) {
        logoImage = null;
      }
    }

    final doc = pw.Document();
    final agora = DateFormat('dd/MM/yyyy').format(DateTime.now());
    final navy = PdfColor.fromHex('#0F172A');
    final indigo = PdfColor.fromHex('#4F46E5');
    final cyan = PdfColor.fromHex('#06B6D4');
    final cyanBright = PdfColor.fromHex('#22D3EE');
    final surface = PdfColor.fromHex('#F8FAFC');
    final border = PdfColor.fromHex('#E2E8F0');
    final textPrimary = PdfColor.fromHex('#0F172A');
    final textMuted = PdfColor.fromHex('#64748B');
    final emeraldFg = PdfColor.fromHex('#047857');
    final emeraldBg = PdfColor.fromHex('#D1FAE5');
    final amberFg = PdfColor.fromHex('#B45309');
    final amberBg = PdfColor.fromHex('#FEF3C7');
    final slateBg = PdfColor.fromHex('#F1F5F9');

    final titulo = (tituloPersonalizado != null && tituloPersonalizado.trim().isNotEmpty)
        ? tituloPersonalizado.trim()
        : (filtroMaterial == 'Todos'
            ? 'CATÁLOGO DE CORES - IMPRESSÃO 3D'
            : 'CATÁLOGO DE CORES ($filtroMaterial) - IMPRESSÃO 3D');

    // Monta cards em linhas de 3 colunas para paginação limpa no pw.MultiPage
    const int cols = 3;
    final List<pw.Widget> gridRows = [];
    for (int i = 0; i < itens.length; i += cols) {
      final rowChildren = <pw.Widget>[];
      for (int c = 0; c < cols; c++) {
        final idx = i + c;
        if (idx < itens.length) {
          final f = itens[idx];
          final corNome = _pdfSafe((f['corNome'] ?? 'Cor').toString());
          final material = _pdfSafe((f['material'] ?? 'PLA').toString());
          final marca = _pdfSafe((f['marca'] ?? '').toString());
          final hexStr = (f['corHex'] ?? '#4F46E5').toString().toUpperCase();
          final swatchColor = _safePdfHex(hexStr);
          final pesoAtual = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
          final alertaMin = (f['alertaEstoqueMinimoGramas'] as num?)?.toDouble() ?? 150.0;
          final fotoBytes = ImagePasteService.decodeBase64Safe(f['fotoBase64']);
          pw.MemoryImage? fotoImg;
          if (fotoBytes != null && fotoBytes.isNotEmpty) {
            try {
              fotoImg = pw.MemoryImage(fotoBytes);
            } catch (_) {
              fotoImg = null;
            }
          }

          final String statusLabel;
          final PdfColor statusFg;
          final PdfColor statusBg;
          if (pesoAtual <= 0.0) {
            statusLabel = 'Sob consulta';
            statusFg = textMuted;
            statusBg = slateBg;
          } else if (pesoAtual <= alertaMin) {
            statusLabel = 'Pouco estoque';
            statusFg = amberFg;
            statusBg = amberBg;
          } else {
            statusLabel = 'Disponível';
            statusFg = emeraldFg;
            statusBg = emeraldBg;
          }

          rowChildren.add(
            pw.Expanded(
              child: pw.Container(
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: border, width: 0.9),
                ),
                child: pw.ClipRRect(
                  horizontalRadius: 10,
                  verticalRadius: 10,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      // Foto real do filamento ou amostra visual da cor HEX
                      pw.Container(
                        height: 118,
                        color: surface,
                        child: fotoImg != null
                            ? pw.Image(fotoImg, fit: pw.BoxFit.cover)
                            : pw.Center(
                                child: pw.Column(
                                  mainAxisAlignment: pw.MainAxisAlignment.center,
                                  children: [
                                    pw.Container(
                                      width: 54,
                                      height: 54,
                                      decoration: pw.BoxDecoration(
                                        color: swatchColor,
                                        shape: pw.BoxShape.circle,
                                        border: pw.Border.all(color: border, width: 2),
                                      ),
                                    ),
                                    pw.SizedBox(height: 6),
                                    pw.Text(
                                      _pdfSafe(hexStr),
                                      style: pw.TextStyle(
                                        fontSize: 7.5,
                                        color: textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.fromLTRB(9, 8, 9, 9),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.center,
                              children: [
                                pw.Container(
                                  width: 10,
                                  height: 10,
                                  decoration: pw.BoxDecoration(
                                    color: swatchColor,
                                    shape: pw.BoxShape.circle,
                                    border: pw.Border.all(color: border, width: 0.8),
                                  ),
                                ),
                                pw.SizedBox(width: 5),
                                pw.Expanded(
                                  child: pw.Text(
                                    corNome.isEmpty ? 'Cor' : corNome,
                                    maxLines: 1,
                                    style: pw.TextStyle(
                                      fontSize: 10,
                                      fontWeight: pw.FontWeight.bold,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            pw.SizedBox(height: 4),
                            pw.Text(
                              mostrarMarca && marca.isNotEmpty ? '$material - $marca' : material,
                              maxLines: 1,
                              style: pw.TextStyle(
                                fontSize: 8.2,
                                color: textMuted,
                              ),
                            ),
                            pw.SizedBox(height: 6),
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                              decoration: pw.BoxDecoration(
                                color: statusBg,
                                borderRadius: pw.BorderRadius.circular(6),
                              ),
                              child: pw.Text(
                                statusLabel,
                                style: pw.TextStyle(
                                  fontSize: 7.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: statusFg,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        } else {
          rowChildren.add(pw.Expanded(child: pw.SizedBox()));
        }
        if (c < cols - 1) {
          rowChildren.add(pw.SizedBox(width: 10));
        }
      }
      gridRows.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: rowChildren,
          ),
        ),
      );
    }

    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(26),
          buildBackground: logoImage != null
              ? (pw.Context ctx) => pw.FullPage(
                    ignoreMargins: true,
                    child: pw.Center(
                      child: pw.Opacity(
                        opacity: 0.04,
                        child: pw.Image(logoImage!, width: 250, height: 250, fit: pw.BoxFit.contain),
                      ),
                    ),
                  )
              : null,
        ),
        footer: (pw.Context ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.SizedBox(height: 8),
            pw.Divider(color: border, thickness: 0.8),
            pw.SizedBox(height: 6),
            if (activeSocialsList.isNotEmpty) ...[
              pw.Wrap(
                spacing: 8,
                runSpacing: 4,
                children: activeSocialsList
                    .map(
                      (s) => pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: pw.BoxDecoration(
                          color: surface,
                          borderRadius: pw.BorderRadius.circular(8),
                          border: pw.Border.all(color: border),
                        ),
                        child: pw.Text(
                          _pdfSafe('${s['label'] ?? ''}: ${s['handle'] ?? ''}'),
                          style: pw.TextStyle(
                            fontSize: 8,
                            fontWeight: pw.FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              pw.SizedBox(height: 5),
            ],
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    _pdfSafe(
                      '$empresaNome - As tonalidades podem variar levemente conforme iluminação e lote.',
                    ),
                    style: pw.TextStyle(fontSize: 7.8, color: textMuted),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  'Pag. ${ctx.pageNumber}/${ctx.pagesCount} - $agora',
                  style: pw.TextStyle(fontSize: 7.8, color: textMuted),
                ),
              ],
            ),
          ],
        ),
        build: (pw.Context ctx) => [
          // Cabeçalho Executivo
          pw.Container(
            decoration: pw.BoxDecoration(
              color: navy,
              borderRadius: pw.BorderRadius.circular(12),
            ),
            child: pw.ClipRRect(
              horizontalRadius: 12,
              verticalRadius: 12,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Row(
                    children: [
                      pw.Expanded(flex: 3, child: pw.Container(height: 5, color: indigo)),
                      pw.Expanded(flex: 2, child: pw.Container(height: 5, color: cyan)),
                    ],
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.fromLTRB(18, 15, 18, 15),
                    child: pw.Row(
                      children: [
                        if (logoImage != null) ...[
                          pw.Container(
                            width: 46,
                            height: 46,
                            padding: const pw.EdgeInsets.all(4),
                            decoration: pw.BoxDecoration(
                              color: PdfColors.white,
                              borderRadius: pw.BorderRadius.circular(10),
                            ),
                            child: pw.Center(child: pw.Image(logoImage, fit: pw.BoxFit.contain)),
                          ),
                          pw.SizedBox(width: 12),
                        ],
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                _pdfSafe(titulo),
                                style: pw.TextStyle(
                                  color: cyanBright,
                                  fontSize: 8.5,
                                  fontWeight: pw.FontWeight.bold,
                                  letterSpacing: 0.9,
                                ),
                              ),
                              pw.SizedBox(height: 3),
                              pw.Text(
                                _pdfSafe(empresaNome),
                                style: pw.TextStyle(
                                  color: PdfColors.white,
                                  fontSize: 16,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.SizedBox(height: 2),
                              pw.Text(
                                _pdfSafe(
                                  'Escolha suas cores favoritas para personalizar sua peça 3D (${itens.length} opção(ões)).',
                                ),
                                style: pw.TextStyle(
                                  color: PdfColor.fromHex('#C7D2FE'),
                                  fontSize: 9,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 14),
          if (gridRows.isEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.all(24),
              decoration: pw.BoxDecoration(
                color: surface,
                borderRadius: pw.BorderRadius.circular(10),
                border: pw.Border.all(color: border),
              ),
              child: pw.Center(
                child: pw.Text(
                  'Nenhuma cor disponível para os filtros selecionados.',
                  style: pw.TextStyle(fontSize: 11, color: textMuted),
                ),
              ),
            )
          else
            ...gridRows,
        ],
      ),
    );

    return doc.save();
  }

  static Future<void> shareCatalogPdf(
    BuildContext context, {
    required List<Map<String, dynamic>> filamentos,
    String filtroMaterial = 'Todos',
    bool somenteDisponiveis = true,
    bool mostrarMarca = false,
  }) async {
    final company = await CompanySettingsService.load();
    final bytes = await buildCatalogPdfBytes(
      filamentos: filamentos,
      filtroMaterial: filtroMaterial,
      somenteDisponiveis: somenteDisponiveis,
      mostrarMarca: mostrarMarca,
    );
    final stamp = DateFormat('yyyyMMdd').format(DateTime.now());
    final matSlug = filtroMaterial == 'Todos'
        ? 'todas'
        : filtroMaterial.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final fileName = 'catalogo_cores_${matSlug}_$stamp.pdf';

    final shareText = 'Olá! Segue o nosso Catálogo de Cores disponíveis para impressão 3D '
        '(*${company.empresaNome}*).\n'
        'Escolha as cores que mais gostar e me avise por aqui para produzirmos a sua peça!';

    if (!context.mounted) return;
    await PdfShareService.deliverPdf(
      context,
      bytes: bytes,
      fileName: fileName,
      title: 'Catálogo de Cores (.PDF)',
      shareText: shareText,
    );
  }
}
