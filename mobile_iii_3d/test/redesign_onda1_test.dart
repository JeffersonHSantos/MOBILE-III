import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/home/screens/home_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/public_quote_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/settings_screen.dart';
import 'package:mobile_iii_3d/main.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// PNG válido 1x1 pixel para testes de preview 3MF sem depender de arquivos externos.
final Uint8List _validPng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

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

  testWidgets('SettingsScreen integra Backup, Manual e Sobre o App dentro de Config.', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const SettingsScreen(),
    ));
    await _pumpUntilLoaded(tester);

    expect(find.byKey(const Key('btn_config_backup')), findsOneWidget);
    expect(find.byKey(const Key('btn_config_manual')), findsOneWidget);
    expect(find.byKey(const Key('btn_config_sobre')), findsOneWidget);

    // 1. Navegar para Backup
    await tester.tap(find.byKey(const Key('btn_config_backup')));
    await tester.pumpAndSettle();
    expect(find.text('Backup & Restauração (.JSON)'), findsOneWidget);
    Navigator.of(tester.element(find.text('Backup & Restauração (.JSON)'))).pop();
    await _pumpUntilLoaded(tester);

    // 2. Navegar para Manual
    await tester.tap(find.byKey(const Key('btn_config_manual')));
    await tester.pumpAndSettle();
    expect(find.text('Manual do Usuário'), findsOneWidget);
    Navigator.of(tester.element(find.text('Manual do Usuário'))).pop();
    await tester.pumpAndSettle();

    // 3. Navegar para Sobre o App
    await tester.tap(find.byKey(const Key('btn_config_sobre')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Documentação'), findsOneWidget);
    expect(find.text('README.md'), findsOneWidget);
  });

  testWidgets('Rota pública /orcamento?q=... abre proposta sem login e decodifica todos os dados', (tester) async {
    const data = QuoteExportData(
      projeto: 'Mini Jesus Decorativo',
      materiaisResumo: 'ELEGOO - BRANCO (PLA MATTE) 150.66g',
      tempoMinutos: 2311,
      valorFinal: 348.30,
      canalNome: 'Venda Direta',
      formaPagamento: 'Pix',
      validadeDias: 15,
      quantidadePecas: 27,
      valorUnitario: 12.90,
      alturaMm: 54.6,
    );
    final url = QuoteExportService.buildShareableLink(data);
    final uri = Uri.parse(url);
    final route = '${uri.path}?${uri.query}';

    await tester.pumpWidget(MyApp(initialRouteOverride: route));
    await tester.pumpAndSettle();

    expect(find.byType(PublicQuoteScreen), findsOneWidget);
    expect(find.text('Mini Jesus Decorativo'), findsOneWidget);
    expect(find.text('27 unidades'), findsOneWidget);
    expect(find.text('Altura 5,5 cm'), findsOneWidget);
    expect(find.textContaining('348,30'), findsWidgets);
    expect(find.byKey(const Key('btn_public_quote_aprovar_whatsapp')), findsOneWidget);
    expect(find.text('Bem-vindo de volta'), findsNothing);
  });

  testWidgets('PublicQuoteScreen trata payload inválido com mensagem amigável', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const PublicQuoteScreen(encodedPayload: 'payload-invalido-!!!'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Link de orçamento inválido ou expirado'), findsOneWidget);
    expect(find.text('Ir para o Sistema'), findsOneWidget);
  });

  testWidgets('FilamentsScreen filtra por material e exige confirmação antes de excluir carretel', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final f in await DbHelper.getAll('filamentos')) {
        await DbHelper.delete('filamentos', f['id']);
      }
      await DbHelper.insert('filamentos', {
        'id': 'fil_test_pla',
        'marca': 'Elegoo',
        'material': 'PLA Matte',
        'corNome': 'Branco Neve',
        'corHex': '#FFFFFF',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 850.0,
        'precoPago': 115.0,
      });
      await DbHelper.insert('filamentos', {
        'id': 'fil_test_petg',
        'marca': '3DLab',
        'material': 'PETG',
        'corNome': 'Azul Cobalto',
        'corHex': '#2563EB',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 900.0,
        'precoPago': 130.0,
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const FilamentsScreen(initialTabIndex: 0),
    ));
    await _pumpUntilLoaded(tester);

    expect(find.text('Branco Neve • PLA Matte'), findsOneWidget);
    expect(find.text('Azul Cobalto • PETG'), findsOneWidget);

    // Filtrar por PETG
    await tester.tap(find.byKey(const Key('chip_filtro_material_PETG')));
    await tester.pumpAndSettle();
    expect(find.text('Azul Cobalto • PETG'), findsOneWidget);
    expect(find.text('Branco Neve • PLA Matte'), findsNothing);

    // Voltar para Todos e testar confirmação de exclusão (Cancelar preserva)
    await tester.tap(find.byKey(const Key('chip_filtro_material_Todos')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_excluir_filamento_fil_test_petg')));
    await tester.pumpAndSettle();
    expect(find.text('Excluir Filamento?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    var fils = await tester.runAsync(() => DbHelper.getAll('filamentos'));
    expect(fils!.any((f) => f['id'] == 'fil_test_petg'), isTrue);

    // Confirmar exclusão remove do banco
    await tester.tap(find.byKey(const Key('btn_excluir_filamento_fil_test_petg')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await _pumpUntilLoaded(tester);

    fils = await tester.runAsync(() => DbHelper.getAll('filamentos'));
    expect(fils!.any((f) => f['id'] == 'fil_test_petg'), isFalse);
  });

  testWidgets('Preview 3MF aparece na Precificação e no Catálogo, e excluir produto exige confirmação', (tester) async {
    await tester.runAsync(() async {
      await DbHelper.database;
      for (final p in await DbHelper.getAll('produtos')) {
        await DbHelper.delete('produtos', p['id']);
      }
      await DbHelper.insert('produtos', {
        'id': 'prod_thumb_test',
        'nome': 'Vaso 3MF com Preview',
        'tempoImpressaoMinutos': 120,
        'tempoMaoDeObraMinutos': 10,
        'pesoPurgaSuporteGramas': 0.0,
        'quantidadeTrocasFilamento': 0,
        'estoqueProntoUnidades': 2,
        'precoVendaSugerido': 49.90,
        'codigoBarrasProduto': '7893D9999',
        'arquivoFatiadoNome': 'vaso.3mf',
        'quantidadePecasNaMesa': 1,
        'fichaTecnicaJson': jsonEncode({
          'thumbnailBase64': base64Encode(_validPng1x1),
          'resumoMateriais': 'PLA Preto 80g',
        }),
      });
    });

    // 1. Thumbnail no PricingCalculatorScreen em Modo Escuro
    PricingDraftState.reset();
    PricingDraftState.hasDraft = true;
    PricingDraftState.arquivoImportadoNome = 'vaso.3mf';
    PricingDraftState.thumbnailBytes = _validPng1x1;

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const PricingCalculatorScreen(),
    ));
    await _pumpUntilLoaded(tester);
    expect(find.byKey(const Key('preview_3mf_thumbnail')), findsOneWidget);
    PricingDraftState.reset();

    // 2. Thumbnail no ProductsScreen + confirmação de exclusão
    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const ProductsScreen(),
    ));
    await _pumpUntilLoaded(tester);

    expect(find.byKey(const Key('thumb_produto_prod_thumb_test')), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu_acoes_produto_prod_thumb_test')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir do Catálogo'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir Produto do Catálogo?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    var prods = await tester.runAsync(() => DbHelper.getAll('produtos'));
    expect(prods!.any((p) => p['id'] == 'prod_thumb_test'), isTrue);

    await tester.tap(find.byKey(const Key('menu_acoes_produto_prod_thumb_test')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir do Catálogo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await _pumpUntilLoaded(tester);

    prods = await tester.runAsync(() => DbHelper.getAll('produtos'));
    expect(prods!.any((p) => p['id'] == 'prod_thumb_test'), isFalse);
  });

  testWidgets('HomeScreen exibe Payback das Impressoras e não exibe Backup/Manual/Sobre no menu lateral', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const HomeScreen(
        user: {
          'id': 'u1',
          'nome': 'Jefferson',
          'email': 'jeff@teste.com',
          'provider': 'google',
        },
      ),
    ));
    await _pumpUntilLoaded(tester);

    expect(find.text('Payback das Impressoras'), findsOneWidget);
    expect(find.text('Últimos Orçamentos'), findsOneWidget);
    // Backup, Manual e Sobre foram movidos para dentro de Config.
    expect(find.text('Sobre o App'), findsNothing);
  });
}
