import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/manual/screens/manual_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/production/screens/production_queue_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/settings_screen.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
import 'package:mobile_iii_3d/services/slicer_parser_service.dart';
import 'package:mobile_iii_3d/utils/number_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (int i = 0; i < 30; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        find.byType(AlertDialog).evaluate().isEmpty) {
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

  group('NumberParser (valores BR e padrão)', () {
    test('parseDouble converte vírgula, milhar e R\$ corretamente', () {
      expect(NumberParser.parseDouble('89,90', 100.0), 89.90);
      expect(NumberParser.parseDouble('120.50', 100.0), 120.50);
      expect(NumberParser.parseDouble('3.850,00', 2500.0), 3850.0);
      expect(NumberParser.parseDouble('R\$ 1.250,75', 0.0), 1250.75);
      expect(NumberParser.parseDouble('3,500.25', 0.0), 3500.25);
      expect(NumberParser.parseDouble('', 42.0), 42.0);
    });

    test('parseInt converte inteiros com milhar e espaços corretamente', () {
      expect(NumberParser.parseInt('4000', 3000), 4000);
      expect(NumberParser.parseInt('4.000', 3000), 4000);
      expect(NumberParser.parseInt(' 160 ', 150), 160);
      expect(NumberParser.parseInt('', 50), 50);
    });
  });

  testWidgets('Cadastro de filamento, insumo e impressora persiste valores com vírgula', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    // 1. Filamento
    await tester.pumpWidget(const MaterialApp(home: FilamentsScreen(initialTabIndex: 0)));
    await _pumpUntilLoaded(tester);

    await tester.tap(find.text('Novo Carretel'));
    await tester.pumpAndSettle();

    final filFields = find.byType(TextFormField);
    await tester.enterText(filFields.at(0), 'Marca Teste BR');
    await tester.enterText(filFields.at(3), '750');
    await tester.enterText(filFields.at(4), '89,90');
    await tester.tap(find.text('Salvar Carretel'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await _pumpUntilLoaded(tester);

    final fils = await tester.runAsync(() => DbHelper.getAll('filamentos'));
    final filSalvo = fils!.firstWhere((f) => f['marca'] == 'Marca Teste BR');
    expect((filSalvo['pesoInicialGramas'] as num).toDouble(), 750.0);
    expect((filSalvo['precoPago'] as num).toDouble(), 89.90);

    // 2. Insumo
    await tester.tap(find.text('Insumos'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Novo Insumo'));
    await tester.pumpAndSettle();

    final insFields = find.byType(TextFormField);
    await tester.enterText(insFields.at(0), 'Insumo Teste BR');
    await tester.enterText(insFields.at(1), '200');
    await tester.enterText(insFields.at(2), '47,50');
    await tester.tap(find.text('Salvar Insumo'));
    await _pumpUntilLoaded(tester);

    final ins = await tester.runAsync(() => DbHelper.getAll('insumos'));
    final insSalvo = ins!.firstWhere((i) => i['nome'] == 'Insumo Teste BR');
    expect((insSalvo['quantidadeComprada'] as num).toInt(), 200);
    expect((insSalvo['precoPacotePago'] as num).toDouble(), 47.50);

    // 3. Impressora
    await tester.tap(find.text('Impressoras 3D'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nova Impressora'));
    await tester.pumpAndSettle();

    final impFields = find.byType(TextFormField);
    await tester.enterText(impFields.at(0), 'Impressora Teste BR');
    await tester.enterText(impFields.at(1), '220');
    await tester.enterText(impFields.at(2), '3.750,50');
    await tester.enterText(impFields.at(3), '5.000');
    await tester.enterText(impFields.at(4), '1,35');
    await tester.tap(find.text('Salvar Impressora'));
    await _pumpUntilLoaded(tester);

    final imps = await tester.runAsync(() => DbHelper.getAll('impressoras'));
    final impSalva = imps!.firstWhere((i) => i['nome'] == 'Impressora Teste BR');
    expect((impSalva['potenciaWatts'] as num).toInt(), 220);
    expect((impSalva['valorAquisicao'] as num).toDouble(), 3750.50);
    expect((impSalva['vidaUtilHoras'] as num).toInt(), 5000);
    expect((impSalva['custoManutencaoHora'] as num).toDouble(), 1.35);
  });

  testWidgets('PricingCalculatorScreen persiste dados preenchidos ao trocar de aba', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);
    PricingDraftState.reset();

    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    final nomeField = find.widgetWithText(TextFormField, 'Novo Projeto 3D');
    expect(nomeField, findsOneWidget);
    await tester.enterText(nomeField, 'Dragão Articulado XL');
    await tester.pump();

    // Simula trocar de aba (desmonta PricingCalculatorScreen)
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Outra Aba'))));
    await tester.pumpAndSettle();

    // Volta para a aba de Precificação
    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    expect(find.text('Dragão Articulado XL'), findsOneWidget);
    PricingDraftState.reset();
  });

  testWidgets('QuotesScreen: compartilhar pendente, design Em Produção e cancelar aprovado', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final v in await DbHelper.getAll('vendas')) {
        await DbHelper.delete('vendas', v['id']);
      }
      for (final p in await DbHelper.getAll('historico_producao')) {
        await DbHelper.delete('historico_producao', p['id']);
      }
      await DbHelper.insert('vendas', {
        'id': 'orc_pend_1',
        'codigoOrcamento': 'ORC-PEND-1',
        'valorTotal': 125.0,
        'statusOrcamento': 'PENDENTE',
        'statusProducao': 'ORCAMENTO',
        'observacoes': 'Item: Suporte Controle | Tempo: 120 min | Filamentos: PLA Preto 50g',
      });
      await DbHelper.insert('vendas', {
        'id': 'orc_aprov_1',
        'codigoOrcamento': 'ORC-APROV-1',
        'valorTotal': 210.0,
        'statusOrcamento': 'APROVADO',
        'statusProducao': 'AGUARDANDO_IMPRESSAO',
        'observacoes': 'Item: Vaso Geométrico | Tempo: 180 min | Filamentos: PLA Branco 90g',
      });
      await DbHelper.insert('historico_producao', {
        'id': 'prod_aprov_1',
        'vendaId': 'orc_aprov_1',
        'produtoId': 'orc_aprov_1',
        'impressoraId': 'imp_1',
        'status': 'AGUARDANDO_IMPRESSAO',
        'custoTotalProducao': 210.0,
        'observacoes': 'Item: Vaso Geométrico',
      });
    });

    await tester.pumpWidget(const MaterialApp(home: QuotesScreen()));
    await _pumpUntilLoaded(tester);

    // Pendente deve ter botão Compartilhar que abre o bottom sheet
    expect(find.text('Compartilhar'), findsWidgets);
    await tester.tap(find.text('Compartilhar').first);
    await tester.pumpAndSettle();
    expect(find.text('Exportar Orçamento ao Cliente'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('.PDF'), findsOneWidget);
    expect(find.text('Link'), findsOneWidget);
    Navigator.of(tester.element(find.text('Exportar Orçamento ao Cliente'))).pop();
    await tester.pumpAndSettle();

    // Aba Aprovados: deve exibir somente 'Em Produção' (não 'AGUARDANDO_IMPRESSAO') e botão Cancelar
    await tester.tap(find.text('Aprovados'));
    await tester.pumpAndSettle();

    expect(find.text('Em Produção'), findsOneWidget);
    expect(find.textContaining('AGUARDANDO_IMPRESSAO'), findsNothing);
    expect(find.text('Cancelar'), findsWidgets);

    await tester.tap(find.text('Cancelar').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar Cancelamento'));
    await _pumpUntilLoaded(tester);

    final vendaAtualizada = await tester.runAsync(() => DbHelper.getById('vendas', 'orc_aprov_1'));
    final prodAtualizada = await tester.runAsync(() => DbHelper.getById('historico_producao', 'prod_aprov_1'));
    expect(vendaAtualizada?['statusOrcamento'], 'CANCELADO');
    expect(prodAtualizada?['status'], 'CANCELADO');
  });

  testWidgets('ProductionQueueScreen permite cancelar ordem e cancela venda vinculada', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final v in await DbHelper.getAll('vendas')) {
        await DbHelper.delete('vendas', v['id']);
      }
      for (final p in await DbHelper.getAll('historico_producao')) {
        await DbHelper.delete('historico_producao', p['id']);
      }
      await DbHelper.insert('vendas', {
        'id': 'orc_prod_cancel',
        'codigoOrcamento': 'ORC-PROD-CANC',
        'valorTotal': 95.0,
        'statusOrcamento': 'APROVADO',
        'statusProducao': 'AGUARDANDO_IMPRESSAO',
        'observacoes': 'Item: Miniatura',
      });
      await DbHelper.insert('historico_producao', {
        'id': 'prod_cancel_1',
        'vendaId': 'orc_prod_cancel',
        'produtoId': 'orc_prod_cancel',
        'impressoraId': 'imp_1',
        'status': 'AGUARDANDO_IMPRESSAO',
        'custoTotalProducao': 95.0,
        'observacoes': 'Item: Miniatura',
      });
    });

    await tester.pumpWidget(const MaterialApp(home: ProductionQueueScreen()));
    await _pumpUntilLoaded(tester);

    expect(find.text('Cancelar'), findsWidgets);
    await tester.tap(find.text('Cancelar').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar Cancelamento'));
    await _pumpUntilLoaded(tester);

    final prod = await tester.runAsync(() => DbHelper.getById('historico_producao', 'prod_cancel_1'));
    final venda = await tester.runAsync(() => DbHelper.getById('vendas', 'orc_prod_cancel'));
    expect(prod?['status'], 'CANCELADO');
    expect(venda?['statusOrcamento'], 'CANCELADO');
    expect(venda?['statusProducao'], 'CANCELADO');
  });

  testWidgets('Filamentos e Insumos permitem cadastrar código de barras EAN', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    await tester.pumpWidget(const MaterialApp(home: FilamentsScreen(initialTabIndex: 0)));
    await _pumpUntilLoaded(tester);

    await tester.tap(find.text('Novo Carretel'));
    await tester.pumpAndSettle();

    final filFields = find.byType(TextFormField);
    await tester.enterText(filFields.at(0), 'Filamento EAN');
    await tester.enterText(filFields.at(5), '789999000111');
    await tester.tap(find.text('Salvar Carretel'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await _pumpUntilLoaded(tester);

    final fils = await tester.runAsync(() => DbHelper.getAll('filamentos'));
    final filSalvo = fils!.firstWhere((f) => f['marca'] == 'Filamento EAN');
    expect(filSalvo['codigoBarrasEan'], '789999000111');

    await tester.tap(find.text('Insumos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo Insumo'));
    await tester.pumpAndSettle();

    final insFields = find.byType(TextFormField);
    await tester.enterText(insFields.at(0), 'Insumo EAN');
    await tester.enterText(insFields.at(3), '789999000222');
    await tester.tap(find.text('Salvar Insumo'));
    await _pumpUntilLoaded(tester);

    final ins = await tester.runAsync(() => DbHelper.getAll('insumos'));
    final insSalvo = ins!.firstWhere((i) => i['nome'] == 'Insumo EAN');
    expect(insSalvo['codigoBarrasEan'], '789999000222');
  });

  testWidgets('SettingsScreen: botão Restaurar de Fábrica limpa todas as tabelas operacionais', (tester) async {
    final backupAntes = await tester.runAsync(() async {
      await DbHelper.database;
      return DbHelper.exportarBancoJson();
    });

    try {
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await _pumpUntilLoaded(tester);

      final btnReset = find.text('Restaurar de Fábrica');
      await tester.ensureVisible(btnReset);
      await tester.tap(btnReset);
      await tester.pumpAndSettle();

      expect(find.text('Restaurar de Fábrica?'), findsOneWidget);
      await tester.tap(find.text('Limpar Tudo'));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await _pumpUntilLoaded(tester);

      final fils = await tester.runAsync(() => DbHelper.getAll('filamentos'));
      final ins = await tester.runAsync(() => DbHelper.getAll('insumos'));
      final imps = await tester.runAsync(() => DbHelper.getAll('impressoras'));
      final clis = await tester.runAsync(() => DbHelper.getAll('clientes'));
      final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
      final configs = await tester.runAsync(() => DbHelper.getAll('configuracoes_gerais'));

      expect(fils, isEmpty);
      expect(ins, isEmpty);
      expect(imps, isEmpty);
      expect(clis, isEmpty);
      expect(vendas, isEmpty);
      expect(configs, isNotEmpty);
    } finally {
      if (backupAntes != null) {
        await tester.runAsync(() => DbHelper.importarBancoJson(backupAntes));
      }
    }
  });

  testWidgets('SettingsScreen: salva Lucro Mínimo por Projeto e Redes Sociais no PDF', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await _pumpUntilLoaded(tester);

    // 1. Selecionar Instagram e preencher @
    final instaChip = find.text('Instagram');
    await tester.ensureVisible(instaChip);
    await tester.tap(instaChip);
    await tester.pumpAndSettle();

    final instaField = find.widgetWithText(TextFormField, 'Instagram');
    expect(instaField, findsOneWidget);
    await tester.enterText(instaField, '@meu_studio_3d');

    final saveEmpresaBtn = find.text('Salvar Empresa & Redes Sociais');
    await tester.ensureVisible(saveEmpresaBtn);
    await tester.tap(saveEmpresaBtn);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();

    final loadedCompany = await tester.runAsync(() => CompanySettingsService.load());
    expect(loadedCompany!.activeSocials.any((s) => s.key == 'instagram' && s.handle == '@meu_studio_3d'), isTrue);

    // 2. Preencher Lucro Mínimo por Projeto (15,00) e salvar
    final lucroMinField = find.widgetWithText(TextFormField, 'Lucro Mínimo por Projeto (R\$)');
    await tester.ensureVisible(lucroMinField);
    await tester.enterText(lucroMinField, '15,00');

    final saveParamsBtn = find.text('Salvar Parâmetros Gerais');
    await tester.ensureVisible(saveParamsBtn);
    await tester.tap(saveParamsBtn);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();

    final configs = await tester.runAsync(() => DbHelper.getAll('configuracoes_gerais'));
    expect((configs!.first['lucroMinimoProjeto'] as num).toDouble(), 15.0);
  });

  testWidgets('ManualScreen renderiza seções do guia e FAQ', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ManualScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Manual do Usuário'), findsOneWidget);
    expect(find.text('1. Configuração da Máquina'), findsOneWidget);
    expect(find.text('2. Calculando Projetos'), findsOneWidget);
    expect(find.text('Recursos Avançados'), findsOneWidget);
    expect(find.text('Perguntas Frequentes'), findsOneWidget);
  });

  testWidgets('PricingCalculatorScreen: lixeirinha limpa tudo e troca de impressora persiste', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final imp in await DbHelper.getAll('impressoras')) {
        await DbHelper.delete('impressoras', imp['id']);
      }
      await DbHelper.insert('impressoras', {
        'id': 'imp_padrao_test',
        'nome': 'Impressora Padrão Teste',
        'potenciaWatts': 150,
        'valorAquisicao': 2500.0,
        'vidaUtilHoras': 3000,
        'custoManutencaoHora': 0.80,
      });
      await DbHelper.insert('impressoras', {
        'id': 'imp_estoque_test',
        'nome': 'Bambu Lab A1 Estoque',
        'potenciaWatts': 160,
        'valorAquisicao': 3570.0,
        'vidaUtilHoras': 4000,
        'custoManutencaoHora': 1.70,
      });
    });

    PricingDraftState.reset();
    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    // 1. Preenche nome e troca para a impressora do estoque
    final nomeField = find.widgetWithText(TextFormField, 'Novo Projeto 3D');
    await tester.enterText(nomeField, 'Projeto GTA VI');
    await tester.pump();

    await tester.tap(find.text('Impressora Padrão Teste'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bambu Lab A1 Estoque').last);
    await tester.pumpAndSettle();

    expect(find.text('Bambu Lab A1 Estoque'), findsOneWidget);
    expect(PricingDraftState.impressoraSelecionadaId, 'imp_estoque_test');

    // 2. Troca de aba e volta: impressora selecionada deve permanecer
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Outra Aba'))));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    expect(find.text('Bambu Lab A1 Estoque'), findsOneWidget);
    expect(find.text('Projeto GTA VI'), findsOneWidget);

    // 3. Clica na lixeirinha ao lado de "1. Arquivo 3D & Projeto" e confirma
    final btnLimpar = find.byKey(const Key('btn_limpar_precificacao'));
    expect(btnLimpar, findsOneWidget);
    await tester.tap(btnLimpar);
    await tester.pumpAndSettle();

    expect(find.text('Limpar Precificação?'), findsOneWidget);
    await tester.tap(find.text('Limpar Tudo'));
    await tester.pumpAndSettle();

    expect(find.text('Novo Projeto 3D'), findsOneWidget);
    expect(find.text('Projeto GTA VI'), findsNothing);
    expect(PricingDraftState.hasDraft, isFalse);
    PricingDraftState.reset();
  });

  testWidgets('PricingCalculatorScreen preserva 2 casas nas gramas, permite digitar % de lucro/risco e aplica preço comercial ,90/,99', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final v in await DbHelper.getAll('vendas')) {
        await DbHelper.delete('vendas', v['id']);
      }
    });

    PricingDraftState.reset();
    PricingDraftState.hasDraft = true;
    PricingDraftState.nomeItem = 'Peça Precisão';
    PricingDraftState.tempoImpressao = '1:00';
    PricingDraftState.tempoMaoDeObra = '0';
    PricingDraftState.filamentosSlots = [
      FilamentCostItem(
        filamentoId: 'manual_precisao',
        nomeCor: 'PLA Branco',
        material: 'PLA',
        precoPorQuilo: 115.46,
        pesoGramas: 150.66,
        slotAms: 1,
        colorHex: '#FFFFFF',
      ),
    ];

    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    // 1. Editar o slot de 150.66g NÃO pode arredondar para 150.7
    final slotTile = find.text('150.66g');
    expect(slotTile, findsOneWidget);
    await tester.ensureVisible(slotTile);
    await tester.tap(slotTile);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, '150.66'), findsOneWidget);
    await tester.tap(find.text('Atualizar'));
    await tester.pumpAndSettle();

    expect(find.text('150.66g'), findsOneWidget);
    expect(PricingDraftState.filamentosSlots.first.pesoGramas, closeTo(150.66, 0.0001));

    // 2. Alterar Margem de Lucro para 125% e Taxa de Risco/Falha para 7,5% digitando direto no campo %
    final margemField = find.byKey(const Key('input_margem_lucro'));
    await tester.ensureVisible(margemField);
    await tester.enterText(margemField, '125');
    await tester.pump();
    expect(PricingDraftState.margemLucro, closeTo(125.0, 0.001));

    final falhaField = find.byKey(const Key('input_taxa_falha'));
    await tester.ensureVisible(falhaField);
    await tester.enterText(falhaField, '7,5');
    await tester.pump();
    expect(PricingDraftState.taxaFalha, closeTo(7.5, 0.001));

    // 3. Selecionar Preço Comercial (,90) e depois (,99) e confirmar que o valor salvo no orçamento segue o preço comercial
    final chip90 = find.byKey(const Key('chip_preco_90'));
    await tester.ensureVisible(chip90);
    await tester.tap(chip90);
    await tester.pumpAndSettle();
    expect(PricingDraftState.modoArredondamento, CommercialRoundingMode.ending90);

    final chip99 = find.byKey(const Key('chip_preco_99'));
    await tester.ensureVisible(chip99);
    await tester.tap(chip99);
    await tester.pumpAndSettle();
    expect(PricingDraftState.modoArredondamento, CommercialRoundingMode.ending99);

    final btnOrc = find.text('Salvar como Orçamento');
    await tester.ensureVisible(btnOrc);
    await tester.tap(btnOrc);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Confirmar Orçamento'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();

    final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
    expect(vendas, isNotEmpty);
    final valorSalvo = (vendas!.last['valorTotal'] as num).toDouble();
    final centavos = ((valorSalvo * 100).round()) % 100;
    expect(centavos, 99);

    PricingDraftState.reset();
  });

  testWidgets('PricingCalculatorScreen calcula preço unitário e da mesa ao informar Peças na Mesa', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);
    PricingDraftState.reset();

    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    final pecasField = find.byKey(const Key('input_pecas_na_mesa'));
    expect(pecasField, findsOneWidget);
    await tester.ensureVisible(pecasField);
    await tester.enterText(pecasField, '27');
    await tester.pumpAndSettle();

    expect(PricingDraftState.pecasNaMesa, '27');
    expect(find.text('PREÇO UNITÁRIO (1 DE 27 NA MESA)'), findsOneWidget);
    expect(find.textContaining('Mesa completa (27 un):'), findsOneWidget);
    expect(find.text('LUCRO / UN'), findsOneWidget);
    expect(find.text('CUSTO / UN'), findsOneWidget);

    PricingDraftState.reset();
  });

  testWidgets('Alerta de estoque insuficiente, tamanho no orçamento ao cliente e Catálogo com ficha técnica/reuso', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      await DbHelper.insert('filamentos', {
        'id': 'fil_saldo_baixo',
        'marca': 'ELEGOO',
        'material': 'PLA MATTE',
        'corNome': 'BRANCO',
        'corHex': '#FFFFFF',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 80.0,
        'precoPago': 115.46,
      });
    });

    // 1. Mensagem ao cliente inclui tamanho (altura) e NÃO expõe qualidade técnica interna
    final msgCliente = QuoteExportService.buildWhatsAppMessage(
      const QuoteExportData(
        projeto: 'MINI_JESUS',
        materiaisResumo: 'ELEGOO - BRANCO (PLA MATTE) 150.66g',
        tempoMinutos: 2311,
        valorFinal: 348.30,
        canalNome: 'Venda Direta / Pix',
        formaPagamento: 'Pix',
        quantidadePecas: 27,
        valorUnitario: 12.90,
        alturaMm: 54.60,
      ),
    );
    expect(msgCliente, contains('5,5 cm'));
    expect(msgCliente, contains('27 unidades'));
    expect(msgCliente, isNot(contains('gyroid')));
    expect(msgCliente, isNot(contains('0.16')));

    // 2. Precificação alerta quando o slot exige mais gramas (150.66g) do que há em estoque (80g)
    PricingDraftState.reset();
    PricingDraftState.hasDraft = true;
    PricingDraftState.nomeItem = 'MINI_JESUS';
    PricingDraftState.pecasNaMesa = '27';
    PricingDraftState.fichaTecnica = const SlicerTechnicalSheet(
      maxHeightMm: 54.60,
      nozzleDiameterMm: 0.4,
      layerHeightMm: 0.16,
      totalLayers: 340,
      infillDensity: '15%',
      infillPattern: 'gyroid',
      wallLoops: 3,
      hasSupport: true,
      hasBrim: true,
      printerModel: 'Bambu Lab A1',
      printProfileName: 'MINI_JESUS',
    );
    PricingDraftState.filamentosSlots = [
      FilamentCostItem(
        filamentoId: 'fil_saldo_baixo',
        nomeCor: 'ELEGOO - BRANCO',
        material: 'PLA MATTE',
        precoPorQuilo: 115.46,
        pesoGramas: 150.66,
        slotAms: 1,
        colorHex: '#FFFFFF',
      ),
    ];

    await tester.pumpWidget(const MaterialApp(home: PricingCalculatorScreen()));
    await _pumpUntilLoaded(tester);

    expect(find.byKey(const Key('banner_estoque_insuficiente')), findsOneWidget);
    expect(find.textContaining('Altura: 5,5 cm'), findsOneWidget);
    expect(find.textContaining('Infill 15% gyroid'), findsOneWidget);

    // 3. Catálogo exibe ficha técnica interna, permite reenviar orçamento e reabrir na precificação
    await tester.runAsync(() async {
      for (final p in await DbHelper.getAll('produtos')) {
        await DbHelper.delete('produtos', p['id']);
      }
      await DbHelper.insert('produtos', {
        'id': 'prod_ficha_test',
        'nome': 'MINI_JESUS Catálogo',
        'tempoImpressaoMinutos': 2311,
        'tempoMaoDeObraMinutos': 10,
        'pesoPurgaSuporteGramas': 0.0,
        'quantidadeTrocasFilamento': 0,
        'estoqueProntoUnidades': 27,
        'precoVendaSugerido': 12.90,
        'codigoBarrasProduto': '7893D55555',
        'arquivoFatiadoNome': 'HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27.gcode',
        'quantidadePecasNaMesa': 27,
        'fichaTecnicaJson': jsonEncode({
          'techSheet': PricingDraftState.fichaTecnica!.toMap(),
          'resumoMateriais': 'ELEGOO - BRANCO (PLA MATTE) 150.66g',
          'valorMesaTotal': 348.30,
          'filamentosSnapshot': [
            {
              'filamentoId': 'fil_saldo_baixo',
              'nomeCor': 'ELEGOO - BRANCO',
              'material': 'PLA MATTE',
              'precoPorQuilo': 115.46,
              'pesoGramas': 150.66,
              'slotAms': 1,
              'colorHex': '#FFFFFF',
            },
          ],
        }),
      });
    });

    await tester.pumpWidget(const MaterialApp(home: ProductsScreen()));
    await _pumpUntilLoaded(tester);

    expect(find.text('MINI_JESUS Catálogo'), findsOneWidget);
    expect(find.text('Altura 5,5 cm'), findsOneWidget);
    expect(find.text('Bico 0.4mm'), findsOneWidget);
    expect(find.text('Infill 15% gyroid'), findsOneWidget);

    // Botão Enviar Orçamento direto do Catálogo
    final btnEnviar = find.byKey(const Key('btn_enviar_orcamento_prod_ficha_test'));
    await tester.ensureVisible(btnEnviar);
    await tester.pumpAndSettle();
    await tester.tap(btnEnviar);
    await tester.pumpAndSettle();
    expect(find.text('Exportar Orçamento ao Cliente'), findsOneWidget);
    Navigator.of(tester.element(find.text('Exportar Orçamento ao Cliente'))).pop();
    await tester.pumpAndSettle();

    // Reabrir na Precificação pelo menu ⋮ carrega receita e ficha técnica de volta
    PricingDraftState.reset();
    final menuBtn = find.byKey(const Key('menu_acoes_produto_prod_ficha_test'));
    await tester.ensureVisible(menuBtn);
    await tester.pumpAndSettle();
    await tester.tap(menuBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reabrir na Precificação'));
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (PricingDraftState.nomeItem == 'MINI_JESUS Catálogo') break;
    }
    await _pumpUntilLoaded(tester);

    expect(PricingDraftState.nomeItem, 'MINI_JESUS Catálogo');
    expect(PricingDraftState.pecasNaMesa, '27');
    expect(PricingDraftState.fichaTecnica?.maxHeightMm, closeTo(54.60, 0.01));
    expect(PricingDraftState.filamentosSlots.first.pesoGramas, closeTo(150.66, 0.01));

    PricingDraftState.reset();
  });
}
