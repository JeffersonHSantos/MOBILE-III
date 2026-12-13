import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/finance/screens/finance_screen.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/finance_analytics_service.dart';
import 'package:mobile_iii_3d/services/finance_report_service.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (int i = 0; i < 40; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Etapa 1 — Composição de Custos, Provisões e Payback Real', () {
    test('PricingCalculatorService separa desgaste (depreciação), manutenção e reserva de falha', () {
      final calc = PricingCalculatorService.calculate(
        filamentos: [
          FilamentCostItem(
            filamentoId: 'fil_1',
            nomeCor: 'Preto',
            material: 'PLA',
            precoPorQuilo: 100.0,
            pesoGramas: 100.0, // R$ 10,00
          ),
        ],
        pesoPurgaSuporteGramas: 0.0,
        quantidadeTrocasFilamento: 0,
        insumos: const [],
        tempoImpressaoFatiadorMinutos: 120, // 2h
        potenciaWatts: 200,
        valorKwh: 1.0, // 0.2 * 2 * 1 = R$ 0,40
        valorAquisicaoImpressora: 3000.0,
        vidaUtilHoras: 3000, // R$ 1,00/h * 2h = R$ 2,00 desgaste
        custoManutencaoHora: 0.75, // R$ 0,75/h * 2h = R$ 1,50 manutenção
        tempoMaoDeObraMinutos: 30,
        valorHoraMaoDeObra: 20.0, // R$ 10,00
        taxaFalhaPercentual: 10.0,
        margemLucroPercentual: 100.0,
      );

      expect(calc.custoDepreciacao, closeTo(2.00, 0.001));
      expect(calc.custoManutencao, closeTo(1.50, 0.001));
      expect(calc.custoDepreciacaoManutencao, closeTo(3.50, 0.001));
      expect(calc.custoBaseTotal, closeTo(23.90, 0.001));
      expect(calc.custoReservaFalha, closeTo(2.39, 0.001));

      final encoded = FinanceAnalyticsService.encodeFromPricingResult(
        calc,
        impressoraId: 'imp_1',
      );
      final decoded = SaleCostComposition.tryDecode(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.impressoraId, 'imp_1');
      expect(decoded.tempoMinutos, 120);
      expect(decoded.custoDepreciacao, closeTo(2.00, 0.01));
      expect(decoded.custoManutencao, closeTo(1.50, 0.01));
      expect(decoded.reservaFalha, closeTo(2.39, 0.01));
      expect(decoded.custoEnergia, closeTo(0.40, 0.01));
      expect(decoded.custoMaoDeObra, closeTo(10.00, 0.01));
    });

    test('DbHelper persiste composicaoCustosJson em vendas e computeProvisions consolida fundos', () async {
      await DbHelper.limparTodosDados();

      final comp1 = const SaleCostComposition(
        impressoraId: 'imp_1',
        tempoMinutos: 180, // 3h
        custoFilamentos: 15.0,
        custoInsumos: 5.0,
        custoEnergia: 0.60,
        custoDepreciacao: 3.90,
        custoManutencao: 2.40,
        custoMaoDeObra: 10.0,
        reservaFalha: 4.50,
        lucroLiquido: 58.60,
      );

      await DbHelper.insert('vendas', {
        'id': 'v_paga_1',
        'codigoOrcamento': 'ORC-P1',
        'valorTotal': 100.0,
        'valorJaPago': 100.0,
        'statusOrcamento': 'APROVADO',
        'statusPagamento': 'PAGO',
        'composicaoCustosJson': comp1.encode(),
      });

      // Venda com 50% de sinal pago -> contabiliza 50% das provisões
      await DbHelper.insert('vendas', {
        'id': 'v_parcial_2',
        'codigoOrcamento': 'ORC-P2',
        'valorTotal': 100.0,
        'valorJaPago': 50.0,
        'statusOrcamento': 'APROVADO',
        'statusPagamento': 'PARCIAL',
        'composicaoCustosJson': comp1.encode(),
      });

      // Venda cancelada -> ignorada
      await DbHelper.insert('vendas', {
        'id': 'v_cancel_3',
        'codigoOrcamento': 'ORC-C3',
        'valorTotal': 200.0,
        'valorJaPago': 0.0,
        'statusOrcamento': 'CANCELADO',
        'statusPagamento': 'ESTORNADO',
        'composicaoCustosJson': comp1.encode(),
      });

      final vendasSalvas = await DbHelper.getAll('vendas');
      final summary = FinanceAnalyticsService.computeProvisions(
        vendas: vendasSalvas,
        movimentacoes: [
          {'tipo': 'SAIDA_DESPESA', 'categoria': 'MANUTENCAO', 'valor': 1.50},
        ],
        avarias: [
          {'itemId': 'fil_1', 'custoEstimadoPerda': 2.00},
        ],
        impressoras: const [],
      );

      expect(summary.vendasPagasContabilizadas, 2);
      expect(summary.vendasComSnapshotExato, 2);
      expect(summary.horasMaquinaFaturadas, closeTo(4.5, 0.01)); // 3h + 1.5h
      expect(summary.reservaFalhaArrecadada, closeTo(6.75, 0.01)); // 4.50 * 1.5
      expect(summary.saldoFundoFalha, closeTo(4.75, 0.01)); // 6.75 - 2.00 avaria
      expect(summary.reservaManutencaoArrecadada, closeTo(3.60, 0.01)); // 2.40 * 1.5
      expect(summary.saldoFundoManutencao, closeTo(2.10, 0.01)); // 3.60 - 1.50 gasto
      expect(summary.reservaDepreciacaoArrecadada, closeTo(5.85, 0.01)); // 3.90 * 1.5
      expect(summary.energiaArrecadada, closeTo(0.90, 0.01));
      expect(summary.maoDeObraArrecadada, closeTo(15.00, 0.01));
      expect(summary.lucroLiquidoAcumulado, closeTo(87.90, 0.01));
    });

    test('computeRealPayback calcula payback real por vendas pagas (não apenas gramas gastas)', () {
      final filamentos = [
        {'id': 'fil_lucrativo', 'precoPago': 120.0, 'pesoInicialGramas': 1000.0, 'pesoAtualGramas': 800.0},
        {'id': 'fil_so_avaria', 'precoPago': 100.0, 'pesoInicialGramas': 1000.0, 'pesoAtualGramas': 500.0},
      ];
      final vendas = [
        {
          'id': 'v1',
          'statusOrcamento': 'APROVADO',
          'statusPagamento': 'PAGO',
          'valorTotal': 180.0,
          'valorJaPago': 180.0,
          'filamentosJson': jsonEncode([
            {'filamentoId': 'fil_lucrativo', 'pesoGramas': 200.0},
          ]),
        },
      ];
      final avarias = [
        {'itemId': 'fil_so_avaria', 'custoEstimadoPerda': 50.0},
      ];
      final impressoras = [
        {'id': 'imp_1', 'valorAquisicao': 3000.0},
      ];
      final movimentacoes = [
        {'tipo': 'ENTRADA', 'categoria': 'VENDA', 'valor': 1000.0},
        {'tipo': 'SAIDA_ESTOQUE', 'categoria': 'FILAMENTO', 'valor': 200.0},
        {'tipo': 'SAIDA_INVESTIMENTO', 'categoria': 'IMPRESSORA', 'valor': 3000.0},
      ];

      final report = FinanceAnalyticsService.computeRealPayback(
        vendas: vendas,
        movimentacoes: movimentacoes,
        avarias: avarias,
        filamentos: filamentos,
        insumos: const [],
        impressoras: impressoras,
      );

      final pbLucrativo = report.filamentos['fil_lucrativo']!;
      expect(pbLucrativo.quitado, isTrue);
      expect(pbLucrativo.retornoLiquido, closeTo(180.0, 0.01));
      expect(pbLucrativo.percentual, closeTo(150.0, 0.01));
      expect(pbLucrativo.saldoPositivo, closeTo(60.0, 0.01));
      expect(pbLucrativo.vendasVinculadas, 1);

      final pbAvaria = report.filamentos['fil_so_avaria']!;
      expect(pbAvaria.quitado, isFalse);
      expect(pbAvaria.retornoLiquido, 0.0);
      expect(pbAvaria.percentual, 0.0);

      // Impressora usa resultado operacional líquido (1000 - 200 = 800, sem abater a compra de 3000 da máquina)
      expect(report.resultadoOperacionalLiquido, closeTo(800.0, 0.01));
      expect(report.impressoras['imp_1']!.retornoLiquido, closeTo(800.0, 0.01));
    });

    test('FinanceReportService inclui Caixinhas e Provisões no PDF e no CSV mensais', () async {
      const provisions = FinanceProvisionsSummary(
        vendasPagasContabilizadas: 3,
        vendasComSnapshotExato: 3,
        vendasEstimadasLegado: 0,
        horasMaquinaFaturadas: 12.5,
        totalRecebidoVendas: 450.0,
        reservaFalhaArrecadada: 35.0,
        avariasReaisTotal: 12.0,
        reservaManutencaoArrecadada: 18.0,
        gastosManutencaoReais: 8.0,
        reservaDepreciacaoArrecadada: 25.0,
        energiaArrecadada: 9.5,
        gastosEnergiaReais: 4.0,
        maoDeObraArrecadada: 60.0,
        custoFilamentosVendas: 80.0,
        custoInsumosVendas: 20.0,
        lucroLiquidoAcumulado: 202.5,
      );

      final csv = FinanceReportService.buildMonthlyCsv(
        movimentacoes: [
          {
            'dataMovimentacao': DateTime.now().toIso8601String(),
            'tipo': 'ENTRADA',
            'categoria': 'VENDA',
            'descricao': 'Pedido ORC-01',
            'status': 'PAGO',
            'valor': 150.0,
          },
        ],
        periodoLabel: 'Dez/2026',
        totalEntradas: 150.0,
        totalSaidas: 12.0,
        totalAvarias: 12.0,
        provisions: provisions,
      );
      expect(csv, contains('Fundo de Falhas (Risco);35,00;12,00;23,00'));
      expect(csv, contains('Fundo de Manutencao e Calibracao;18,00;8,00;10,00'));
      expect(csv, contains('Desgaste / Depreciacao Maquinas;25,00;0,00;25,00'));
      expect(csv, contains('Energia Eletrica (kWh);9,50;4,00;5,50'));

      final pdfBytes = await FinanceReportService.buildMonthlyPdfBytes(
        periodoLabel: 'Dez/2026',
        movimentacoes: const [],
        avarias: const [],
        totalEntradas: 450.0,
        totalSaidas: 12.0,
        investimentoMaquinas: 3000.0,
        totalEntradasHistorico: 438.0,
        provisions: provisions,
        companyOverride: CompanySettings(
          empresaNome: 'Bru e Jeff 3D',
          socials: CompanySettingsService.defaultSocials(),
        ),
      );
      expect(pdfBytes.length, greaterThan(1500));
      expect(utf8.decode(pdfBytes.sublist(0, 5), allowMalformed: true), '%PDF-');
    });

    testWidgets('FinanceScreen exibe aba Caixinhas com descontos e aba Payback real', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_pb_1',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Preto',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 800.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('vendas', {
          'id': 'v_cx_1',
          'codigoOrcamento': 'ORC-CX1',
          'valorTotal': 160.0,
          'valorJaPago': 160.0,
          'statusOrcamento': 'APROVADO',
          'statusPagamento': 'PAGO',
          'filamentosJson': jsonEncode([
            {'filamentoId': 'fil_pb_1', 'pesoGramas': 200.0},
          ]),
          'composicaoCustosJson': const SaleCostComposition(
            tempoMinutos: 180,
            custoFilamentos: 20.0,
            custoEnergia: 2.0,
            custoDepreciacao: 4.0,
            custoManutencao: 6.0,
            custoMaoDeObra: 15.0,
            reservaFalha: 12.0,
            lucroLiquido: 101.0,
          ).encode(),
        });
        await DbHelper.insert('avarias', {
          'id': 'av_cx_1',
          'tipoItem': 'FILAMENTO',
          'itemId': 'fil_pb_1',
          'itemNome': 'Bambu PLA Preto',
          'quantidadePerdida': 20.0,
          'custoEstimadoPerda': 5.0,
          'motivo': 'Teste',
          'dataAvaria': DateTime.now().toIso8601String(),
        });
        await DbHelper.insert('movimentacoes_caixa', {
          'id': 'mov_manut_1',
          'tipo': 'SAIDA_DESPESA',
          'categoria': 'MANUTENCAO',
          'descricao': 'Troca de bico',
          'valor': 2.0,
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'status': 'PAGO',
        });
      });

      await tester.pumpWidget(const MaterialApp(home: FinanceScreen()));
      await _pumpUntilLoaded(tester);

      // Abre aba Caixinhas
      await tester.tap(find.byKey(const Key('tab_finance_caixinhas')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('card_caixinha_falhas')), findsOneWidget);
      expect(find.byKey(const Key('btn_caixinha_avaria')), findsOneWidget);
      expect(find.textContaining('3.0h de máquina faturadas'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('card_caixinha_manutencao')),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('card_caixinha_manutencao')), findsOneWidget);
      expect(find.byKey(const Key('btn_caixinha_manutencao')), findsOneWidget);

      // Abre aba Payback e confirma retorno real (> investido -> PAGO com sobra!)
      await tester.tap(find.byKey(const Key('tab_finance_payback')));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 venda(s) paga(s)'), findsOneWidget);
      expect(find.textContaining('PAGO (+'), findsOneWidget);
    });
  });
}
