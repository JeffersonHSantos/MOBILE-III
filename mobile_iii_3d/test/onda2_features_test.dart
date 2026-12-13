import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/finance/screens/finance_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/production/screens/production_queue_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
  for (int i = 0; i < 30; i++) {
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

  testWidgets('FinanceScreen renderiza gráficos mensais/categoria, filtra período e confirma exclusão', (tester) async {
    final now = DateTime.now();
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final m in await DbHelper.getAll('movimentacoes_caixa')) {
        await DbHelper.delete('movimentacoes_caixa', m['id']);
      }
      await DbHelper.insert('movimentacoes_caixa', {
        'id': 'mov_recente_1',
        'tipo': 'ENTRADA',
        'categoria': 'VENDA',
        'descricao': 'Venda Miniatura Recente',
        'valor': 250.0,
        'dataMovimentacao': now.toIso8601String(),
        'status': 'PAGO',
      });
      await DbHelper.insert('movimentacoes_caixa', {
        'id': 'mov_antiga_1',
        'tipo': 'SAIDA_ESTOQUE',
        'categoria': 'FILAMENTO',
        'descricao': 'Compra PLA Antiga',
        'valor': 120.0,
        'dataMovimentacao': now.subtract(const Duration(days: 60)).toIso8601String(),
        'status': 'PAGO',
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const FinanceScreen(),
    ));
    await _pumpUntilLoaded(tester);

    final verticalScroll = find.byType(Scrollable).first;

    expect(find.byKey(const Key('chart_fluxo_mensal')), findsOneWidget);
    final donut = find.byKey(const Key('chart_categorias_donut'));
    await tester.scrollUntilVisible(donut, 200, scrollable: verticalScroll);
    expect(donut, findsOneWidget);

    // Voltar ao topo para interagir com filtros de período
    final chip7d = find.byKey(const Key('chip_periodo_7D'));
    await tester.scrollUntilVisible(chip7d, -250, scrollable: verticalScroll);
    await tester.tap(chip7d);
    await tester.pumpAndSettle();

    final movRecente = find.text('Venda Miniatura Recente');
    await tester.scrollUntilVisible(movRecente, 200, scrollable: verticalScroll);
    expect(movRecente, findsOneWidget);
    expect(find.text('Compra PLA Antiga'), findsNothing);

    // Voltar para Tudo e excluir pelo menu kebab com confirmação
    final chipTudo = find.byKey(const Key('chip_periodo_TUDO'));
    await tester.scrollUntilVisible(chipTudo, -300, scrollable: verticalScroll);
    await tester.tap(chipTudo);
    await tester.pumpAndSettle();

    final menuKebab = find.byKey(const Key('menu_mov_mov_antiga_1'));
    await tester.scrollUntilVisible(menuKebab, 200, scrollable: verticalScroll);
    await tester.drag(verticalScroll, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(menuKebab);
    await tester.pumpAndSettle();

    final btnDel = find.byKey(const Key('btn_excluir_mov_mov_antiga_1'));
    expect(btnDel, findsOneWidget);
    await tester.tap(btnDel);
    await tester.pumpAndSettle();
    expect(find.text('Excluir Lançamento?'), findsOneWidget);

    await tester.tap(find.text('Excluir'));
    await _pumpUntilLoaded(tester);

    final movs = await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa'));
    expect(movs!.any((m) => m['id'] == 'mov_antiga_1'), isFalse);
    expect(movs.any((m) => m['id'] == 'mov_recente_1'), isTrue);
  });

  testWidgets('QuotesScreen permite buscar, editar valor/sinal, duplicar e compartilhar aprovados', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final v in await DbHelper.getAll('vendas')) {
        await DbHelper.delete('vendas', v['id']);
      }
      await DbHelper.insert('vendas', {
        'id': 'orc_edit_1',
        'codigoOrcamento': 'ORC-EDIT-1',
        'valorTotal': 200.0,
        'descontoAplicado': 0.0,
        'valorJaPago': 0.0,
        'statusOrcamento': 'PENDENTE',
        'statusProducao': 'ORCAMENTO',
        'statusPagamento': 'PENDENTE',
        'observacoes': 'Item: Capacete IronMan | Tempo: 300 min',
      });
      await DbHelper.insert('vendas', {
        'id': 'orc_aprov_2',
        'codigoOrcamento': 'ORC-APROV-2',
        'valorTotal': 150.0,
        'statusOrcamento': 'APROVADO',
        'statusProducao': 'ORCAMENTO',
        'statusPagamento': 'PENDENTE',
        'observacoes': 'Item: Vaso Nórdico | Tempo: 120 min',
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const QuotesScreen(),
    ));
    await _pumpUntilLoaded(tester);

    // 1. Busca filtra corretamente
    await tester.enterText(find.byKey(const Key('input_busca_orcamentos')), 'Inexistente');
    await tester.pumpAndSettle();
    expect(find.text('ORC-EDIT-1'), findsNothing);

    await tester.enterText(find.byKey(const Key('input_busca_orcamentos')), 'Capacete');
    await tester.pumpAndSettle();
    expect(find.text('ORC-EDIT-1'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('input_busca_orcamentos')), '');
    await tester.pumpAndSettle();

    // 2. Editar orçamento: alterar valor para 180 e sinal para 90 -> PARCIAL
    await tester.tap(find.byKey(const Key('btn_editar_orc_orc_edit_1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('input_edit_orc_valor')), '180,00');
    await tester.enterText(find.byKey(const Key('input_edit_orc_sinal')), '90,00');
    await tester.tap(find.byKey(const Key('btn_salvar_edicao_orcamento')));
    await _pumpUntilLoaded(tester);

    final orcAtualizado = await tester.runAsync(() => DbHelper.getById('vendas', 'orc_edit_1'));
    expect((orcAtualizado?['valorTotal'] as num?)?.toDouble(), closeTo(180.0, 0.01));
    expect((orcAtualizado?['valorJaPago'] as num?)?.toDouble(), closeTo(90.0, 0.01));
    expect(orcAtualizado?['statusPagamento'], 'PARCIAL');
    expect(find.textContaining('Sinal recebido:'), findsOneWidget);

    // 3. Duplicar orçamento
    await tester.tap(find.byKey(const Key('btn_duplicar_orc_orc_edit_1')));
    await _pumpUntilLoaded(tester);
    final todasVendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
    expect(todasVendas!.length, 3);

    // 4. Aba Aprovados também oferece botão Compartilhar
    await tester.tap(find.text('Aprovados'));
    await tester.pumpAndSettle();
    expect(find.text('ORC-APROV-2'), findsOneWidget);
    expect(find.text('Compartilhar'), findsWidgets);
  });

  testWidgets('ProductionQueueScreen filtra status, troca impressora e reenvia ordem após falha', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final p in await DbHelper.getAll('historico_producao')) {
        await DbHelper.delete('historico_producao', p['id']);
      }
      for (final i in await DbHelper.getAll('impressoras')) {
        await DbHelper.delete('impressoras', i['id']);
      }
      await DbHelper.insert('impressoras', {
        'id': 'imp_a',
        'nome': 'Bambu A1 Principal',
        'potenciaWatts': 160,
        'valorAquisicao': 3500.0,
        'vidaUtilHoras': 4000,
        'custoManutencaoHora': 1.5,
      });
      await DbHelper.insert('impressoras', {
        'id': 'imp_b',
        'nome': 'Bambu A1 Mini',
        'potenciaWatts': 110,
        'valorAquisicao': 2200.0,
        'vidaUtilHoras': 4000,
        'custoManutencaoHora': 1.0,
      });
      await DbHelper.insert('historico_producao', {
        'id': 'prod_ativa_1',
        'produtoId': 'prod_ref_1',
        'impressoraId': 'imp_a',
        'status': 'AGUARDANDO_IMPRESSAO',
        'custoTotalProducao': 80.0,
        'observacoes': 'Item: Suporte Headset',
      });
      await DbHelper.insert('historico_producao', {
        'id': 'prod_falha_1',
        'produtoId': 'prod_ref_2',
        'impressoraId': 'imp_a',
        'status': 'FALHA',
        'custoTotalProducao': 55.0,
        'observacoes': 'Item: Peça Falhou',
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const ProductionQueueScreen(),
    ));
    await _pumpUntilLoaded(tester);

    // Filtro inicial ATIVAS exibe apenas ativa
    expect(find.text('Item: Suporte Headset'), findsOneWidget);
    expect(find.text('Item: Peça Falhou'), findsNothing);

    // Trocar impressora para Bambu A1 Mini
    await tester.tap(find.byKey(const Key('btn_trocar_imp_prod_ativa_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bambu A1 Principal (160W)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bambu A1 Mini (110W)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirmar_troca_impressora')));
    await _pumpUntilLoaded(tester);

    final ordemAtualizada = await tester.runAsync(() => DbHelper.getById('historico_producao', 'prod_ativa_1'));
    expect(ordemAtualizada?['impressoraId'], 'imp_b');

    // Ir para filtro Falhas/Cancel. e clicar em Reenviar para Fila
    await tester.tap(find.byKey(const Key('chip_prod_FALHAS')));
    await tester.pumpAndSettle();
    expect(find.text('Item: Peça Falhou'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_reenviar_prod_prod_falha_1')));
    await _pumpUntilLoaded(tester);

    final todasOrdens = await tester.runAsync(() => DbHelper.getAll('historico_producao'));
    final ativas = todasOrdens!.where((o) => o['status'] == 'AGUARDANDO_IMPRESSAO').toList();
    expect(ativas.length, 2);
  });

  testWidgets('PricingCalculatorScreen exibe Simulador de Desconto e Comparador Multi-Canal', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      final canais = await DbHelper.getAll('canais_venda');
      if (canais.length < 2) {
        await DbHelper.insert('canais_venda', {
          'id': 'canal_direto_test',
          'nome': 'Venda Direta',
          'comissaoPercentual': 0.0,
          'taxaFixaPorVenda': 0.0,
          'taxaAntecipacaoPercentual': 0.0,
        });
        await DbHelper.insert('canais_venda', {
          'id': 'canal_shopee_test',
          'nome': 'Shopee Teste',
          'comissaoPercentual': 20.0,
          'taxaFixaPorVenda': 4.0,
          'taxaAntecipacaoPercentual': 0.0,
        });
      }
    });

    PricingDraftState.reset();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const PricingCalculatorScreen(),
    ));
    await _pumpUntilLoaded(tester);

    final simCard = find.byKey(const Key('card_simulador_desconto'));
    await tester.ensureVisible(simCard);
    expect(simCard, findsOneWidget);

    // Selecionar -10% no simulador de desconto
    final chip10 = find.byKey(const Key('chip_desconto_10'));
    await tester.ensureVisible(chip10);
    await tester.tap(chip10);
    await tester.pumpAndSettle();
    expect(find.text('Preço c/ desconto'), findsOneWidget);
    expect(find.byKey(const Key('btn_aplicar_desconto_orcamento')), findsOneWidget);

    // Comparador multi-canal aparece e permite trocar de canal com 1 toque
    final compCard = find.byKey(const Key('card_comparador_canais'));
    await tester.ensureVisible(compCard);
    expect(compCard, findsOneWidget);

    final canais = await tester.runAsync(() => DbHelper.getAll('canais_venda'));
    final outroCanal = canais!.firstWhere(
      (c) => c['id']?.toString() != PricingDraftState.canalVendaSelecionadoId,
      orElse: () => canais.last,
    );
    final rowCanal = find.byKey(Key('row_comparador_canal_${outroCanal['id']}'));
    await tester.ensureVisible(rowCanal);
    await tester.tap(rowCanal);
    await tester.pumpAndSettle();

    expect(PricingDraftState.canalVendaSelecionadoId, outroCanal['id']?.toString());
    PricingDraftState.reset();
  });
}
