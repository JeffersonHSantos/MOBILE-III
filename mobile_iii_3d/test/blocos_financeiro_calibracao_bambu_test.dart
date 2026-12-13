import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/finance/screens/finance_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/production/screens/bambu_history_import_screen.dart';
import 'package:mobile_iii_3d/features/production/screens/production_queue_screen.dart';
import 'package:mobile_iii_3d/services/bambu_history_import_service.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/filament_calibration_service.dart';
import 'package:mobile_iii_3d/services/finance_analytics_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (int i = 0; i < 45; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pumpAndSettle();
}

Future<void> _pumpAsyncWork(WidgetTester tester, {int ticks = 14}) async {
  for (int i = 0; i < ticks; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
  await _pumpUntilLoaded(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Bloco 1 — Fila Offline, Redesign Financeiro e Uso Próprio / Presente', () {
    test('CloudSyncService enfileira, deduplica e limpa pendências offline', () async {
      await CloudSyncService.clearOfflineQueue();
      expect(CloudSyncService.pendingOfflineOpsCount.value, 0);

      await CloudSyncService.enqueueOfflineOp(
        workspaceId: 'ws_test',
        table: 'filamentos',
        id: 'fil_1',
        op: 'upsert',
        data: {'id': 'fil_1', 'pesoAtualGramas': 900.0},
      );
      expect(CloudSyncService.pendingOfflineOpsCount.value, 1);

      // Mesma tabela + id deve substituir sem duplicar
      await CloudSyncService.enqueueOfflineOp(
        workspaceId: 'ws_test',
        table: 'filamentos',
        id: 'fil_1',
        op: 'upsert',
        data: {'id': 'fil_1', 'pesoAtualGramas': 850.0},
      );
      expect(CloudSyncService.pendingOfflineOpsCount.value, 1);

      await CloudSyncService.enqueueOfflineOp(
        workspaceId: 'ws_test',
        table: 'movimentacoes_caixa',
        id: 'mov_1',
        op: 'delete',
      );
      expect(CloudSyncService.pendingOfflineOpsCount.value, 2);

      await CloudSyncService.clearOfflineQueue();
      expect(CloudSyncService.pendingOfflineOpsCount.value, 0);
    });

    test('FinanceAnalyticsService calcula Contas a Receber e separa Calibração de Avarias', () {
      final now = DateTime.now();
      final vendas = [
        {
          'id': 'v_receber_1',
          'codigoOrcamento': 'ORC-R1',
          'clienteId': 'cli_1',
          'statusOrcamento': 'APROVADO',
          'statusPagamento': 'PARCIAL',
          'valorTotal': 150.0,
          'valorJaPago': 50.0,
          'dataCriacao': now.toIso8601String(),
          'composicaoCustosJson': const SaleCostComposition(
            tempoMinutos: 120,
            custoFilamentos: 15.0,
            custoEnergia: 2.0,
            custoDepreciacao: 3.0,
            custoManutencao: 12.0,
            custoMaoDeObra: 10.0,
            reservaFalha: 15.0,
            lucroLiquido: 93.0,
          ).encode(),
        },
        {
          'id': 'v_paga_1',
          'codigoOrcamento': 'ORC-P1',
          'statusOrcamento': 'APROVADO',
          'statusPagamento': 'PAGO',
          'valorTotal': 200.0,
          'valorJaPago': 200.0,
          'dataCriacao': now.toIso8601String(),
          'composicaoCustosJson': const SaleCostComposition(
            tempoMinutos: 240,
            custoFilamentos: 25.0,
            custoEnergia: 3.0,
            custoDepreciacao: 5.0,
            custoManutencao: 16.0,
            custoMaoDeObra: 20.0,
            reservaFalha: 20.0,
            lucroLiquido: 111.0,
          ).encode(),
        },
      ];
      final movs = [
        {
          'tipo': 'SAIDA_DESPESA',
          'categoria': 'MANUTENCAO',
          'descricao': 'Troca bico 0.4',
          'valor': 5.0,
          'dataMovimentacao': now.toIso8601String(),
        },
        {
          'tipo': 'SAIDA_DESPESA',
          'categoria': 'CALIBRACAO',
          'descricao': 'Calibração PLA Preto (Benchy)',
          'valor': 3.5,
          'dataMovimentacao': now.toIso8601String(),
        },
      ];
      final avarias = [
        {
          'itemNome': 'PLA Preto',
          'motivo': 'Descolou',
          'custoEstimadoPerda': 4.0,
          'dataAvaria': now.toIso8601String(),
        },
      ];

      final receber = FinanceAnalyticsService.computeAccountsReceivable(vendas);
      expect(receber.vendasEmAberto.length, 1);
      expect(receber.vendasEmAberto.first['codigoOrcamento'], 'ORC-R1');
      expect(receber.totalAReceber, closeTo(100.0, 0.01));

      final prov = FinanceAnalyticsService.computeProvisions(
        vendas: vendas,
        movimentacoes: movs,
        avarias: avarias,
        impressoras: const [],
      );
      // Calibração (3.5) soma em Manutenção (5.0) = 8.5, e NÃO toca Avarias (4.0)!
      expect(prov.gastosManutencaoReais, closeTo(5.0, 0.01));
      expect(prov.gastosCalibracaoReais, closeTo(3.5, 0.01));
      expect(prov.totalDescontadoManutencao, closeTo(8.5, 0.01));
      expect(prov.avariasReaisTotal, closeTo(4.0, 0.01));
      expect(prov.manutencoesDescontadas.length, 2);
      expect(prov.avariasDescontadas.length, 1);
      expect(prov.ticketMedio, greaterThan(0));
      expect(prov.lucroPorHora, greaterThan(0));
    });

    testWidgets('FinanceScreen exibe Hero Card, Contas a Receber com Quitar e busca no Extrato', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('clientes', {
          'id': 'cli_fin_1',
          'nome': 'Carlos Eduardo',
          'telefoneWhatsapp': '11988887777',
        });
        await DbHelper.insert('vendas', {
          'id': 'v_rec_ui',
          'codigoOrcamento': 'ORC-REC1',
          'clienteId': 'cli_fin_1',
          'statusOrcamento': 'APROVADO',
          'statusPagamento': 'PENDENTE',
          'valorTotal': 85.0,
          'valorJaPago': 0.0,
          'dataCriacao': DateTime.now().toIso8601String(),
          'observacoes': 'Item: Miniatura Dragão',
        });
        await DbHelper.insert('movimentacoes_caixa', {
          'id': 'mov_ui_1',
          'tipo': 'SAIDA_DESPESA',
          'categoria': 'USO_PROPRIO',
          'descricao': 'Uso Próprio: Suporte Bicos',
          'valor': 12.5,
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'status': 'PAGO',
        });
      });

      await tester.pumpWidget(const MaterialApp(home: FinanceScreen()));
      await _pumpUntilLoaded(tester);

      expect(find.byKey(const Key('card_finance_hero')), findsOneWidget);
      expect(find.byKey(const Key('card_contas_a_receber')), findsOneWidget);
      expect(find.textContaining('Carlos Eduardo'), findsOneWidget);

      // Quitar direto pelo botão Contas a Receber + confirmação
      await tester.scrollUntilVisible(
        find.byKey(const Key('btn_quitar_recebivel_v_rec_ui')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_quitar_recebivel_v_rec_ui')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_quitar_recebivel')));
      await _pumpAsyncWork(tester);

      final vendaAtualizada = await tester.runAsync(() => DbHelper.getById('vendas', 'v_rec_ui'));
      expect(vendaAtualizada?['statusPagamento'], 'PAGO');
      expect(find.byKey(const Key('card_contas_a_receber')), findsNothing);

      // Busca no Extrato filtra por "Suporte Bicos"
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('input_busca_extrato')),
        220,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_busca_extrato')), 'Suporte Bicos');
      await tester.pumpAndSettle();
      expect(find.textContaining('Uso Próprio: Suporte Bicos'), findsOneWidget);
    });

    testWidgets('Calculadora registra Presente / Brinde sem receita e Fila conclui Uso Próprio', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('impressoras', {
          'id': 'imp_u1',
          'nome': 'Nossa-Bambu(A1)',
          'potenciaWatts': 150,
          'valorAquisicao': 3200.0,
          'vidaUtilHoras': 3000,
          'custoManutencaoHora': 0.80,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_u1',
          'marca': 'Bambu Lab',
          'material': 'PLA',
          'corNome': 'Vermelho',
          'corHex': '#DC2626',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 500.0,
          'precoPago': 100.0,
        });
      });

      // 1. Testar envio de Uso Próprio concluído via Fila de Produção
      await tester.runAsync(() async {
        await DbHelper.insert('historico_producao', {
          'id': 'prod_uso_fila',
          'vendaId': null,
          'produtoId': 'interno',
          'impressoraId': 'imp_u1',
          'dataProducao': DateTime.now().toIso8601String(),
          'quantidadeProduzida': 1,
          'status': 'IMPRIMINDO',
          'custoTotalProducao': 14.50,
          'tempoImpressaoMinutos': 90,
          'tipoOrdem': 'USO_PROPRIO',
          'filamentosJson': jsonEncode([
            {'filamentoId': 'fil_u1', 'nome': 'Vermelho', 'pesoGramas': 40.0},
          ]),
          'insumosJson': '[]',
          'observacoes': '[Uso Próprio] Item: Organizador de Bicos',
        });
      });

      await tester.pumpWidget(const MaterialApp(home: ProductionQueueScreen()));
      await _pumpUntilLoaded(tester);

      expect(find.text('Uso Próprio'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);

      await tester.tap(find.text('Confirmar Sucesso'));
      await _pumpAsyncWork(tester);

      final filDepois = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_u1'));
      expect((filDepois?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(460.0, 0.01));

      final movs = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
      final movUso = movs!.where((m) => m['categoria'] == 'USO_PROPRIO').toList();
      expect(movUso.length, 1);
      expect((movUso.first['valor'] as num).toDouble(), closeTo(14.50, 0.01));

      final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
      expect(vendas, isEmpty);

      // 2. Testar botão Uso Próprio / Presente na Calculadora
      await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);

      await tester.ensureVisible(find.byKey(const Key('btn_uso_proprio_presente')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_uso_proprio_presente')));
      await _pumpAsyncWork(tester, ticks: 6);
      expect(find.byKey(const Key('dialog_uso_proprio_presente')), findsOneWidget);

      await tester.tap(find.byKey(const Key('chip_tipo_presente')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_custo_uso_proprio')), '18.00');
      await tester.tap(find.byKey(const Key('btn_confirmar_uso_proprio')));
      await _pumpAsyncWork(tester);

      final movsFinal = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
      final movPresente = movsFinal!.where((m) => m['categoria'] == 'PRESENTE').toList();
      expect(movPresente.length, 1);
      expect((movPresente.first['valor'] as num).toDouble(), closeTo(18.0, 0.01));
    });
  });

  group('Bloco 2 — Ficha Técnica de Calibração nos Filamentos', () {
    test('FilamentCalibrationService salva ficha, abate estoque, soma horas e lança em CALIBRACAO', () async {
      await DbHelper.limparTodosDados();
      await DbHelper.insert('impressoras', {
        'id': 'imp_cal_1',
        'nome': 'Bambu A1',
        'potenciaWatts': 200,
      });
      await DbHelper.insert('filamentos', {
        'id': 'fil_cal_1',
        'marca': '3D Prime',
        'material': 'PLA',
        'corNome': 'Cinza',
        'corHex': '#64748B',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 800.0,
        'precoPago': 100.0,
      });

      final fil = (await DbHelper.getById('filamentos', 'fil_cal_1'))!;
      final res = await FilamentCalibrationService.registrarConsumo(
        filamento: fil,
        fichaBase: const FilamentCalibrationData(
          fatorK: 0.024,
          vazaoFlowRatio: 0.98,
          tempBicoC: 215,
          tempMesaC: 60,
          velVolumetricaMax: 18.0,
          testesRealizados: ['Dinâmica de Fluxo (K)', 'Vazão (Flow)', 'Benchy (Barco)'],
        ),
        gramasGastas: 25.0, // R$ 2,50 material
        tempoMinutos: 60, // 200W * 1h * R$ 1,00 = R$ 0,20 energia
        impressoraId: 'imp_cal_1',
        custoKwh: 1.0,
        potenciaWatts: 200,
      );

      expect(res.ficha.calibrado, isTrue);
      expect(res.custoRegistrado, closeTo(2.70, 0.01));
      expect(res.ficha.resumoCurto(), contains('K: 0.024'));
      expect(res.ficha.resumoCurto(), contains('Vazão: 0.98'));

      final filDepois = (await DbHelper.getById('filamentos', 'fil_cal_1'))!;
      expect((filDepois['pesoAtualGramas'] as num).toDouble(), closeTo(775.0, 0.01));
      final fichaLida = FilamentCalibrationData.decode(filDepois['calibracaoJson']);
      expect(fichaLida.calibrado, isTrue);
      expect(fichaLida.totalGramasCalibracao, closeTo(25.0, 0.01));

      // Verifica horas da impressora e categoria CALIBRACAO no caixa
      final prods = await DbHelper.getAll('historico_producao');
      final maint = FilamentsScreen.computePrinterMaintenance(
        impressoraId: 'imp_cal_1',
        producoes: prods,
        vendas: const [],
      );
      expect(maint.horasTrabalhadas, closeTo(1.0, 0.01));

      final movs = await DbHelper.getAll('movimentacoes_caixa');
      expect(movs.any((m) => m['categoria'] == 'CALIBRACAO'), isTrue);
      final avarias = await DbHelper.getAll('avarias');
      expect(avarias, isEmpty);
    });

    testWidgets('FilamentsScreen abre modal de Calibração e marca carretel como Calibrado', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_ui_cal',
          'marca': 'Bambu',
          'material': 'PLA Basic',
          'corNome': 'Azul',
          'corHex': '#2563EB',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 900.0,
          'precoPago': 120.0,
        });
      });

      await tester.pumpWidget(const MaterialApp(home: FilamentsScreen()));
      await _pumpUntilLoaded(tester);

      expect(find.byKey(const Key('badge_calibrado_fil_ui_cal')), findsNothing);
      await tester.tap(find.byKey(const Key('btn_calibracao_filamento_fil_ui_cal')));
      await _pumpAsyncWork(tester, ticks: 6);

      await tester.enterText(find.byKey(const Key('input_cal_fator_k')), '0.022');
      await tester.enterText(find.byKey(const Key('input_cal_vazao')), '0.97');
      await tester.enterText(find.byKey(const Key('input_cal_temp_bico')), '210');
      await tester.enterText(find.byKey(const Key('input_cal_temp_mesa')), '60');

      final sheetScroll = find.descendant(
        of: find.byKey(const Key('dialog_calibracao_filamento')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('input_cal_gramas')),
        200,
        scrollable: sheetScroll.first,
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('input_cal_gramas')), '20');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('btn_registrar_consumo_calibracao')),
        200,
        scrollable: sheetScroll.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_registrar_consumo_calibracao')));
      await _pumpAsyncWork(tester);

      expect(find.byKey(const Key('badge_calibrado_fil_ui_cal')), findsOneWidget);
      expect(find.textContaining('K: 0.022'), findsOneWidget);
      final filDepois = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_ui_cal'));
      expect((filDepois?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(880.0, 0.01));
    });
  });

  group('Bloco 3 — Importador em Lote do Histórico do Bambu Studio', () {
    test('BambuHistoryImportService filtra só Sucesso do JSON, parseia GCODE e grava lote completo', () async {
      await DbHelper.limparTodosDados();
      await DbHelper.insert('impressoras', {
        'id': 'imp_a1',
        'nome': 'Nossa-Bambu(A1)',
        'potenciaWatts': 150,
        'valorAquisicao': 3200.0,
        'vidaUtilHoras': 3000,
        'custoManutencaoHora': 0.80,
      });
      await DbHelper.insert('filamentos', {
        'id': 'fil_branco',
        'marca': 'Bambu',
        'material': 'PLA',
        'corNome': 'Branco',
        'corHex': '#FFFFFF',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 1000.0,
        'precoPago': 100.0,
      });

      final filamentos = await DbHelper.getAll('filamentos');
      final impressoras = await DbHelper.getAll('impressoras');

      final jsonSample = jsonEncode({
        'hits': [
          {
            'title': 'Mini Jesus - Monitor',
            'status': 2,
            'costTime': 7200, // 120 min (2h)
            'weight': 150.0,
            'deviceName': 'Nossa-Bambu(A1)',
            'endTime': '2026-12-10T17:46:00',
            'amsDetailMapping': [
              {'filamentType': 'PLA', 'sourceColor': 'FFFFFFFF', 'weight': 150.0},
            ],
          },
          {
            'title': 'Impressao Falha Ignorada',
            'status': 3, // FAILED
            'costTime': 1800,
            'weight': 30.0,
            'deviceName': 'Nossa-Bambu(A1)',
          },
          {
            'title': 'Pill Buddy',
            'status': 'Sucesso',
            'costTime': 3600, // 60 min (1h)
            'weight': 50.0,
            'deviceName': 'Nossa-Bambu(A1)',
            'endTime': '2026-12-10T15:14:00',
          },
        ],
      });

      final parsed = BambuHistoryImportService.parseFromBambuHistoryJson(
        jsonSample,
        filamentos: filamentos,
        impressoras: impressoras,
      );
      expect(parsed.ignoradosNaoSucesso, 1);
      expect(parsed.items.length, 2);
      expect(parsed.items.first.impressoraId, 'imp_a1');
      expect(parsed.items.first.slots.first.filamentoId, 'fil_branco');

      // Item 0 -> VENDA com baixa de estoque; Item 1 -> HISTORICO sem caixa e com baixa
      parsed.items[0].modoDestino = 'VENDA';
      parsed.items[0].valorVenda = 120.0;
      parsed.items[0].lancarNoCaixa = true;
      parsed.items[0].descontarEstoque = true;

      parsed.items[1].modoDestino = 'HISTORICO';
      parsed.items[1].descontarEstoque = true;

      // Também testa parse de GCODE sintético
      const gcodeContent = '; model printing time: 1h 30m 0s; total estimated time: 1h 30m 0s\n'
          '; filament_type = PLA\n'
          '; filament_colour = #FFFFFF\n'
          '; total filament weight [g] : 40.0\n'
          '; printer_model = Bambu Lab A1\n';
      final gcodeDraft = BambuHistoryImportService.parseFromSlicerBytes(
        fileName: 'superhero_duo.gcode',
        bytes: Uint8List.fromList(utf8.encode(gcodeContent)),
        filamentos: filamentos,
        impressoras: impressoras,
      );
      expect(gcodeDraft.tempoMinutos, 90);
      expect(gcodeDraft.pesoTotalGramas, closeTo(40.0, 0.01));
      gcodeDraft.modoDestino = 'PRESENTE';
      gcodeDraft.lancarNoCaixa = true;
      gcodeDraft.descontarEstoque = false; // sem desconto neste item

      final result = await BambuHistoryImportService.commitBatchImport(
        items: [...parsed.items, gcodeDraft],
        filamentos: filamentos,
        impressoras: impressoras,
      );

      expect(result.importados, 3);
      expect(result.totalHoras, closeTo(4.5, 0.01)); // 2h + 1h + 1.5h
      expect(result.totalGramasBaixadas, closeTo(200.0, 0.01)); // 150 + 50 (item 3 desativado)
      expect(result.vendasCriadas, 1);
      expect(result.lancamentosCaixa, 2); // 1 VENDA + 1 PRESENTE

      final filDepois = (await DbHelper.getById('filamentos', 'fil_branco'))!;
      expect((filDepois['pesoAtualGramas'] as num).toDouble(), closeTo(800.0, 0.01));

      final prods = await DbHelper.getAll('historico_producao');
      final maint = FilamentsScreen.computePrinterMaintenance(
        impressoraId: 'imp_a1',
        producoes: prods,
        vendas: await DbHelper.getAll('vendas'),
      );
      expect(maint.horasTrabalhadas, closeTo(4.5, 0.01));
    });

    testWidgets('BambuHistoryImportScreen importa via JSON e grava no banco', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('impressoras', {
          'id': 'imp_ui_a1',
          'nome': 'Nossa-Bambu(A1)',
          'potenciaWatts': 150,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_ui_pla',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Preto',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 600.0,
          'precoPago': 100.0,
        });
      });

      await tester.pumpWidget(const MaterialApp(home: BambuHistoryImportScreen()));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.byKey(const Key('btn_bambu_pick_json')));
      await tester.pumpAndSettle();

      final payload = jsonEncode({
        'hits': [
          {
            'title': 'Pill Buddy UI',
            'status': 2,
            'costTime': 4680,
            'weight': 42.0,
            'deviceName': 'Nossa-Bambu(A1)',
          },
          {
            'title': 'Cancelada',
            'status': 3,
            'costTime': 1200,
            'weight': 10.0,
          },
        ],
      });
      await tester.enterText(find.byKey(const Key('input_bambu_json_texto')), payload);
      await tester.tap(find.byKey(const Key('btn_confirmar_parse_json')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('card_bambu_draft_0')), findsOneWidget);
      expect(find.text('Pill Buddy UI'), findsOneWidget);
      expect(find.text('Cancelada'), findsNothing);

      await tester.tap(find.byKey(const Key('btn_bambu_confirmar_importacao')));
      await _pumpAsyncWork(tester);

      final prods = await tester.runAsync(() => DbHelper.getAll('historico_producao'));
      expect(prods!.length, 1);
      expect(prods.first['tipoOrdem'], 'HISTORICO');
      final fil = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_ui_pla'));
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(558.0, 0.01));
    });

    testWidgets('Adicionar Manual aceita múltiplos filamentos, Venda com valor e Uso Próprio', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('impressoras', {
          'id': 'imp_m1',
          'nome': 'Nossa-Bambu(A1)',
          'potenciaWatts': 150,
          'valorAquisicao': 3200.0,
          'vidaUtilHoras': 3000,
          'custoManutencaoHora': 0.80,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_m1',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Branco',
          'corHex': '#FFFFFF',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 800.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_m2',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Vermelho',
          'corHex': '#DC2626',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 700.0,
          'precoPago': 100.0,
        });
      });

      await tester.pumpWidget(const MaterialApp(home: BambuHistoryImportScreen()));
      await _pumpUntilLoaded(tester);

      // 1. Adicionar Manual como VENDA com 2 filamentos (60g Branco + 40g Vermelho)
      await tester.tap(find.byKey(const Key('btn_bambu_add_manual')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dialog_bambu_manual')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('input_bambu_manual_titulo')), 'Pill Buddy Multicolor');
      await tester.enterText(find.byKey(const Key('input_bambu_manual_horas')), '1:30');
      await tester.enterText(find.byKey(const Key('input_bambu_manual_gramas_0')), '60');

      // Adiciona 2º filamento (auto-seleciona o 2º carretel não usado: fil_m2 Vermelho)
      await tester.tap(find.byKey(const Key('btn_bambu_manual_add_filamento')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_bambu_manual_gramas_1')), '40');
      await tester.pumpAndSettle();

      // Marca como VENDA e informa valor de venda R$ 95,00
      final dlgScroll = find.descendant(
        of: find.byKey(const Key('dialog_bambu_manual')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('chip_manual_destino_VENDA')),
        180,
        scrollable: dlgScroll.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_manual_destino_VENDA')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('input_bambu_manual_valor_venda')),
        180,
        scrollable: dlgScroll.first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_bambu_manual_valor_venda')), '95.00');
      await tester.tap(find.byKey(const Key('btn_confirmar_bambu_manual')));
      await tester.pumpAndSettle();

      expect(find.text('Pill Buddy Multicolor'), findsOneWidget);
      expect(find.text('100.0g'), findsOneWidget);

      // 2. Adicionar Manual como USO PRÓPRIO (1 filamento 25g)
      await tester.tap(find.byKey(const Key('btn_bambu_add_manual')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_bambu_manual_titulo')), 'Suporte Bancada');
      await tester.enterText(find.byKey(const Key('input_bambu_manual_gramas_0')), '25');
      final dlgScroll2 = find.descendant(
        of: find.byKey(const Key('dialog_bambu_manual')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('chip_manual_destino_USO_PROPRIO')),
        180,
        scrollable: dlgScroll2.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_manual_destino_USO_PROPRIO')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_bambu_manual')));
      await tester.pumpAndSettle();

      // Confirma importação dos 2 itens
      await tester.tap(find.byKey(const Key('btn_bambu_confirmar_importacao')));
      await _pumpAsyncWork(tester);

      // Verifica baixa dos 2 carretéis: fil_m1 = 800 - 60 - 25 = 715g; fil_m2 = 700 - 40 = 660g
      final fil1 = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_m1'));
      final fil2 = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_m2'));
      expect((fil1?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(715.0, 0.01));
      expect((fil2?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(660.0, 0.01));

      // Verifica Venda de R$ 95,00 e lançamento de Uso Próprio no Caixa
      final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
      expect(vendas!.length, 1);
      expect((vendas.first['valorTotal'] as num).toDouble(), closeTo(95.0, 0.01));

      final movs = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
      expect(movs!.any((m) => m['categoria'] == 'VENDA' && (m['valor'] as num).toDouble() == 95.0), isTrue);
      expect(movs.any((m) => m['categoria'] == 'USO_PROPRIO'), isTrue);
    });
  });
}
