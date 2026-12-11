import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/quotes/screens/public_quote_screen.dart';
import 'package:mobile_iii_3d/features/quotes/screens/quotes_screen.dart';
import 'package:mobile_iii_3d/services/cloud_sync_service.dart';
import 'package:mobile_iii_3d/services/image_paste_service.dart';
import 'package:mobile_iii_3d/services/public_quote_service.dart';
import 'package:mobile_iii_3d/services/theme_service.dart';
import 'package:mobile_iii_3d/widgets/project_photo_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDown(() async {
    await CloudSyncService.detachUser();
  });

  test('PublicQuoteService gera IDs curtos, URL limpa, WhatsApp normalizado e decodifica documento com foto', () {
    final id = PublicQuoteService.generatePublicQuoteId(Random(7));
    expect(id, matches(RegExp(r'^Q[A-Z2-9]{7}$')));
    expect(
      PublicQuoteService.buildInteractiveUrl(id),
      'https://mobile-iii-3d.web.app/orcamento?id=$id',
    );
    expect(PublicQuoteService.normalizeWhatsAppDigits('(11) 98765-4321'), '5511987654321');
    expect(PublicQuoteService.normalizeWhatsAppDigits('+55 41 99999-0000'), '5541999990000');
    expect(PublicQuoteService.normalizeWhatsAppDigits('abc'), isNull);

    final parsed = PublicQuoteData.fromFirestoreDoc(id, {
      'codigoOrcamento': 'ORC-990011',
      'projeto': 'Mini Jesus 27x',
      'clienteNome': 'Ana Paula',
      'materiaisResumo': 'PLA Matte Branco 150,7g',
      'pesoGramas': 150.66,
      'tempoMinutos': 2311,
      'valorFinal': 348.30,
      'quantidadePecas': 27,
      'valorUnitario': 12.90,
      'alturaMm': 54.6,
      'formaPagamento': 'Pix',
      'validadeDias': 15,
      'status': 'PENDENTE',
      'thumbnailBase64': base64Encode(_samplePng),
      'empresaNome': 'Studio Família 3D',
      'empresaWhatsApp': '(11) 99999-8888',
      'empresaRedes': [
        {'key': 'instagram', 'label': 'Instagram', 'handle': '@studiofamilia3d'},
      ],
    });

    expect(parsed, isNotNull);
    expect(parsed!.isInteractive, isTrue);
    expect(parsed.projeto, 'Mini Jesus 27x');
    expect(parsed.thumbnailBytes, isNotNull);
    expect(parsed.empresaNome, 'Studio Família 3D');
    expect(parsed.empresaRedes.length, 1);
  });

  test('CloudSyncService.applyClientDecisionLocally move orçamento pendente para APROVADO e RECUSADO', () async {
    await DbHelper.database;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final approveId = 'venda_approve_$stamp';
    final rejectId = 'venda_reject_$stamp';

    await DbHelper.insert('vendas', {
      'id': approveId,
      'codigoOrcamento': 'ORC-AP1',
      'valorTotal': 129.90,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'statusPagamento': 'PENDENTE',
      'observacoes': 'Item: Vaso Geométrico',
      'publicQuoteId': 'QAPROV01',
    });

    final okApprove = await CloudSyncService.applyClientDecisionLocally(
      vendaId: approveId,
      newStatus: 'APROVADO',
      clientName: 'Carlos',
      note: 'Pode fazer em preto!',
    );
    expect(okApprove, isTrue);

    final updatedApproved = await DbHelper.getById('vendas', approveId);
    expect(updatedApproved?['statusOrcamento'], 'APROVADO');
    expect(updatedApproved?['clientFeedback'], contains('Carlos'));
    expect(updatedApproved?['clientFeedback'], contains('Pode fazer em preto!'));
    expect(CloudSyncService.lastClientQuoteEvent.value?.status, 'APROVADO');

    // Idempotência: uma segunda chamada sobre orçamento já aprovado não altera nada
    final secondTry = await CloudSyncService.applyClientDecisionLocally(
      vendaId: approveId,
      newStatus: 'RECUSADO',
    );
    expect(secondTry, isFalse);

    await DbHelper.insert('vendas', {
      'id': rejectId,
      'codigoOrcamento': 'ORC-RJ1',
      'valorTotal': 89.90,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'statusPagamento': 'PENDENTE',
      'observacoes': 'Item: Suporte Headset',
      'publicQuoteId': 'QRECUS01',
    });

    final okReject = await CloudSyncService.applyClientDecisionLocally(
      vendaId: rejectId,
      newStatus: 'RECUSADO',
      note: 'Preciso de prazo menor',
    );
    expect(okReject, isTrue);

    final updatedRejected = await DbHelper.getById('vendas', rejectId);
    expect(updatedRejected?['statusOrcamento'], 'RECUSADO');
    expect(updatedRejected?['clientFeedback'], contains('Preciso de prazo menor'));
  });

  testWidgets('ProjectPhotoPickerCard exibe ações Colar/Galeria e alterna foto/remoção no Modo Escuro', (tester) async {
    Uint8List? currentPhoto = _samplePng;

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: Scaffold(
        body: StatefulBuilder(
          builder: (ctx, setState) => Padding(
            padding: const EdgeInsets.all(16),
            child: ProjectPhotoPickerCard(
              imageBytes: currentPhoto,
              onChanged: (bytes) => setState(() => currentPhoto = bytes),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('card_project_photo_picker')), findsOneWidget);
    expect(find.byKey(const Key('btn_colar_foto')), findsOneWidget);
    expect(find.byKey(const Key('btn_escolher_foto')), findsOneWidget);
    expect(find.byKey(const Key('btn_remover_foto')), findsOneWidget);
    expect(find.text('Pronta'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_remover_foto')));
    await tester.pumpAndSettle();

    expect(currentPhoto, isNull);
    expect(find.byKey(const Key('btn_remover_foto')), findsNothing);
    expect(ImagePasteService.encodeBase64IfValid(_samplePng), isNotNull);
  });

  testWidgets('PublicQuoteScreen interativa exibe foto, aprova pelo cliente e atualiza comprovante ao vivo', (tester) async {
    bool? sentApproved;
    String? sentName;
    String? sentNote;

    final data = PublicQuoteData(
      id: 'QTEST123',
      codigoOrcamento: 'ORC-5501',
      projeto: 'Luminária Lua 3D',
      clienteNome: 'Mariana',
      materiaisResumo: 'PLA Branco Perolado — 180,0g',
      pesoGramas: 180.0,
      tempoMinutos: 420,
      valorFinal: 149.90,
      quantidadePecas: 1,
      alturaMm: 160.0,
      formaPagamento: 'Pix',
      validadeDias: 15,
      thumbnailBytes: _samplePng,
      empresaNome: 'Estúdio 3D Teste',
      empresaRedes: const [
        {'key': 'instagram', 'label': 'Instagram', 'handle': '@estudio3dteste'},
      ],
    );

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: PublicQuoteScreen(
        initialData: data,
        onSubmitDecisionOverride: ({
          required quoteId,
          required approved,
          clientName,
          note,
        }) async {
          sentApproved = approved;
          sentName = clientName;
          sentNote = note;
          return null;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('public_quote_photo')), findsOneWidget);
    expect(find.byKey(const Key('btn_public_quote_aprovar')), findsOneWidget);
    expect(find.byKey(const Key('btn_public_quote_recusar')), findsOneWidget);
    expect(find.byKey(const Key('btn_public_quote_pdf')), findsOneWidget);
    expect(find.text('@estudio3dteste'), findsOneWidget);

    // Cliente aprova o orçamento
    await tester.ensureVisible(find.byKey(const Key('btn_public_quote_aprovar')));
    await tester.tap(find.byKey(const Key('btn_public_quote_aprovar')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('input_client_decision_name')), 'Mariana Costa');
    await tester.enterText(find.byKey(const Key('input_client_decision_note')), 'Pode produzir!');
    await tester.tap(find.byKey(const Key('btn_confirmar_decisao_cliente')));
    await tester.pumpAndSettle();

    expect(sentApproved, isTrue);
    expect(sentName, 'Mariana Costa');
    expect(sentNote, 'Pode produzir!');
    expect(find.byKey(const Key('card_client_decision_receipt')), findsOneWidget);
    expect(find.text('Orçamento Aprovado com Sucesso!'), findsOneWidget);
    expect(find.byKey(const Key('btn_public_quote_aprovar')), findsNothing);
  });

  testWidgets('PublicQuoteScreen interativa permite cliente recusar com motivo rápido', (tester) async {
    bool? sentApproved;
    String? sentNote;

    final data = PublicQuoteData(
      id: 'QTEST999',
      projeto: 'Peça Técnica ABS',
      materiaisResumo: 'ABS Preto 90g',
      tempoMinutos: 180,
      valorFinal: 79.90,
      formaPagamento: 'Pix',
    );

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.lightTheme,
      home: PublicQuoteScreen(
        initialData: data,
        onSubmitDecisionOverride: ({
          required quoteId,
          required approved,
          clientName,
          note,
        }) async {
          sentApproved = approved;
          sentNote = note;
          return null;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('btn_public_quote_recusar')));
    await tester.tap(find.byKey(const Key('btn_public_quote_recusar')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Preciso de prazo menor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirmar_decisao_cliente')));
    await tester.pumpAndSettle();

    expect(sentApproved, isFalse);
    expect(sentNote, 'Preciso de prazo menor');
    expect(find.text('Resposta Enviada — Orçamento Recusado'), findsOneWidget);
  });

  testWidgets('QuotesScreen exibe foto do orçamento, selo de Link Interativo e feedback do cliente', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final vendaId = 'venda_ui_$stamp';

    await tester.runAsync(() async {
      await DbHelper.database;
      await DbHelper.insert('vendas', {
        'id': vendaId,
        'codigoOrcamento': 'ORC-FOTO1',
        'valorTotal': 199.90,
        'statusOrcamento': 'APROVADO',
        'statusProducao': 'ORCAMENTO',
        'statusPagamento': 'PENDENTE',
        'observacoes': 'Item: Busto Super Herói | Tempo: 300 min',
        'thumbnailBase64': base64Encode(_samplePng),
        'publicQuoteId': 'QLINK777',
        'clientFeedback': 'Aprovado pelo cliente via link (Lucas): Show!',
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeService.darkTheme,
      home: const QuotesScreen(),
    ));
    for (int i = 0; i < 30; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.pumpAndSettle();

    // Ir para aba Aprovados
    await tester.tap(find.textContaining('Aprovados'));
    await tester.pumpAndSettle();

    expect(find.byKey(Key('thumb_orc_$vendaId')), findsOneWidget);
    expect(find.text('Link Interativo (QLINK777)'), findsOneWidget);
    expect(find.text('Aprovado pelo cliente via link (Lucas): Show!'), findsOneWidget);
  });
}
