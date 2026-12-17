import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/pricing/screens/pricing_calculator_screen.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/pdf_share_service.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// PNG 1x1 válido em memória para testar miniatura de produto sem assets externos.
final Uint8List _samplePng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

QuoteExportData _sampleQuote({
  Uint8List? thumbnailBytes,
  String? publicQuoteId = 'QCBB556W',
}) {
  return QuoteExportData(
    codigoOrcamento: 'ORC-703705',
    projeto: 'teclas_omen_04_nozzle',
    materiaisResumo: 'ELEGOO - PRETO (PLA MATTE) 5.69g',
    tempoMinutos: 27,
    valorFinal: 17.18,
    canalNome: 'Venda Direta / Pix',
    formaPagamento: 'Pix',
    validadeDias: 7,
    thumbnailBytes: thumbnailBytes,
    publicQuoteId: publicQuoteId,
    clienteTelefoneWhatsapp: '(54) 99999-8888',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await CloudSyncService.detachUser();
  });

  group('ORÇAMENTO COMPLETO e .PDF com mensagem + link', () {
    test('buildCompleteWhatsAppMessage monta exatamente a mensagem do WhatsApp + link na linha seguinte', () {
      final data = _sampleQuote();
      const link = 'https://mobile-iii-3d.web.app/orcamento?id=QCBB556W';

      final msg = QuoteExportService.buildCompleteWhatsAppMessage(
        data,
        link: link,
      );

      final lines = msg.split('\n');
      expect(lines.first, '*ORÇAMENTO DE IMPRESSÃO 3D*');
      expect(lines[1], '━━━━━━━━━━━━━━━━━━━━');
      expect(msg, contains('*Código:* ORC-703705'));
      expect(msg, contains('*Projeto:* teclas_omen_04_nozzle'));
      expect(msg, contains('*Material/Cores:* ELEGOO - PRETO (PLA MATTE) 5.69g'));
      expect(msg, contains('*Tempo estimado de produção:* 27 min'));
      expect(msg, contains('*Forma de pagamento:* Pix (Venda Direta / Pix)'));
      expect(msg, contains('*Valor Final:*'));
      expect(msg, contains('17,18'));
      expect(lines[lines.length - 2], '_Validade do orçamento: 7 dias._');
      expect(lines.last, link);
    });

    test('PdfShareService.detectImageMediaInfo identifica PNG, JPEG, WebP e GIF corretamente', () {
      expect(
        PdfShareService.detectImageMediaInfo(_samplePng1x1).mimeType,
        'image/png',
      );
      expect(
        PdfShareService.detectImageMediaInfo(_samplePng1x1).extension,
        'png',
      );

      final jpgBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00]);
      expect(PdfShareService.detectImageMediaInfo(jpgBytes).mimeType, 'image/jpeg');
      expect(PdfShareService.detectImageMediaInfo(jpgBytes).extension, 'jpg');

      final webpBytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
      ]);
      expect(PdfShareService.detectImageMediaInfo(webpBytes).mimeType, 'image/webp');
      expect(PdfShareService.detectImageMediaInfo(webpBytes).extension, 'webp');

      final gifBytes = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);
      expect(PdfShareService.detectImageMediaInfo(gifBytes).mimeType, 'image/gif');
      expect(PdfShareService.detectImageMediaInfo(gifBytes).extension, 'gif');
    });

    test('PdfShareService.buildWhatsAppMessageUri inclui telefone normalizado quando informado', () {
      final withPhone = PdfShareService.buildWhatsAppMessageUri(
        message: 'Olá orçamento',
        whatsAppPhoneDigits: '5554999998888',
      );
      expect(withPhone.toString(), startsWith('https://wa.me/5554999998888?text='));

      final withoutPhone = PdfShareService.buildWhatsAppMessageUri(
        message: 'Olá orçamento',
      );
      expect(withoutPhone.toString(), startsWith('https://wa.me/?text='));
    });

    testWidgets('showExportBottomSheet exibe o botão ORÇAMENTO COMPLETO e as 3 opções individuais', (tester) async {
      final data = _sampleQuote(thumbnailBytes: _samplePng1x1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => QuoteExportService.showExportBottomSheet(ctx, data),
                child: const Text('Compartilhar'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Compartilhar'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('btn_export_orcamento_completo')), findsOneWidget);
      expect(find.text('ORÇAMENTO COMPLETO'), findsOneWidget);
      expect(find.byKey(const Key('btn_export_whatsapp')), findsOneWidget);
      expect(find.byKey(const Key('btn_export_pdf')), findsOneWidget);
      expect(find.byKey(const Key('btn_export_link')), findsOneWidget);
    });

    testWidgets('ORÇAMENTO COMPLETO exibe foto do produto + mensagem completa + link interativo', (tester) async {
      final data = _sampleQuote(thumbnailBytes: _samplePng1x1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => QuoteExportService.showExportBottomSheet(ctx, data),
                child: const Text('Compartilhar'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Compartilhar'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_export_orcamento_completo')));
      await tester.pumpAndSettle();

      expect(find.text('ORÇAMENTO COMPLETO'), findsOneWidget);
      expect(find.text('Foto do produto anexada'), findsOneWidget);
      expect(find.textContaining('foto_teclas_omen_04_nozzle.png'), findsOneWidget);
      expect(
        find.textContaining('https://mobile-iii-3d.web.app/orcamento?id=QCBB556W'),
        findsOneWidget,
      );
      expect(find.textContaining('*Código:* ORC-703705'), findsOneWidget);
      expect(find.byKey(const Key('btn_complete_enviar_whatsapp')), findsOneWidget);
      expect(find.byKey(const Key('btn_complete_copiar_texto')), findsOneWidget);
      expect(find.byKey(const Key('btn_complete_baixar_foto')), findsOneWidget);
    });

    testWidgets('ORÇAMENTO COMPLETO sem foto exibe opção para anexar foto e mantém envio', (tester) async {
      final data = _sampleQuote(thumbnailBytes: null);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => QuoteExportService.shareCompleteBudget(
                  ctx,
                  data,
                  showLoadingDialog: false,
                ),
                child: const Text('Abrir Completo'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir Completo'));
      await tester.pumpAndSettle();

      expect(find.text('Sem foto anexada neste orçamento'), findsOneWidget);
      expect(find.byKey(const Key('btn_complete_anexar_foto')), findsOneWidget);
      expect(find.byKey(const Key('btn_complete_enviar_whatsapp')), findsOneWidget);
      expect(
        find.textContaining('https://mobile-iii-3d.web.app/orcamento?id=QCBB556W'),
        findsOneWidget,
      );
    });

    testWidgets('Exportação .PDF envia a mesma mensagem do WhatsApp + link junto com o arquivo .pdf', (tester) async {
      final data = _sampleQuote(thumbnailBytes: _samplePng1x1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => QuoteExportService.showExportBottomSheet(ctx, data),
                child: const Text('Compartilhar'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Compartilhar'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_export_pdf')));
      await tester.pumpAndSettle();

      expect(find.textContaining('orcamento_teclas_omen_04_nozzle.pdf'), findsOneWidget);
      expect(find.text('Mensagem + Link que acompanham o .PDF:'), findsOneWidget);
      expect(find.textContaining('*ORÇAMENTO DE IMPRESSÃO 3D*'), findsOneWidget);
      expect(find.textContaining('*Código:* ORC-703705'), findsOneWidget);
      expect(
        find.textContaining('https://mobile-iii-3d.web.app/orcamento?id=QCBB556W'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('btn_pdf_enviar_app')), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_baixar')), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_imprimir')), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_copiar_msg')), findsOneWidget);
      expect(find.byKey(const Key('btn_pdf_abrir_wa')), findsOneWidget);
    });

    testWidgets('PricingCalculatorScreen exibe botão ORÇAMENTO COMPLETO, salva orçamento e abre envio com foto', (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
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
      PricingDraftState.nomeItem = 'teclas_omen_04_nozzle';
      PricingDraftState.thumbnailBytes = _samplePng1x1;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.darkTheme,
          home: const PricingCalculatorScreen(),
        ),
      );

      for (int i = 0; i < 35; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();

      final completoBtn = find.byKey(const Key('btn_pricing_orcamento_completo'));
      expect(completoBtn, findsOneWidget);
      await tester.ensureVisible(completoBtn);
      await tester.tap(completoBtn);

      for (int i = 0; i < 20; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byKey(const Key('btn_complete_enviar_whatsapp')).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.text('Foto do produto anexada'), findsOneWidget);
      expect(find.textContaining('foto_teclas_omen_04_nozzle.png'), findsOneWidget);
      expect(find.textContaining('*Projeto:* teclas_omen_04_nozzle'), findsOneWidget);
      expect(find.textContaining('https://mobile-iii-3d.web.app/orcamento?'), findsOneWidget);

      final vendas = await tester.runAsync(() => DbHelper.getAll('vendas'));
      expect(vendas, isNotNull);
      expect(
        vendas!.any(
          (v) =>
              v['statusOrcamento'] == 'PENDENTE' &&
              (v['observacoes'] ?? '').toString().contains('teclas_omen_04_nozzle'),
        ),
        isTrue,
      );
    });
  });
}
