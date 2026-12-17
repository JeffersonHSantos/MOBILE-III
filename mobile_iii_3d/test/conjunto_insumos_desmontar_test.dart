import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/bundle_builder_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/services/bundle_service.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/insumo_catalog_service.dart';
import 'package:mobile_iii_3d/services/order_workflow_service.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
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

Future<void> _waitDialogClose(WidgetTester tester) async {
  for (int i = 0; i < 40; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
    if (find.byType(AlertDialog).evaluate().isEmpty) break;
  }
  await _pumpUntilLoaded(tester);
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

  group('Classificação Peças vs Conjuntos (Acessório vs Embalagem)', () {
    test('Produto com insumo ACESSORIO vira Conjunto; com apenas EMBALAGEM ou sem insumo fica em Peças', () {
      final allInsumos = [
        {
          'id': 'ins_led',
          'nome': 'LUZ LED REDONDA',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 8,
          'precoPacotePago': 50.0,
        },
        {
          'id': 'ins_caixa',
          'nome': 'Caixa Kraft',
          'categoria': 'EMBALAGEM',
          'quantidadeComprada': 50,
          'quantidadeAtual': 50,
          'precoPacotePago': 100.0,
        },
      ];

      final prodComLed = {
        'id': 'p_presepio_led',
        'nome': 'PRESEPIO ILUMINADO + LED',
        'precoVendaSugerido': 65.0,
        'quantidadePecasNaMesa': 1,
        'estoqueProntoUnidades': 1,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 22.0}), // legado, sem flag nova
      };
      final prodSoEmbalagem = {
        'id': 'p_vaso_caixa',
        'nome': 'Vaso na Caixa',
        'precoVendaSugerido': 45.0,
        'quantidadePecasNaMesa': 1,
        'estoqueProntoUnidades': 2,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 15.0}),
      };
      final prodSozinho = {
        'id': 'p_sozinho',
        'nome': 'Presépio Simples',
        'precoVendaSugerido': 40.0,
        'quantidadePecasNaMesa': 1,
        'estoqueProntoUnidades': 2,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 12.0}),
      };

      final prodInsumos = [
        {'id': 'pi_1', 'produtoId': 'p_presepio_led', 'insumoId': 'ins_led', 'quantidadeUtilizada': 1},
        {'id': 'pi_2', 'produtoId': 'p_vaso_caixa', 'insumoId': 'ins_caixa', 'quantidadeUtilizada': 1},
      ];

      expect(
        BundleService.isConjuntoCatalogEntry(
          prodComLed,
          allProdutoInsumos: prodInsumos,
          allInsumos: allInsumos,
        ),
        isTrue,
      );
      expect(
        BundleService.isConjuntoCatalogEntry(
          prodSoEmbalagem,
          allProdutoInsumos: prodInsumos,
          allInsumos: allInsumos,
        ),
        isFalse,
      );
      expect(
        BundleService.isConjuntoCatalogEntry(
          prodSozinho,
          allProdutoInsumos: prodInsumos,
          allInsumos: allInsumos,
        ),
        isFalse,
      );
      expect(BundleService.sugerirNomePecaDesmontada('PRESEPIO ILUMINADO + LED'), 'PRESEPIO ILUMINADO');
    });

    testWidgets('Salvar da Precificação com ACESSORIO exibe aviso e salva na aba Conjuntos (não em Peças)', (tester) async {
      const filId = 'fil_presepio_1';
      const ledId = 'ins_led_prec_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': filId,
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Branco',
          'corHex': '#FFFFFF',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('insumos', {
          'id': ledId,
          'nome': 'LUZ LED REDONDA',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 10,
          'precoPacotePago': 50.0, // R$ 5,00/un
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'PRESEPIO ILUMINADO + LED';
      PricingDraftState.pecasNaMesa = '1';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: filId,
          nomeCor: '3DLab - Branco',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 120.0,
          slotAms: 1,
          colorHex: '#FFFFFF',
        ),
      ];
      PricingDraftState.insumosAdicionados = [
        InsumoCostItem(
          insumoId: ledId,
          nome: 'LUZ LED REDONDA',
          custoUnitario: 5.0,
          quantidade: 1,
        ),
      ];

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const PricingCalculatorScreen(),
      ));
      await _pumpUntilLoaded(tester);

      final btnCatalogo = find.text('Salvar no Catálogo de Produtos');
      await tester.ensureVisible(btnCatalogo);
      await tester.tap(btnCatalogo);
      for (int i = 0; i < 20; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byKey(const Key('badge_destino_categoria_catalogo')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('Será salvo em Conjuntos'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      // LED deve ter sofrido baixa (10 -> 9)
      final ledDepois = await tester.runAsync(() => DbHelper.getById('insumos', ledId));
      expect((ledDepois?['quantidadeAtual'] as num?)?.toInt(), 9);

      // Abre o Catálogo: deve aparecer em CONJUNTOS e NÃO em PEÇAS
      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.byKey(const Key('chip_filtro_pecas')));
      await tester.pumpAndSettle();
      expect(find.text('PRESEPIO ILUMINADO + LED'), findsNothing);

      await tester.tap(find.byKey(const Key('chip_filtro_conjuntos')));
      await tester.pumpAndSettle();
      expect(find.text('PRESEPIO ILUMINADO + LED'), findsOneWidget);
      expect(find.text('CONJUNTO • COM INSUMO'), findsOneWidget);
    });
  });

  group('Desmontar Conjunto com Insumo e Exclusão com Devolução', () {
    testWidgets('Desmontar devolve LED para Catálogo > Insumos e envia impressão para Catálogo > Peças', (tester) async {
      const filId = 'fil_desm_1';
      const ledId = 'ins_led_desm_1';
      const embId = 'ins_emb_desm_1';
      const conjId = 'prod_presepio_desm_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': filId,
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Branco',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 880.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('insumos', {
          'id': ledId,
          'nome': 'LUZ LED REDONDA',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 9,
          'precoPacotePago': 50.0, // R$ 5,00/un
        });
        await DbHelper.insert('insumos', {
          'id': embId,
          'nome': 'Caixa Natal',
          'categoria': 'EMBALAGEM',
          'quantidadeComprada': 20,
          'quantidadeAtual': 19,
          'precoPacotePago': 40.0,
        });
        await DbHelper.insert('produtos', {
          'id': conjId,
          'nome': 'PRESEPIO ILUMINADO + LED',
          'tempoImpressaoMinutos': 240,
          'estoqueProntoUnidades': 1,
          'precoVendaSugerido': 65.0,
          'codigoBarrasProduto': '7893D163018',
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({
            'custoBaseUnitario': 22.0,
            'margemLucro': 100.0,
            'taxaFalha': 10.0,
          }),
        });
        await DbHelper.insert('produto_filamentos', {
          'id': 'pf_desm_1',
          'produtoId': conjId,
          'filamentoId': filId,
          'pesoUtilizadoGramas': 120.0,
          'slotAms': 1,
        });
        await DbHelper.insert('produto_insumos', {
          'id': 'pi_desm_led',
          'produtoId': conjId,
          'insumoId': ledId,
          'quantidadeUtilizada': 1,
        });
        await DbHelper.insert('produto_insumos', {
          'id': 'pi_desm_emb',
          'produtoId': conjId,
          'insumoId': embId,
          'quantidadeUtilizada': 1,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      // Filtra Conjuntos e toca em Desmontar
      await tester.tap(find.byKey(const Key('chip_filtro_conjuntos')));
      await tester.pumpAndSettle();
      expect(find.text('PRESEPIO ILUMINADO + LED'), findsOneWidget);

      final btnDesmontar = find.byKey(const Key('btn_desmontar_produto_$conjId'));
      await tester.ensureVisible(btnDesmontar);
      await tester.tap(btnDesmontar);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dialog_desmontar_conjunto_$conjId')), findsOneWidget);
      final nomeCtrlField = tester.widget<TextFormField>(find.byKey(const Key('input_desmontar_nome_peca')));
      expect(nomeCtrlField.controller?.text, 'PRESEPIO ILUMINADO');

      // Marca para remover o conjunto ao zerar (faz scroll dentro do diálogo primeiro)
      final chkRemover = find.byKey(const Key('chk_desmontar_remover_conjunto'));
      await tester.ensureVisible(chkRemover);
      await tester.pumpAndSettle();
      await tester.tap(chkRemover);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_confirmar_desmontar_conjunto')));
      await _waitDialogClose(tester);

      // 1. LED voltou ao estoque (9 -> 10) sem alterar quantidadeComprada nem precoPacotePago
      final ledDepois = await tester.runAsync(() => DbHelper.getById('insumos', ledId));
      expect((ledDepois?['quantidadeAtual'] as num?)?.toInt(), 10);
      expect((ledDepois?['quantidadeComprada'] as num?)?.toInt(), 10);
      expect((ledDepois?['precoPacotePago'] as num?)?.toDouble(), closeTo(50.0, 0.01));

      // 2. Conjunto original foi removido
      final conjDepois = await tester.runAsync(() => DbHelper.getById('produtos', conjId));
      expect(conjDepois, isNull);

      // 3. Impressão 3D agora está na aba PEÇAS com estoque 1 e SEM o LED
      await tester.tap(find.byKey(const Key('chip_filtro_pecas')));
      await tester.pumpAndSettle();
      expect(find.text('PRESEPIO ILUMINADO'), findsOneWidget);

      final produtos = await tester.runAsync(() => DbHelper.getAll('produtos'));
      final novaPeca = produtos!.firstWhere((p) => p['nome'] == 'PRESEPIO ILUMINADO');
      expect((novaPeca['estoqueProntoUnidades'] as num?)?.toInt(), 1);
      final allProdIns = await tester.runAsync(() => DbHelper.getAll('produto_insumos'));
      // Apenas embalagem copiada; LED NÃO está vinculado à peça
      final insDaNovaPeca = allProdIns!.where((pi) => pi['produtoId'] == novaPeca['id']).toList();
      expect(insDaNovaPeca.any((pi) => pi['insumoId'] == ledId), isFalse);
      expect(insDaNovaPeca.any((pi) => pi['insumoId'] == embId), isTrue);

      // 4. LED aparece na aba INSUMOS com 10 un
      await tester.tap(find.byKey(const Key('chip_filtro_insumos')));
      await tester.pumpAndSettle();
      expect(find.text('LUZ LED REDONDA'), findsOneWidget);
      expect(find.text('Estoque: 10 un'), findsOneWidget);
    });

    testWidgets('Excluir conjunto montado com estoque > 0 oferece devolver acessório ao estoque e limpa vínculos', (tester) async {
      const ledId = 'ins_led_exc_1';
      const conjId = 'prod_presepio_exc_1';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('insumos', {
          'id': ledId,
          'nome': 'MINI VELA LED',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 20,
          'quantidadeAtual': 18,
          'precoPacotePago': 60.0,
        });
        await DbHelper.insert('produtos', {
          'id': conjId,
          'nome': 'PRESEPIO + VELA',
          'tempoImpressaoMinutos': 180,
          'estoqueProntoUnidades': 2,
          'precoVendaSugerido': 55.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 18.0}),
        });
        await DbHelper.insert('produto_insumos', {
          'id': 'pi_exc_1',
          'produtoId': conjId,
          'insumoId': ledId,
          'quantidadeUtilizada': 1,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      // Abre menu de ações e clica em Excluir do Catálogo
      await tester.tap(find.byKey(const Key('menu_acoes_produto_$conjId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir do Catálogo'));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byKey(const Key('dialog_excluir_produto_$conjId')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dialog_excluir_produto_$conjId')), findsOneWidget);
      expect(find.byKey(const Key('chk_excluir_devolver_insumos')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_confirmar_excluir_produto')));
      await _waitDialogClose(tester);

      // Deve ter devolvido +2 velas LED (18 -> 20) e apagado produto + vínculo produto_insumos
      final ledDepois = await tester.runAsync(() => DbHelper.getById('insumos', ledId));
      expect((ledDepois?['quantidadeAtual'] as num?)?.toInt(), 20);
      final prodDepois = await tester.runAsync(() => DbHelper.getById('produtos', conjId));
      expect(prodDepois, isNull);
      final prodIns = await tester.runAsync(() => DbHelper.getAll('produto_insumos'));
      expect(prodIns!.where((pi) => pi['produtoId'] == conjId), isEmpty);
    });

    test('Desmontar parcialmente soma em Peça existente e mantém saldo restante do Conjunto', () async {
      await DbHelper.limparTodosDados();
      const ledId = 'ins_led_parc';
      const pecaExistenteId = 'prod_peca_existente';
      const conjId = 'prod_conj_parc';

      await DbHelper.insert('insumos', {
        'id': ledId,
        'nome': 'LUZ LED REDONDA',
        'categoria': 'ACESSORIO',
        'quantidadeComprada': 20,
        'quantidadeAtual': 15,
        'precoPacotePago': 100.0,
      });
      await DbHelper.insert('produtos', {
        'id': pecaExistenteId,
        'nome': 'PRESEPIO ILUMINADO',
        'tempoImpressaoMinutos': 200,
        'estoqueProntoUnidades': 2,
        'precoVendaSugerido': 50.0,
        'quantidadePecasNaMesa': 1,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 15.0}),
      });
      await DbHelper.insert('produtos', {
        'id': conjId,
        'nome': 'PRESEPIO ILUMINADO + LED',
        'tempoImpressaoMinutos': 200,
        'estoqueProntoUnidades': 3,
        'precoVendaSugerido': 65.0,
        'quantidadePecasNaMesa': 1,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 20.0}),
      });
      await DbHelper.insert('produto_insumos', {
        'id': 'pi_parc_1',
        'produtoId': conjId,
        'insumoId': ledId,
        'quantidadeUtilizada': 1,
      });

      final conj = (await DbHelper.getById('produtos', conjId))!;
      final res = await BundleService.desmontarProdutoComAcessorio(
        produto: conj,
        quantidadeDesmontar: 2,
        destinoPecaExistenteId: pecaExistenteId,
      );

      expect(res.quantidadeDesmontada, 2);
      expect(res.criouNovaPeca, isFalse);
      expect(res.conjuntoRemovido, isFalse);
      expect(res.estoqueRestanteConjunto, 1);
      expect(res.insumosDevolvidos[ledId]?.quantidade, 2);

      final ledDepois = (await DbHelper.getById('insumos', ledId))!;
      final pecaDepois = (await DbHelper.getById('produtos', pecaExistenteId))!;
      final conjDepois = (await DbHelper.getById('produtos', conjId))!;
      expect((ledDepois['quantidadeAtual'] as num).toInt(), 17); // 15 + 2
      expect((pecaDepois['estoqueProntoUnidades'] as num).toInt(), 4); // 2 + 2
      expect((conjDepois['estoqueProntoUnidades'] as num).toInt(), 1); // 3 - 2
    });
  });

  group('Montar Conjunto com Peça 3D + Insumo Acessório', () {
    testWidgets('BundleBuilderScreen combina Peça + Insumo, calcula estoque ao vivo e baixa ambos na venda/pedido', (tester) async {
      const pecaId = 'peca_presepio_kit';
      const ledId = 'ins_led_kit';

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('produtos', {
          'id': pecaId,
          'nome': 'Presépio 3D',
          'tempoImpressaoMinutos': 180,
          'estoqueProntoUnidades': 4,
          'precoVendaSugerido': 50.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 18.0}),
        });
        await DbHelper.insert('insumos', {
          'id': ledId,
          'nome': 'Base LED USB',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 3,
          'precoPacotePago': 100.0, // custo R$ 10,00
          'precoVendaAvulso': 20.0,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const BundleBuilderScreen(),
      ));
      await _pumpUntilLoaded(tester);

      await tester.enterText(find.byKey(const Key('input_kit_nome')), 'Conjunto Presépio + Base LED');
      await tester.ensureVisible(find.byKey(const Key('btn_kit_add_$pecaId')));
      await tester.tap(find.byKey(const Key('btn_kit_add_$pecaId')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('btn_kit_add_insumo_$ledId')));
      await tester.tap(find.byKey(const Key('btn_kit_add_insumo_$ledId')));
      await tester.pumpAndSettle();

      // Soma = 50 + 20 = R$ 70,00 | Estoque montável = min(4, 3) = 3 kit(s)
      expect(find.textContaining('70,00'), findsWidgets);
      expect(find.text('3 kit(s)'), findsOneWidget);

      final saveBtn = find.byKey(const Key('btn_salvar_conjunto'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        final prods = await tester.runAsync(() => DbHelper.getAll('produtos'));
        if (prods != null && prods.any((p) => p['nome'] == 'Conjunto Presépio + Base LED')) break;
      }

      final allProds = (await tester.runAsync(() => DbHelper.getAll('produtos')))!;
      final allIns = (await tester.runAsync(() => DbHelper.getAll('insumos')))!;
      final kit = allProds.firstWhere((p) => p['nome'] == 'Conjunto Presépio + Base LED');

      // Estoque ao vivo considera ambos (peça 4, led 3 -> 3)
      expect(OrderWorkflowService.getAvailableStock(kit, allProds, allInsumos: allIns), 3);

      // Receita de produção inclui o insumo LED do kit
      final recipe = await tester.runAsync(() => OrderWorkflowService.buildRecipeForCatalogProduct(kit, quantidade: 2));
      expect(recipe!.insumos.length, 1);
      expect(recipe.insumos.first['insumoId'], ledId);
      expect(recipe.insumos.first['quantidade'], 2);

      // Dar baixa (venda de 1 kit) -> peça 4->3, LED 3->2
      await tester.runAsync(() => BundleService.registrarVendaConjunto(
            kitProduto: kit,
            quantidadeKits: 1,
            valorUnitarioKit: 70.0,
          ));
      final pecaAposVenda = await tester.runAsync(() => DbHelper.getById('produtos', pecaId));
      final ledAposVenda = await tester.runAsync(() => DbHelper.getById('insumos', ledId));
      expect((pecaAposVenda?['estoqueProntoUnidades'] as num?)?.toInt(), 3);
      expect((ledAposVenda?['quantidadeAtual'] as num?)?.toInt(), 2);

      // Atender pedido do estoque (1 kit) e cancelar devolvendo ao estoque
      final created = await tester.runAsync(() => OrderWorkflowService.createQuoteFromCatalogProduct(
            produto: kit,
            valorTotal: 70.0,
            validadeDias: 15,
            observacoes: 'Item: Conjunto Presépio + Base LED',
          ));
      final venda = (await tester.runAsync(() => DbHelper.getById('vendas', created!.vendaId)))!;
      final fulfillRes = await tester.runAsync(() => OrderWorkflowService.fulfillApprovedQuoteFromStock(venda));
      expect(fulfillRes!.ok, isTrue);

      expect(((await tester.runAsync(() => DbHelper.getById('produtos', pecaId)))?['estoqueProntoUnidades'] as num?)?.toInt(), 2);
      expect(((await tester.runAsync(() => DbHelper.getById('insumos', ledId)))?['quantidadeAtual'] as num?)?.toInt(), 1);

      final vendaAtendida = (await tester.runAsync(() => DbHelper.getById('vendas', created!.vendaId)))!;
      await tester.runAsync(() => OrderWorkflowService.cancelOrder(
            orcamento: vendaAtendida,
            enviarPecaParaEstoque: true,
          ));
      expect(((await tester.runAsync(() => DbHelper.getById('produtos', pecaId)))?['estoqueProntoUnidades'] as num?)?.toInt(), 3);
      expect(((await tester.runAsync(() => DbHelper.getById('insumos', ledId)))?['quantidadeAtual'] as num?)?.toInt(), 2);
      // Custo unitário do LED permanece intacto após devolução
      final ledFinal = (await tester.runAsync(() => DbHelper.getById('insumos', ledId)))!;
      expect(InsumoCatalogService.unitCost(ledFinal), closeTo(10.0, 0.01));
    });
  });
}
