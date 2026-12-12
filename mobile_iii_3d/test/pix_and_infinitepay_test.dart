import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/features/quotes/screens/public_quote_screen.dart';
import 'package:mobile_iii_3d/main.dart';
import 'package:mobile_iii_3d/services/company_settings_service.dart';
import 'package:mobile_iii_3d/services/pix_service.dart';
import 'package:mobile_iii_3d/services/public_quote_service.dart';
import 'package:mobile_iii_3d/services/quote_export_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CompanySettingsService.setActiveUserScope(null);
  });

  group('Pix BR Code & InfinitePay', () {
    test('CRC16-CCITT bate com o vetor oficial EMVCo/BACEN', () {
      expect(PixService.computeCrc16Ccitt('123456789'), '29B1');
    });

    test('Gera BR Code Pix válido com valor exato, txid e checksum CRC16', () {
      final code = PixService.buildBrCode(
        pixKey: '(54) 99999-8888',
        merchantName: 'Bru e Jeff 3D Estúdio',
        merchantCity: 'Caxias do Sul',
        amount: 79.90,
        txId: 'ORC-2026-001',
      );
      expect(code, isNotNull);
      expect(code!, startsWith('000201'));
      expect(code, contains('br.gov.bcb.pix'));
      expect(code, contains('+5554999998888'));
      expect(code, contains('5303986'));
      expect(code, contains('540579.90'));
      expect(code, contains('5802BR'));
      expect(code, contains('BRU E JEFF 3D ESTUDIO'));
      expect(code, contains('CAXIAS DO SUL'));
      expect(code, contains('ORC2026001'));

      // Confere integridade do CRC16 nos últimos 4 dígitos
      final body = code.substring(0, code.length - 4);
      final crc = code.substring(code.length - 4);
      expect(body.endsWith('6304'), isTrue);
      expect(PixService.computeCrc16Ccitt(body), crc);

      // Rejeita chave vazia ou valor negativo
      expect(PixService.buildBrCode(pixKey: '  ', merchantName: 'Teste', amount: 10), isNull);
      expect(PixService.buildBrCode(pixKey: 'a@b.com', merchantName: 'Teste', amount: -5), isNull);
    });

    test('InfinitePay monta URL segura a partir da InfiniteTag e bloqueia esquemas/domínios inválidos', () {
      expect(PixService.buildInfinitePayUrl(r'$bruejeff3d'), 'https://pay.infinitepay.io/bruejeff3d');
      expect(PixService.buildInfinitePayUrl('bruejeff3d'), 'https://pay.infinitepay.io/bruejeff3d');
      expect(
        PixService.buildInfinitePayUrl('https://link.infinitepay.io/bruejeff3d/abc'),
        'https://link.infinitepay.io/bruejeff3d/abc',
      );
      expect(PixService.buildInfinitePayUrl('javascript:alert(1)'), isNull);
      expect(PixService.buildInfinitePayUrl('https://evil.example.com/pay'), isNull);
      expect(PixService.buildInfinitePayUrl('http://pay.infinitepay.io/tag'), isNull);
    });

    test('CompanySettingsService persiste e sincroniza pixChave, pixCidade e infinitePayHandle', () async {
      await CompanySettingsService.save(
        empresaNome: 'Bru e Jeff 3D',
        pixChave: 'pix@bruejeff3d.com.br',
        pixCidade: 'Caxias do Sul',
        infinitePayHandle: r'$bruejeff3d',
      );
      final loaded = await CompanySettingsService.load();
      expect(loaded.pixChave, 'pix@bruejeff3d.com.br');
      expect(loaded.pixCidade, 'Caxias do Sul');
      expect(loaded.infinitePayHandle, r'$bruejeff3d');

      final exported = await CompanySettingsService.exportMap();
      SharedPreferences.setMockInitialValues({});
      await CompanySettingsService.importMap(exported);
      final restored = await CompanySettingsService.load();
      expect(restored.pixChave, 'pix@bruejeff3d.com.br');
      expect(restored.pixCidade, 'Caxias do Sul');
      expect(restored.infinitePayHandle, r'$bruejeff3d');
    });

    testWidgets('Produto em estoque exibe Comprar Agora e só libera Pix/InfinitePay após confirmar', (tester) async {
      expect(
        PublicQuoteService.buildInteractiveUrl('QPIX1234', isReadyToBuy: true),
        'https://mobile-iii-3d.web.app/comprar?id=QPIX1234',
      );
      expect(
        PublicQuoteService.buildInteractiveUrl('QPIX1234', isReadyToBuy: false),
        'https://mobile-iii-3d.web.app/orcamento?id=QPIX1234',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PublicQuoteScreen(
            initialData: const PublicQuoteData(
              id: 'QPIX1234',
              codigoOrcamento: 'ORC-901',
              projeto: 'Dragão Articulado',
              materiaisResumo: 'PLA Silk Ouro',
              tempoMinutos: 180,
              valorFinal: 120.0,
              isCatalogItem: true,
              estoqueDisponivel: 3,
              empresaNome: 'Bru e Jeff 3D',
              empresaPixChave: 'pix@bruejeff3d.com.br',
              empresaPixCidade: 'Caxias do Sul',
              empresaInfinitePay: r'$studio3dbruejeff',
            ),
            onSubmitDecisionOverride: ({
              required String quoteId,
              required bool approved,
              String? clientName,
              String? note,
            }) async =>
                null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Antes de clicar em Comprar Agora: mostra botão Comprar e aviso, esconde QR Code Pix
      expect(find.text('Comprar Agora'), findsOneWidget);
      expect(find.byKey(const Key('banner_pix_apos_confirmar')), findsOneWidget);
      expect(find.byKey(const Key('qr_pix_brcode')), findsNothing);

      // Clica em Comprar Agora -> confirma compra
      await tester.ensureVisible(find.byKey(const Key('btn_public_quote_aprovar')));
      await tester.tap(find.byKey(const Key('btn_public_quote_aprovar')));
      await tester.pumpAndSettle();

      expect(find.text('Confirmar Compra?'), findsOneWidget);
      expect(find.text('Confirmar e Ver Pagamento'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_decisao_cliente')));
      await tester.pumpAndSettle();

      // Após confirmar: mostra status aguardando pagamento e revela Pix QR + InfinitePay
      expect(find.text('Pedido Reservado — Aguardando Pagamento!'), findsOneWidget);
      expect(find.byKey(const Key('card_pix_infinitepay')), findsOneWidget);
      expect(find.byKey(const Key('qr_pix_brcode')), findsOneWidget);
      expect(find.byKey(const Key('btn_copiar_pix_brcode')), findsOneWidget);
      expect(find.byKey(const Key('btn_pagar_infinitepay')), findsOneWidget);
    });

    testWidgets('Rota /comprar?id=... abre PublicQuoteScreen sem exigir login', (tester) async {
      await tester.pumpWidget(const MyApp(initialRouteOverride: '/comprar?q=invalid'));
      await tester.pumpAndSettle();
      expect(find.byType(PublicQuoteScreen), findsOneWidget);
    });

    test('PDF executivo gera bytes válidos com bloco QR Code Pix e InfinitePay', () async {
      final bytes = await QuoteExportService.buildPdfBytes(
        const QuoteExportData(
          projeto: 'Vaso Geométrico',
          materiaisResumo: 'PLA Branco',
          tempoMinutos: 90,
          valorFinal: 65.0,
          canalNome: 'Venda Direta',
          formaPagamento: 'Pix',
          codigoOrcamento: 'ORC-777',
        ),
        overrideCompanyName: 'Bru e Jeff 3D',
        overridePixChave: 'pix@bruejeff3d.com.br',
        overridePixCidade: 'Caxias do Sul',
        overrideInfinitePay: r'$bruejeff3d',
      );
      expect(bytes.length, greaterThan(1000));
    });
  });
}
