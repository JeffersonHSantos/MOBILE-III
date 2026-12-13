import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/finance/screens/finance_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/bundle_builder_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/public_quote_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/services/commercial_tools_service.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/delivery_label_service.dart';
import 'package:mobile_iii_3d/services/pdf_share_service.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('1. Open Graph / WhatsApp Preview em web/index.html', () {
    test('contém meta tags og:title, og:description, og:image, og:url e twitter:card', () {
      final html = File('web/index.html').readAsStringSync();
      expect(html, contains('property="og:title"'));
      expect(html, contains('property="og:description"'));
      expect(html, contains('property="og:image"'));
      expect(html, contains('https://mobile-iii-3d.web.app/icons/Icon-512.png'));
      expect(html, contains('property="og:url"'));
      expect(html, contains('name="twitter:card"'));
    });
  });

  group('2. Compartilhamento de PDF para outros aplicativos', () {
    test('formatByteSize formata bytes, KB e MB corretamente', () {
      expect(PdfShareService.formatByteSize(512), '512 B');
      expect(PdfShareService.formatByteSize(25 * 1024), '25 KB');
      expect(PdfShareService.formatByteSize(2 * 1024 * 1024), '2.00 MB');
    });

    testWidgets('deliverPdf exibe ações de Enviar para outro app, Baixar PDF e Imprimir', (tester) async {
      final fakePdf = Uint8List.fromList(utf8.encode('%PDF-1.4 fake pdf bytes'));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => PdfShareService.deliverPdf(
                  ctx,
                  bytes: fakePdf,
                  fileName: 'orcamento_teste.pdf',
                  title: 'Orçamento — Dragão Artic',
                  shareText: 'Segue o PDF do orçamento',
                ),
                child: const Text('Abrir PDF'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir PDF'));
      await tester.pumpAndSettle();

      expect(find.text('Orçamento — Dragão Artic'), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_enviar_app')), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_baixar')), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_imprimir')), findsOneWidget);
    });
  });

  group('3. Cobrança rápida no WhatsApp e alerta de vencimento', () {
    final company = CompanySettings(
      empresaNome: 'Bru e Jeff 3D',
      pixChave: 'pix@bruejeff3d.com.br',
      pixCidade: 'Caxias do Sul',
      infinitePayHandle: r'$bruejeff3d',
      socials: CompanySettingsService.defaultSocials(),
    );

    test('expiringSoonQuotes filtra apenas PENDENTE vencendo hoje ou em até 2 dias', () {
      final now = DateTime(2026, 12, 12, 10, 0);
      final vendas = [
        {
          'id': 'v1',
          'codigoOrcamento': 'ORC-HOJE',
          'statusOrcamento': 'PENDENTE',
          'dataValidade': DateTime(2026, 12, 12, 23, 59).toIso8601String(),
        },
        {
          'id': 'v2',
          'codigoOrcamento': 'ORC-2DIAS',
          'statusOrcamento': 'PENDENTE',
          'dataValidade': DateTime(2026, 12, 14, 18, 0).toIso8601String(),
        },
        {
          'id': 'v3',
          'codigoOrcamento': 'ORC-LONGE',
          'statusOrcamento': 'PENDENTE',
          'dataValidade': DateTime(2026, 12, 20).toIso8601String(),
        },
        {
          'id': 'v4',
          'codigoOrcamento': 'ORC-APROV',
          'statusOrcamento': 'APROVADO',
          'dataValidade': DateTime(2026, 12, 12).toIso8601String(),
        },
        {
          'id': 'v5',
          'codigoOrcamento': 'ORC-ONTEM',
          'statusOrcamento': 'PENDENTE',
          'dataValidade': DateTime(2026, 12, 11).toIso8601String(),
        },
      ];

      final expiring = CommercialToolsService.expiringSoonQuotes(vendas, withinDays: 2, now: now);
      expect(expiring.map((v) => v['id']).toList(), ['v1', 'v2']);
    });

    test('buildWhatsAppUri normaliza telefone brasileiro com DDI 55', () {
      final uriWithPhone = CommercialToolsService.buildWhatsAppUri(
        message: 'Teste',
        phone: '(54) 99988-7766',
      );
      expect(uriWithPhone.toString(), startsWith('https://wa.me/5554999887766?text='));

      final uriWithoutPhone = CommercialToolsService.buildWhatsAppUri(
        message: 'Teste',
        phone: '',
      );
      expect(uriWithoutPhone.toString(), startsWith('https://wa.me/?text='));
    });

    test('buildWhatsAppBillingMessage gera mensagem de sinal, saldo restante e lembrete com Pix e InfinitePay', () {
      final now = DateTime(2026, 12, 12, 10, 0);
      final venda = {
        'id': 'v_100',
        'codigoOrcamento': 'ORC-100',
        'statusOrcamento': 'APROVADO',
        'statusPagamento': 'PARCIAL',
        'valorTotal': 200.0,
        'valorJaPago': 80.0,
        'observacoes': 'Item: Vaso Geométrico | Qtd: 2 un',
        'publicQuoteId': 'pq_abc123',
        'dataValidade': DateTime(2026, 12, 13).toIso8601String(),
      };

      final msgSinal = CommercialToolsService.buildWhatsAppBillingMessage(
        venda: venda,
        type: WhatsAppChargeType.sinal,
        company: company,
        clienteNome: 'Maria',
        now: now,
      );
      expect(msgSinal, contains('Olá, Maria!'));
      expect(msgSinal, contains('Sinal (50%)'));
      expect(msgSinal, contains('100,00'));
      expect(msgSinal, contains('000201'));
      expect(msgSinal, contains('https://pay.infinitepay.io/bruejeff3d'));

      final msgRestante = CommercialToolsService.buildWhatsAppBillingMessage(
        venda: venda,
        type: WhatsAppChargeType.saldoRestante,
        company: company,
        clienteNome: 'Maria',
        now: now,
      );
      expect(msgRestante, contains('Sinal já pago'));
      expect(msgRestante, contains('80,00'));
      expect(msgRestante, contains('120,00'));
      expect(msgRestante, contains('000201'));

      final msgLembrete = CommercialToolsService.buildWhatsAppBillingMessage(
        venda: venda,
        type: WhatsAppChargeType.lembreteVencimento,
        company: company,
        clienteNome: 'Maria',
        now: now,
      );
      expect(msgLembrete, contains('vence amanhã'));
      expect(msgLembrete, contains('pq_abc123'));
    });

    testWidgets('QuotesScreen exibe banner de vencendo em 48h, botão Cobrar Zap e Etiqueta em aprovados', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('clientes', {
          'id': 'cli_1',
          'nome': 'Carlos Silva',
          'telefoneWhatsapp': '(54) 99111-2222',
        });
        await DbHelper.insert('vendas', {
          'id': 'orc_pend_1',
          'codigoOrcamento': 'ORC-VENCE',
          'clienteId': 'cli_1',
          'valorTotal': 150.0,
          'valorJaPago': 0.0,
          'statusOrcamento': 'PENDENTE',
          'statusProducao': 'ORCAMENTO',
          'statusPagamento': 'PENDENTE',
          'dataCriacao': DateTime.now().toIso8601String(),
          'dataValidade': DateTime.now().add(const Duration(days: 1)).toIso8601String(),
          'observacoes': 'Item: Suporte Headset | Qtd: 1 un',
        });
        await DbHelper.insert('vendas', {
          'id': 'orc_aprov_1',
          'codigoOrcamento': 'ORC-APROV',
          'clienteId': 'cli_1',
          'valorTotal': 120.0,
          'valorJaPago': 60.0,
          'statusOrcamento': 'APROVADO',
          'statusProducao': 'AGUARDANDO_IMPRESSAO',
          'statusPagamento': 'PARCIAL',
          'dataCriacao': DateTime.now().toIso8601String(),
          'observacoes': 'Item: Luminária Lua | Qtd: 1 un',
        });
      });

      await tester.pumpWidget(const MaterialApp(home: QuotesScreen()));
      await _pumpUntilLoaded(tester);

      expect(find.byKey(const Key('banner_orcamentos_vencendo')), findsOneWidget);
      expect(find.byKey(const Key('btn_cobrar_whatsapp_orc_pend_1')), findsOneWidget);

      await tester.tap(find.text('Aprovados'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('btn_cobrar_whatsapp_orc_aprov_1')), findsOneWidget);
      expect(find.byKey(const Key('btn_etiqueta_orc_orc_aprov_1')), findsOneWidget);
    });
  });

  group('4. Lista de Compras Automática no Estoque', () {
    test('detecta filamentos/insumos abaixo do mínimo e déficit para fila de produção ativa', () {
      final filamentos = [
        {
          'id': 'fil_ok',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Branco',
          'corHex': '#FFFFFF',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 800.0,
          'precoPago': 120.0,
          'alertaEstoqueMinimoGramas': 150.0,
        },
        {
          'id': 'fil_baixo',
          'marca': '3D Lab',
          'material': 'PETG',
          'corNome': 'Preto',
          'corHex': '#111827',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 100.0,
          'precoPago': 110.0,
          'alertaEstoqueMinimoGramas': 150.0,
          'fornecedorOndeComprou': '3D Lab Oficial',
        },
        {
          'id': 'fil_fila_critico',
          'marca': 'Voolt3D',
          'material': 'PLA',
          'corNome': 'Vermelho',
          'corHex': '#DC2626',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 300.0, // acima do mínimo de 150g, MAS a fila ativa precisa de 500g!
          'precoPago': 95.0,
          'alertaEstoqueMinimoGramas': 150.0,
        },
      ];

      final insumos = [
        {
          'id': 'ins_ima',
          'nome': 'Ímã Neodímio 6x2mm',
          'categoria': 'Fixação',
          'quantidadeComprada': 50,
          'quantidadeAtual': 3,
          'precoPacotePago': 25.0,
        },
        {
          'id': 'ins_ok',
          'nome': 'Parafuso M3',
          'categoria': 'Fixação',
          'quantidadeComprada': 100,
          'quantidadeAtual': 80,
          'precoPacotePago': 18.0,
        },
      ];

      final vendas = [
        {
          'id': 'v_ativa',
          'filamentosJson': jsonEncode([
            {'filamentoId': 'fil_fila_critico', 'pesoGramas': 500.0},
          ]),
          'insumosJson': jsonEncode([
            {'insumoId': 'ins_ima', 'quantidade': 10},
          ]),
        },
        {
          'id': 'v_concluida',
          'filamentosJson': jsonEncode([
            {'filamentoId': 'fil_ok', 'pesoGramas': 900.0},
          ]),
        },
      ];

      final producoes = [
        {'id': 'p1', 'vendaId': 'v_ativa', 'status': 'AGUARDANDO_IMPRESSAO'},
        {'id': 'p2', 'vendaId': 'v_concluida', 'status': 'SUCESSO'},
      ];

      final report = CommercialToolsService.buildStockShoppingList(
        filamentos: filamentos,
        insumos: insumos,
        producoes: producoes,
        vendas: vendas,
      );

      expect(report.totalItens, 3);
      expect(report.totalFilamentos, 2);
      expect(report.totalInsumos, 1);
      expect(report.totalCriticos, 2); // fil_fila_critico (-200g) e ins_ima (-7 un)
      expect(report.itens.first.id, 'fil_fila_critico');
      expect(report.itens.first.urgencia, ShoppingItemUrgency.critico);
      expect(report.itens.first.saldoProjetado, -200.0);
      expect(report.custoTotalEstimado, closeTo(95.0 + 110.0 + 25.0, 0.01));

      final text = CommercialToolsService.buildShoppingListWhatsAppText(
        report,
        empresaNome: 'Bru e Jeff 3D',
      );
      expect(text, contains('LISTA DE COMPRAS — Bru e Jeff 3D'));
      expect(text, contains('Voolt3D'));
      expect(text, contains('3D Lab Oficial'));
      expect(text, contains('Ímã Neodímio'));
      expect(text, contains('230,00'));
    });

    testWidgets('FilamentsScreen abre modal da Lista de Compras com botão de cópia e WhatsApp', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('filamentos', {
          'id': 'f_low',
          'marca': 'Bambu',
          'material': 'PLA',
          'corNome': 'Dourado',
          'corHex': '#F59E0B',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 80.0,
          'precoPago': 130.0,
          'alertaEstoqueMinimoGramas': 150.0,
        });
      });

      await tester.pumpWidget(const MaterialApp(home: FilamentsScreen()));
      await _pumpUntilLoaded(tester);

      expect(find.textContaining('Valor pago:'), findsOneWidget);
      expect(find.textContaining('130,00'), findsOneWidget);

      final btn = find.byKey(const Key('btn_lista_compras_estoque'));
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.text('Lista de Compras Automática'), findsOneWidget);
      expect(find.text('Bambu • PLA • Dourado'), findsOneWidget);
      expect(find.byKey(const Key('btn_copiar_lista_compras')), findsOneWidget);
      expect(find.byKey(const Key('btn_whatsapp_lista_compras')), findsOneWidget);
    });
  });

  group('5. Etiqueta de Entrega / Pedido em PDF', () {
    test('buildLabelPdfBytes gera PDF A6 válido com QR Code para pedido pago e parcial', () async {
      final dataParcial = DeliveryLabelData.fromRecords(
        venda: {
          'id': 'v_etq',
          'codigoOrcamento': 'ORC-901',
          'valorTotal': 180.0,
          'valorJaPago': 90.0,
          'statusPagamento': 'PARCIAL',
          'publicQuoteId': 'pq_901',
          'observacoes': 'Item: Bustos Decorativos | Qtd: 3 un | Filamentos: PLA Mármore',
        },
        cliente: {
          'id': 'c_etq',
          'nome': 'Ana Paula Souza',
          'telefoneWhatsapp': '(54) 99876-5432',
          'endereco': 'Rua Júlio de Castilhos',
          'numero': '1450',
          'bairro': 'Centro',
          'cidade': 'Caxias do Sul',
          'estado': 'RS',
          'cep': '95010-000',
        },
        impressoraNome: 'Bambu Lab A1',
      );

      expect(dataParcial.codigoPedido, 'ORC-901');
      expect(dataParcial.tituloProjeto, 'Bustos Decorativos');
      expect(dataParcial.quantidadePecas, 3);
      expect(dataParcial.clienteEndereco, contains('Rua Júlio de Castilhos'));
      expect(dataParcial.clienteEndereco, contains('Caxias do Sul/RS'));
      expect(dataParcial.valorRestante, closeTo(90.0, 0.01));

      final pdfBytes = await DeliveryLabelService.buildLabelPdfBytes(
        dataParcial,
        overrideCompanyName: 'Bru e Jeff 3D',
        overrideCompanyWhatsApp: '(54) 99999-0000',
      );
      expect(pdfBytes.length, greaterThan(1000));
      expect(utf8.decode(pdfBytes.sublist(0, 5), allowMalformed: true), '%PDF-');

      final dataPago = DeliveryLabelData(
        codigoPedido: 'ORC-902',
        tituloProjeto: 'Suporte Controle',
        quantidadePecas: 1,
        clienteNome: 'João Pedro',
        statusPagamento: 'PAGO',
        valorTotal: 75.0,
        valorRestante: 0.0,
      );
      final pdfPago = await DeliveryLabelService.buildLabelPdfBytes(
        dataPago,
        overrideCompanyName: 'Bru e Jeff 3D',
      );
      expect(pdfPago.length, greaterThan(1000));
      expect(utf8.decode(pdfPago.sublist(0, 5), allowMalformed: true), '%PDF-');
    });
  });

  group('6. Código do Orçamento no WhatsApp e no Link compartilhável', () {
    test('buildWhatsAppMessage e buildShareableLink incluem e decodificam codigoOrcamento', () {
      const exportData = QuoteExportData(
        projeto: 'Dragão Articulado',
        materiaisResumo: 'PLA Silk Ouro',
        tempoMinutos: 185,
        valorFinal: 89.90,
        canalNome: 'Venda Direta',
        formaPagamento: 'Pix',
        validadeDias: 15,
        codigoOrcamento: 'ORC-778899',
      );

      final waMsg = QuoteExportService.buildWhatsAppMessage(exportData);
      expect(waMsg, contains('*Código:* ORC-778899'));
      expect(waMsg, contains('*Projeto:* Dragão Articulado'));

      final link = QuoteExportService.buildShareableLink(exportData);
      final decoded = PublicQuoteData.fromUri(Uri.parse(link));
      expect(decoded, isNotNull);
      expect(decoded!.codigoOrcamento, 'ORC-778899');
      expect(decoded.projeto, 'Dragão Articulado');
    });

    testWidgets('PublicQuoteScreen não exibe botão Área do Gestor ao cliente', (tester) async {
      final quote = PublicQuoteData(
        codigoOrcamento: 'ORC-778899',
        projeto: 'Dragão Articulado',
        materiaisResumo: 'PLA Silk Ouro',
        tempoMinutos: 185,
        valorFinal: 89.90,
        formaPagamento: 'Pix',
        validadeDias: 15,
      );

      await tester.pumpWidget(MaterialApp(home: PublicQuoteScreen(initialData: quote)));
      await tester.pumpAndSettle();

      expect(find.text('Área do Gestor'), findsNothing);
      expect(find.text('PROPOSTA ORC-778899'), findsOneWidget);
    });
  });

  group('7. Financeiro: Detalhes do item vendido e menu kebab no Extrato', () {
    testWidgets('clicar no lançamento exibe item vendido e menu kebab oferece ações estilo Catálogo', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('clientes', {
          'id': 'cli_fin_1',
          'nome': 'Fernanda Lima',
          'telefoneWhatsapp': '(54) 99222-3333',
        });
        await DbHelper.insert('vendas', {
          'id': 'venda_fin_1',
          'codigoOrcamento': 'ORC-554433',
          'clienteId': 'cli_fin_1',
          'valorTotal': 140.0,
          'valorJaPago': 140.0,
          'statusOrcamento': 'APROVADO',
          'statusProducao': 'CONCLUIDO',
          'statusPagamento': 'PAGO',
          'quantidadePecas': 2,
          'dataCriacao': DateTime.now().toIso8601String(),
          'observacoes': 'Item: Porta-Controles Darth Vader | Qtd: 2 un | Tempo: 210 min | Filamentos: PLA Preto Fosco',
        });
        await DbHelper.insert('movimentacoes_caixa', {
          'id': 'mov_fin_1',
          'tipo': 'ENTRADA',
          'categoria': 'VENDA',
          'referenciaId': 'venda_fin_1',
          'descricao': 'Pagamento ORC-554433',
          'valor': 140.0,
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'status': 'PAGO',
        });
      });

      await tester.pumpWidget(const MaterialApp(home: FinanceScreen()));
      await _pumpUntilLoaded(tester);

      final scroll = find.byType(Scrollable).first;
      final tile = find.byKey(const Key('tile_mov_mov_fin_1'));
      await tester.scrollUntilVisible(tile, 200, scrollable: scroll);
      await tester.drag(scroll, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(tile, findsOneWidget);

      // Clicar no lançamento abre detalhes com informações do item vendido
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('card_detalhe_item_vendido')), findsOneWidget);
      expect(find.text('Porta-Controles Darth Vader'), findsOneWidget);
      expect(find.text('ORC-554433'), findsOneWidget);
      expect(find.textContaining('Fernanda Lima'), findsOneWidget);
      expect(find.textContaining('PLA Preto Fosco'), findsOneWidget);

      // Fechar modal de detalhes
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Abrir menu kebab e conferir opções semelhantes ao Catálogo
      final kebab = find.byKey(const Key('menu_mov_mov_fin_1'));
      await tester.tap(kebab);
      await tester.pumpAndSettle();

      expect(find.text('Ver item vendido'), findsOneWidget);
      expect(find.text('Editar lançamento'), findsOneWidget);
      expect(find.text('Duplicar lançamento'), findsOneWidget);
      expect(find.text('Exportar / Enviar .PDF'), findsOneWidget);
      expect(find.text('Enviar recibo no WhatsApp'), findsOneWidget);
      expect(find.text('Etiqueta de Entrega (.PDF)'), findsOneWidget);
      expect(find.text('Excluir lançamento'), findsOneWidget);
    });
  });

  group('8. Catálogo: ordenação por estoque, novos filtros e Montar Conjunto com todo estoque', () {
    testWidgets('ProductsScreen ordena itens em estoque na frente de zerados e filtra Em/Sem Estoque', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('produtos', {
          'id': 'prod_zero_1',
          'nome': 'AAA Peça Zerada',
          'tempoImpressaoMinutos': 60,
          'estoqueProntoUnidades': 0,
          'precoVendaSugerido': 30.0,
        });
        await DbHelper.insert('produtos', {
          'id': 'prod_est_1',
          'nome': 'ZZZ Peça Com Estoque',
          'tempoImpressaoMinutos': 90,
          'estoqueProntoUnidades': 4,
          'precoVendaSugerido': 55.0,
        });
      });

      await tester.pumpWidget(const MaterialApp(home: ProductsScreen()));
      await _pumpUntilLoaded(tester);

      // Item com estoque (>0) deve aparecer acima do item zerado mesmo começando com ZZZ
      final yComEstoque = tester.getTopLeft(find.text('ZZZ Peça Com Estoque')).dy;
      final yZerada = tester.getTopLeft(find.text('AAA Peça Zerada')).dy;
      expect(yComEstoque, lessThan(yZerada));

      // Filtrar Em Estoque oculta a zerada
      await tester.tap(find.byKey(const Key('chip_filtro_em_estoque')));
      await tester.pumpAndSettle();
      expect(find.text('ZZZ Peça Com Estoque'), findsOneWidget);
      expect(find.text('AAA Peça Zerada'), findsNothing);

      // Filtrar Sem Estoque mostra apenas a zerada
      await tester.tap(find.byKey(const Key('chip_filtro_sem_estoque')));
      await tester.pumpAndSettle();
      expect(find.text('AAA Peça Zerada'), findsOneWidget);
      expect(find.text('ZZZ Peça Com Estoque'), findsNothing);
    });

    testWidgets('BundleBuilderScreen filtra somente em estoque e seleciona tudo em estoque em 1 clique', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.limparTodosDados();
        await DbHelper.insert('produtos', {
          'id': 'kit_p_zero',
          'nome': 'Peça Sem Estoque',
          'tempoImpressaoMinutos': 50,
          'estoqueProntoUnidades': 0,
          'precoVendaSugerido': 25.0,
        });
        await DbHelper.insert('produtos', {
          'id': 'kit_p_est_a',
          'nome': 'Vaso A Estoque',
          'tempoImpressaoMinutos': 60,
          'estoqueProntoUnidades': 3,
          'precoVendaSugerido': 40.0,
        });
        await DbHelper.insert('produtos', {
          'id': 'kit_p_est_b',
          'nome': 'Vaso B Estoque',
          'tempoImpressaoMinutos': 70,
          'estoqueProntoUnidades': 2,
          'precoVendaSugerido': 60.0,
        });
      });

      await tester.pumpWidget(const MaterialApp(home: BundleBuilderScreen()));
      await _pumpUntilLoaded(tester);

      expect(find.text('Categoria: Conjunto'), findsOneWidget);

      // Filtrar somente em estoque oculta Peça Sem Estoque
      final chipEst = find.byKey(const Key('chip_bundle_somente_estoque'));
      await tester.ensureVisible(chipEst);
      await tester.tap(chipEst);
      await tester.pumpAndSettle();

      expect(find.text('Vaso A Estoque'), findsOneWidget);
      expect(find.text('Vaso B Estoque'), findsOneWidget);
      expect(find.text('Peça Sem Estoque'), findsNothing);

      // Selecionar tudo em estoque em 1 clique
      final btnTudo = find.byKey(const Key('btn_selecionar_tudo_estoque'));
      await tester.ensureVisible(btnTudo);
      await tester.tap(btnTudo);
      await tester.pumpAndSettle();

      expect(find.text('2 modelo(s) • 2 peça(s) selecionadas'), findsOneWidget);
    });
  });
}
