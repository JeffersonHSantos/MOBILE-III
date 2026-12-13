import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/services/commercial_tools_service.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/delivery_label_service.dart';
import 'package:mobile_iii_3d/services/pdf_share_service.dart';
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
}
