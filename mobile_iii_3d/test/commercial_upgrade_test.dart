import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/clients/screens/clients_screen.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/features/home/screens/home_screen.dart';
import 'package:mobile_iii_3d/features/production/screens/production_queue_screen.dart';
import 'package:mobile_iii_3d/features/products/screens/products_screen.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/finance_report_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (int i = 0; i < 30; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pump(const Duration(milliseconds: 120));
}

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await DbHelper.limparTodosDados();
  });

  group('Upgrade Comercial & Qualidade > 9.0', () {
    testWidgets('HomeScreen (mobile e desktop) não possui botões redundantes de Modo Escuro', (tester) async {
      await tester.runAsync(() async => await DbHelper.database);

      // Mobile
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const HomeScreen(
          user: {'id': 'u1', 'nome': 'Jeff', 'email': 'jeff@studio3d.com', 'provider': 'google'},
        ),
      ));
      await _pumpUntilLoaded(tester);
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.dark_mode_rounded), findsNothing);
      expect(find.byIcon(Icons.light_mode_rounded), findsNothing);
      expect(find.text('Modo Escuro Futurista'), findsNothing);

      // Desktop (redimensiona e aguarda recarga da nova instância desktop do Dashboard)
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump();
      await _pumpUntilLoaded(tester);
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(seconds: 11));

      expect(find.byIcon(Icons.dark_mode_rounded), findsNothing);
      expect(find.byIcon(Icons.light_mode_rounded), findsNothing);
    });

    testWidgets('Catálogo permite vincular Link/.3MF e Duplicar Produto com estoque 0', (tester) async {
      const prodId = 'prod_lib_3mf_1';
      await tester.runAsync(() async {
        await DbHelper.insert('produtos', {
          'id': prodId,
          'nome': 'Dragão Articulado',
          'tempoImpressaoMinutos': 180,
          'quantidadePecasNaMesa': 1,
          'precoVendaSugerido': 89.90,
          'estoqueProntoUnidades': 5,
          'codigoBarrasProduto': '3D-900001',
          'fichaTecnicaJson': jsonEncode({'resumoMateriais': 'PLA Silk'}),
        });
        await DbHelper.insert('produto_filamentos', {
          'id': 'pf_lib_1',
          'produtoId': prodId,
          'filamentoId': 'fil_1',
          'pesoUtilizadoGramas': 95.0,
          'slotAms': 1,
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      // 1) Vincular Link do Modelo e caminho .3MF
      await tester.tap(find.byKey(const Key('menu_acoes_produto_$prodId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Link / Arquivo .3MF'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('input_link_modelo_3d')),
        'https://makerworld.com/models/12345',
      );
      await tester.enterText(
        find.byKey(const Key('input_path_3mf_local')),
        r'D:\Modelos3D\Dragao_Articulado.3mf',
      );
      await tester.tap(find.byKey(const Key('btn_salvar_biblioteca_modelo_3d')));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      expect(find.byKey(const Key('btn_abrir_link_modelo_$prodId')), findsOneWidget);
      expect(find.byKey(const Key('btn_abrir_3mf_local_$prodId')), findsOneWidget);

      // 2) Duplicar Produto
      await tester.tap(find.byKey(const Key('menu_acoes_produto_$prodId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duplicar Produto'));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.text('Dragão Articulado (Cópia)').evaluate().isNotEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      expect(find.text('Dragão Articulado (Cópia)'), findsOneWidget);
      final prods = await tester.runAsync(() => DbHelper.getAll('produtos'));
      final copia = prods!.firstWhere((p) => p['nome'] == 'Dragão Articulado (Cópia)');
      expect(copia['estoqueProntoUnidades'], 0);
      final pfs = await tester.runAsync(() => DbHelper.getAll('produto_filamentos'));
      expect(pfs!.where((pf) => pf['produtoId'] == copia['id']).length, 1);
    });

    testWidgets('ClientsScreen exibe total gasto e abre histórico do cliente com botão WhatsApp', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.insert('clientes', {
          'id': 'cli_hist_1',
          'nome': 'Bruna Costa',
          'telefoneWhatsapp': '(54) 99988-7766',
          'email': 'bruna@cliente.com',
          'cidade': 'Passo Fundo',
          'estado': 'RS',
        });
        await DbHelper.insert('vendas', {
          'id': 'v_cli_1',
          'codigoOrcamento': 'ORC-777001',
          'clienteId': 'cli_hist_1',
          'dataCriacao': DateTime.now().toIso8601String(),
          'valorTotal': 149.90,
          'statusOrcamento': 'APROVADO',
          'statusProducao': 'CONCLUIDO',
          'statusPagamento': 'PAGO',
          'observacoes': 'Mini Jesus 10x',
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ClientsScreen(),
      ));
      await _pumpUntilLoaded(tester);

      expect(find.textContaining('1 pedido(s)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tile_cliente_cli_hist_1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sheet_historico_cliente')), findsOneWidget);
      expect(find.byKey(const Key('btn_whatsapp_recompra_cliente')), findsOneWidget);
      expect(find.text('ORC-777001'), findsOneWidget);
    });

    test('Contador de horas por impressora soma produção concluída e dispara alertas preventivos', () {
      final prodBase = [
        {
          'id': 'p1',
          'impressoraId': 'imp_a1',
          'vendaId': 'v1',
          'status': 'SUCESSO',
          'observacoes': 'Tempo: 17400 min', // 290h
        },
        {
          'id': 'p2',
          'impressoraId': 'imp_a1',
          'vendaId': 'v2',
          'status': 'CANCELADO',
          'observacoes': 'Tempo: 6000 min', // ignorado!
        },
      ];
      final resLub = FilamentsScreen.computePrinterMaintenance(
        impressoraId: 'imp_a1',
        producoes: prodBase,
        vendas: const [],
      );
      expect(resLub.impressoesConcluidas, 1);
      expect(resLub.horasTrabalhadas, closeTo(290.0, 0.01));
      expect(resLub.alertaLubrificacao, isTrue);
      expect(resLub.alertaRevisaoBico, isFalse);

      final resBico = FilamentsScreen.computePrinterMaintenance(
        impressoraId: 'imp_a1',
        producoes: [
          ...prodBase,
          {
            'id': 'p3',
            'impressoraId': 'imp_a1',
            'status': 'SUCESSO',
            'observacoes': 'Lote grande 200h 0m',
          },
        ],
        vendas: const [],
      );
      expect(resBico.horasTrabalhadas, closeTo(490.0, 0.01));
      expect(resBico.alertaRevisaoBico, isTrue);
    });

    testWidgets('Fila de Produção pergunta baixa manual em vez de descontar 60g fixos', (tester) async {
      await tester.runAsync(() async {
        await DbHelper.insert('filamentos', {
          'id': 'fil_prod_1',
          'marca': 'Elegoo',
          'material': 'PLA',
          'corNome': 'Preto',
          'pesoInicialGramas': 1000.0,
          'pesoAtualGramas': 500.0,
          'precoPago': 100.0,
        });
        await DbHelper.insert('historico_producao', {
          'id': 'hp_manual_1',
          'produtoId': 'prod_manual_1',
          'impressoraId': 'imp_1',
          'dataProducao': DateTime.now().toIso8601String(),
          'quantidadeProduzida': 1,
          'status': 'IMPRIMINDO',
          'custoTotalProducao': 15.0,
          'observacoes': 'Ordem sem receita vinculada',
        });
      });

      await tester.pumpWidget(MaterialApp(
        theme: ThemeService.darkTheme,
        home: const ProductionQueueScreen(),
      ));
      await _pumpUntilLoaded(tester);

      await tester.tap(find.text('Confirmar Sucesso'));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byKey(const Key('dialog_baixa_manual_producao')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      // Abre modal de baixa manual em vez de descontar 60g silenciosamente
      expect(find.byKey(const Key('dialog_baixa_manual_producao')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_pular_baixa_producao')));
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byKey(const Key('dialog_baixa_manual_producao')).evaluate().isEmpty) break;
      }
      await _pumpUntilLoaded(tester);

      // Peso deve continuar intacto em 500g (não 440g!)
      final fil = await tester.runAsync(() => DbHelper.getById('filamentos', 'fil_prod_1'));
      expect((fil!['pesoAtualGramas'] as num).toDouble(), closeTo(500.0, 0.01));
    });

    test('FinanceReportService gera PDF mensal válido e CSV estruturado com avarias', () async {
      final movs = [
        {
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'tipo': 'ENTRADA',
          'categoria': 'VENDA',
          'descricao': 'Venda Mini Jesus 27x',
          'status': 'PAGO',
          'valor': 404.73,
        },
        {
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'tipo': 'SAIDA_ESTOQUE',
          'categoria': 'FILAMENTO',
          'descricao': 'Compra PLA Branco',
          'status': 'PAGO',
          'valor': 115.00,
        },
      ];
      final avarias = [
        {'custoEstimadoPerda': 18.50},
      ];

      final csv = FinanceReportService.buildMonthlyCsv(
        movimentacoes: movs,
        periodoLabel: 'Dez/2026',
        totalEntradas: 404.73,
        totalSaidas: 115.00,
        totalAvarias: 18.50,
      );
      expect(csv, contains('Relatorio Financeiro;Dez/2026'));
      expect(csv, contains('Avarias: 18,50'));
      expect(csv, contains('Venda Mini Jesus 27x'));

      final pdfBytes = await FinanceReportService.buildMonthlyPdfBytes(
        periodoLabel: 'Dez/2026',
        movimentacoes: movs,
        avarias: avarias,
        totalEntradas: 404.73,
        totalSaidas: 115.00,
        investimentoMaquinas: 3500.0,
        totalEntradasHistorico: 1750.0,
        companyOverride: CompanySettings(
          empresaNome: 'Bru e Jeff 3D',
          socials: CompanySettingsService.defaultSocials(),
        ),
      );
      expect(pdfBytes.length, greaterThan(1500));
      expect(utf8.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });
}
