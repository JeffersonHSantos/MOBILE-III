import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/quotes/screens/public_quote_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/settings_screen.dart';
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

  tearDownAll(() async {
    await DbHelper.database;
    final configs = await DbHelper.getAll('configuracoes_gerais');
    if (configs.isNotEmpty) {
      await DbHelper.update(
        'configuracoes_gerais',
        {'validadeOrcamentoDias': 15},
        configs.first['id'].toString(),
      );
    }
  });

  testWidgets('SettingsScreen salva prazo de validade padrão dos orçamentos', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const SettingsScreen(),
    ));
    await _pumpUntilLoaded(tester);

    final validadeField = find.byKey(const Key('input_validade_orcamento_dias'));
    await tester.ensureVisible(validadeField);
    expect(validadeField, findsOneWidget);

    await tester.tap(find.text('7 dias'));
    await tester.pumpAndSettle();

    final saveBtn = find.text('Salvar Parâmetros Gerais');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
    await tester.pumpAndSettle();

    final savedDays = await tester.runAsync(() => DbHelper.getValidadeOrcamentoPadraoDias());
    expect(savedDays, 7);
  });

  test('DbHelper.encerrarOrcamentosVencidos encerra apenas PENDENTES vencidos', () async {
    await DbHelper.database;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final idVencido = 'orc_venc_$stamp';
    final idFuturo = 'orc_fut_$stamp';
    final idAprovAntigo = 'orc_aprov_$stamp';

    await DbHelper.insert('vendas', {
      'id': idVencido,
      'codigoOrcamento': 'ORC-VENC',
      'valorTotal': 99.90,
      'statusOrcamento': 'PENDENTE',
      'dataValidade': DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
    });
    await DbHelper.insert('vendas', {
      'id': idFuturo,
      'codigoOrcamento': 'ORC-FUT',
      'valorTotal': 120.00,
      'statusOrcamento': 'PENDENTE',
      'dataValidade': DateTime.now().add(const Duration(days: 5)).toIso8601String(),
    });
    await DbHelper.insert('vendas', {
      'id': idAprovAntigo,
      'codigoOrcamento': 'ORC-APR',
      'valorTotal': 150.00,
      'statusOrcamento': 'APROVADO',
      'dataValidade': DateTime.now().subtract(const Duration(days: 10)).toIso8601String(),
    });

    final encerrados = await DbHelper.encerrarOrcamentosVencidos();
    expect(encerrados.any((e) => e['id'] == idVencido), isTrue);

    expect((await DbHelper.getById('vendas', idVencido))?['statusOrcamento'], 'EXPIRADO');
    expect((await DbHelper.getById('vendas', idFuturo))?['statusOrcamento'], 'PENDENTE');
    expect((await DbHelper.getById('vendas', idAprovAntigo))?['statusOrcamento'], 'APROVADO');
  });

  testWidgets('PublicQuoteScreen vencida bloqueia aprovação/preço antigo e destaca contato e redes sociais', (tester) async {
    final expiredQuote = PublicQuoteData(
      id: 'QEXP9999',
      codigoOrcamento: 'ORC-EXPIRED',
      projeto: 'Suporte Controle PS5',
      materiaisResumo: 'PLA Preto 85g',
      tempoMinutos: 150,
      valorFinal: 79.90,
      formaPagamento: 'Pix',
      validadeDias: 7,
      createdAt: DateTime.now().subtract(const Duration(days: 10)),
      expiresAt: DateTime.now().subtract(const Duration(days: 3)),
      status: 'PENDENTE',
      empresaNome: 'Estúdio 3D Teste',
      empresaWhatsApp: '(11) 99999-1234',
      empresaRedes: const [
        {'key': 'instagram', 'label': 'Instagram', 'handle': '@estudio3dteste'},
        {'key': 'whatsapp', 'label': 'WhatsApp', 'handle': '(11) 99999-1234'},
      ],
    );

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: PublicQuoteScreen(initialData: expiredQuote),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('card_public_quote_expired')), findsOneWidget);
    expect(find.byKey(const Key('btn_public_quote_solicitar_atualizacao')), findsOneWidget);
    expect(find.text('Orçamento Encerrado'), findsOneWidget);
    expect(find.text('@estudio3dteste'), findsOneWidget);

    // Aprovar, Recusar, PDF e valor antigo NÃO podem aparecer quando vencido
    expect(find.byKey(const Key('btn_public_quote_aprovar')), findsNothing);
    expect(find.byKey(const Key('btn_public_quote_recusar')), findsNothing);
    expect(find.byKey(const Key('btn_public_quote_pdf')), findsNothing);
    expect(find.textContaining('79,90'), findsNothing);
  });

  testWidgets('QuotesScreen encerra pendente vencido automaticamente e permite renovar com 1 clique', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final vencId = 'orc_renew_$stamp';

    await tester.runAsync(() async {
      await DbHelper.database;
      for (final v in await DbHelper.getAll('vendas')) {
        await DbHelper.delete('vendas', v['id']);
      }
      await DbHelper.insert('vendas', {
        'id': vencId,
        'codigoOrcamento': 'ORC-VENC-UI',
        'valorTotal': 89.90,
        'statusOrcamento': 'PENDENTE',
        'statusProducao': 'ORCAMENTO',
        'statusPagamento': 'PENDENTE',
        'observacoes': 'Item: Porta Chaves 3D | Tempo: 90 min',
        'dataCriacao': DateTime.now().subtract(const Duration(days: 20)).toIso8601String(),
        'dataValidade': DateTime.now().subtract(const Duration(days: 5)).toIso8601String(),
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const QuotesScreen(),
    ));
    await _pumpUntilLoaded(tester);

    // Saiu de Pendentes automaticamente!
    expect(find.text('ORC-VENC-UI'), findsNothing);

    // Aparece na aba Recusados com selo ENCERRADO e botão Renovar
    await tester.tap(find.text('Recusados'));
    await tester.pumpAndSettle();
    expect(find.text('ORC-VENC-UI'), findsOneWidget);
    expect(find.text('ENCERRADO'), findsOneWidget);

    final btnRenovar = find.byKey(Key('btn_renovar_orc_$vencId'));
    expect(btnRenovar, findsOneWidget);
    await tester.tap(btnRenovar);
    await _pumpUntilLoaded(tester);

    // Voltou para PENDENTE com nova validade futura!
    final renewed = await tester.runAsync(() => DbHelper.getById('vendas', vencId));
    expect(renewed?['statusOrcamento'], 'PENDENTE');
    final newExp = DateTime.tryParse((renewed?['dataValidade'] ?? '').toString());
    expect(newExp != null && newExp.isAfter(DateTime.now()), isTrue);
  });
}
