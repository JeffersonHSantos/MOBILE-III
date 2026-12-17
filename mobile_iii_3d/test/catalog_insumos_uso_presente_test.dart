import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/finance_analytics_service.dart';
import 'package:mobile_iii_3d/services/insumo_catalog_service.dart';
import 'package:mobile_iii_3d/services/order_workflow_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (int i = 0; i < 35; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await CloudSyncService.detachUser();
  });

  group('InsumoCatalogService — Regras de categoria e piso de custo', () {
    test('somente ACESSORIO entra no Catálogo (EMBALAGEM nunca entra)', () {
      expect(InsumoCatalogService.isCatalogAccessory({'categoria': 'ACESSORIO'}), isTrue);
      expect(InsumoCatalogService.isCatalogAccessory({'categoria': 'acessorio'}), isTrue);
      expect(InsumoCatalogService.isCatalogAccessory({'categoria': 'EMBALAGEM'}), isFalse);
      expect(InsumoCatalogService.isCatalogAccessory({'categoria': ''}), isFalse);
    });

    test('preço efetivo e clamp nunca descem abaixo do valor de custo unitário', () {
      final ins = {
        'id': 'ins_rule_1',
        'nome': 'Ímã Neodímio',
        'categoria': 'ACESSORIO',
        'quantidadeComprada': 100,
        'quantidadeAtual': 80,
        'precoPacotePago': 50.0, // custo = R$ 0,50
      };

      expect(InsumoCatalogService.unitCost(ins), closeTo(0.50, 0.001));
      expect(InsumoCatalogService.minimumSellingPrice(ins), 0.50);
      expect(InsumoCatalogService.effectiveSellingPrice(ins), 0.50);
      expect(InsumoCatalogService.hasCustomSellingPrice(ins), isFalse);
      expect(InsumoCatalogService.isPriceBelowCost(0.49, ins), isTrue);
      expect(InsumoCatalogService.isPriceBelowCost(0.50, ins), isFalse);
      expect(InsumoCatalogService.clampSellingPrice(0.10, ins), 0.50);
      expect(InsumoCatalogService.clampSellingPrice(2.00, ins), 2.00);

      final insComPreco = {...ins, 'precoVendaAvulso': 2.00};
      expect(InsumoCatalogService.effectiveSellingPrice(insComPreco), 2.00);
      expect(InsumoCatalogService.hasCustomSellingPrice(insComPreco), isTrue);
      expect(InsumoCatalogService.profitMarginPercent(insComPreco), closeTo(300.0, 0.1));

      // Mesmo que um dado legado traga precoVendaAvulso abaixo do custo, nunca desce do custo
      final insLegadoAbaixo = {...ins, 'precoVendaAvulso': 0.20};
      expect(InsumoCatalogService.effectiveSellingPrice(insLegadoAbaixo), 0.50);
    });
  });

  group('Catálogo — Insumos (Acessórios), piso de custo, Uso Próprio e Presente', () {
    testWidgets('Catálogo exibe apenas ACESSORIO sob filtro Insumos, oculta EMBALAGEM e trava preço >= custo', (tester) async {
      const acessId = 'ins_cat_acess_1';
      const embId = 'ins_cat_emb_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('insumos', {
          'id': acessId,
          'nome': 'Argola Chaveiro Dourada',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 100,
          'quantidadeAtual': 50,
          'precoPacotePago': 40.0, // custo = R$ 0,40
        });
        await DbHelper.insert('insumos', {
          'id': embId,
          'nome': 'Caixa Kraft Envio',
          'categoria': 'EMBALAGEM',
          'quantidadeComprada': 50,
          'quantidadeAtual': 50,
          'precoPacotePago': 100.0,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      // Em "Todos": aparece apenas o ACESSORIO; EMBALAGEM nunca entra
      expect(find.text('Argola Chaveiro Dourada'), findsOneWidget);
      expect(find.text('Caixa Kraft Envio'), findsNothing);

      // Filtro "Insumos" exibe o acessório
      await tester.tap(find.byKey(const Key('chip_filtro_insumos')));
      await tester.pumpAndSettle();
      expect(find.text('Argola Chaveiro Dourada'), findsOneWidget);
      expect(find.text('Caixa Kraft Envio'), findsNothing);

      // Editar preço: tentar colocar valor abaixo do custo (0.20 < 0.40) deve bloquear o botão Salvar
      await tester.tap(find.byKey(const Key('btn_preco_insumo_$acessId')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('input_preco_avulso_insumo')), '0.20');
      await tester.pumpAndSettle();

      final btnSalvarDesab = tester.widget<ElevatedButton>(find.byKey(const Key('btn_salvar_preco_insumo')));
      expect(btnSalvarDesab.onPressed, isNull);

      // Colocar preço válido acima do custo (R$ 2,50) libera e salva
      await tester.enterText(find.byKey(const Key('input_preco_avulso_insumo')), '2.50');
      await tester.pumpAndSettle();
      final btnSalvarHab = tester.widget<ElevatedButton>(find.byKey(const Key('btn_salvar_preco_insumo')));
      expect(btnSalvarHab.onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('btn_salvar_preco_insumo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      final insAtualizado = await tester.runAsync(() => DbHelper.getById('insumos', acessId));
      expect((insAtualizado?['precoVendaAvulso'] as num?)?.toDouble(), closeTo(2.50, 0.001));
    });

    testWidgets('Dar Baixa de Acessório no Catálogo suporta Venda (trava >= custo), Uso Próprio e Presente + atualiza Payback', (tester) async {
      const acessId = 'ins_baixa_cat_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('insumos', {
          'id': acessId,
          'nome': 'Ímã Neodímio 8mm',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 100,
          'quantidadeAtual': 20,
          'precoPacotePago': 50.0, // custo = R$ 0,50
          'precoVendaAvulso': 2.00,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      // 1. Venda: abaixo do custo bloqueia; acima do custo lança VENDA_INSUMO no Caixa
      await tester.tap(find.byKey(const Key('btn_dar_baixa_insumo_$acessId')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('input_baixa_valor_unit')), '0.10');
      await tester.pumpAndSettle();
      expect(
        tester.widget<ElevatedButton>(find.byKey(const Key('btn_confirmar_baixa_catalogo'))).onPressed,
        isNull,
      );

      await tester.enterText(find.byKey(const Key('input_baixa_qtd')), '2');
      await tester.enterText(find.byKey(const Key('input_baixa_valor_unit')), '2.00');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      // 2. Uso Próprio (3 un -> custo R$ 1,50)
      await tester.tap(find.byKey(const Key('btn_dar_baixa_insumo_$acessId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_baixa_USO_PROPRIO')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_baixa_qtd')), '3');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      // 3. Presente (4 un -> custo R$ 2,00)
      await tester.tap(find.byKey(const Key('btn_dar_baixa_insumo_$acessId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_baixa_PRESENTE')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_baixa_qtd')), '4');
      await tester.enterText(find.byKey(const Key('input_baixa_obs')), 'Brinde cliente');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      final insDepois = await tester.runAsync(() => DbHelper.getById('insumos', acessId));
      expect((insDepois?['quantidadeAtual'] as num?)?.toInt(), 11); // 20 - 2 - 3 - 4

      final movs = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
      final vendaMov = movs!.firstWhere((m) => m['categoria'] == 'VENDA_INSUMO');
      expect((vendaMov['valor'] as num).toDouble(), closeTo(4.00, 0.01));
      final usoMov = movs.firstWhere((m) => m['categoria'] == 'USO_PROPRIO');
      expect((usoMov['valor'] as num).toDouble(), closeTo(1.50, 0.01));
      final presMov = movs.firstWhere((m) => m['categoria'] == 'PRESENTE');
      expect((presMov['valor'] as num).toDouble(), closeTo(2.00, 0.01));
      expect((presMov['descricao'] ?? '').toString(), contains('Brinde cliente'));

      // Payback real de insumos contabiliza venda avulsa do Catálogo
      final payback = FinanceAnalyticsService.computeRealPayback(
        vendas: const [],
        movimentacoes: movs,
        avarias: const [],
        filamentos: const [],
        insumos: [insDepois!],
        impressoras: const [],
      );
      expect(payback.insumos[acessId]?.retornoVendasPagas, closeTo(4.00, 0.01));
      expect(payback.insumos[acessId]?.vendasVinculadas, 1);
    });

    testWidgets('Peça 3D e Conjunto no Catálogo suportam Dar Baixa como Uso Próprio e Presente', (tester) async {
      const prodId = 'prod_uso_pres_1';
      const kitId = 'kit_uso_pres_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('produtos', {
          'id': prodId,
          'nome': 'Vaso Geométrico',
          'tempoImpressaoMinutos': 120,
          'estoqueProntoUnidades': 10,
          'precoVendaSugerido': 45.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 11.50}),
        });
        await DbHelper.insert('produtos', {
          'id': kitId,
          'nome': 'Kit 2 Vasos',
          'tempoImpressaoMinutos': 240,
          'estoqueProntoUnidades': 5,
          'precoVendaSugerido': 80.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({
            'isKit': true,
            'custoTotalKit': 23.0,
            'custoBaseUnitario': 23.0,
            'kitItems': [
              {'produtoId': prodId, 'nome': 'Vaso Geométrico', 'quantidade': 2, 'precoUnitario': 45.0},
            ],
          }),
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      // Peça 3D -> Uso Próprio (1 un -> custo R$ 11,50)
      await tester.tap(find.byKey(const Key('btn_dar_baixa_produto_$prodId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_baixa_USO_PROPRIO')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      // Peça 3D -> Presente (2 un -> custo R$ 23,00)
      await tester.tap(find.byKey(const Key('btn_dar_baixa_produto_$prodId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_baixa_PRESENTE')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_baixa_qtd')), '2');
      await tester.enterText(find.byKey(const Key('input_baixa_obs')), 'Presente mãe');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      // Conjunto -> Presente (1 kit = -2 vasos -> custo R$ 23,00)
      await tester.tap(find.byKey(const Key('chip_filtro_conjuntos')));
      await tester.pumpAndSettle();
      final btnKit = find.byKey(const Key('btn_vender_kit_$kitId'));
      await tester.ensureVisible(btnKit);
      await tester.pumpAndSettle();
      await tester.tap(btnKit);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_baixa_PRESENTE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      final prodDepois = await tester.runAsync(() => DbHelper.getById('produtos', prodId));
      expect((prodDepois?['estoqueProntoUnidades'] as num?)?.toInt(), 5); // 10 - 1 - 2 - 2

      final movs = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
      final usoList = movs!.where((m) => m['categoria'] == 'USO_PROPRIO').toList();
      final presList = movs.where((m) => m['categoria'] == 'PRESENTE').toList();
      expect(usoList.length, 1);
      expect((usoList.first['valor'] as num).toDouble(), closeTo(11.50, 0.01));
      expect(presList.length, 2);
    });
  });

  group('Estoque (FilamentsScreen) — Acessório só Excluir e Avaria (sem Dar baixa de venda)', () {
    testWidgets('Acessório em Estoque exibe Excluir e Avaria (registra avaria) e oculta Dar baixa manual', (tester) async {
      const acessId = 'ins_est_acess_1';
      const embId = 'ins_est_emb_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('insumos', {
          'id': acessId,
          'nome': 'Base LED USB',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 10,
          'precoPacotePago': 150.0, // custo = R$ 15,00
        });
        await DbHelper.insert('insumos', {
          'id': embId,
          'nome': 'Plástico Bolha',
          'categoria': 'EMBALAGEM',
          'quantidadeComprada': 50,
          'quantidadeAtual': 50,
          'precoPacotePago': 25.0,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const FilamentsScreen(initialTabIndex: 1),
      ));
      await _pumpUntilLoaded(tester);

      // Acessório tem Excluir e Avaria, mas NÃO tem Dar baixa manual no Estoque
      expect(find.byKey(const Key('btn_excluir_insumo_$acessId')), findsOneWidget);
      expect(find.byKey(const Key('btn_avaria_insumo_$acessId')), findsOneWidget);
      expect(find.byKey(const Key('btn_baixa_insumo_$acessId')), findsNothing);

      // Embalagem continua tendo Avaria e Dar baixa no Estoque
      expect(find.byKey(const Key('btn_avaria_insumo_$embId')), findsOneWidget);
      expect(find.byKey(const Key('btn_baixa_insumo_$embId')), findsOneWidget);

      // Registra quebra de 2 unidades da Base LED USB
      await tester.tap(find.byKey(const Key('btn_avaria_insumo_$acessId')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_avaria_insumo_qtd')), '2');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_avaria_insumo')));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      final acessDepois = await tester.runAsync(() => DbHelper.getById('insumos', acessId));
      expect((acessDepois?['quantidadeAtual'] as num?)?.toInt(), 8);

      final avarias = await tester.runAsync(() => DbHelper.getAll('avarias'));
      expect(avarias!.length, 1);
      expect(avarias.first['tipoItem'], 'INSUMO');
      expect((avarias.first['custoEstimadoPerda'] as num).toDouble(), closeTo(30.0, 0.01));
    });
  });

  group('OrderWorkflowService — Orçamento e atendimento de Acessório do Catálogo', () {
    test('cria orçamento de acessório, atende do estoque e devolve no cancelamento preservando custo', () async {
      await DbHelper.limparTodosDados();
      const insId = 'ins_wf_1';
      await DbHelper.insert('insumos', {
        'id': insId,
        'nome': 'Corrente Chaveiro',
        'categoria': 'ACESSORIO',
        'quantidadeComprada': 50,
        'quantidadeAtual': 20,
        'precoPacotePago': 25.0, // custo = R$ 0,50
        'precoVendaAvulso': 3.00,
      });

      final ins = (await DbHelper.getById('insumos', insId))!;
      final created = await OrderWorkflowService.createQuoteFromCatalogInsumo(
        insumo: ins,
        valorTotal: 9.0,
        validadeDias: 15,
        quantidade: 3,
        observacoes: 'Item: Corrente Chaveiro | Acessório avulso',
      );

      final venda = (await DbHelper.getById('vendas', created.vendaId))!;
      expect(OrderWorkflowService.isLinkedInsumoQuote(venda), isTrue);

      final res = await OrderWorkflowService.fulfillApprovedQuoteFromStock(venda);
      expect(res.ok, isTrue);

      final insAposAtender = (await DbHelper.getById('insumos', insId))!;
      expect((insAposAtender['quantidadeAtual'] as num).toInt(), 17);

      final vendaAtual = (await DbHelper.getById('vendas', created.vendaId))!;
      await OrderWorkflowService.cancelOrder(
        orcamento: vendaAtual,
        enviarPecaParaEstoque: true,
      );

      final insAposCancelar = (await DbHelper.getById('insumos', insId))!;
      expect((insAposCancelar['quantidadeAtual'] as num).toInt(), 20);
      expect(InsumoCatalogService.unitCost(insAposCancelar), closeTo(0.50, 0.001));
    });
  });
}
