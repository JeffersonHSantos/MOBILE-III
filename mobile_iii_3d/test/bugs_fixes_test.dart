import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/manual/screens/manual_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/production/screens/production_queue_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/settings_screen.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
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
}
