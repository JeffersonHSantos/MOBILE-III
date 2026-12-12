import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/production/screens/production_queue_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/order_workflow_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 220)));
  for (int i = 0; i < 40; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        find.byType(AlertDialog).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<void> _waitUntilFound(WidgetTester tester, Finder finder) async {
  for (int i = 0; i < 60; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (finder.evaluate().isNotEmpty) break;
  }
  await tester.pumpAndSettle();
}

Future<void> _waitUntilGone(WidgetTester tester, Finder finder) async {
  for (int i = 0; i < 60; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (finder.evaluate().isEmpty && find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await DbHelper.limparTodosDados();
  });

  group('Ciclo completo: Catálogo sem estoque, Produção sem pagamento automático e Cancelar -> Estoque', () {
    testWidgets(
      '1. Produto do catálogo sem estoque (0 un) aprovado via link permite mandar p/ produção com receita, conclui sem pagar automático e confirma pagamento em 2x',
      (tester) async {
        const filId = 'fil_pla_preto_wf';
        const insId = 'ins_ima_wf';
        const prodId = 'prod_cat_zero_wf';
        const impId = 'imp_bambu_wf';

        late String vendaId;
        await tester.runAsync(() async {
          await DbHelper.insert('impressoras', {
            'id': impId,
            'nome': 'Bambu Lab A1',
            'potenciaWatts': 160,
            'valorAquisicao': 3200.0,
            'vidaUtilHoras': 4000,
            'custoManutencaoHora': 1.2,
          });
          await DbHelper.insert('filamentos', {
            'id': filId,
            'marca': 'Elegoo',
            'material': 'PLA',
            'corNome': 'Preto',
            'pesoInicialGramas': 1000.0,
            'pesoAtualGramas': 1000.0,
            'precoPago': 110.0,
          });
          await DbHelper.insert('insumos', {
            'id': insId,
            'nome': 'Imã 6x2',
            'categoria': 'ACESSORIO',
            'quantidadeComprada': 50,
            'quantidadeAtual': 50,
            'precoPacotePago': 25.0,
          });
          await DbHelper.insert('produtos', {
            'id': prodId,
            'nome': 'Suporte Alexa Darth',
            'impressoraPadraoId': impId,
            'tempoImpressaoMinutos': 240,
            'tempoMaoDeObraMinutos': 10,
            'pesoPurgaSuporteGramas': 20.0,
            'quantidadeTrocasFilamento': 0,
            'estoqueProntoUnidades': 0,
            'precoVendaSugerido': 120.0,
            'quantidadePecasNaMesa': 2, // 2 na mesa -> 1 unidade usa metade da receita!
            'fichaTecnicaJson': jsonEncode({'resumoMateriais': 'Elegoo - Preto (PLA)'}),
          });
          await DbHelper.insert('produto_filamentos', {
            'id': 'pf_wf_1',
            'produtoId': prodId,
            'filamentoId': filId,
            'pesoUtilizadoGramas': 180.0, // +20g purga = 200g p/ 2 un -> 100g p/ 1 un
            'slotAms': 1,
          });
          await DbHelper.insert('produto_insumos', {
            'id': 'pi_wf_1',
            'produtoId': prodId,
            'insumoId': insId,
            'quantidadeUtilizada': 4, // 4 p/ 2 un -> 2 p/ 1 un
          });

          final prod = (await DbHelper.getById('produtos', prodId))!;
          final created = await OrderWorkflowService.createQuoteFromCatalogProduct(
            produto: prod,
            valorTotal: 120.0,
            validadeDias: 15,
            quantidadePecas: 1,
            observacoes: 'Item: Suporte Alexa Darth | Estoque: 0 un | Tempo: 120 min',
          );
          vendaId = created.vendaId;

          // Cliente aprova pelo link público!
          final ok = await CloudSyncService.applyClientDecisionLocally(
            vendaId: vendaId,
            newStatus: 'APROVADO',
            clientName: 'Rafael',
            note: 'Pode fazer!',
          );
          expect(ok, isTrue);
        });

        // Verifica receita salva na venda
        final vendaPosAprov = await tester.runAsync(() => DbHelper.getById('vendas', vendaId));
        expect(vendaPosAprov?['produtoId'], prodId);
        expect(vendaPosAprov?['statusOrcamento'], 'APROVADO');
        expect(vendaPosAprov?['statusProducao'], 'ORCAMENTO');
        expect(vendaPosAprov?['statusPagamento'], 'PENDENTE');

        // 1) No Catálogo deve mostrar banner de pedido aprovado sem estoque
        await tester.pumpWidget(MaterialApp(
          theme: ThemeService.darkTheme,
          home: const ProductsScreen(),
        ));
        await _pumpUntilLoaded(tester);
        expect(find.byKey(const Key('banner_pedidos_catalogo_$prodId')), findsOneWidget);

        // 2) Em Orçamentos -> Aprovados deve mostrar selo "sem estoque", "Aguardando pagamento" e botões Cancelar + Mandar para Produção (sem Atender do Estoque!)
        await tester.pumpWidget(MaterialApp(
          theme: ThemeService.darkTheme,
          home: const QuotesScreen(initialTabIndex: 1),
        ));
        await _pumpUntilLoaded(tester);

        expect(find.byKey(Key('badge_estoque_orc_$vendaId')), findsOneWidget);
        expect(find.text('Aguardando pagamento'), findsOneWidget);
        expect(find.byKey(Key('btn_cancelar_orc_$vendaId')), findsOneWidget);
        expect(find.byKey(Key('btn_mandar_producao_$vendaId')), findsOneWidget);
        expect(find.byKey(Key('btn_atender_estoque_$vendaId')), findsNothing);
        expect(find.byKey(Key('btn_confirmar_pag_$vendaId')), findsOneWidget);

        // Envia para a Fila de Produção
        final btnProd = find.byKey(Key('btn_mandar_producao_$vendaId'));
        await tester.ensureVisible(btnProd);
        await tester.pump();
        await tester.tap(btnProd);
        for (int i = 0; i < 40; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
          await tester.pump();
          if (find.byKey(Key('btn_mandar_producao_$vendaId')).evaluate().isEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty) {
            break;
          }
        }
        await _pumpUntilLoaded(tester);

        expect(find.text('Em Produção'), findsWidgets);
        final ordens = await tester.runAsync(() => DbHelper.getAll('historico_producao'));
        expect(ordens!.length, 1);
        expect(ordens.first['produtoId'], prodId);
        expect(ordens.first['impressoraId'], impId);

        // 3) Na Fila de Produção: inicia e conclui impressão -> baixa filamento/insumo, MAS NÃO paga nem lança caixa!
        await tester.pumpWidget(MaterialApp(
          theme: ThemeService.darkTheme,
          home: const ProductionQueueScreen(),
        ));
        await _pumpUntilLoaded(tester);

        expect(find.text('Aguardando pagamento'), findsOneWidget);
        await tester.tap(find.text('Iniciar Impressão'));
        await _waitUntilFound(tester, find.text('Confirmar Sucesso'));

        await tester.tap(find.text('Confirmar Sucesso'));
        await _waitUntilGone(tester, find.text('Confirmar Sucesso'));

        final filDepois = await tester.runAsync(() => DbHelper.getById('filamentos', filId));
        final insDepois = await tester.runAsync(() => DbHelper.getById('insumos', insId));
        final vendaDepoisProd = await tester.runAsync(() => DbHelper.getById('vendas', vendaId));
        final caixaAntesPag = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));

        expect((filDepois?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(900.0, 0.01));
        expect((insDepois?['quantidadeAtual'] as num?)?.toInt(), 48);
        expect(vendaDepoisProd?['statusProducao'], 'CONCLUIDO');
        expect(vendaDepoisProd?['statusPagamento'], 'PENDENTE');
        expect(caixaAntesPag, isEmpty);

        // 4) Em Orçamentos -> Aprovados: confirma primeiro um sinal de 50% (R$ 60), depois quita os R$ 60 restantes!
        await tester.pumpWidget(MaterialApp(
          key: const ValueKey('quotes_pag_stage'),
          theme: ThemeService.darkTheme,
          home: const QuotesScreen(initialTabIndex: 1),
        ));
        await _pumpUntilLoaded(tester);

        await tester.ensureVisible(find.byKey(Key('btn_confirmar_pag_$vendaId')));
        await tester.tap(find.byKey(Key('btn_confirmar_pag_$vendaId')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dialog_confirmar_pagamento')), findsOneWidget);
        await tester.tap(find.byKey(const Key('chip_pag_50_pct')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn_salvar_confirmacao_pagamento')));
        await _waitUntilGone(tester, find.byKey(const Key('dialog_confirmar_pagamento')));
        await _pumpUntilLoaded(tester);

        final vendaParcial = await tester.runAsync(() => DbHelper.getById('vendas', vendaId));
        final caixaParcial = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
        expect(vendaParcial?['statusPagamento'], 'PARCIAL');
        expect((vendaParcial?['valorJaPago'] as num?)?.toDouble(), closeTo(60.0, 0.01));
        expect(caixaParcial!.length, 1);
        expect((caixaParcial.first['valor'] as num?)?.toDouble(), closeTo(60.0, 0.01));

        // Limpa snackbar anterior e quita o restante (R$ 60)
        ScaffoldMessenger.of(tester.element(find.byType(QuotesScreen))).clearSnackBars();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(Key('btn_confirmar_pag_$vendaId')));
        await tester.tap(find.byKey(Key('btn_confirmar_pag_$vendaId')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('btn_salvar_confirmacao_pagamento')));
        await _waitUntilGone(tester, find.byKey(const Key('dialog_confirmar_pagamento')));
        await _pumpUntilLoaded(tester);

        final vendaQuitada = await tester.runAsync(() => DbHelper.getById('vendas', vendaId));
        final caixaFinal = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
        expect(vendaQuitada?['statusPagamento'], 'PAGO');
        expect((vendaQuitada?['valorJaPago'] as num?)?.toDouble(), closeTo(120.0, 0.01));
        expect(caixaFinal!.length, 2);
        final somaCaixa = caixaFinal.fold<double>(0.0, (s, m) => s + ((m['valor'] as num?)?.toDouble() ?? 0.0));
        expect(somaCaixa, closeTo(120.0, 0.01));
      },
    );

    testWidgets(
      '2. Cliente cancela pedido JÁ FABRICADO sem pagar -> peça vai para o Estoque Pronto do Catálogo (produto existente e produto avulso)',
      (tester) async {
        const prodId = 'prod_vaso_cancel_wf';
        const vendaCatId = 'venda_cat_fabricado_wf';

        await tester.runAsync(() async {
          await DbHelper.insert('produtos', {
            'id': prodId,
            'nome': 'Vaso Espiral Branco',
            'tempoImpressaoMinutos': 180,
            'estoqueProntoUnidades': 0,
            'precoVendaSugerido': 85.0,
            'quantidadePecasNaMesa': 1,
          });
          await DbHelper.insert('vendas', {
            'id': vendaCatId,
            'codigoOrcamento': 'ORC-FAB-01',
            'produtoId': prodId,
            'quantidadePecas': 2,
            'valorTotal': 170.0,
            'valorJaPago': 0.0,
            'statusOrcamento': 'APROVADO',
            'statusProducao': 'CONCLUIDO',
            'statusPagamento': 'PENDENTE',
            'observacoes': 'Item: Vaso Espiral Branco | Qtd: 2 un | Tempo: 360 min',
          });
          await DbHelper.insert('historico_producao', {
            'id': 'hp_fab_01',
            'vendaId': vendaCatId,
            'produtoId': prodId,
            'impressoraId': 'imp_1',
            'quantidadeProduzida': 2,
            'status': 'SUCESSO',
            'custoTotalProducao': 170.0,
            'observacoes': 'Item: Vaso Espiral Branco',
          });
        });

        await tester.pumpWidget(MaterialApp(
          theme: ThemeService.darkTheme,
          home: const QuotesScreen(initialTabIndex: 1),
        ));
        await _pumpUntilLoaded(tester);

        // Deve existir botão "Cancelar / Estocar" no pedido concluído
        final btnCanc = find.byKey(const Key('btn_cancelar_pos_prod_$vendaCatId'));
        expect(btnCanc, findsOneWidget);
        await tester.ensureVisible(btnCanc);
        await tester.tap(btnCanc);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dialog_cancelar_pos_producao')), findsOneWidget);
        expect(find.byKey(const Key('chk_enviar_peca_estoque')), findsOneWidget);

        await tester.tap(find.byKey(const Key('btn_confirmar_cancelamento_pedido')));
        await _pumpUntilLoaded(tester);

        final prodDepois = await tester.runAsync(() => DbHelper.getById('produtos', prodId));
        final vendaDepois = await tester.runAsync(() => DbHelper.getById('vendas', vendaCatId));
        final hpDepois = await tester.runAsync(() => DbHelper.getById('historico_producao', 'hp_fab_01'));

        expect((prodDepois?['estoqueProntoUnidades'] as num?)?.toInt(), 2);
        expect(vendaDepois?['statusOrcamento'], 'CANCELADO');
        expect(vendaDepois?['statusProducao'], 'CANCELADO');
        // Produção real continua SUCESSO para contabilizar horas de manutenção da impressora!
        expect(hpDepois?['status'], 'SUCESSO');

        // Agora testa peça avulsa (sem produtoId prévio) + sinal já pago -> cria novo produto no Catálogo e estorna caixa!
        const vendaAvulsaId = 'venda_avulsa_fab_wf';
        await tester.runAsync(() async {
          await DbHelper.insert('vendas', {
            'id': vendaAvulsaId,
            'codigoOrcamento': 'ORC-AVU-02',
            'quantidadePecas': 1,
            'valorTotal': 90.0,
            'valorJaPago': 0.0,
            'statusOrcamento': 'APROVADO',
            'statusProducao': 'CONCLUIDO',
            'statusPagamento': 'PENDENTE',
            'observacoes': 'Item: Miniatura Dragão Custom | Tempo: 150 min | Filamentos: PLA Vermelho 60g',
            'filamentosJson': jsonEncode([
              {'filamentoId': 'fil_x', 'nome': 'PLA Vermelho', 'pesoGramas': 60.0},
            ]),
          });
          await OrderWorkflowService.registerPayment(
            vendaId: vendaAvulsaId,
            valorRecebidoAgora: 45.0,
            formaPagamentoNome: 'Pix',
          );
          final vendaAtual = (await DbHelper.getById('vendas', vendaAvulsaId))!;
          final res = await OrderWorkflowService.cancelOrder(
            orcamento: vendaAtual,
            enviarPecaParaEstoque: true,
            nomeNovoProdutoCatalogo: 'Dragão Custom Pronta Entrega',
            estornarValorPago: true,
          );
          expect(res.estocou, isTrue);
          expect(res.estornouCaixa, isTrue);
          expect(res.valorEstornado, closeTo(45.0, 0.01));
        });

        final produtos = await tester.runAsync(() => DbHelper.getAll('produtos'));
        final novoProd = produtos!.firstWhere((p) => p['nome'] == 'Dragão Custom Pronta Entrega');
        expect((novoProd['estoqueProntoUnidades'] as num?)?.toInt(), 1);
        expect((novoProd['precoVendaSugerido'] as num?)?.toDouble(), closeTo(90.0, 0.01));

        final vendaAvulsaFinal = await tester.runAsync(() => DbHelper.getById('vendas', vendaAvulsaId));
        expect(vendaAvulsaFinal?['statusPagamento'], 'ESTORNADO');
        expect((vendaAvulsaFinal?['valorJaPago'] as num?)?.toDouble(), closeTo(0.0, 0.01));

        final caixaFinal = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
        expect(caixaFinal!.where((m) => m['referenciaId'] == vendaAvulsaId && m['tipo'] == 'ENTRADA'), isEmpty);
      },
    );

    test('3. Produto do catálogo COM estoque pronto: Atender do Estoque baixa prateleira sem pagar automático e cancelar devolve', () async {
      const prodId = 'prod_pronto_wf';
      await DbHelper.insert('produtos', {
        'id': prodId,
        'nome': 'Chaveiro Coração 3D',
        'tempoImpressaoMinutos': 40,
        'estoqueProntoUnidades': 5,
        'precoVendaSugerido': 25.0,
        'quantidadePecasNaMesa': 1,
      });

      final prod = (await DbHelper.getById('produtos', prodId))!;
      final created = await OrderWorkflowService.createQuoteFromCatalogProduct(
        produto: prod,
        valorTotal: 50.0,
        validadeDias: 15,
        quantidadePecas: 2,
        observacoes: 'Item: Chaveiro Coração 3D | Qtd: 2 un | Estoque: 5 un',
      );

      final venda = (await DbHelper.getById('vendas', created.vendaId))!;
      final resAtender = await OrderWorkflowService.fulfillApprovedQuoteFromStock(venda);
      expect(resAtender.ok, isTrue);

      final prodApos = await DbHelper.getById('produtos', prodId);
      final vendaApos = await DbHelper.getById('vendas', created.vendaId);
      final caixaApos = await DbHelper.getAll('movimentacoes_caixa');

      expect((prodApos?['estoqueProntoUnidades'] as num?)?.toInt(), 3);
      expect(vendaApos?['statusProducao'], 'ATENDIDO_ESTOQUE');
      expect(vendaApos?['statusPagamento'], 'PENDENTE');
      expect(caixaApos, isEmpty);

      // Cliente cancela depois da separação -> devolve as 2 unidades para o estoque (3 -> 5)!
      await OrderWorkflowService.cancelOrder(
        orcamento: vendaApos!,
        enviarPecaParaEstoque: true,
      );
      final prodDevolvido = await DbHelper.getById('produtos', prodId);
      expect((prodDevolvido?['estoqueProntoUnidades'] as num?)?.toInt(), 5);
    });
  });
}
