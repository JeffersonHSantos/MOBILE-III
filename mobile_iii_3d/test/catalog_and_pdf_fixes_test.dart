import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/home/screens/home_screen.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/public_quote_screen.dart';
import 'package:mobile_iii_3d/services/bundle_service.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:mobile_iii_3d/services/public_quote_service.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:mobile_iii_3d/widgets/app_ui.dart';
import 'package:mobile_iii_3d/widgets/project_photo_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final Uint8List _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Extrai as streams descomprimidas (FlateDecode) e reconstrói o texto visível renderizado no PDF.
({String rawStreams, String visibleText}) _inspectPdfContent(Uint8List pdfBytes) {
  final streamBuf = StringBuffer();
  final streamMarker = ascii.encode('stream');
  final endStreamMarker = ascii.encode('endstream');
  int pos = 0;
  while (pos < pdfBytes.length) {
    final start = _indexOfBytes(pdfBytes, streamMarker, pos);
    if (start < 0) break;
    int dataStart = start + streamMarker.length;
    if (dataStart < pdfBytes.length && pdfBytes[dataStart] == 13) dataStart++;
    if (dataStart < pdfBytes.length && pdfBytes[dataStart] == 10) dataStart++;
    final end = _indexOfBytes(pdfBytes, endStreamMarker, dataStart);
    if (end < 0) break;
    int dataEnd = end;
    while (dataEnd > dataStart && (pdfBytes[dataEnd - 1] == 10 || pdfBytes[dataEnd - 1] == 13)) {
      dataEnd--;
    }
    final slice = pdfBytes.sublist(dataStart, dataEnd);
    try {
      final decoded = zlib.decode(slice);
      streamBuf.writeln(latin1.decode(decoded, allowInvalid: true));
    } catch (_) {
      // Stream não comprimida ou imagem
    }
    pos = end + endStreamMarker.length;
  }
  final rawStreams = streamBuf.toString();
  final tokens = <String>[];
  for (final m in RegExp(r'\[\(([^)]*)\)\]TJ').allMatches(rawStreams)) {
    final t = m.group(1)!.replaceAll(r'\(', '(').replaceAll(r'\)', ')');
    tokens.add(t);
  }
  return (rawStreams: rawStreams, visibleText: tokens.join(' '));
}

int _indexOfBytes(Uint8List haystack, List<int> needle, int start) {
  outer:
  for (int i = start; i <= haystack.length - needle.length; i++) {
    for (int j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}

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
    PricingDraftState.reset();
  });

  group('1. PDF Executivo: corpo completo e valores sempre visíveis', () {
    test('buildPdfBytes gera corpo completo com valores, especificações e sem Infinity/NaN', () async {
      await CompanySettingsService.save(
        empresaNome: 'Studio Teste 3D',
        logoBytes: _validPng,
        socials: {
          'instagram': const SocialNetworkEntry(
            key: 'instagram',
            label: 'Instagram',
            placeholder: '@studio',
            enabled: true,
            handle: '@studioteste3d',
          ),
          'whatsapp': const SocialNetworkEntry(
            key: 'whatsapp',
            label: 'WhatsApp',
            placeholder: '(11) 99999-9999',
            enabled: true,
            handle: '(11) 99999-8888',
          ),
        },
      );

      final singlePdf = await QuoteExportService.buildPdfBytes(
        QuoteExportData(
          projeto: 'Luminaria Lua 3D',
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

      final singleInfo = _inspectPdfContent(singlePdf);
      expect(singleInfo.rawStreams, isNot(contains('Infinity')));
      expect(singleInfo.rawStreams, isNot(contains('NaN')));
      expect(singleInfo.visibleText, contains('Studio Teste 3D'));
      expect(singleInfo.visibleText, contains('Luminaria Lua 3D'));
      expect(singleInfo.visibleText, contains('MATERIAL / CORES'));
      expect(singleInfo.visibleText, contains('PLA Branco Perolado 180g'));
      expect(singleInfo.visibleText, contains('149,90'));
      expect(singleInfo.visibleText, contains('@studioteste3d'));

      final kitPdf = await QuoteExportService.buildPdfBytes(
        QuoteExportData(
          projeto: 'Kit Presepio Completo',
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

      final kitInfo = _inspectPdfContent(kitPdf);
      expect(kitInfo.rawStreams, isNot(contains('Infinity')));
      expect(kitInfo.rawStreams, isNot(contains('NaN')));
      expect(kitInfo.visibleText, contains('Kit Presepio Completo'));
      expect(kitInfo.visibleText, contains('Anjo 3D'));
      expect(kitInfo.visibleText, contains('Estrela Guia'));
      expect(kitInfo.visibleText, contains('199,90'));
      expect(kitInfo.visibleText, contains('240,00'));

      // Item de catálogo (Mini Jesus feito em lote de 27, precificado a R$ 14,99)
      final catalogPdf = await QuoteExportService.buildPdfBytes(
        QuoteExportData(
          projeto: 'Mini Jesus',
          materiaisResumo: 'ELEGOO - BRANCO (PLA MATTE), ELEGOO - BEGE (PLA BASIC)',
          tempoMinutos: 85,
          valorFinal: 14.99,
          canalNome: 'Venda Direta / Pix',
          formaPagamento: 'Pix',
          quantidadePecas: 1,
          alturaMm: 54.6,
          thumbnailBytes: _validPng,
          isCatalogItem: true,
          estoqueDisponivel: 27,
        ),
      );

      final catalogInfo = _inspectPdfContent(catalogPdf);
      expect(catalogInfo.rawStreams, isNot(contains('Infinity')));
      expect(catalogInfo.rawStreams, isNot(contains('NaN')));
      expect(catalogInfo.visibleText, contains('Mini Jesus'));
      expect(catalogInfo.visibleText, contains('VALOR DO PRODUTO'));
      expect(catalogInfo.visibleText, contains('14,99'));
      expect(catalogInfo.visibleText, contains('Em estoque: 27 un'));
      expect(catalogInfo.visibleText, isNot(contains('Lote:')));
      expect(catalogInfo.visibleText, isNot(contains('404,73')));

      // Exporta PDFs para inspeção visual se a variável de ambiente estiver definida
      final dumpDir = Platform.environment['DUMP_TEST_PDF_DIR'];
      if (dumpDir != null && dumpDir.isNotEmpty) {
        Directory(dumpDir).createSync(recursive: true);
        File('$dumpDir/single_quote.pdf').writeAsBytesSync(singlePdf);
        File('$dumpDir/kit_quote.pdf').writeAsBytesSync(kitPdf);
        File('$dumpDir/catalog_mini_jesus.pdf').writeAsBytesSync(catalogPdf);
      }
    });
  });

  group('2. Baixa automática de filamentos ao salvar e dar entrada no Catálogo', () {
    testWidgets('Salvar item em lote (27x Mini Jesus) no catálogo desconta filamentos e insumos do estoque', (tester) async {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final filBrancoId = 'fil_branco_$stamp';
      final filVermelhoId = 'fil_vermelho_$stamp';
      final insumoId = 'ins_argola_$stamp';

      await tester.runAsync(() async {
        await DbHelper.database;
        for (final p in await DbHelper.getAll('produtos')) {
          await DbHelper.delete('produtos', p['id']);
        }
        await DbHelper.insert('filamentos', {
          'id': filBrancoId,
          'marca': 'ELEGOO',
          'material': 'PLA MATTE',
          'corNome': 'BRANCO',
          'corHex': '#FFFFFF',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 115.46,
        });
        await DbHelper.insert('filamentos', {
          'id': filVermelhoId,
          'marca': 'MASTERPRINT',
          'material': 'PLA HP',
          'corNome': 'VERMELHO',
          'corHex': '#DC2626',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 1000.0,
          'precoPago': 113.01,
        });
        await DbHelper.insert('insumos', {
          'id': insumoId,
          'nome': 'Argola Chaveiro',
          'categoria': 'ACESSORIO',
          'quantidadeComprada': 100,
          'quantidadeAtual': 100,
          'precoPacotePago': 40.0,
        });
      });

      PricingDraftState.reset();
      PricingDraftState.hasDraft = true;
      PricingDraftState.nomeItem = 'Mini Jesus';
      PricingDraftState.pecasNaMesa = '27';
      PricingDraftState.tempoImpressao = '38:31';
      PricingDraftState.tempoMaoDeObra = '10';
      PricingDraftState.filamentosSlots = [
        FilamentCostItem(
          filamentoId: filBrancoId,
          nomeCor: 'ELEGOO - BRANCO',
          material: 'PLA MATTE',
          precoPorQuilo: 115.46,
          pesoGramas: 150.66,
          slotAms: 1,
          colorHex: '#FFFFFF',
        ),
        FilamentCostItem(
          filamentoId: filVermelhoId,
          nomeCor: 'MASTERPRINT - VERMELHO',
          material: 'PLA HP',
          precoPorQuilo: 113.01,
          pesoGramas: 65.95,
          slotAms: 2,
          colorHex: '#DC2626',
        ),
      ];
      PricingDraftState.insumosAdicionados = [
        InsumoCostItem(
          insumoId: insumoId,
          nome: 'Argola Chaveiro',
          custoUnitario: 0.40,
          quantidade: 27,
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
        if (find.byKey(const Key('chk_baixa_filamento_catalogo')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      // Estoque pronto deve vir pré-preenchido com 27 (quantidade da mesa) e checkbox de baixa marcado
      expect(find.byKey(const Key('chk_baixa_filamento_catalogo')), findsOneWidget);
      final estoqueWidget = tester.widget<TextFormField>(
        find.byKey(const Key('input_catalogo_estoque_pronto')),
      );
      expect(estoqueWidget.controller?.text, '27');

      await tester.tap(find.byKey(const Key('btn_confirmar_salvar_catalogo')));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();

      final brancoDepois = await tester.runAsync(() => DbHelper.getById('filamentos', filBrancoId));
      final vermelhoDepois = await tester.runAsync(() => DbHelper.getById('filamentos', filVermelhoId));
      final insumoDepois = await tester.runAsync(() => DbHelper.getById('insumos', insumoId));
      final produtos = await tester.runAsync(() => DbHelper.getAll('produtos'));

      expect((brancoDepois?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(849.34, 0.01));
      expect((vermelhoDepois?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(934.05, 0.01));
      expect((insumoDepois?['quantidadeAtual'] as num?)?.toInt(), 73);
      final prodSalvo = produtos!.firstWhere((p) => p['nome'] == 'Mini Jesus');
      expect((prodSalvo['estoqueProntoUnidades'] as num?)?.toInt(), 27);

      // Agora testa Dar Entrada no catálogo (+27 un = 1 nova mesa completa -> baixa novamente)
      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      final btnEntrada = find.byKey(Key('btn_dar_entrada_produto_${prodSalvo['id']}'));
      await tester.ensureVisible(btnEntrada);
      await tester.tap(btnEntrada);
      for (int i = 0; i < 20; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byKey(const Key('chk_baixa_filamento_entrada_catalogo')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chk_baixa_filamento_entrada_catalogo')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_entrada_catalogo')));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();

      final brancoAposEntrada = await tester.runAsync(() => DbHelper.getById('filamentos', filBrancoId));
      final vermelhoAposEntrada = await tester.runAsync(() => DbHelper.getById('filamentos', filVermelhoId));
      final prodAposEntrada = await tester.runAsync(() => DbHelper.getById('produtos', prodSalvo['id'].toString()));

      expect((prodAposEntrada?['estoqueProntoUnidades'] as num?)?.toInt(), 54);
      expect((brancoAposEntrada?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(698.68, 0.01));
      expect((vermelhoAposEntrada?['pesoAtualGramas'] as num?)?.toDouble(), closeTo(868.10, 0.01));
    });
  });

  group('3. Renomear itens no Catálogo', () {
    testWidgets('ProductsScreen permite renomear item e sincroniza nome dentro de Conjuntos', (tester) async {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final prodId = 'prod_rename_$stamp';
      final kitId = 'kit_rename_$stamp';

      await tester.runAsync(() async {
        await DbHelper.database;
        for (final p in await DbHelper.getAll('produtos')) {
          await DbHelper.delete('produtos', p['id']);
        }
        await DbHelper.insert('produtos', {
          'id': prodId,
          'nome': 'HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27',
          'precoVendaSugerido': 14.99,
          'tempoImpressaoMinutos': 2311,
          'estoqueProntoUnidades': 27,
          'quantidadePecasNaMesa': 27,
        });
        await DbHelper.insert('produtos', {
          'id': kitId,
          'nome': 'Kit Especial',
          'precoVendaSugerido': 29.90,
          'tempoImpressaoMinutos': 120,
          'estoqueProntoUnidades': 5,
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode({
            'isKit': true,
            'kitItems': [
              {
                'produtoId': prodId,
                'nome': 'HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27',
                'quantidade': 2,
                'precoUnitario': 14.99,
              },
            ],
          }),
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      expect(find.text('HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27'), findsOneWidget);

      final menuBtn = find.byKey(Key('menu_acoes_produto_$prodId'));
      await tester.ensureVisible(menuBtn);
      await tester.tap(menuBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Renomear'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('input_novo_nome_produto')), 'Mini Jesus');
      await tester.tap(find.byKey(const Key('btn_confirmar_renomear_produto')));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      expect(find.text('Mini Jesus'), findsOneWidget);
      expect(find.text('HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27'), findsNothing);

      final prodDepois = await tester.runAsync(() => DbHelper.getById('produtos', prodId));
      final kitDepois = await tester.runAsync(() => DbHelper.getById('produtos', kitId));
      expect(prodDepois?['nome'], 'Mini Jesus');
      final kitItems = BundleService.extractPublicKitItems(kitDepois!);
      expect(kitItems.first.nome, 'Mini Jesus');
    });
  });

  group('4. Compartilhamento de item do catálogo em lote (valor unitário + estoque)', () {
    test('WhatsApp e Link offline exibem valor unitário (14,99) e estoque sem quantidade/total de lote', () {
      const dataEstoqueAlto = QuoteExportData(
        projeto: 'Mini Jesus',
        materiaisResumo: 'ELEGOO - BRANCO (PLA MATTE), ELEGOO - BEGE (PLA BASIC)',
        tempoMinutos: 85,
        valorFinal: 14.99,
        canalNome: 'Venda Direta / Pix',
        formaPagamento: 'Pix',
        quantidadePecas: 1,
        isCatalogItem: true,
        estoqueDisponivel: 27,
      );

      final msgAlto = QuoteExportService.buildWhatsAppMessage(dataEstoqueAlto);
      expect(msgAlto, contains('14,99'));
      expect(msgAlto, contains('27 unidades disponíveis'));
      expect(msgAlto, isNot(contains('*Quantidade:*')));
      expect(msgAlto, isNot(contains('404,73')));

      const dataEstoqueBaixo = QuoteExportData(
        projeto: 'Mini Jesus',
        materiaisResumo: 'ELEGOO - BRANCO (PLA MATTE)',
        tempoMinutos: 85,
        valorFinal: 14.99,
        canalNome: 'Venda Direta / Pix',
        formaPagamento: 'Pix',
        quantidadePecas: 1,
        isCatalogItem: true,
        estoqueDisponivel: 2,
      );
      final msgBaixo = QuoteExportService.buildWhatsAppMessage(dataEstoqueBaixo);
      expect(msgBaixo, contains('2 unidades disponíveis (últimas unidades!)'));

      final link = QuoteExportService.buildShareableLink(dataEstoqueBaixo);
      final decoded = PublicQuoteData.fromUri(Uri.parse(link));
      expect(decoded, isNotNull);
      expect(decoded!.isCatalogItem, isTrue);
      expect(decoded.estoqueDisponivel, 2);
      expect(decoded.valorFinal, closeTo(14.99, 0.001));
      expect(decoded.quantidadePecas, 1);
      expect(decoded.valorUnitario, isNull);
    });

    testWidgets('ProductsScreen compartilha item feito em lote (27x) pelo valor unitário (R\$ 14,99) e exibe estoque', (tester) async {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final prodId = 'prod_jesus_lote_$stamp';

      await tester.runAsync(() async {
        await DbHelper.database;
        for (final p in await DbHelper.getAll('produtos')) {
          await DbHelper.delete('produtos', p['id']);
        }
        for (final v in await DbHelper.getAll('vendas')) {
          await DbHelper.delete('vendas', v['id']);
        }
        await DbHelper.insert('produtos', {
          'id': prodId,
          'nome': 'Mini Jesus',
          'tempoImpressaoMinutos': 2311,
          'estoqueProntoUnidades': 27,
          'precoVendaSugerido': 14.99,
          'quantidadePecasNaMesa': 27,
          'fichaTecnicaJson': jsonEncode({
            'resumoMateriais': 'ELEGOO - BRANCO (PLA MATTE) 150.66g, MASTERPRINT - VERMELHO (PLA HP) 65.95g',
            'valorMesaTotal': 404.73,
            'canalNome': 'Venda Direta / Pix',
            'formaPagamento': 'Pix',
          }),
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      final btnEnviar = find.byKey(Key('btn_enviar_orcamento_$prodId'));
      await tester.ensureVisible(btnEnviar);
      await tester.tap(btnEnviar);
      await tester.pumpAndSettle();

      // O menu de compartilhamento deve mostrar R$ 14,99 (e NUNCA R$ 404,73!)
      expect(find.textContaining('14,99'), findsWidgets);
      expect(find.textContaining('404,73'), findsNothing);

      // Ao clicar em Link, o orçamento auto-salvo também grava R$ 14,99 e estoque (sem Qtd: 27 un)
      await tester.tap(find.text('Link'));
      for (int i = 0; i < 20; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.text('Copiar & Fechar').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
      expect(vendas, isNotEmpty);
      final vendaSalva = vendas!.last;
      expect((vendaSalva['valorTotal'] as num).toDouble(), closeTo(14.99, 0.01));
      expect(vendaSalva['observacoes'].toString(), contains('Estoque: 27 un'));
      expect(vendaSalva['observacoes'].toString(), isNot(contains('Qtd: 27')));
    });

    testWidgets('PublicQuoteScreen exibe preço unitário e estoque restante sem bloco de Quantidade', (tester) async {
      const catalogData = PublicQuoteData(
        id: 'QCAT001',
        projeto: 'Mini Jesus',
        materiaisResumo: 'ELEGOO - BRANCO (PLA MATTE), ELEGOO - BEGE (PLA BASIC)',
        tempoMinutos: 85,
        valorFinal: 14.99,
        quantidadePecas: 1,
        formaPagamento: 'Pix',
        isCatalogItem: true,
        estoqueDisponivel: 2,
        empresaNome: 'Studio 3D',
      );

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const PublicQuoteScreen(initialData: catalogData),
      ));
      await tester.pumpAndSettle();

      expect(find.text('VALOR DO PRODUTO'), findsOneWidget);
      expect(find.textContaining('14,99'), findsOneWidget);
      expect(find.byKey(const Key('badge_public_quote_estoque')), findsOneWidget);
      expect(find.text('Últimas 2 un em estoque!'), findsOneWidget);
      expect(find.text('ESTOQUE DISPONÍVEL'), findsOneWidget);
      expect(find.text('Restam poucas unidades!'), findsOneWidget);
      expect(find.text('QUANTIDADE'), findsNothing);
    });
  });

  group('5. UX Mobile, Câmera/Galeria, Seg/Troca=0 e limpeza de redundâncias', () {
    testWidgets('Ícone de foto abre opções de Câmera e Galeria / Arquivos', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ProjectPhotoPickerCard(
              imageBytes: null,
              onChanged: (_) {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_icone_foto_picker')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('opt_foto_camera')), findsOneWidget);
      expect(find.byKey(const Key('opt_foto_galeria')), findsOneWidget);
      expect(find.text('Câmera'), findsOneWidget);
      expect(find.text('Galeria / Arquivos'), findsOneWidget);
    });

    test('Seg/Troca inicia em 0 por padrão na Precificação e no motor de cálculo', () {
      PricingDraftState.reset();
      expect(PricingDraftState.segundosPorTroca, '0');

      final calc = PricingCalculatorService.calculate(
        filamentos: [
          FilamentCostItem(nomeCor: 'PLA', material: 'PLA', precoPorQuilo: 100, pesoGramas: 50),
        ],
        pesoPurgaSuporteGramas: 0,
        quantidadeTrocasFilamento: 10,
        insumos: [],
        tempoImpressaoFatiadorMinutos: 60,
        potenciaWatts: 150,
        valorKwh: 1.0,
        valorAquisicaoImpressora: 2000,
        vidaUtilHoras: 2000,
        custoManutencaoHora: 0.5,
        tempoMaoDeObraMinutos: 0,
        valorHoraMaoDeObra: 25,
        taxaFalhaPercentual: 10,
        margemLucroPercentual: 100,
      );
      expect(calc.tempoAdicionalTrocasMinutos, 0);
      expect(calc.tempoTotalEfetivoMinutos, 60);
    });

    testWidgets('HomeScreen no mobile exibe apenas um cabeçalho/botão Sair e remove Acesso Rápido redundante', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async => await DbHelper.database);

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const HomeScreen(
          user: {
            'id': 'u_mob',
            'nome': 'Jefferson',
            'email': 'jeff@teste.com',
            'provider': 'google',
          },
        ),
      ));
      await _pumpUntilLoaded(tester);

      // Apenas 1 AppBar e apenas 1 botão Sair visível na tela inicial mobile (nunca empilhados!)
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byIcon(Icons.logout_rounded), findsOneWidget);
      // Bloco redundante "Acesso Rápido" removido do Dashboard
      expect(find.text('Acesso Rápido'), findsNothing);
    });

    testWidgets('Mensagens de aviso (SnackBar) exibem botão X para fechar e somem automaticamente rápido', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.darkTheme,
          builder: (context, child) => AppScaffoldMessenger(
            child: child ?? const SizedBox.shrink(),
          ),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    key: const Key('btn_aviso_padrao'),
                    onPressed: () {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Item salvo com sucesso!')),
                      );
                    },
                    child: const Text('Mostrar Aviso'),
                  ),
                  ElevatedButton(
                    key: const Key('btn_aviso_acao'),
                    onPressed: () {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: const Text('Orçamento aprovado!'),
                          action: SnackBarAction(label: 'Ver', onPressed: () {}),
                        ),
                      );
                    },
                    child: const Text('Mostrar Com Ação'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 1) Exibe botão X e fecha imediatamente ao clicar no X
      await tester.tap(find.byKey(const Key('btn_aviso_padrao')));
      await tester.pumpAndSettle();
      expect(find.text('Item salvo com sucesso!'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Item salvo com sucesso!'), findsNothing);

      // 2) Some automaticamente após ~2,8s (antes dos antigos 4s)
      await tester.tap(find.byKey(const Key('btn_aviso_padrao')));
      await tester.pumpAndSettle();
      expect(find.text('Item salvo com sucesso!'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 3200));
      await tester.pumpAndSettle();
      expect(find.text('Item salvo com sucesso!'), findsNothing);

      // 3) Mesmo com SnackBarAction, não fica preso (persist: false) e exibe X
      await tester.tap(find.byKey(const Key('btn_aviso_acao')));
      await tester.pumpAndSettle();
      expect(find.text('Orçamento aprovado!'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 3200));
      await tester.pumpAndSettle();
      expect(find.text('Orçamento aprovado!'), findsNothing);
    });
  });
}
