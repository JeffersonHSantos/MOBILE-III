import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/damages/screens/damages_screen.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/finance/screens/finance_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/bug_report_screen.dart';
import 'package:mobile_iii_3d/features/settings/screens/settings_screen.dart';
import 'package:mobile_iii_3d/services/bambu_history_import_service.dart';
import 'package:mobile_iii_3d/services/bundle_service.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/commercial_tools_service.dart';
import 'package:mobile_iii_3d/services/filament_catalog_pdf_service.dart';
import 'package:mobile_iii_3d/services/finance_analytics_service.dart';
import 'package:mobile_iii_3d/services/finance_report_service.dart';
import 'package:mobile_iii_3d/services/order_workflow_service.dart';
import 'package:mobile_iii_3d/services/pix_service.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:mobile_iii_3d/services/slicer_parser_service.dart';
import 'package:mobile_iii_3d/services/stock_purchase_finance_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:mobile_iii_3d/utils/number_parser.dart';
import 'package:mobile_iii_3d/utils/password_hasher.dart';
import 'package:mobile_iii_3d/widgets/barcode_scanner_modal.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final Uint8List _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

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
  await tester.pumpAndSettle();
}

Future<void> _openSaveToCatalogDialog(WidgetTester tester) async {
  final btnCatalogo = find.text('Salvar no Catálogo de Produtos');
  await tester.ensureVisible(btnCatalogo);
  await tester.tap(btnCatalogo);
  for (int i = 0; i < 25; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
    if (find.byKey(const Key('btn_confirmar_salvar_catalogo')).evaluate().isNotEmpty) break;
  }
  await tester.pumpAndSettle();
}

/// Extrai texto legível de streams FlateDecode de um PDF gerado pelo pacote `pdf`,
/// recombinando tokens `[(Palavra)]TJ` em texto contínuo.
String _extractPdfText(Uint8List pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  final buf = StringBuffer();
  final streamReg = RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream');
  final tokenReg = RegExp(r'\[\(([^)]*)\)\]TJ');
  for (final m in streamReg.allMatches(raw)) {
    final slice = m.group(1);
    if (slice == null || slice.isEmpty) continue;
    try {
      final decoded = ZLibDecoder().decodeBytes(latin1.encode(slice));
      final text = latin1.decode(decoded, allowInvalid: true);
      final words = tokenReg
          .allMatches(text)
          .map((tm) => (tm.group(1) ?? '').replaceAll(r'\(', '(').replaceAll(r'\)', ')'))
          .toList();
      if (words.isNotEmpty) {
        buf.writeln(words.join(' '));
      } else {
        buf.writeln(text);
      }
    } catch (_) {}
  }
  return buf.toString();
}

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await CloudSyncService.detachUser();
    PricingDraftState.reset();
  });

  // ===========================================================================
  // GRUPO 1: BAIXA DE FILAMENTOS E INSUMOS AO COLOCAR NO CATÁLOGO (1, LOTE E MUITOS)
  // ===========================================================================
  group('1. Regressão — Baixa de Filamentos no Catálogo (1 un, Lote, Muitos, Cascata e Limites)', () {
    testWidgets('Salvar 1 unidade desconta exatamente peso do slot + purga do carretel vinculado', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_1un',
          'marca': 'Bambu Lab',
          'material': 'PLA',
          'corNome': 'Preto',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 120.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Vaso Unitário';
      PricingDraftState.pecasNaMesa = '1';
      PricingDraftState.tempoImpressao = '2:00';
      PricingDraftState.pesoPurga = '15.5';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'fil_1un',
          nomeCor: 'Bambu Lab - Preto',
          material: 'PLA',
          precoPorQuilo: 120.0,
          pesoGramas: 84.5,
          slotAms: 1,
          colorHex: '#111827',
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      final fil = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_1un'));
      // 1000 - (84.5 + 15.5) = 900.0g
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(900.0, 0.01));
    });

    testWidgets('Salvar MUITOS itens (50 unidades de 1 peça/mesa = 50x peso) desconta proporcionalmente quando há saldo',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_bulk_ok',
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Cinza',
          'corHex': '#64748B',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Chaveiro Lote 50';
      PricingDraftState.pecasNaMesa = '1';
      PricingDraftState.tempoImpressao = '0:30';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'fil_bulk_ok',
          nomeCor: '3DLab - Cinza',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 12.5,
          slotAms: 1,
          colorHex: '#64748B',
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      // 50 unidades * 12.5g = 625g
      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '50');
      await tester.pumpAndSettle();
      expect(find.textContaining('-625.00g'), findsWidgets);

      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      final fil = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_bulk_ok'));
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(375.0, 0.01));
    });

    testWidgets(
        'Salvar MUITOS itens acima do 1º carretel (2500g vs 2x1000g) exibe alerta vermelho de déficit E cascateia para o 2º carretel igual',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_spool_1',
          'marca': 'Bambu Lab',
          'material': 'PLA',
          'corNome': 'Preto',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 120.0,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_spool_2',
          'marca': 'Bambu Lab',
          'material': 'PLA',
          'corNome': 'Preto',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 120.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Peça Pesada x50';
      PricingDraftState.pecasNaMesa = '1';
      PricingDraftState.tempoImpressao = '1:00';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'fil_spool_1',
          nomeCor: 'Bambu Lab - Preto',
          material: 'PLA',
          precoPorQuilo: 120.0,
          pesoGramas: 50.0,
          slotAms: 1,
          colorHex: '#111827',
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      // 50 unidades * 50g = 2500g (consome 1000g do spool_1 + 1000g do spool_2, e alerta 500g faltantes!)
      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '50');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chk_cascata_filamento_catalogo')), findsOneWidget);
      expect(find.byKey(const Key('banner_alerta_saldo_filamento_catalogo')), findsOneWidget);
      expect(find.textContaining('500.00g'), findsWidgets);

      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      final spool1 = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_spool_1'));
      final spool2 = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_spool_2'));
      // Ambos os carretéis idênticos foram baixados em cascata!
      expect((spool1?['pesoAtualGramas'] as num?)?.toDouble(), 0.0);
      expect((spool2?['pesoAtualGramas'] as num?)?.toDouble(), 0.0);
    });

    testWidgets(
        'Digitar quantidade com ponto de milhar ("1.000") ao salvar no Catálogo salva 1000 un e desconta filamento corretamente',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_milhar',
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Branco',
          'corHex': '#FFFFFF',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Botão Miniatura';
      PricingDraftState.pecasNaMesa = '10';
      PricingDraftState.tempoImpressao = '0:20';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'fil_milhar',
          nomeCor: '3DLab - Branco',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 5.0, // 0.5g por unidade -> 1000 un = 500g
          slotAms: 1,
          colorHex: '#FFFFFF',
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '1.000');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      final fil = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_milhar'));
      final prods = await tester.runAsync(() => DbHelper.getAll('produtos'));
      final prod = prods!.firstWhere((p) => p['nome'] == 'Botão Miniatura');
      expect((prod['estoqueProntoUnidades'] as num).toInt(), 1000);
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(500.0, 0.01));
    });

    testWidgets(
        'Salvar no Catálogo com 2 slots do MESMO carretel soma ambos; com checkbox desmarcado ou estoque 0 ou filamento manual NÃO desconta',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_dup',
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Azul',
          'corHex': '#2563EB',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Peça Duplo Slot';
      PricingDraftState.pecasNaMesa = '2';
      PricingDraftState.tempoImpressao = '1:00';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'fil_dup',
          nomeCor: '3DLab - Azul',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 30.0,
          slotAms: 1,
          colorHex: '#2563EB',
        ),
        FilamentCostItem(
          filamentoId: 'fil_dup',
          nomeCor: '3DLab - Azul',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 20.0,
          slotAms: 2,
          colorHex: '#2563EB',
        ),
        FilamentCostItem(
          filamentoId: 'manual_1',
          nomeCor: 'Manual Teste',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 40.0,
          slotAms: 3,
          colorHex: '#000000',
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      // 6 unidades = 3 mesas -> (30+20)*3 = 150g descontados; manual_1 ignorado
      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '6');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      var fil = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('filamentos', 'fil_dup'));
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(850.0, 0.01));

      // Desmarcar checkbox -> NÃO desconta nada
      await _openSaveToCatalogDialog(tester);
      await tester.tap(find.byKey(const Key('chk_baixa_filamento_catalogo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      fil = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('filamentos', 'fil_dup'));
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(850.0, 0.01));

      // Estoque 0 (sob encomenda) com checkbox marcado -> NÃO desconta nada
      await _openSaveToCatalogDialog(tester);
      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '0');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      fil = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('filamentos', 'fil_dup'));
      expect((fil?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(850.0, 0.01));
    });

    testWidgets('Purga multicolor AMS (80g x 5 mesas = 400g) é distribuída proporcionalmente entre todos os slots',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_ams_1',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Branco',
          'corHex': '#FFFFFF',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_ams_2',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Vermelho',
          'corHex': '#DC2626',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Boneco AMS';
      PricingDraftState.pecasNaMesa = '2';
      PricingDraftState.tempoImpressao = '5:00';
      PricingDraftState.pesoPurga = '80';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'fil_ams_1',
          nomeCor: 'Bambu - Branco',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 40.0,
          slotAms: 1,
          colorHex: '#FFFFFF',
        ),
        FilamentCostItem(
          filamentoId: 'fil_ams_2',
          nomeCor: 'Bambu - Vermelho',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 40.0,
          slotAms: 2,
          colorHex: '#DC2626',
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      // 10 unidades = 5 mesas: cada slot tem 50% do peso -> (40 + 40 purga) * 5 = 400g cada!
      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '10');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      final f1 = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_ams_1'));
      final f2 = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_ams_2'));
      expect((f1?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(600.0, 0.01));
      expect((f2?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(600.0, 0.01));
    });

    testWidgets(
        'Simetria de insumo fracionário: salvar 1 de 4 peças desconta 1 insumo e Desmontar devolve +1 (saldo líquido inalterado)',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('insumos', {
          'id': 'ins_frac_1',
          'nome': 'Ímã Neodímio',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 10,
          'precoPacotePago': 50.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Peça com Ímã Lote 4';
      PricingDraftState.pecasNaMesa = '4';
      PricingDraftState.tempoImpressao = '1:00';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: 'manual_1',
          nomeCor: 'PLA Manual',
          material: 'PLA',
          precoPorQuilo: 100.0,
          pesoGramas: 40.0,
          slotAms: 1,
        ),
      ];
      PricingDraftState.insumosAdicionados = [
        InsumoCostItem(
          insumoId: 'ins_frac_1',
          nome: 'Ímã Neodímio',
          custoUnitario: 5.0,
          quantidade: 1, // 1 insumo na mesa de 4 peças -> clamp >= 1 ao salvar 1 peça
        ),
      ];

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const PricingCalculatorScreen()));
      await _pumpUntilLoaded(tester);
      await _openSaveToCatalogDialog(tester);

      await tester.enterText(find.byKey(const Key('input_catalogo_estoque_pronto')), '1');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      await _waitDialogClose(tester);

      final insDepoisSalvar = await tester.runAsync(() => DbHelper.getById('insumos', 'ins_frac_1'));
      expect((insDepoisSalvar?['quantidadeAtual'] as num).toInt(), 9);

      final prods = (await tester.runAsync(() => DbHelper.getAll('produtos')))!;
      final prod = prods.firstWhere((p) => p['nome'] == 'Peça com Ímã Lote 4');
      await tester.runAsync(() => BundleService.desmontarProdutoComAcessorio(
            produto: prod,
            quantidadeDesmontar: 1,
          ));

      final insDepoisDesmontar = await tester.runAsync(() => DbHelper.getById('insumos', 'ins_frac_1'));
      expect((insDepoisDesmontar?['quantidadeAtual'] as num).toInt(), 10);
    });

    testWidgets(
        'Dar Entrada em produto do Catálogo via Leitor QR/Código de Barras desconta filamentos e insumos proporcionalmente',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_qr_cat',
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Verde',
          'corHex': '#10B981',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('produtos', {
          'id': 'prod_qr_cat',
          'nome': 'Suporte QR',
          'estoqueProntoUnidades': 2,
          'precoVendaSugerido': 35.0,
          'codigoBarrasProduto': '7893D555555',
          'quantidadePecasNaMesa': 1,
        });
        await DbHelper.insert('produto_filamentos', {
          'id': 'pf_qr_cat',
          'produtoId': 'prod_qr_cat',
          'filamentoId': 'fil_qr_cat',
          'pesoUtilizadoGramas': 100.0,
          'slotAms': 1,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => handleScannedInventoryCode(ctx, '7893D555555'),
              child: const Text('Bipar'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bipar'));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.text('Dar Entrada').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dar Entrada'));
      for (int i = 0; i < 30; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byKey(const Key('chk_baixa_filamento_scanner')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chk_baixa_filamento_scanner')), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar Entrada'));
      await _waitDialogClose(tester);

      final prod = await tester.runAsync(() => DbHelper.getById('produtos', 'prod_qr_cat'));
      final fil = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_qr_cat'));
      expect((prod?['estoqueProntoUnidades'] as num).toInt(), 7); // 2 + 5
      expect((fil?['pesoAtualGramas'] as num).toDouble(), closeTo(500.0, 0.01)); // 1000 - 500g
    });

    testWidgets(
        'Dar Entrada no Catálogo com MUITOS itens (100 un, "1.000" com ponto e excedente) desconta com cascata e alerta déficit',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_ent_bulk',
          'marca': '3DLab',
          'material': 'PLA',
          'corNome': 'Amarelo',
          'corHex': '#EAB308',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('produtos', {
          'id': 'prod_ent_bulk',
          'nome': 'Tag Personalizada',
          'tempoImpressaoMinutos': 60,
          'estoqueProntoUnidades': 10,
          'precoVendaSugerido': 8.0,
          'quantidadePecasNaMesa': 10,
          'pesoPurgaSuporteGramas': 5.0,
        });
        await DbHelper.insert('produto_filamentos', {
          'id': 'pf_ent_bulk',
          'produtoId': 'prod_ent_bulk',
          'filamentoId': 'fil_ent_bulk',
          'pesoUtilizadoGramas': 45.0, // 45g + 5g purga = 50g por mesa de 10 un (5g/un)
          'slotAms': 1,
        });
      });

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const ProductsScreen()));
      await _pumpUntilLoaded(tester);

      final btnEntrada = find.byKey(const Key('btn_dar_entrada_produto_prod_ent_bulk'));
      Future<void> abrirEntrada() async {
        await tester.ensureVisible(btnEntrada);
        await tester.tap(btnEntrada);
        for (int i = 0; i < 30; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
          await tester.pump();
          if (find.byKey(const Key('input_dar_entrada_qtd')).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();
      }

      // 1) Dar Entrada de +100 un (10 mesas = 500g) -> sobra 500g exatos
      await abrirEntrada();
      await tester.enterText(find.byKey(const Key('input_dar_entrada_qtd')), '100');
      await tester.pumpAndSettle();
      expect(find.textContaining('-500.00g'), findsWidgets);

      await tester.tap(find.byKey(const Key('btn_confirmar_entrada_catalogo')));
      await _waitDialogClose(tester);

      var fil = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('filamentos', 'fil_ent_bulk'));
      var prod = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('produtos', 'prod_ent_bulk'));
      expect((prod?['estoqueProntoUnidades'] as num).toInt(), 110);
      expect((fil?['pesoAtualGramas'] as num).toDouble(), closeTo(500.0, 0.01));

      // 2) Dar Entrada com ponto de milhar ("1.000") -> agora interpreta 1000 un, exibe alerta de déficit e dá baixa!
      await abrirEntrada();
      await tester.enterText(find.byKey(const Key('input_dar_entrada_qtd')), '1.000');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('banner_alerta_saldo_filamento_entrada')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_entrada_catalogo')));
      await _waitDialogClose(tester);

      fil = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('filamentos', 'fil_ent_bulk'));
      prod = await tester.runAsync<Map<String, dynamic>?>(() => DbHelper.getById('produtos', 'prod_ent_bulk'));
      expect((prod?['estoqueProntoUnidades'] as num).toInt(), 1110); // 110 + 1000
      expect((fil?['pesoAtualGramas'] as num).toDouble(), 0.0);
    });
  });

  // ===========================================================================
  // GRUPO 2: AVARIAS (DamagesScreen + ProductsScreen Dar Baixa Avaria + Cancelamento)
  // ===========================================================================
  group('2. Regressão — Avarias (DamagesScreen, Catálogo e Cancelamento)', () {
    testWidgets(
        'DamagesScreen: (a) Peça mostra seletor com custo real; (b) carretel 500g calcula custo real (/pesoInicial); (c) Insumo vazio bloqueia confirmação',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        // Filamento de 500g por R$ 80 (custo real = R$ 0,16/g; 50g = R$ 8,00)
        await DbHelper.insert('filamentos', {
          'id': 'fil_500g',
          'marca': 'Silk',
          'material': 'PLA',
          'corNome': 'Ouro',
          'corHex': '#F59E0B',
          'pesoInicialGramas': 500.0,
          'pesoAtualGramas': 500.0,
          'precoPago': 80.0,
        });
        await DbHelper.insert('produtos', {
          'id': 'prod_av_1',
          'nome': 'Dragão Articulado',
          'estoqueProntoUnidades': 3,
          'precoVendaSugerido': 120.0,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 30.0}),
        });
      });

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const DamagesScreen()));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.text('Registrar Avaria'));
      await tester.pumpAndSettle();

      // (b) 50g de um carretel 500g/R$80 = R$ 8,00
      expect(find.textContaining('8,00'), findsOneWidget);

      // (a) Ao selecionar "Peça" (PRODUTO), renderiza dropdown_avaria_produto e mostra custo real (R$ 30,00)
      await tester.tap(find.text('Peça'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dropdown_avaria_produto')), findsOneWidget);
      expect(find.textContaining('30,00'), findsOneWidget);

      // (c) Ao selecionar "Insumo" vazio, botão de confirmar fica desabilitado e não cria registro corrompido!
      await tester.tap(find.text('Insumo'));
      await tester.pumpAndSettle();
      final btnConfirm = tester.widget<ElevatedButton>(find.byKey(const Key('btn_confirmar_avaria_modal')));
      expect(btnConfirm.onPressed, isNull);

      final avarias = (await tester.runAsync(() => DbHelper.getAll('avarias')))!;
      expect(avarias, isEmpty);
    });

    testWidgets('Dar Baixa como AVARIA no Catálogo (ProductsScreen) lança custo de produção real (não preço de venda)',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('produtos', {
          'id': 'prod_baixa_av',
          'nome': 'Boneco Premium',
          'estoqueProntoUnidades': 5,
          'precoVendaSugerido': 100.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 25.0}),
        });
      });

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const ProductsScreen()));
      await _pumpUntilLoaded(tester);

      final btnBaixa = find.byKey(const Key('btn_dar_baixa_produto_prod_baixa_av'));
      await tester.ensureVisible(btnBaixa);
      await tester.tap(btnBaixa);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chip_baixa_AVARIA')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      await _waitDialogClose(tester);

      final avarias = (await tester.runAsync(() => DbHelper.getAll('avarias')))!;
      expect(avarias, hasLength(1));
      expect((avarias.first['custoEstimadoPerda'] as num).toDouble(), closeTo(25.0, 0.01));
    });
  });

  // ===========================================================================
  // GRUPO 3: PRECIFICAÇÃO, ESTRESSE MATEMÁTICO & PARSERS
  // ===========================================================================
  group('3. Regressão — Motor de Precificação, Limites Extremos e Parsers', () {
    test('PricingCalculatorService resiste a limites extremos (0g, 0min, taxas >= 100%, lote 500 peças)', () {
      final zeroCalc = PricingCalculatorService.calculate(
        filamentos: [],
        pesoPurgaSuporteGramas: 0,
        quantidadeTrocasFilamento: 0,
        insumos: [],
        tempoImpressaoFatiadorMinutos: 0,
        potenciaWatts: 0,
        valorKwh: 0,
        valorAquisicaoImpressora: 0,
        vidaUtilHoras: 0,
        custoManutencaoHora: 0,
        tempoMaoDeObraMinutos: 0,
        valorHoraMaoDeObra: 0,
        taxaFalhaPercentual: 0,
        margemLucroPercentual: 0,
      );
      expect(zeroCalc.precoVendaDiretaSugerido.isFinite, isTrue);
      expect(zeroCalc.precoVendaDiretaSugerido, 0.0);
      expect(zeroCalc.precoMarketplaceSugerido.isFinite, isTrue);

      final highFee = PricingCalculatorService.calculate(
        filamentos: [FilamentCostItem(nomeCor: 'PLA', material: 'PLA', precoPorQuilo: 100, pesoGramas: 50)],
        pesoPurgaSuporteGramas: 0,
        quantidadeTrocasFilamento: 0,
        insumos: [],
        tempoImpressaoFatiadorMinutos: 60,
        potenciaWatts: 150,
        valorKwh: 1.0,
        valorAquisicaoImpressora: 3000,
        vidaUtilHoras: 3000,
        custoManutencaoHora: 1.0,
        tempoMaoDeObraMinutos: 10,
        valorHoraMaoDeObra: 30,
        taxaFalhaPercentual: 10,
        margemLucroPercentual: 100,
        comissaoMarketplacePercentual: 60,
        taxaPagamentoPercentual: 30,
        taxaImpostoPercentual: 20,
      );
      expect(highFee.precoMarketplaceSugerido.isFinite, isTrue);
      expect(highFee.precoMarketplaceSugerido, greaterThan(0));

      final lote500 = PricingCalculatorService.calculate(
        filamentos: [FilamentCostItem(nomeCor: 'PLA', material: 'PLA', precoPorQuilo: 100, pesoGramas: 2500)],
        pesoPurgaSuporteGramas: 50,
        quantidadeTrocasFilamento: 0,
        insumos: [],
        tempoImpressaoFatiadorMinutos: 1200,
        potenciaWatts: 160,
        valorKwh: 0.95,
        valorAquisicaoImpressora: 3900,
        vidaUtilHoras: 4000,
        custoManutencaoHora: 0.85,
        tempoMaoDeObraMinutos: 60,
        valorHoraMaoDeObra: 25,
        taxaFalhaPercentual: 10,
        margemLucroPercentual: 100,
        quantidadePecasNaMesa: 500,
      );
      expect(lote500.quantidadePecasNaMesa, 500);
      expect(lote500.precoVendaDiretaUnitario * 500, closeTo(lote500.precoVendaDiretaSugerido, 0.05));
      final r90 = PricingCalculatorService.applyCommercialRounding(
          lote500.precoVendaDiretaUnitario, CommercialRoundingMode.ending90);
      final r99 = PricingCalculatorService.applyCommercialRounding(
          lote500.precoVendaDiretaUnitario, CommercialRoundingMode.ending99);
      expect((r90 * 100).round() % 100, 90);
      expect((r99 * 100).round() % 100, 99);
      expect(r90, greaterThanOrEqualTo(lote500.precoVendaDiretaUnitario));
      expect(r99, greaterThanOrEqualTo(lote500.precoVendaDiretaUnitario));
    });

    test('FilamentsScreen.parseGramasSeguro interpreta milhar BR ("1.000") e decimais sem ambiguidade', () {
      expect(FilamentsScreen.parseGramasSeguro('1.000', 0), 1000.0);
      expect(FilamentsScreen.parseGramasSeguro('2.500', 0), 2500.0);
      expect(FilamentsScreen.parseGramasSeguro('1000', 0), 1000.0);
      expect(FilamentsScreen.parseGramasSeguro('500,5', 0), 500.5);
      expect(FilamentsScreen.parseGramasSeguro('1.250,5', 0), 1250.5);
      expect(FilamentsScreen.parseGramasSeguro('1.5', 0), 1.5);
      expect(NumberParser.tryParseInt('1.000'), 1000);
    });
  });

  // ===========================================================================
  // GRUPO 4: SLICER PARSER (.3MF e .GCODE)
  // ===========================================================================
  group('4. Regressão — SlicerParserService (.3MF e .GCODE)', () {
    test('Resiste a arquivo .3MF corrompido ou vazio sem lançar exceção', () {
      final corrupted = SlicerParserService.parse3mfBytes(Uint8List.fromList([1, 2, 3, 4, 5]), 'corrompido.3mf');
      expect(corrupted.totalTimeMinutes, 0);
      expect(corrupted.totalWeightGrams, 0.0);
      expect(corrupted.filaments, isEmpty);

      final emptyGcode = SlicerParserService.parseGcodeBytes(Uint8List(0), 'vazio.gcode');
      expect(emptyGcode.totalTimeMinutes, 0);
      expect(emptyGcode.filaments, isEmpty);
    });

    test('.3MF com slice_info.config + plate_1.gcode preserva a Ficha Técnica completa (techSheet != null)', () {
      final archive = Archive();
      const sliceInfoXml = '''<?xml version="1.0" encoding="UTF-8"?>
<config>
  <plate>
    <metadata key="prediction" value="3600"/>
    <metadata key="weight" value="45.5"/>
    <filament id="1" type="PLA" color="#111827" used_g="45.5"/>
  </plate>
</config>''';
      const gcodeContent = '''
; printer_model = Bambu Lab A1
; layer_height = 0.2
; max_z_height: 85.4
; sparse_infill_density = 15%
; enable_support = 1
; total estimated time: 1h 0m
; total filament weight [g] : 45.5
''';
      archive.addFile(ArchiveFile('Metadata/slice_info.config', sliceInfoXml.length, utf8.encode(sliceInfoXml)));
      archive.addFile(ArchiveFile('Metadata/plate_1.gcode', gcodeContent.length, utf8.encode(gcodeContent)));
      archive.addFile(ArchiveFile('Metadata/plate_1.png', _validPng.length, _validPng));

      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final parsed = SlicerParserService.parse3mfBytes(zipBytes, 'teste_bambu.3mf');

      expect(parsed.totalTimeMinutes, 60);
      expect(parsed.totalWeightGrams, closeTo(45.5, 0.01));
      expect(parsed.thumbnailBytes, isNotNull);
      expect(parsed.techSheet, isNotNull);
      expect(parsed.techSheet?.printerModel, 'Bambu Lab A1');
      expect(parsed.techSheet?.maxHeightMm, closeTo(85.4, 0.1));
      expect(parsed.techSheet?.hasSupport, isTrue);
    });
  });

  // ===========================================================================
  // GRUPO 5: CICLO DE ORÇAMENTOS, PRODUÇÃO, CANCELAMENTO & DUPLICAÇÃO
  // ===========================================================================
  group('5. Regressão — Orçamentos, Produção, Cancelamento Pós-Produção e Duplicação', () {
    test('Ciclo completo: Orçamento -> Pagamento -> Cancelamento pós-produção como Avaria usa custo real de produção',
        () async {
      await DbHelper.limparTodosDados();
      await DbHelper.insert('impressoras', {
        'id': 'imp_e2e',
        'nome': 'Bambu Lab A1',
        'potenciaWatts': 160,
        'valorAquisicao': 3600.0,
        'vidaUtilHoras': 4000,
        'custoManutencaoHora': 0.9,
      });
      await DbHelper.insert('produtos', {
        'id': 'prod_e2e',
        'nome': 'Luminária Lua',
        'tempoImpressaoMinutos': 120,
        'estoqueProntoUnidades': 0,
        'precoVendaSugerido': 100.0,
        'quantidadePecasNaMesa': 1,
        'fichaTecnicaJson': jsonEncode({
          'custoBaseUnitario': 30.0,
          'thumbnailBase64': base64Encode(_validPng),
        }),
      });

      final created = await OrderWorkflowService.createQuoteFromCatalogProduct(
        produto: (await DbHelper.getById('produtos', 'prod_e2e'))!,
        valorTotal: 100.0,
        validadeDias: 7,
        observacoes: 'Item: Luminária Lua',
      );
      expect(created.vendaId, isNotEmpty);

      final vendaInicial = (await DbHelper.getById('vendas', created.vendaId))!;
      await DbHelper.update(
        'vendas',
        Map<String, dynamic>.from(vendaInicial)..['statusOrcamento'] = 'APROVADO',
        created.vendaId,
      );
      await OrderWorkflowService.registerPayment(vendaId: created.vendaId, valorRecebidoAgora: 50.0);
      var venda = (await DbHelper.getById('vendas', created.vendaId))!;
      expect(venda['statusPagamento'], 'PARCIAL');
      expect(OrderWorkflowService.valorRestante(venda), closeTo(50.0, 0.01));

      await OrderWorkflowService.registerPayment(vendaId: created.vendaId, valorRecebidoAgora: 50.0);
      venda = (await DbHelper.getById('vendas', created.vendaId))!;
      expect(venda['statusPagamento'], 'PAGO');
      expect(OrderWorkflowService.valorRestante(venda), closeTo(0.0, 0.01));

      final upConcluido = Map<String, dynamic>.from(venda)..['statusProducao'] = 'CONCLUIDO';
      await DbHelper.update('vendas', upConcluido, created.vendaId);

      final cancelRes = await OrderWorkflowService.cancelOrder(
        orcamento: upConcluido,
        enviarPecaParaEstoque: false,
        registrarComoAvaria: true,
        estornarValorPago: true,
      );
      expect(cancelRes.estornouCaixa, isTrue);
      expect(cancelRes.valorEstornado, closeTo(100.0, 0.01));
      final avarias = await DbHelper.getAll('avarias');
      expect(avarias, hasLength(1));
      // Registra R$ 30,00 (custo real de produção) em vez de R$ 100,00 (preço de venda)!
      expect((avarias.first['custoEstimadoPerda'] as num).toDouble(), closeTo(30.0, 0.01));
    });

    testWidgets('Duplicar orçamento na QuotesScreen preserva composicaoCustosJson (Caixinhas)', (tester) async {
      final composicao = jsonEncode({
        'custoFilamentos': 20.0,
        'custoEnergia': 5.0,
        'custoDepreciacao': 4.0,
        'custoManutencao': 3.0,
        'reservaFalha': 3.2,
        'lucroLiquido': 114.8,
      });

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('vendas', {
          'id': 'orc_orig_dup',
          'codigoOrcamento': 'ORC-111111',
          'valorTotal': 150.0,
          'statusOrcamento': 'PENDENTE',
          'statusProducao': 'ORCAMENTO',
          'statusPagamento': 'PENDENTE',
          'dataCriacao': DateTime.now().toIso8601String(),
          'dataValidade': DateTime.now().add(const Duration(days: 10)).toIso8601String(),
          'observacoes': 'Item: Vaso Geometrico',
          'composicaoCustosJson': composicao,
        });
      });

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const QuotesScreen()));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.byTooltip('Duplicar orçamento').first);
      await _pumpUntilLoaded(tester);

      final vendas = (await tester.runAsync(() => DbHelper.getAll('vendas')))!;
      expect(vendas.length, 2);
      final copia = vendas.firstWhere((v) => v['id'] != 'orc_orig_dup');
      expect(copia['composicaoCustosJson'], composicao);
    });
  });

  // ===========================================================================
  // GRUPO 6: FINANCEIRO, CSV, CAIXINHAS & LISTA DE COMPRAS
  // ===========================================================================
  group('6. Regressão — Financeiro, CSV Anti-Injeção e Lista de Compras', () {
    test('FinanceReportService neutraliza CSV Formula Injection (=, +, -, @)', () {
      final csv = FinanceReportService.buildMonthlyCsv(
        movimentacoes: [
          {
            'dataMovimentacao': '2026-12-16T10:00:00',
            'tipo': 'ENTRADA',
            'categoria': 'VENDA',
            'descricao': '=CMD|"/C calc"!A0',
            'status': 'PAGO',
            'valor': 99.0,
          },
        ],
        periodoLabel: 'Dezembro',
        totalEntradas: 99.0,
        totalSaidas: 0.0,
        totalAvarias: 0.0,
      );
      expect(csv, contains("'=CMD"));
    });

    test('CommercialToolsService.buildStockShoppingList inclui ordens ativas de USO_PROPRIO / PRESENTE sem vendaId',
        () {
      final report = CommercialToolsService.buildStockShoppingList(
        filamentos: [
          {
            'id': 'fil_shop_1',
            'marca': '3DLab',
            'material': 'PLA',
            'corNome': 'Preto',
            'corHex': '#111827',
            'pesoInicialGramas': 1000.0,
            'pesoAtualGramas': 300.0, // acima do mínimo de 150g, MAS insuficiente para 400g na fila!
            'alertaEstoqueMinimoGramas': 150.0,
            'precoPago': 100.0,
          },
        ],
        insumos: [],
        producoes: [
          {
            'id': 'prod_uso_1',
            'vendaId': null,
            'tipoDestino': 'USO_PROPRIO',
            'status': 'AGUARDANDO_IMPRESSAO',
            'filamentosJson': jsonEncode([
              {'filamentoId': 'fil_shop_1', 'pesoGramas': 400.0},
            ]),
          },
        ],
        vendas: [],
      );
      expect(report.itens, hasLength(1));
      expect(report.itens.first.demandaFila, closeTo(400.0, 0.01));
      expect(report.itens.first.urgencia, ShoppingItemUrgency.critico);
    });
  });

  // ===========================================================================
  // GRUPO 7: IMPORTAÇÃO EM LOTE BAMBU STUDIO
  // ===========================================================================
  group('7. Regressão — BambuHistoryImportService (Lote e IDs de Canal/Pagamento)', () {
    test('commitBatchImport vincula IDs existentes de canal_venda (canal_1) e forma_pagamento (fp_1)', () async {
      await DbHelper.limparTodosDados();
      await DbHelper.insert('impressoras', {
        'id': 'imp_bambu_1',
        'nome': 'Bambu Lab A1',
        'potenciaWatts': 160,
        'valorAquisicao': 3600.0,
        'vidaUtilHoras': 4000,
        'custoManutencaoHora': 0.85,
      });
      await DbHelper.insert('filamentos', {
        'id': 'fil_bambu_1',
        'marca': 'Bambu Lab',
        'material': 'PLA',
        'corNome': 'Preto',
        'corHex': '#111827',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 1000.0,
        'precoPago': 120.0,
      });

      final draft = BambuHistoryDraftItem(
        id: 'd1',
        titulo: 'Suporte Controle',
        dataImpressao: DateTime.now(),
        tempoMinutos: 120,
        pesoTotalGramas: 80.0,
        slots: [
          BambuHistorySlotDraft(
            material: 'PLA',
            colorHex: '#111827',
            weightGrams: 80.0,
            filamentoId: 'fil_bambu_1',
          ),
        ],
        impressoraId: 'imp_bambu_1',
        modoDestino: 'VENDA',
        valorVenda: 55.0,
        lancarNoCaixa: true,
        descontarEstoque: true,
        origem: 'Manual',
      );

      final res = await BambuHistoryImportService.commitBatchImport(
        items: [draft],
        filamentos: await DbHelper.getAll('filamentos'),
        impressoras: await DbHelper.getAll('impressoras'),
        configGeral: (await DbHelper.getAll('configuracoes_gerais')).first,
      );

      expect(res.importados, 1);
      expect(res.totalGramasBaixadas, closeTo(80.0, 0.01));

      final fil = await DbHelper.getById('filamentos', 'fil_bambu_1');
      expect((fil?['pesoAtualGramas'] as num).toDouble(), closeTo(920.0, 0.01));

      final canais = await DbHelper.getAll('canais_venda');
      final formas = await DbHelper.getAll('formas_pagamento');
      final vendas = await DbHelper.getAll('vendas');
      final venda = vendas.first;

      expect(canais.any((c) => c['id'] == venda['canalVendaId']), isTrue);
      expect(formas.any((f) => f['id'] == venda['formaPagamentoId']), isTrue);
    });
  });

  // ===========================================================================
  // GRUPO 8: DBHELPER, BACKUP ROUND-TRIP, PIX & SEGURANÇA
  // ===========================================================================
  group('8. Regressão — DbHelper Edge Cases, Backup, Pix CRC16 e Segurança', () {
    test('DbHelper.darBaixaEstoqueFilamento/Insumo ignora valores negativos e resiste a pesoAtualGramas null',
        () async {
      await DbHelper.limparTodosDados();
      await DbHelper.insert('filamentos', {
        'id': 'fil_neg',
        'marca': 'Teste',
        'material': 'PLA',
        'corNome': 'Preto',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 500.0,
        'precoPago': 100.0,
      });
      await DbHelper.insert('insumos', {
        'id': 'ins_neg',
        'nome': 'Argola',
        'categoria': 'ACESSORIO',
        'quantidadeComprada': 50,
        'quantidadeAtual': 20,
        'precoPacotePago': 20.0,
      });

      await DbHelper.darBaixaEstoqueFilamento(filamentoId: 'fil_neg', pesoGramas: -100.0);
      await DbHelper.darBaixaEstoqueInsumo(insumoId: 'ins_neg', quantidade: -5);

      expect(((await DbHelper.getById('filamentos', 'fil_neg'))!['pesoAtualGramas'] as num).toDouble(), 500.0);
      expect(((await DbHelper.getById('insumos', 'ins_neg'))!['quantidadeAtual'] as num).toInt(), 20);

      await DbHelper.insert('filamentos', {
        'id': 'fil_null_peso',
        'marca': 'Legado',
        'material': 'PLA',
        'corNome': 'Sem Peso',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': null,
        'precoPago': 100.0,
      });
      await DbHelper.darBaixaEstoqueFilamento(filamentoId: 'fil_null_peso', pesoGramas: 10.0);
      final leg = await DbHelper.getById('filamentos', 'fil_null_peso');
      expect((leg?['pesoAtualGramas'] as num?)?.toDouble(), 0.0);
    });

    test('Backup JSON round-trip restaura todas as tabelas (incluindo fotoBase64 e bug_reports) e nunca vaza usuarios',
        () async {
      await DbHelper.limparTodosDados();
      final pngB64 = base64Encode(_validPng);
      await DbHelper.insert('clientes', {'id': 'cli_rt', 'nome': 'Cliente Teste', 'telefoneWhatsapp': '54999998888'});
      await DbHelper.insert('filamentos', {
        'id': 'fil_rt',
        'marca': '3DLab',
        'material': 'PLA',
        'corNome': 'Roxo',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 750.0,
        'precoPago': 110.0,
        'fotoBase64': pngB64,
      });
      await DbHelper.insert('bug_reports', {
        'id': 'bug_rt',
        'titulo': 'Teste Backup Bug',
        'modulo': 'Catálogo de Produtos',
        'gravidade': 'ALTO',
        'descricao': 'Descrição de teste',
        'status': 'ABERTO',
        'dataCriacao': DateTime.now().toIso8601String(),
      });
      await DbHelper.insert('produtos', {
        'id': 'prod_rt',
        'nome': 'Peça Roundtrip',
        'estoqueProntoUnidades': 4,
        'precoVendaSugerido': 49.90,
        'quantidadePecasNaMesa': 2,
      });
      await DbHelper.insert('produto_filamentos', {
        'id': 'pf_rt',
        'produtoId': 'prod_rt',
        'filamentoId': 'fil_rt',
        'pesoUtilizadoGramas': 60.0,
        'slotAms': 1,
      });

      final exported = await DbHelper.exportarBancoJson();
      final map = jsonDecode(exported) as Map<String, dynamic>;
      expect(map.containsKey('usuarios'), isFalse);
      expect(map.containsKey('bug_reports'), isTrue);

      await DbHelper.limparTodosDados();
      expect(await DbHelper.getAll('produtos'), isEmpty);
      expect(await DbHelper.getAll('bug_reports'), isEmpty);

      await DbHelper.importarBancoJson(exported);
      expect(await DbHelper.getById('clientes', 'cli_rt'), isNotNull);
      final filRt = await DbHelper.getById('filamentos', 'fil_rt');
      expect((filRt?['pesoAtualGramas'] as num).toDouble(), closeTo(750.0, 0.01));
      expect(filRt?['fotoBase64'], pngB64);
      final bugRt = await DbHelper.getById('bug_reports', 'bug_rt');
      expect(bugRt?['titulo'], 'Teste Backup Bug');
      expect(((await DbHelper.getById('produtos', 'prod_rt'))!['estoqueProntoUnidades'] as num).toInt(), 4);
      final pfs = await DbHelper.getAll('produto_filamentos');
      expect(pfs.any((r) => r['produtoId'] == 'prod_rt' && r['filamentoId'] == 'fil_rt'), isTrue);
    });

    test('DbHelper.limparTodosDados preenche validadeOrcamentoDias == 15', () async {
      await DbHelper.limparTodosDados();
      final cfg = (await DbHelper.getAll('configuracoes_gerais')).first;
      expect(cfg['id'], 'config_default');
      expect(cfg['validadeOrcamentoDias'], 15);
    });

    test('PixService gera BR Code válido com CRC16-CCITT e bloqueia URLs inseguras na InfinitePay', () {
      final br = PixService.buildBrCode(
        pixKey: '(54) 99999-8888',
        merchantName: 'Bru & Jeff 3D',
        merchantCity: 'Caxias do Sul',
        amount: 149.90,
        txId: 'ORC-9001',
      );
      expect(br, isNotNull);
      expect(br!.contains('5406149.90'), isTrue);
      final body = br.substring(0, br.length - 4);
      final crc = br.substring(br.length - 4);
      expect(PixService.computeCrc16Ccitt(body), crc);

      expect(PixService.buildInfinitePayUrl('javascript:alert(1)'), isNull);
      expect(PixService.buildInfinitePayUrl('https://evil.com/pay'), isNull);
      expect(PixService.buildInfinitePayUrl(r'$bruejeff3d'), 'https://pay.infinitepay.io/bruejeff3d');
    });

    test('PasswordHasher usa sal aleatório único e verifica corretamente', () {
      final h1 = PasswordHasher.hash('MinhaSenhaForte!2026');
      final h2 = PasswordHasher.hash('MinhaSenhaForte!2026');
      expect(h1, isNot(h2));
      expect(PasswordHasher.isHashed(h1), isTrue);
      expect(PasswordHasher.verify('MinhaSenhaForte!2026', h1), isTrue);
      expect(PasswordHasher.verify('SenhaErrada', h1), isFalse);
    });

    test('FilamentsScreen.computePrinterMaintenance dispara alertas aos 300h (lubrificação) e 500h (bico)', () {
      final res290 = FilamentsScreen.computePrinterMaintenance(
        impressoraId: 'imp_1',
        producoes: [
          {'impressoraId': 'imp_1', 'status': 'SUCESSO', 'tempoImpressaoMinutos': 290 * 60},
        ],
        vendas: [],
      );
      expect(res290.horasTrabalhadas, closeTo(290.0, 0.1));
      expect(res290.alertaLubrificacao, isTrue);
      expect(res290.alertaRevisaoBico, isFalse);

      final res490 = FilamentsScreen.computePrinterMaintenance(
        impressoraId: 'imp_1',
        producoes: [
          {'impressoraId': 'imp_1', 'status': 'SUCESSO', 'tempoImpressaoMinutos': 490 * 60},
        ],
        vendas: [],
      );
      expect(res490.alertaRevisaoBico, isTrue);
    });
  });

  // ===========================================================================
  // GRUPO 9: NOVO RECURSO — RELATAR BUGS NAS CONFIGURAÇÕES
  // ===========================================================================
  group('9. Novo Recurso — Relatar Bugs (SettingsScreen + BugReportScreen)', () {
    testWidgets('SettingsScreen exibe opção Relatar Bugs e abre BugReportScreen com fluxo completo de CRUD e Markdown',
        (tester) async {
      await tester.runAsync(() => DbHelper.limparTodosDados());

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const SettingsScreen()));
      await _pumpUntilLoaded(tester);

      final btnBug = find.byKey(const Key('btn_config_relatar_bug'));
      await tester.ensureVisible(btnBug);
      expect(btnBug, findsOneWidget);

      await tester.tap(btnBug);
      // Avança a transição da MaterialPageRoute antes de aguardar o carregamento SQLite
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(BugReportScreen).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
      expect(find.byType(BugReportScreen), findsOneWidget);

      // Abrir modal e cadastrar novo bug
      await tester.tap(find.byKey(const Key('btn_novo_relato_bug')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('input_bug_titulo')), 'Botão travou ao exportar');
      await tester.enterText(find.byKey(const Key('input_bug_descricao')), 'Ficou girando ao salvar PDF');
      await tester.enterText(find.byKey(const Key('input_bug_passos')), '1. Abrir Catálogo 2. Exportar PDF');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_salvar_relato_bug')));
      await _waitDialogClose(tester);
      await _pumpUntilLoaded(tester);

      final rows = (await tester.runAsync(() => DbHelper.getAll('bug_reports')))!;
      expect(rows, hasLength(1));
      expect(rows.first['titulo'], 'Botão travou ao exportar');
      expect(rows.first['status'], 'ABERTO');
      expect(find.text('Botão travou ao exportar'), findsOneWidget);

      // Verifica relatório Markdown gerado
      final md = BugReportScreen.buildMarkdownReport(rows);
      expect(md, contains('Relatório de Bugs'));
      expect(md, contains('Botão travou ao exportar'));
      expect(md, contains('Passos para reproduzir'));

      // Marcar como Resolvido
      final bugId = rows.first['id'].toString();
      await tester.tap(find.byKey(Key('btn_resolver_bug_$bugId')));
      await tester.pump();
      await _pumpUntilLoaded(tester);

      final updated = await tester.runAsync(() => DbHelper.getById('bug_reports', bugId));
      expect(updated?['status'], 'RESOLVIDO');
    });
  });

  // ===========================================================================
  // GRUPO 10: NOVO RECURSO — FOTO NO FILAMENTO & CATÁLOGO DE CORES (.PDF)
  // ===========================================================================
  group('10. Novo Recurso — Foto no Filamento e Catálogo de Cores (.PDF)', () {
    testWidgets(
        'FilamentsScreen salva peso "1.000" como 1000g, exibe foto cadastrada no card e abre modal do Catálogo de Cores (.PDF)',
        (tester) async {
      final pngB64 = base64Encode(_validPng);
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_foto_1',
          'marca': 'Bambu Lab',
          'material': 'PLA Silk',
          'corNome': 'Dourado Real',
          'corHex': '#F59E0B',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 820.0,
          'precoPago': 165.0,
          'fotoBase64': pngB64,
        });
        await DbHelper.insert('filamentos', {
          'id': 'fil_sem_foto_2',
          'marca': '3DLab',
          'material': 'PETG',
          'corNome': 'Azul Oceano',
          'corHex': '#0284C7',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 0.0, // Zerado (sob consulta)
          'precoPago': 110.0,
          'fotoBase64': '',
        });
      });

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const FilamentsScreen()));
      await _pumpUntilLoaded(tester);

      // Card exibe miniatura real da foto cadastrada
      expect(find.byKey(const Key('thumb_filamento_fil_foto_1')), findsOneWidget);
      expect(find.byKey(const Key('btn_gerar_catalogo_cores_tab')), findsOneWidget);
      expect(find.textContaining('1/2 com foto'), findsOneWidget);

      // Cadastra novo carretel digitando "1.000" no peso inicial -> deve salvar 1000.0g (não 1.0g!)
      await tester.tap(find.text('Novo Carretel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picker_foto_filamento')), findsOneWidget);

      final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField));
      await tester.enterText(fields.at(2), 'Verde Menta');
      await tester.enterText(fields.at(3), '1.000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar Carretel'));
      await _waitDialogClose(tester);

      final fils = (await tester.runAsync(() => DbHelper.getAll('filamentos')))!;
      final novo = fils.firstWhere((f) => f['corNome'] == 'Verde Menta');
      expect((novo['pesoInicialGramas'] as num).toDouble(), closeTo(1000.0, 0.01));
      expect((novo['pesoAtualGramas'] as num).toDouble(), closeTo(1000.0, 0.01));

      // Abre modal do Catálogo de Cores (.PDF)
      await tester.tap(find.byKey(const Key('btn_catalogo_cores_pdf')));
      await tester.pumpAndSettle();
      expect(find.text('Catálogo de Cores (.PDF)'), findsOneWidget);
      // 2 disponíveis (Dourado Real + Verde Menta), 1 com foto real (PETG zerado oculto por padrão)
      expect(find.textContaining('2 cor(es) selecionada(s) • 1 com foto real cadastrada'), findsOneWidget);

      // Desliga filtro "Somente disponíveis" -> passa a incluir o PETG zerado (3 cores)
      await tester.tap(find.byKey(const Key('switch_catalogo_cores_disponiveis')));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 cor(es) selecionada(s)'), findsOneWidget);
    });

    test('FilamentCatalogPdfService gera PDF válido com fotos e NUNCA vaza preços, custos ou gramas internas',
        () async {
      final pngB64 = base64Encode(_validPng);
      final filamentos = [
        {
          'id': 'f1',
          'marca': 'MarcaSecretaXYZ',
          'material': 'PLA Silk',
          'corNome': 'Ouro Metalico',
          'corHex': '#F59E0B',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 742.5,
          'alertaEstoqueMinimoGramas': 150.0,
          'precoPago': 187.65,
          'fotoBase64': pngB64,
        },
        {
          'id': 'f2',
          'marca': 'OutraMarca',
          'material': 'PETG',
          'corNome': 'Verde Esmeralda',
          'corHex': '#10B981',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 120.0, // Pouco estoque
          'alertaEstoqueMinimoGramas': 150.0,
          'precoPago': 134.99,
          'fotoBase64': '',
        },
        {
          'id': 'f3',
          'marca': 'ZeroMarca',
          'material': 'ABS',
          'corNome': 'Preto Fosco',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 0.0, // Esgotado
          'alertaEstoqueMinimoGramas': 150.0,
          'precoPago': 99.90,
          'fotoBase64': '',
        },
      ];

      // 1) Filtro padrão: somenteDisponiveis = true -> exclui f3
      final somenteDisp = FilamentCatalogPdfService.filterFilamentsForCatalog(
        filamentos: filamentos,
        somenteDisponiveis: true,
      );
      expect(somenteDisp.map((e) => e['id']), containsAll(['f1', 'f2']));
      expect(somenteDisp.any((e) => e['id'] == 'f3'), isFalse);

      // 2) Filtro por material PETG
      final soPetg = FilamentCatalogPdfService.filterFilamentsForCatalog(
        filamentos: filamentos,
        filtroMaterial: 'PETG',
        somenteDisponiveis: true,
      );
      expect(soPetg, hasLength(1));
      expect(soPetg.first['id'], 'f2');

      // 3) Geração real de bytes .PDF (sem mostrar marca)
      final pdfBytes = await FilamentCatalogPdfService.buildCatalogPdfBytes(
        filamentos: filamentos,
        filtroMaterial: 'Todos',
        somenteDisponiveis: true,
        mostrarMarca: false,
        overrideCompanyName: 'Bru e Jeff 3D Studio',
        overrideSocials: const [
          {'key': 'instagram', 'label': 'Instagram', 'handle': '@bruejeff3d'},
        ],
      );

      expect(pdfBytes.length, greaterThan(1000));
      expect(latin1.decode(pdfBytes.sublist(0, 5)), '%PDF-');

      final pdfText = _extractPdfText(pdfBytes);
      expect(pdfText, contains('Bru e Jeff 3D Studio'));
      expect(pdfText, contains('Ouro Metalico'));
      expect(pdfText, contains('Verde Esmeralda'));
      expect(pdfText, isNot(contains('Preto Fosco'))); // zerado filtrado
      expect(pdfText, isNot(contains('NaN')));
      expect(pdfText, isNot(contains('Infinity')));

      // PRIVACIDADE COMERCIAL: nunca pode vazar preço pago, gramas em estoque ou marca oculta!
      expect(pdfText, isNot(contains('187,65')));
      expect(pdfText, isNot(contains('187.65')));
      expect(pdfText, isNot(contains('134,99')));
      expect(pdfText, isNot(contains('742')));
      expect(pdfText, isNot(contains('MarcaSecretaXYZ')));
    });
  });

  // ===========================================================================
  // GRUPO 11: CATÁLOGO DAR BAIXA COM CLIENTE + PAGO/PENDENTE + FINANCEIRO PENDENTES
  // ===========================================================================
  group('11. Novo Recurso — Baixa no Catálogo com Cliente, Pendentes de Pagamento e Menu Kebab', () {
    testWidgets(
        'Dar Baixa como Não Pagou com cliente entra em Financeiro -> Pendentes (sem somar no Caixa), oferece Menu Kebab completo e entra no Caixa ao confirmar pagamento',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('clientes', {
          'id': 'cli_pend_1',
          'nome': 'Maria Oliveira',
          'telefoneWhatsapp': '54999990000',
        });
        await DbHelper.insert('produtos', {
          'id': 'prod_pend_1',
          'nome': 'Luminária Dragão',
          'estoqueProntoUnidades': 5,
          'precoVendaSugerido': 80.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 22.0}),
        });
      });

      // 1) Dar baixa no Catálogo com cliente e opção "Não Pagou"
      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const ProductsScreen()));
      await _pumpUntilLoaded(tester);

      final btnBaixa = find.byKey(const Key('btn_dar_baixa_produto_prod_pend_1'));
      await tester.ensureVisible(btnBaixa);
      await tester.tap(btnBaixa);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('input_baixa_qtd')), '2');
      await tester.enterText(find.byKey(const Key('input_baixa_cliente')), 'Maria Oliveira');
      await tester.tap(find.byKey(const Key('chip_baixa_pendente')));
      await tester.pumpAndSettle();

      expect(find.text('Registrar Pendente'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      await _waitDialogClose(tester);

      final prodDepois = await tester.runAsync(() => DbHelper.getById('produtos', 'prod_pend_1'));
      expect((prodDepois?['estoqueProntoUnidades'] as num).toInt(), 3); // 5 - 2

      final movsAntes = (await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa')))!;
      expect(movsAntes, hasLength(1));
      final movId = movsAntes.first['id'].toString();
      expect(movsAntes.first['status'], 'PENDENTE');
      expect((movsAntes.first['valor'] as num).toDouble(), closeTo(160.0, 0.01));
      expect(movsAntes.first['descricao'], contains('Maria Oliveira'));

      // Payback / Resultado Operacional NÃO deve somar item ainda pendente
      final paybackAntes = FinanceAnalyticsService.computeRealPayback(
        vendas: const [],
        movimentacoes: movsAntes,
        avarias: const [],
        filamentos: const [],
        insumos: const [],
        impressoras: const [],
      );
      expect(paybackAntes.resultadoOperacionalLiquido, 0.0);

      // 2) Abrir FinanceScreen: em TODOS não aparece e saldo do caixa continua R$ 0,00; em PENDENTES aparece completo
      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const FinanceScreen()));
      await _pumpUntilLoaded(tester);

      // Hero card saldo permanece R$ 0,00 e A Receber mostra R$ 160,00
      expect(
        find.descendant(of: find.byKey(const Key('card_finance_hero')), matching: find.textContaining('0,00')),
        findsWidgets,
      );
      expect(find.textContaining('160,00'), findsWidgets);

      // Rola até o chip Pendentes e verifica o contador
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('chip_extrato_PENDENTES')),
        220,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      // Em TODOS (ativo por padrão), o lançamento PENDENTE não entra no extrato pago
      expect(find.byKey(Key('tile_mov_$movId')), findsNothing);

      // Troca para PENDENTES
      await tester.tap(find.byKey(const Key('chip_extrato_PENDENTES')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('banner_pendentes_pagamento')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(Key('tile_mov_$movId')),
        180,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(Key('tile_mov_$movId')), findsOneWidget);
      expect(find.text('Cliente: Maria Oliveira'), findsOneWidget);
      expect(find.byKey(Key('btn_pagar_mov_$movId')), findsOneWidget);

      // Abre menu Kebab (⋮) e verifica todas as opções (incluindo Cliente pagou, Ver detalhes, Editar, Excluir)
      await tester.tap(find.byKey(Key('menu_mov_$movId')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('menu_pagar_mov_$movId')), findsOneWidget);
      expect(find.text('Ver detalhes'), findsOneWidget);
      expect(find.text('Editar lançamento'), findsOneWidget);
      expect(find.text('Excluir lançamento'), findsOneWidget);

      // Confirma pagamento via menu Kebab ("Cliente pagou (Confirmar)")
      await tester.tap(find.byKey(Key('menu_pagar_mov_$movId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_confirmar_pagar_mov')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_confirmar_pagar_mov')));
      await _waitDialogClose(tester);
      await _pumpUntilLoaded(tester);

      // Agora no banco virou PAGO
      final movDepois = await tester.runAsync(() => DbHelper.getById('movimentacoes_caixa', movId));
      expect(movDepois?['status'], 'PAGO');

      // Saiu de PENDENTES e aparece em TODOS
      expect(find.byKey(Key('tile_mov_$movId')), findsNothing);
      final chipTodos = find.byKey(const Key('chip_extrato_TODOS'), skipOffstage: false);
      await tester.ensureVisible(chipTodos);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_extrato_TODOS')));
      await tester.pumpAndSettle();
      final tileMov = find.byKey(Key('tile_mov_$movId'), skipOffstage: false);
      if (tileMov.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          find.byKey(Key('tile_mov_$movId')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
      } else {
        await tester.ensureVisible(tileMov);
      }
      await tester.pumpAndSettle();
      expect(find.byKey(Key('tile_mov_$movId')), findsOneWidget);
    });

    testWidgets(
        'Dar Baixa de Peça (Já Pagou), Conjunto (Pendente) e Insumo (Pendente) registram cliente e status corretos',
        (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('produtos', {
          'id': 'prod_pago_1',
          'nome': 'Chaveiro Coruja',
          'estoqueProntoUnidades': 10,
          'precoVendaSugerido': 20.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({'custoBaseUnitario': 5.0}),
        });
        await DbHelper.insert('produtos', {
          'id': 'kit_pend_1',
          'nome': 'Kit 2 Corujas',
          'estoqueProntoUnidades': 5,
          'precoVendaSugerido': 35.0,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({
            'isKit': true,
            'custoTotalKit': 10.0,
            'custoBaseUnitario': 10.0,
            'kitItems': [
              {'produtoId': 'prod_pago_1', 'nome': 'Chaveiro Coruja', 'quantidade': 2, 'precoUnitario': 20.0},
            ],
          }),
        });
        await DbHelper.insert('insumos', {
          'id': 'ins_pend_1',
          'nome': 'Base LED',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 10,
          'quantidadeAtual': 10,
          'precoPacotePago': 100.0,
          'precoVendaAvulso': 25.0,
        });
      });

      // 1) Peça 3D com Já Pagou + nome do cliente -> entra PAGO no caixa
      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const ProductsScreen()));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.byKey(const Key('btn_dar_baixa_produto_prod_pago_1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('input_baixa_cliente')), 'João Pedro');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirmar_baixa_catalogo')));
      await _waitDialogClose(tester);

      // 2) Conjunto/Kit como Pendente + cliente via serviço/modal
      await tester.runAsync(() async {
        final kit = (await DbHelper.getById('produtos', 'kit_pend_1'))!;
        await BundleService.registrarBaixaConjunto(
          kitProduto: kit,
          quantidadeKits: 1,
          tipoBaixa: 'VENDA',
          valorUnitarioKit: 35.0,
          clienteNome: 'Ana Clara',
          statusPagamento: 'PENDENTE',
        );
        await DbHelper.darBaixaManualInsumo(
          insumoId: 'ins_pend_1',
          insumoNome: 'Base LED',
          quantidade: 2,
          registrarVendaNoCaixa: true,
          valorVendaTotal: 50.0,
          observacoes: 'Catálogo',
          clienteNome: 'Lucas Lima',
          statusPagamento: 'PENDENTE',
        );
      });

      final movs = (await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa')))!;
      expect(movs, hasLength(3));
      final movPago = movs.firstWhere((m) => m['descricao'].toString().contains('João Pedro'));
      final movKitPend = movs.firstWhere((m) => m['descricao'].toString().contains('Ana Clara'));
      final movInsPend = movs.firstWhere((m) => m['descricao'].toString().contains('Lucas Lima'));

      expect(movPago['status'], 'PAGO');
      expect((movPago['valor'] as num).toDouble(), closeTo(20.0, 0.01));
      expect(movKitPend['status'], 'PENDENTE');
      expect((movKitPend['valor'] as num).toDouble(), closeTo(35.0, 0.01));
      expect(movInsPend['status'], 'PENDENTE');
      expect((movInsPend['valor'] as num).toDouble(), closeTo(50.0, 0.01));

      // Apenas a venda PAGA (R$ 20) entra no resultado operacional!
      final payback = FinanceAnalyticsService.computeRealPayback(
        vendas: const [],
        movimentacoes: movs,
        avarias: const [],
        filamentos: const [],
        insumos: (await tester.runAsync(() => DbHelper.getAll('insumos')))!,
        impressoras: const [],
      );
      expect(payback.resultadoOperacionalLiquido, closeTo(20.0, 0.01));
      expect(payback.insumos['ins_pend_1']?.vendasVinculadas, 0);
    });
  });

  // ===========================================================================
  // GRUPO 12: PARCELAMENTO DE COMPRAS NO ESTOQUE, GASTOS/INVESTIMENTOS E SYNC
  // ===========================================================================
  group('12. Novo Recurso — Parcelamento no Estoque, Gastos/Investimentos e Sync Financeiro', () {
    test('StockPurchaseFinanceService calcula parcelas sem perda de centavos e ajusta fim de mês', () {
      // 31/01 + 1 mês -> 28/02 (ano não bissexto) e 29/02 (ano bissexto 2028)
      expect(
        StockPurchaseFinanceService.addMonthsSafe(DateTime(2027, 1, 31), 1),
        DateTime(2027, 2, 28),
      );
      expect(
        StockPurchaseFinanceService.addMonthsSafe(DateTime(2028, 1, 31), 1),
        DateTime(2028, 2, 29),
      );

      // R$ 100 em 3x -> 33.33 + 33.33 + 33.34 == 100.00
      final refHoje = DateTime(2026, 6, 15, 12);
      final parcelas = StockPurchaseFinanceService.buildInstallments(
        valorTotal: 100.0,
        dataCompra: DateTime(2026, 6, 15, 12),
        parcelas: 3,
        referenciaHoje: refHoje,
      );
      expect(parcelas, hasLength(3));
      expect(parcelas[0].valor, closeTo(33.33, 0.001));
      expect(parcelas[1].valor, closeTo(33.33, 0.001));
      expect(parcelas[2].valor, closeTo(33.34, 0.001));
      final soma = parcelas.fold<double>(0.0, (s, p) => s + p.valor);
      expect(soma, closeTo(100.0, 0.001));

      // Parcela 1 até hoje = PAGO; parcelas 2 e 3 (meses futuros) = PENDENTE
      expect(parcelas[0].status, 'PAGO');
      expect(parcelas[1].status, 'PENDENTE');
      expect(parcelas[2].status, 'PENDENTE');
    });

    test('registrarCompraNoFinanceiro, findUnregisteredStockPurchases e summarizeExpensesAndInstallments', () async {
      await DbHelper.limparTodosDados();
      final hoje = DateTime(2026, 6, 15, 12);

      await DbHelper.insert('filamentos', {
        'id': 'fil_parc_1',
        'marca': '3DLab',
        'material': 'PLA',
        'corNome': 'Azul Royal',
        'pesoInicialGramas': 1000.0,
        'pesoAtualGramas': 1000.0,
        'precoPago': 150.0,
        'dataCompra': hoje.toIso8601String(),
        'parcelas': 3,
      });
      await DbHelper.insert('insumos', {
        'id': 'ins_parc_1',
        'nome': 'Ímãs Neodímio',
        'categoria': 'ACESSORIO',
        'quantidadeComprada': 100,
        'quantidadeAtual': 100,
        'precoPacotePago': 60.0,
        'dataCompra': hoje.toIso8601String(),
        'parcelas': 1,
      });
      await DbHelper.insert('impressoras', {
        'id': 'imp_parc_1',
        'nome': 'Bambu Lab A1',
        'potenciaWatts': 160,
        'valorAquisicao': 3000.0,
        'vidaUtilHoras': 4000,
        'custoManutencaoHora': 0.85,
        'dataCompra': hoje.toIso8601String(),
        'parcelas': 10,
      });

      // Antes de lançar, todos os 3 itens aparecem como não lançados
      final antes = StockPurchaseFinanceService.findUnregisteredStockPurchases(
        filamentos: await DbHelper.getAll('filamentos'),
        insumos: await DbHelper.getAll('insumos'),
        impressoras: await DbHelper.getAll('impressoras'),
        movimentacoes: await DbHelper.getAll('movimentacoes_caixa'),
      );
      expect(antes, hasLength(3));

      // Lança filamento (3x de 50), insumo (1x de 60) e impressora (10x de 300) + venda paga (R$ 500) + energia (R$ 40)
      final resFil = await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
        itemTipo: 'FILAMENTO',
        itemId: 'fil_parc_1',
        tituloItem: '3DLab Azul Royal (PLA)',
        valorTotal: 150.0,
        dataCompra: hoje,
        parcelas: 3,
        referenciaHoje: hoje,
      );
      expect(resFil.totalParcelas, 3);
      expect(resFil.pagasAgora, 1);
      expect(resFil.futuras, 2);

      // Re-registrar o mesmo filamento substitui sem duplicar
      await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
        itemTipo: 'FILAMENTO',
        itemId: 'fil_parc_1',
        tituloItem: '3DLab Azul Royal (PLA)',
        valorTotal: 150.0,
        dataCompra: hoje,
        parcelas: 3,
        referenciaHoje: hoje,
      );

      await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
        itemTipo: 'INSUMO',
        itemId: 'ins_parc_1',
        tituloItem: 'Ímãs Neodímio (100 un)',
        valorTotal: 60.0,
        dataCompra: hoje,
        parcelas: 1,
        referenciaHoje: hoje,
      );
      await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
        itemTipo: 'IMPRESSORA',
        itemId: 'imp_parc_1',
        tituloItem: 'Bambu Lab A1',
        valorTotal: 3000.0,
        dataCompra: hoje,
        parcelas: 10,
        referenciaHoje: hoje,
      );
      await DbHelper.insert('movimentacoes_caixa', {
        'id': 'mov_venda_ok',
        'tipo': 'ENTRADA',
        'categoria': 'VENDA',
        'descricao': 'Venda Direta',
        'valor': 500.0,
        'dataMovimentacao': hoje.toIso8601String(),
        'status': 'PAGO',
      });
      await DbHelper.insert('movimentacoes_caixa', {
        'id': 'mov_energia_ok',
        'tipo': 'SAIDA_DESPESA',
        'categoria': 'ENERGIA',
        'descricao': 'Conta de Luz',
        'valor': 40.0,
        'dataMovimentacao': hoje.toIso8601String(),
        'status': 'PAGO',
      });

      final movs = await DbHelper.getAll('movimentacoes_caixa');
      // 3 (filamento) + 1 (insumo) + 10 (impressora) + 2 (venda + energia) = 16 (zero duplicatas!)
      expect(movs, hasLength(16));

      // Agora nenhum item do estoque está sem lançamento
      final depois = StockPurchaseFinanceService.findUnregisteredStockPurchases(
        filamentos: await DbHelper.getAll('filamentos'),
        insumos: await DbHelper.getAll('insumos'),
        impressoras: await DbHelper.getAll('impressoras'),
        movimentacoes: movs,
      );
      expect(depois, isEmpty);

      // Resumo separa corretamente gastos de estoque, despesas operacionais, investimentos CAPEX e parcelas futuras
      final breakdown = StockPurchaseFinanceService.summarizeExpensesAndInstallments(
        movimentacoesPeriodo: movs,
        todasMovimentacoes: movs,
      );
      expect(breakdown.entradas, closeTo(500.0, 0.01));
      expect(breakdown.gastosFilamentos, closeTo(50.0, 0.01)); // 1ª parcela de 3x
      expect(breakdown.gastosInsumos, closeTo(60.0, 0.01)); // à vista
      expect(breakdown.despesasOperacionais, closeTo(40.0, 0.01)); // energia
      expect(breakdown.investimentosMaquinas, closeTo(300.0, 0.01)); // 1ª parcela de 10x
      // Resultado operacional (sem máquinas): 500 - (50 + 60 + 40) = 350
      expect(breakdown.resultadoOperacional, closeTo(350.0, 0.01));
      // Saldo geral do caixa (com máquinas): 500 - 450 = 50
      expect(breakdown.saldoGeralCaixa, closeTo(50.0, 0.01));
      // A pagar (futuras): 2*50 (filamento) + 9*300 (impressora) = 2800 em 11 parcelas ao longo de 9 meses
      expect(breakdown.totalAPagar, closeTo(2800.0, 0.01));
      expect(breakdown.quantidadeAPagar, 11);
      expect(breakdown.compromissosPorMes, hasLength(9));
      expect(breakdown.compromissosPorMes.first.label, 'Jul/2026');
      expect(breakdown.compromissosPorMes.first.total, closeTo(350.0, 0.01)); // 50 filamento + 300 impressora

      // Relatórios CSV e PDF incluem o detalhamento completo e parcelas futuras
      final csv = FinanceReportService.buildMonthlyCsv(
        movimentacoes: movs.where((m) => m['status'] != 'PENDENTE').toList(),
        periodoLabel: 'Todo o Período',
        totalEntradas: breakdown.entradas,
        totalSaidas: breakdown.totalSaidasEfetivadas,
        totalAvarias: 0.0,
        breakdown: breakdown,
      );
      expect(csv, contains('Gastos com Filamentos'));
      expect(csv, contains('Investimentos (Impressoras)'));
      expect(csv, contains('Parcelas Futuras por Mes'));
      expect(csv, contains('Jul/2026'));

      final pdfBytes = await FinanceReportService.buildMonthlyPdfBytes(
        periodoLabel: 'Todo o Período',
        movimentacoes: movs.where((m) => m['status'] != 'PENDENTE').toList(),
        avarias: const [],
        totalEntradas: breakdown.entradas,
        totalSaidas: breakdown.totalSaidasEfetivadas,
        investimentoMaquinas: 3000.0,
        totalEntradasHistorico: 350.0,
        breakdown: breakdown,
      );
      expect(pdfBytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
      final pdfText = _extractPdfText(pdfBytes);
      expect(pdfText, contains('Detalhamento de Gastos'));
      expect(pdfText, contains('Parcelas Futuras'));
    });

    testWidgets(
        'E2E: cadastrar filamento parcelado em 3x lança 1ª parcela no Caixa e 2 futuras em Pendentes com Paguei Parcela',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() => DbHelper.limparTodosDados());

      // 1) Abre FilamentsScreen e cadastra filamento de R$ 150 em 3x
      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const FilamentsScreen()));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Bambu Lab');
      await tester.enterText(find.byType(TextFormField).at(1), 'PLA Basic');
      await tester.enterText(find.byType(TextFormField).at(2), 'Verde Esmeralda');
      await tester.enterText(find.byType(TextFormField).at(3), '1000');
      await tester.enterText(find.byType(TextFormField).at(4), '150');
      await tester.pumpAndSettle();

      // Seleciona 3x no dropdown de parcelamento
      final dropParcelas = find.byKey(const Key('dropdown_parcelas_estoque'));
      await tester.ensureVisible(dropParcelas);
      await tester.tap(dropParcelas);
      await tester.pumpAndSettle();
      await tester.tap(find.text('3x mensal').last);
      await tester.pumpAndSettle();

      // Confirma que a prévia exibe 3x de R$ 50,00/mês
      expect(find.textContaining('50,00'), findsWidgets);

      await tester.tap(find.text('Salvar Carretel'));
      await _waitDialogClose(tester);
      await _pumpUntilLoaded(tester);

      // Verifica SQLite: 1 filamento com parcelas=3 e 3 lançamentos no caixa (1 PAGO + 2 PENDENTE)
      final fils = (await tester.runAsync(() => DbHelper.getAll('filamentos')))!;
      expect(fils, hasLength(1));
      expect(fils.first['parcelas'], 3);
      expect(fils.first['dataCompra'], isNotNull);

      final movs = (await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa')))!;
      expect(movs, hasLength(3));
      expect(movs.where((m) => m['status'] == 'PAGO'), hasLength(1));
      expect(movs.where((m) => m['status'] == 'PENDENTE'), hasLength(2));

      // 2) Abre FinanceScreen e verifica Detalhamento de Gastos, Parcelas Futuras e Paguei Parcela
      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const FinanceScreen()));
      await _pumpUntilLoaded(tester);

      final vScroll = find.byType(Scrollable).first;

      await tester.scrollUntilVisible(
        find.byKey(const Key('card_detalhamento_gastos')),
        220,
        scrollable: vScroll,
      );
      expect(find.byKey(const Key('card_detalhamento_gastos')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('card_parcelas_futuras_mes')),
        220,
        scrollable: vScroll,
      );
      expect(find.byKey(const Key('card_parcelas_futuras_mes')), findsOneWidget);
      // Nenhum item fora do financeiro
      expect(find.byKey(const Key('card_sync_compras_estoque')), findsNothing);

      // Vai para aba Pendentes do extrato e confirma pagamento da primeira parcela futura
      await tester.scrollUntilVisible(
        find.byKey(const Key('chip_extrato_PENDENTES')),
        220,
        scrollable: vScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chip_extrato_PENDENTES')));
      await tester.pumpAndSettle();

      final parcelaPendente = movs.firstWhere((m) => m['status'] == 'PENDENTE');
      final movId = parcelaPendente['id'].toString();
      await tester.scrollUntilVisible(
        find.byKey(Key('btn_pagar_mov_$movId')),
        220,
        scrollable: vScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Paguei Parcela'), findsWidgets);
      expect(find.text('Cliente Pagou'), findsNothing);

      await tester.tap(find.byKey(Key('btn_pagar_mov_$movId')));
      await tester.pumpAndSettle();

      expect(find.text('Confirmar Pagamento'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_pagar_mov')));
      await _waitDialogClose(tester);
      await _pumpUntilLoaded(tester);

      final movsApos = (await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa')))!;
      expect(movsApos.where((m) => m['status'] == 'PAGO'), hasLength(2));
      expect(movsApos.where((m) => m['status'] == 'PENDENTE'), hasLength(1));
    });

    testWidgets(
        'E2E: FinanceScreen exibe banner para sincronizar compras antigas do Estoque e lança sem duplicar',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'fil_antigo_1',
          'marca': 'Voolt3D',
          'material': 'PLA',
          'corNome': 'Vermelho',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 600.0,
          'precoPago': 120.0,
        });
        await DbHelper.insert('impressoras', {
          'id': 'imp_antiga_1',
          'nome': 'Bambu A1 Mini',
          'potenciaWatts': 150,
          'valorAquisicao': 2400.0,
          'vidaUtilHoras': 4000,
          'custoManutencaoHora': 0.85,
        });
      });

      await tester.pumpWidget(MaterialApp(theme: ThemeService.darkTheme, home: const FinanceScreen()));
      await _pumpUntilLoaded(tester);

      final vScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('card_sync_compras_estoque')),
        220,
        scrollable: vScroll,
      );
      // Banner de sincronização aparece com os 2 itens não lançados
      expect(find.byKey(const Key('card_sync_compras_estoque')), findsOneWidget);
      expect(find.textContaining('2 compra(s) do Estoque fora do Financeiro'), findsOneWidget);

      final btnAbrirSync = find.byKey(const Key('btn_abrir_sync_estoque_financeiro'));
      await tester.ensureVisible(btnAbrirSync);
      await tester.tap(btnAbrirSync);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dialog_sync_estoque_financeiro')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_sync_estoque_financeiro')));
      await _waitDialogClose(tester);
      await _pumpUntilLoaded(tester);

      // Banner desaparece e lançamentos entram corretamente no banco
      expect(find.byKey(const Key('card_sync_compras_estoque')), findsNothing);
      final movs = (await tester.runAsync(() => DbHelper.getAll('movimentacoes_caixa')))!;
      expect(movs, hasLength(2));
      expect(movs.any((m) => m['categoria'] == 'FILAMENTO' && m['tipo'] == 'SAIDA_ESTOQUE'), isTrue);
      expect(movs.any((m) => m['categoria'] == 'IMPRESSORA' && m['tipo'] == 'SAIDA_INVESTIMENTO'), isTrue);
    });
  });
}
