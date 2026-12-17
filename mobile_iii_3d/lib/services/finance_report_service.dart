import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'company_settings_service.dart';
import 'finance_analytics_service.dart';
import 'pdf_share_service.dart';
import 'stock_purchase_finance_service.dart';

/// Serviço de geração de Relatórios Financeiros (PDF executivo + CSV) para fechamento mensal/MEI.
class FinanceReportService {
  static final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  static final _dateFmt = DateFormat('dd/MM/yyyy');
  static final _dateTimeFmt = DateFormat('dd/MM/yyyy HH:mm');

  static String _pdfSafe(String text) {
    final buf = StringBuffer();
    for (final rune in text.runes) {
      if (rune == 0x2022) {
        buf.write('-');
      } else if (rune == 0x2013 || rune == 0x2014) {
        buf.write('-');
      } else if (rune >= 0x20 && rune <= 0xFF) {
        buf.writeCharCode(rune);
      } else if (rune == 0x0A || rune == 0x0D || rune == 0x09) {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString();
  }

  /// Neutraliza CSV Formula Injection (OWASP): prefixa células que iniciam com `=`, `+`, `-`, `@`, `\t` ou `\r`.
  static String sanitizeCsvCell(String raw) {
    final cleaned = raw.replaceAll(';', ',').replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
    if (cleaned.isEmpty) return '';
    final first = cleaned[0];
    if (first == '=' || first == '+' || first == '-' || first == '@' || first == '\t') {
      return "'$cleaned";
    }
    return cleaned;
  }

  static String buildMonthlyCsv({
    required List<Map<String, dynamic>> movimentacoes,
    required String periodoLabel,
    required double totalEntradas,
    required double totalSaidas,
    required double totalAvarias,
    FinanceProvisionsSummary? provisions,
    FinanceExpenseBreakdown? breakdown,
  }) {
    final buf = StringBuffer();
    buf.writeln('Relatorio Financeiro;${sanitizeCsvCell(periodoLabel)}');
    buf.writeln(
      'Resumo;Entradas: ${totalEntradas.toStringAsFixed(2).replaceAll('.', ',')};'
      'Saidas: ${totalSaidas.toStringAsFixed(2).replaceAll('.', ',')};'
      'Avarias: ${totalAvarias.toStringAsFixed(2).replaceAll('.', ',')};'
      'Lucro Liquido: ${(totalEntradas - totalSaidas).toStringAsFixed(2).replaceAll('.', ',')}',
    );
    if (breakdown != null) {
      String fmtB(double v) => v.toStringAsFixed(2).replaceAll('.', ',');
      buf.writeln('');
      buf.writeln('Detalhamento de Gastos e Investimentos;Valor');
      buf.writeln('Gastos com Filamentos;${fmtB(breakdown.gastosFilamentos)}');
      buf.writeln('Gastos com Insumos;${fmtB(breakdown.gastosInsumos)}');
      buf.writeln('Despesas Operacionais;${fmtB(breakdown.despesasOperacionais)}');
      buf.writeln('Investimentos (Impressoras);${fmtB(breakdown.investimentosMaquinas)}');
      buf.writeln('Resultado Operacional (sem CAPEX);${fmtB(breakdown.resultadoOperacional)}');
      buf.writeln('Saldo Geral do Caixa;${fmtB(breakdown.saldoGeralCaixa)}');
      buf.writeln('Parcelas Futuras a Pagar;${fmtB(breakdown.totalAPagar)}');
      if (breakdown.compromissosPorMes.isNotEmpty) {
        buf.writeln('');
        buf.writeln('Parcelas Futuras por Mes;Parcelas;Filamentos;Insumos;Impressoras;Outros;Total');
        for (final c in breakdown.compromissosPorMes) {
          buf.writeln(
            '${sanitizeCsvCell(c.label)};${c.quantidadeParcelas};${fmtB(c.filamentos)};'
            '${fmtB(c.insumos)};${fmtB(c.impressoras)};${fmtB(c.outros)};${fmtB(c.total)}',
          );
        }
      }
    }
    if (provisions != null && provisions.vendasPagasContabilizadas > 0) {
      String fmt(double v) => v.toStringAsFixed(2).replaceAll('.', ',');
      buf.writeln('');
      buf.writeln('Caixinhas e Provisoes Arrecadadas;Arrecadado;Descontado/Gasto;Saldo');
      buf.writeln(
        'Fundo de Falhas (Risco);${fmt(provisions.reservaFalhaArrecadada)};${fmt(provisions.avariasReaisTotal)};${fmt(provisions.saldoFundoFalha)}',
      );
      buf.writeln(
        'Fundo de Manutencao e Calibracao;${fmt(provisions.reservaManutencaoArrecadada)};${fmt(provisions.totalDescontadoManutencao)};${fmt(provisions.saldoFundoManutencao)}',
      );
      buf.writeln(
        'Desgaste / Depreciacao Maquinas;${fmt(provisions.reservaDepreciacaoArrecadada)};0,00;${fmt(provisions.reservaDepreciacaoArrecadada)}',
      );
      buf.writeln(
        'Energia Eletrica (kWh);${fmt(provisions.energiaArrecadada)};${fmt(provisions.gastosEnergiaReais)};${fmt(provisions.saldoFundoEnergia)}',
      );
      buf.writeln(
        'Mao de Obra;${fmt(provisions.maoDeObraArrecadada)};0,00;${fmt(provisions.maoDeObraArrecadada)}',
      );
      buf.writeln(
        'Horas de Maquina Faturadas;${provisions.horasMaquinaFaturadas.toStringAsFixed(1).replaceAll('.', ',')}h;Vendas Pagas: ${provisions.vendasPagasContabilizadas};Lucro Liquido Vendas: ${fmt(provisions.lucroLiquidoAcumulado)}',
      );
    }
    buf.writeln('');
    buf.writeln('Data;Tipo;Categoria;Descricao;Status;Valor');
    for (final m in movimentacoes) {
      final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
      final dtStr = dt != null ? _dateTimeFmt.format(dt) : '';
      final tipo = sanitizeCsvCell((m['tipo'] ?? '').toString());
      final cat = sanitizeCsvCell((m['categoria'] ?? '').toString());
      final desc = sanitizeCsvCell((m['descricao'] ?? '').toString());
      final status = sanitizeCsvCell((m['status'] ?? '').toString());
      final val = ((m['valor'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2).replaceAll('.', ',');
      buf.writeln('$dtStr;$tipo;$cat;$desc;$status;$val');
    }
    return buf.toString();
  }

  static Future<Uint8List> buildMonthlyPdfBytes({
    required String periodoLabel,
    required List<Map<String, dynamic>> movimentacoes,
    required List<Map<String, dynamic>> avarias,
    required double totalEntradas,
    required double totalSaidas,
    required double investimentoMaquinas,
    required double totalEntradasHistorico,
    FinanceProvisionsSummary? provisions,
    FinanceExpenseBreakdown? breakdown,
    CompanySettings? companyOverride,
  }) async {
    final company = companyOverride ?? await CompanySettingsService.load();
    final empresaNome = company.empresaNome.trim().isNotEmpty
        ? company.empresaNome.trim()
        : 'Estudio de Impressao 3D';
    final totalAvarias = avarias.fold<double>(
      0.0,
      (sum, a) => sum + ((a['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0),
    );
    final lucroLiquido = totalEntradas - totalSaidas;
    final paybackPct = investimentoMaquinas > 0
        ? ((totalEntradasHistorico / investimentoMaquinas) * 100.0).clamp(0.0, 100.0)
        : 0.0;

    final Map<String, double> porCategoria = {};
    for (final m in movimentacoes) {
      final cat = (m['categoria'] ?? 'OUTROS').toString().toUpperCase();
      final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
      if (val <= 0) continue;
      porCategoria[cat] = (porCategoria[cat] ?? 0.0) + val;
    }
    final categoriasOrdenadas = porCategoria.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final pdf = pw.Document(
      title: _pdfSafe('Relatorio Financeiro - $periodoLabel'),
      author: _pdfSafe(empresaNome),
    );

    final navy = PdfColor.fromHex('#0F172A');
    final accent = PdfColor.fromHex('#4F46E5');
    final green = PdfColor.fromHex('#15803D');
    final red = PdfColor.fromHex('#B91C1C');
    final amber = PdfColor.fromHex('#B45309');
    final border = PdfColor.fromHex('#CBD5E1');
    final lightBg = PdfColor.fromHex('#F8FAFC');
    final muted = PdfColor.fromHex('#475569');

    pw.Widget kpiCard(String title, String value, PdfColor color) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: lightBg,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            border: pw.Border.all(color: border),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                _pdfSafe(title),
                style: pw.TextStyle(fontSize: 8.5, color: muted, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                _pdfSafe(value),
                style: pw.TextStyle(fontSize: 13, color: color, fontWeight: pw.FontWeight.bold),
              ),
            ],
          ),
        ),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageTheme: const pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.all(28),
        ),
        header: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 14),
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: navy,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    _pdfSafe(empresaNome),
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    _pdfSafe('Relatorio Financeiro de Fechamento - $periodoLabel'),
                    style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 10),
                  ),
                ],
              ),
              pw.Text(
                _pdfSafe('Gerado em ${_dateFmt.format(DateTime.now())}'),
                style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 9),
              ),
            ],
          ),
        ),
        footer: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 10),
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Pagina ${ctx.pageNumber} de ${ctx.pagesCount}',
            style: pw.TextStyle(fontSize: 8.5, color: muted),
          ),
        ),
        build: (ctx) => [
          pw.Row(
            children: [
              kpiCard('RECEITAS (ENTRADAS)', _currency.format(totalEntradas), green),
              pw.SizedBox(width: 8),
              kpiCard('SAIDAS / CUSTOS', _currency.format(totalSaidas), red),
              pw.SizedBox(width: 8),
              kpiCard('AVARIAS / PERDAS', _currency.format(totalAvarias), amber),
              pw.SizedBox(width: 8),
              kpiCard(
                'LUCRO LIQUIDO',
                _currency.format(lucroLiquido),
                lucroLiquido >= 0 ? accent : red,
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          if (investimentoMaquinas > 0) ...[
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: lightBg,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
                border: pw.Border.all(color: border),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    _pdfSafe(
                      'Payback do Parque de Impressoras: ${_currency.format(totalEntradasHistorico)} recuperado de ${_currency.format(investimentoMaquinas)}',
                    ),
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: navy),
                  ),
                  pw.Text(
                    '${paybackPct.toStringAsFixed(1)}%',
                    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: accent),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
          ],
          if (breakdown != null) ...[
            pw.Text(
              'Detalhamento de Gastos e Investimentos',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: navy),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: border, width: 0.5),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: navy),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
              },
              headers: const ['Grupo Financeiro', 'Total no Periodo'],
              data: [
                ['Entradas (Faturamento Recebido)', _pdfSafe(_currency.format(breakdown.entradas))],
                ['Compras de Filamentos (Estoque)', _pdfSafe(_currency.format(breakdown.gastosFilamentos))],
                ['Compras de Insumos (Estoque)', _pdfSafe(_currency.format(breakdown.gastosInsumos))],
                ['Despesas Operacionais (Manut., Energia, Calibracao, Avarias...)', _pdfSafe(_currency.format(breakdown.despesasOperacionais))],
                ['Investimentos em Maquinas (Impressoras 3D)', _pdfSafe(_currency.format(breakdown.investimentosMaquinas))],
                ['Resultado Operacional (sem CAPEX de Maquinas)', _pdfSafe(_currency.format(breakdown.resultadoOperacional))],
                ['Saldo Geral do Caixa (Entradas - Todas Saidas)', _pdfSafe(_currency.format(breakdown.saldoGeralCaixa))],
                if (breakdown.totalAPagar > 0)
                  ['Compromissos Futuros (Parcelas a Pagar)', _pdfSafe(_currency.format(breakdown.totalAPagar))],
              ],
            ),
            pw.SizedBox(height: 14),
            if (breakdown.compromissosPorMes.isNotEmpty) ...[
              pw.Text(
                _pdfSafe('Parcelas Futuras a Pagar por Mes (${breakdown.quantidadeAPagar} parcela(s))'),
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: navy),
              ),
              pw.SizedBox(height: 6),
              pw.TableHelper.fromTextArray(
                border: pw.TableBorder.all(color: border, width: 0.5),
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5, color: PdfColors.white),
                headerDecoration: pw.BoxDecoration(color: amber),
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                cellAlignments: {
                  0: pw.Alignment.centerLeft,
                  1: pw.Alignment.center,
                  2: pw.Alignment.centerRight,
                  3: pw.Alignment.centerRight,
                  4: pw.Alignment.centerRight,
                  5: pw.Alignment.centerRight,
                },
                headers: const ['Mes', 'Qtd', 'Filamentos', 'Insumos', 'Impressoras', 'Total Mes'],
                data: breakdown.compromissosPorMes.map((c) {
                  return [
                    _pdfSafe(c.label),
                    '${c.quantidadeParcelas}',
                    _pdfSafe(_currency.format(c.filamentos)),
                    _pdfSafe(_currency.format(c.insumos)),
                    _pdfSafe(_currency.format(c.impressoras)),
                    _pdfSafe(_currency.format(c.total)),
                  ];
                }).toList(),
              ),
              pw.SizedBox(height: 14),
            ],
          ],
          if (categoriasOrdenadas.isNotEmpty) ...[
            pw.Text(
              'Resumo por Categoria',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: navy),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: border, width: 0.5),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: navy),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
              },
              headers: const ['Categoria', 'Total Movimentado'],
              data: categoriasOrdenadas
                  .map((e) => [_pdfSafe(e.key), _pdfSafe(_currency.format(e.value))])
                  .toList(),
            ),
            pw.SizedBox(height: 14),
          ],
          if (provisions != null && provisions.vendasPagasContabilizadas > 0) ...[
            pw.Text(
              _pdfSafe(
                'Reservas e Caixinhas Arrecadadas (${provisions.vendasPagasContabilizadas} venda(s) paga(s) - ${provisions.horasMaquinaFaturadas.toStringAsFixed(1)}h de maquina)',
              ),
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: navy),
            ),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: border, width: 0.5),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: accent),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerRight,
                2: pw.Alignment.centerRight,
                3: pw.Alignment.centerRight,
              },
              headers: const ['Caixinha / Reserva', 'Arrecadado', 'Descontado', 'Saldo Atual'],
              data: [
                [
                  'Fundo de Falhas (Risco)',
                  _pdfSafe(_currency.format(provisions.reservaFalhaArrecadada)),
                  _pdfSafe(_currency.format(provisions.avariasReaisTotal)),
                  _pdfSafe(_currency.format(provisions.saldoFundoFalha)),
                ],
                [
                  'Fundo de Manutencao e Calibracao',
                  _pdfSafe(_currency.format(provisions.reservaManutencaoArrecadada)),
                  _pdfSafe(_currency.format(provisions.totalDescontadoManutencao)),
                  _pdfSafe(_currency.format(provisions.saldoFundoManutencao)),
                ],
                [
                  'Desgaste / Depreciacao (Reposicao)',
                  _pdfSafe(_currency.format(provisions.reservaDepreciacaoArrecadada)),
                  _pdfSafe(_currency.format(0.0)),
                  _pdfSafe(_currency.format(provisions.reservaDepreciacaoArrecadada)),
                ],
                [
                  'Energia Eletrica (kWh)',
                  _pdfSafe(_currency.format(provisions.energiaArrecadada)),
                  _pdfSafe(_currency.format(provisions.gastosEnergiaReais)),
                  _pdfSafe(_currency.format(provisions.saldoFundoEnergia)),
                ],
                [
                  'Mao de Obra Arrecadada',
                  _pdfSafe(_currency.format(provisions.maoDeObraArrecadada)),
                  '-',
                  _pdfSafe(_currency.format(provisions.maoDeObraArrecadada)),
                ],
                [
                  'Lucro Liquido Acumulado (Vendas)',
                  _pdfSafe(_currency.format(provisions.lucroLiquidoAcumulado)),
                  '-',
                  _pdfSafe(_currency.format(provisions.lucroLiquidoAcumulado)),
                ],
              ],
            ),
            pw.SizedBox(height: 14),
          ],
          pw.Text(
            _pdfSafe('Extrato de Lancamentos (${movimentacoes.length})'),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: navy),
          ),
          pw.SizedBox(height: 6),
          if (movimentacoes.isEmpty)
            pw.Text(
              'Nenhuma movimentacao registrada neste periodo.',
              style: pw.TextStyle(fontSize: 10, color: muted),
            )
          else
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: border, width: 0.5),
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: navy),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.centerLeft,
                4: pw.Alignment.centerRight,
              },
              headers: const ['Data', 'Tipo', 'Categoria', 'Descricao', 'Valor'],
              data: movimentacoes.map((m) {
                final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
                final dtStr = dt != null ? _dateFmt.format(dt) : '-';
                final tipo = (m['tipo'] ?? '').toString() == 'ENTRADA' ? 'Entrada' : 'Saida';
                final cat = (m['categoria'] ?? 'OUTROS').toString();
                final desc = (m['descricao'] ?? '-').toString();
                final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
                return [
                  _pdfSafe(dtStr),
                  _pdfSafe(tipo),
                  _pdfSafe(cat),
                  _pdfSafe(desc),
                  _pdfSafe(_currency.format(val)),
                ];
              }).toList(),
            ),
        ],
      ),
    );

    return pdf.save();
  }

  static Future<void> shareMonthlyPdf({
    BuildContext? context,
    required String periodoLabel,
    required List<Map<String, dynamic>> movimentacoes,
    required List<Map<String, dynamic>> avarias,
    required double totalEntradas,
    required double totalSaidas,
    required double investimentoMaquinas,
    required double totalEntradasHistorico,
    FinanceProvisionsSummary? provisions,
    FinanceExpenseBreakdown? breakdown,
  }) async {
    final bytes = await buildMonthlyPdfBytes(
      periodoLabel: periodoLabel,
      movimentacoes: movimentacoes,
      avarias: avarias,
      totalEntradas: totalEntradas,
      totalSaidas: totalSaidas,
      investimentoMaquinas: investimentoMaquinas,
      totalEntradasHistorico: totalEntradasHistorico,
      provisions: provisions,
      breakdown: breakdown,
    );
    final stamp = DateFormat('yyyy-MM').format(DateTime.now());
    final fileName = 'relatorio_financeiro_3d_$stamp.pdf';
    if (context != null && context.mounted) {
      await PdfShareService.deliverPdf(
        context,
        bytes: bytes,
        fileName: fileName,
        title: 'Relatório Financeiro ($periodoLabel)',
        shareText: 'Relatório financeiro em PDF ($periodoLabel).',
      );
      return;
    }
    await PdfShareService.deliverPdf(
      null,
      bytes: bytes,
      fileName: fileName,
      title: 'Relatório Financeiro ($periodoLabel)',
      shareText: 'Relatório financeiro em PDF ($periodoLabel).',
    );
  }
}
