import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/auth/screens/login_screen.dart';
import 'package:mobile_iii_3d/main.dart';
import 'package:mobile_iii_3d/services/bundle_service.dart';
import 'package:mobile_iii_3d/services/finance_report_service.dart';
import 'package:mobile_iii_3d/services/order_workflow_service.dart';
import 'package:mobile_iii_3d/services/public_quote_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Checklist de Segurança (14 falhas)', () {
    testWidgets('#1 Rota /admin ou desconhecida sempre exige LoginScreen', (tester) async {
      await tester.pumpWidget(const MyApp(initialRouteOverride: '/admin'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    test('#4 e #5 PublicQuoteData.tryDecode rejeita valor negativo e normaliza quantidade -1', () {
      final negPricePayload = base64Url.encode(
        utf8.encode(jsonEncode({'p': 'Peça Teste', 'v': -99.90, 'q': 1})),
      );
      expect(PublicQuoteData.tryDecode(negPricePayload), isNull);

      final negQtyPayload = base64Url.encode(
        utf8.encode(jsonEncode({'p': 'Peça Teste', 'v': 50.0, 'q': -1, 'est': -5})),
      );
      final decoded = PublicQuoteData.tryDecode(negQtyPayload);
      expect(decoded, isNotNull);
      expect(decoded!.quantidadePecas, 1);
      expect(decoded.estoqueDisponivel, 0);
    });

    test('#5 OrderWorkflowService.registerPayment ignora valores negativos ou zero e BundleService trava quantidade -1', () async {
      await DbHelper.limparTodosDados();
      await DbHelper.insert('vendas', {
        'id': 'v_sec_neg',
        'codigoOrcamento': 'ORC-SEC-1',
        'valorTotal': 100.0,
        'valorJaPago': 0.0,
        'statusOrcamento': 'APROVADO',
        'statusProducao': 'CONCLUIDO',
        'statusPagamento': 'PENDENTE',
      });

      final resNeg = await OrderWorkflowService.registerPayment(
        vendaId: 'v_sec_neg',
        valorRecebidoAgora: -50.0,
      );
      expect(resNeg.valorRegistrado, 0.0);
      expect(await DbHelper.getAll('movimentacoes_caixa'), isEmpty);

      final calc = BundleService.calculate(
        items: const [
          BundleItemSelection(
            produtoId: 'p1',
            nome: 'Peça',
            quantidade: -5,
            precoUnitario: 60.0,
            custoUnitario: 25.0,
          ),
        ],
        descontoPercentualSolicitado: 150.0,
      );
      expect(calc.totalPecasNoConjunto, 1);
      expect(calc.precoFinalConjunto, closeTo(25.0, 0.01));
    });

    test('#12 CSV Formula Injection é neutralizado no relatório financeiro', () {
      expect(FinanceReportService.sanitizeCsvCell('=CMD|\' /C calc\'!A0'), "'=CMD|' /C calc'!A0");
      expect(FinanceReportService.sanitizeCsvCell('+2+3'), "'+2+3");
      expect(FinanceReportService.sanitizeCsvCell('-10+20'), "'-10+20");
      expect(FinanceReportService.sanitizeCsvCell('@SUM(A1:A5)'), "'@SUM(A1:A5)");
      expect(FinanceReportService.sanitizeCsvCell('Venda Mini Jesus; Lote 1'), 'Venda Mini Jesus, Lote 1');

      final csv = FinanceReportService.buildMonthlyCsv(
        movimentacoes: [
          {
            'dataMovimentacao': DateTime.now().toIso8601String(),
            'tipo': 'ENTRADA',
            'categoria': 'VENDA',
            'descricao': '=HYPERLINK("https://evil.test","Clique")',
            'status': 'PAGO',
            'valor': 10.0,
          },
        ],
        periodoLabel: 'Dez/2026',
        totalEntradas: 10.0,
        totalSaidas: 0.0,
        totalAvarias: 0.0,
      );
      expect(csv, contains("'=HYPERLINK("));
    });

    test('#2, #4, #7, #9, #10 e #14 firestore.rules mantém travas críticas de servidor', () {
      final rulesFile = File('firestore.rules');
      expect(rulesFile.existsSync(), isTrue);
      final rules = rulesFile.readAsStringSync();

      // Verificação de e-mail exigida no servidor para contas password
      expect(rules, contains("email_verified == true"));
      // Impede sequestro de workspace alheio na criação
      expect(rules, contains("workspaceId == ('ws_' + request.auth.uid)"));
      // Impede reuso de convite exigindo consumo atômico no mesmo WriteBatch via getAfter()
      expect(rules, contains('inviteAfter.used == true'));
      expect(rules, contains('inviteAfter.usedByUid == request.auth.uid'));
      // Impede escalada de privilégio (convite só pode dar editor/viewer e só altera o próprio uid)
      expect(rules, contains("role in ['editor', 'viewer']"));
      expect(rules, contains('members.diff(resource.data.members).affectedKeys()'));
      // Impede alterar valorFinal ou forjar clientDecisionAt em propostas públicas
      expect(rules, contains('request.resource.data.valorFinal == resource.data.valorFinal'));
      expect(rules, contains('request.resource.data.clientDecisionAt == request.time'));
      // Bloqueia listagem aberta de coleções públicas e bloqueia tudo por padrão
      expect(rules, contains('allow list: if false;'));
      expect(rules, contains('allow read, write: if false;'));
    });

    test('#10 Firebase App Check usa Site Key pública com Fraud Defense (reCAPTCHA Enterprise)', () async {
      expect(kWebRecaptchaSiteKey, startsWith('6L'));
      expect(kWebRecaptchaSiteKey.length, greaterThanOrEqualTo(30));
      final mainSource = File('lib/main.dart').readAsStringSync();
      expect(mainSource, contains('ReCaptchaEnterpriseProvider('));
      // Em ambiente de teste sem Firebase nativo, não deve lançar exceção
      await expectLater(initFirebaseAppCheckSafe(), completes);
    });
  });
}
