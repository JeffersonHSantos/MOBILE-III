import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/auth/screens/login_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/bundle_builder_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/services/bundle_service.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:mobile_iii_3d/services/public_quote_service.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:mobile_iii_3d/widgets/social_brand_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final Uint8List _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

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

  tearDownAll(() async {
    await DbHelper.database;
    for (final p in await DbHelper.getAll('produtos')) {
      await DbHelper.delete('produtos', p['id']);
    }
  });

  testWidgets('LoginScreen exibe botões sociais Google, Apple e GitHub com alto contraste no Modo Escuro', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const LoginScreen(),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('btn_social_google')), findsOneWidget);
    expect(find.byKey(const Key('btn_social_apple')), findsOneWidget);
    expect(find.byKey(const Key('btn_social_github')), findsOneWidget);

    final appleIcon = tester.widget<AppleBrandIcon>(find.byType(AppleBrandIcon));
    final githubIcon = tester.widget<GitHubBrandIcon>(find.byType(GitHubBrandIcon));
    expect(appleIcon.color, Colors.white);
    expect(githubIcon.color, Colors.white);
  });

  test('BundleService soma peças, aplica desconto comercial e bloqueia desconto abaixo do custo', () {
    const items = [
      BundleItemSelection(
        produtoId: 'p1',
        nome: 'Vaso Geométrico',
        quantidade: 2,
        precoUnitario: 50.0,
        custoUnitario: 20.0,
        tempoUnitarioMinutos: 90,
        estoqueProntoUnidades: 5,
      ),
      BundleItemSelection(
        produtoId: 'p2',
        nome: 'Base Decorativa',
        quantidade: 1,
        precoUnitario: 80.0,
        custoUnitario: 32.0,
        tempoUnitarioMinutos: 120,
        estoqueProntoUnidades: 3,
      ),
    ];

    // Soma = 2*50 + 80 = 180,00 | Custo mínimo = 2*20 + 32 = 72,00 | Máx desc = 108,00 (60%)
    final semDesconto = BundleService.calculate(items: items);
    expect(semDesconto.somaPrecosOriginais, closeTo(180.0, 0.01));
    expect(semDesconto.custoTotalMinimo, closeTo(72.0, 0.01));
    expect(semDesconto.descontoMaximoSeguroValor, closeTo(108.0, 0.01));
    expect(semDesconto.descontoMaximoSeguroPercentual, closeTo(60.0, 0.01));
    expect(semDesconto.bloqueadoPeloCusto, isFalse);
    expect(semDesconto.kitsMontaveisEmPrateleira, 2); // min(5~/2=2, 3~/1=3)
    expect(semDesconto.tempoTotalMinutos, 300);

    // Desconto seguro de 15% + final ,90 -> 180 * 0.85 = 153 -> 153.90
    final comDescontoSeguro = BundleService.calculate(
      items: items,
      descontoPercentualSolicitado: 15.0,
      roundingMode: CommercialRoundingMode.ending90,
    );
    expect(comDescontoSeguro.bloqueadoPeloCusto, isFalse);
    expect(comDescontoSeguro.precoFinalConjunto, closeTo(153.90, 0.01));
    expect(comDescontoSeguro.lucroLiquidoEstimado, greaterThan(80.0));

    // Tentativa de desconto abusivo (85% -> R$ 27,00) DEVE ser travada no custo R$ 72,00!
    final bloqueadoPct = BundleService.calculate(
      items: items,
      descontoPercentualSolicitado: 85.0,
    );
    expect(bloqueadoPct.bloqueadoPeloCusto, isTrue);
    expect(bloqueadoPct.precoFinalConjunto, closeTo(72.0, 0.01));
    expect(bloqueadoPct.lucroLiquidoEstimado, closeTo(0.0, 0.01));

    // Tentativa em R$ acima da margem também é travada no custo R$ 72,00!
    final bloqueadoReais = BundleService.calculate(
      items: items,
      descontoValorSolicitado: 150.0,
    );
    expect(bloqueadoReais.bloqueadoPeloCusto, isTrue);
    expect(bloqueadoReais.precoFinalConjunto, closeTo(72.0, 0.01));
  });

  test('BundleService salva conjunto e dá baixa automática das peças no estoque ao vender', () async {
    await DbHelper.database;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final p1Id = 'comp_a_$stamp';
    final p2Id = 'comp_b_$stamp';

    await DbHelper.insert('produtos', {
      'id': p1Id,
      'nome': 'Vaso Mini',
      'precoVendaSugerido': 40.0,
      'tempoImpressaoMinutos': 60,
      'estoqueProntoUnidades': 6,
      'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 15.0}),
    });
    await DbHelper.insert('produtos', {
      'id': p2Id,
      'nome': 'Bandeja Oval',
      'precoVendaSugerido': 60.0,
      'tempoImpressaoMinutos': 90,
      'estoqueProntoUnidades': 4,
      'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 25.0}),
    });

    final selections = [
      BundleItemSelection(
        produtoId: p1Id,
        nome: 'Vaso Mini',
        quantidade: 2,
        precoUnitario: 40.0,
        custoUnitario: 15.0,
        tempoUnitarioMinutos: 60,
        estoqueProntoUnidades: 6,
      ),
      BundleItemSelection(
        produtoId: p2Id,
        nome: 'Bandeja Oval',
        quantidade: 1,
        precoUnitario: 60.0,
        custoUnitario: 25.0,
        tempoUnitarioMinutos: 90,
        estoqueProntoUnidades: 4,
      ),
    ];

    final calc = BundleService.calculate(items: selections, descontoPercentualSolicitado: 10.0);
    final savedKit = await BundleService.saveKitToCatalog(
      nome: 'Kit Decoração Sala',
      items: selections,
      calc: calc,
      thumbnailBytes: _validPng,
    );

    expect(BundleService.isKitProduct(savedKit), isTrue);
    expect(BundleService.extractPublicKitItems(savedKit).length, 2);

    // Vende 2 conjuntos -> deve descontar 4 de p1 (6 -> 2) e 2 de p2 (4 -> 2)
    await BundleService.registrarVendaConjunto(
      kitProduto: savedKit,
      quantidadeKits: 2,
      valorUnitarioKit: calc.precoFinalConjunto,
    );

    final p1Depois = await DbHelper.getById('produtos', p1Id);
    final p2Depois = await DbHelper.getById('produtos', p2Id);
    expect(p1Depois?['estoqueProntoUnidades'], 2);
    expect(p2Depois?['estoqueProntoUnidades'], 2);

    final movs = await DbHelper.getAll('movimentacoes_caixa');
    expect(movs.any((m) => m['referenciaId'] == savedKit['id']), isTrue);
  });

  test('QuoteExportService.buildPdfBytes gera PDF executivo válido para peça única e para Conjunto', () async {
    await CompanySettingsService.save(
      empresaNome: 'Studio Premium 3D',
      logoBytes: _validPng,
    );

    final singlePdf = await QuoteExportService.buildPdfBytes(
      QuoteExportData(
        projeto: 'Luminária Lua 3D',
        codigoOrcamento: 'ORC-7001',
        clienteNome: 'Fernanda',
        materiaisResumo: 'PLA Branco Perolado 180g',
        tempoMinutos: 420,
        valorFinal: 149.90,
        canalNome: 'Venda Direta',
        formaPagamento: 'Pix',
        alturaMm: 160.0,
        pesoGramas: 180.0,
        thumbnailBytes: _validPng,
      ),
    );
    expect(singlePdf.length, greaterThan(500));
    expect(utf8.decode(singlePdf.sublist(0, 5)), '%PDF-');

    final kitPdf = await QuoteExportService.buildPdfBytes(
      QuoteExportData(
        projeto: 'Kit Presépio Completo',
        codigoOrcamento: 'ORC-7002',
        materiaisResumo: 'Conjunto: 2x Anjo + 1x Estrela',
        tempoMinutos: 600,
        valorFinal: 199.90,
        valorOriginalSemDesconto: 240.00,
        kitItems: const [
          PublicQuoteKitItem(nome: 'Anjo 3D', quantidade: 2, precoUnitario: 90.0),
          PublicQuoteKitItem(nome: 'Estrela Guia', quantidade: 1, precoUnitario: 60.0),
        ],
        canalNome: 'Venda Direta',
        formaPagamento: 'Pix',
        thumbnailBytes: _validPng,
      ),
    );
    expect(kitPdf.length, greaterThan(500));
    expect(utf8.decode(kitPdf.sublist(0, 5)), '%PDF-');
  });

  testWidgets('ProductsScreen abre BundleBuilderScreen, ativa trava de custo e salva Conjunto no catálogo', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final p1Id = 'ui_kit_p1_$stamp';
    final p2Id = 'ui_kit_p2_$stamp';

    await tester.runAsync(() async {
      await DbHelper.database;
      for (final p in await DbHelper.getAll('produtos')) {
        await DbHelper.delete('produtos', p['id']);
      }
      await DbHelper.insert('produtos', {
        'id': p1Id,
        'nome': 'Vaso Espiral',
        'precoVendaSugerido': 60.0,
        'tempoImpressaoMinutos': 120,
        'estoqueProntoUnidades': 4,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 25.0}),
      });
      await DbHelper.insert('produtos', {
        'id': p2Id,
        'nome': 'Suporte Madeira 3D',
        'precoVendaSugerido': 40.0,
        'tempoImpressaoMinutos': 60,
        'estoqueProntoUnidades': 3,
        'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 15.0}),
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const ProductsScreen(),
    ));
    await _pumpUntilLoaded(tester);

    await tester.tap(find.byKey(const Key('btn_montar_conjunto')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _pumpUntilLoaded(tester);

    expect(find.byType(BundleBuilderScreen), findsOneWidget);
    await tester.enterText(find.byKey(const Key('input_kit_nome')), 'Conjunto Vaso + Suporte');

    // Seleciona 1 de cada (Soma = R$ 100,00 | Custo mínimo = R$ 40,00)
    await tester.ensureVisible(find.byKey(Key('btn_kit_add_$p1Id')));
    await tester.tap(find.byKey(Key('btn_kit_add_$p1Id')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(Key('btn_kit_add_$p2Id')));
    await tester.tap(find.byKey(Key('btn_kit_add_$p2Id')));
    await tester.pumpAndSettle();

    // Tenta aplicar 90% de desconto -> trava de custo deve disparar e manter R$ 40,00!
    final descField = find.byKey(const Key('input_kit_desconto'));
    await tester.ensureVisible(descField);
    await tester.enterText(descField, '90');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('banner_trava_custo_kit')), findsOneWidget);
    expect(find.textContaining('40,00'), findsWidgets);

    // Salva o conjunto no catálogo
    final saveBtn = find.byKey(const Key('btn_salvar_conjunto'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    for (int i = 0; i < 35; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.byKey(const Key('chip_filtro_conjuntos')).evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();

    // Filtra por Conjuntos no Catálogo e verifica o card salvo
    await tester.tap(find.byKey(const Key('chip_filtro_conjuntos')));
    await tester.pumpAndSettle();

    expect(find.text('Conjunto Vaso + Suporte'), findsOneWidget);
    expect(find.text('CONJUNTO / KIT'), findsOneWidget);
  });

  testWidgets('Botão Link direto na Precificação salva orçamento automaticamente em Pendentes', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.runAsync(() async {
      await DbHelper.database;
      for (final v in await DbHelper.getAll('vendas')) {
        await DbHelper.delete('vendas', v['id']);
      }
    });

    PricingDraftState.reset();
    PricingDraftState.hasDraft = true;
    PricingDraftState.nomeItem = 'Dragão Articulado Link Direto';

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const PricingCalculatorScreen(),
    ));
    await _pumpUntilLoaded(tester);

    final linkBtn = find.byKey(const Key('btn_pricing_share_link'));
    expect(linkBtn, findsOneWidget);
    await tester.ensureVisible(linkBtn);
    await tester.tap(linkBtn);
    for (int i = 0; i < 20; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('Copiar & Fechar').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();

    final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
    expect(vendas, isNotNull);
    expect(
      vendas!.any((v) =>
          v['statusOrcamento'] == 'PENDENTE' &&
          (v['observacoes'] ?? '').toString().contains('Dragão Articulado Link Direto')),
      isTrue,
    );
  });
}
