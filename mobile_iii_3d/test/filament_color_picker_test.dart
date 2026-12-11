import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:mobile_iii_3d/features/filaments/screens/filaments_screen.dart';
import 'package:mobile_iii_3d/widgets/filament_color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (int i = 0; i < 30; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        find.byType(AlertDialog).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('FilamentColorUtils (HEX, RGB, HSL, CMYK e casamento AMS)', () {
    test('converte corretamente entre HEX, RGB, HSL e CMYK', () {
      final red = FilamentColorUtils.parseHex('#f00');
      expect(FilamentColorUtils.toHex(red), '#FF0000');
      expect(FilamentColorUtils.redChannel(red), 255);
      expect(FilamentColorUtils.greenChannel(red), 0);
      expect(FilamentColorUtils.blueChannel(red), 0);

      final brown = FilamentColorUtils.fromRgb(139, 69, 19);
      expect(FilamentColorUtils.toHex(brown), '#8B4513');

      final fromHsl = FilamentColorUtils.fromHsl(240, 100, 50);
      expect(FilamentColorUtils.toHex(fromHsl), '#0000FF');
      final hslBack = FilamentColorUtils.toHsl(fromHsl);
      expect(hslBack.h, 240);
      expect(hslBack.s, 100);
      expect(hslBack.l, 50);

      final fromCmyk = FilamentColorUtils.fromCmyk(0, 100, 100, 0);
      expect(FilamentColorUtils.toHex(fromCmyk), '#FF0000');
      final cmykBack = FilamentColorUtils.toCmyk(fromCmyk);
      expect(cmykBack.c, 0);
      expect(cmykBack.m, 100);
      expect(cmykBack.y, 100);
      expect(cmykBack.k, 0);
    });

    test('casa família de material e cores exatas/aproximadas com o estoque AMS', () {
      expect(FilamentColorUtils.materialsMatch('PLA MATTE', 'PLA'), isTrue);
      expect(FilamentColorUtils.materialsMatch('PLA+', 'PLA'), isTrue);
      expect(FilamentColorUtils.materialsMatch('PETG', 'PLA'), isFalse);

      final stock = [
        {'id': '1', 'marca': 'ELEGOO', 'material': 'PLA MATTE', 'corNome': 'BRANCO', 'corHex': '#FFFFFF'},
        {'id': '2', 'marca': 'ELEGOO', 'material': 'PLA BASIC', 'corNome': 'BEGE', 'corHex': '#F5F5DC'},
        {'id': '3', 'marca': 'GENERIC', 'material': 'PLA BASIC', 'corNome': 'MARROM CAFÉ', 'corHex': '#8B4513'},
        {'id': '4', 'marca': 'MASTERPRINT', 'material': 'PLA HP', 'corNome': 'VERMELHO', 'corHex': '#DC2626'},
      ];

      final mBranco = FilamentColorUtils.matchStockFilament(stock, 'PLA', '#FFFFFF');
      expect(mBranco.colorMatched, isTrue);
      expect(mBranco.filament?['id'], '1');

      final mBege = FilamentColorUtils.matchStockFilament(stock, 'PLA', '#F5F5DC');
      expect(mBege.colorMatched, isTrue);
      expect(mBege.filament?['id'], '2');

      final mMarrom = FilamentColorUtils.matchStockFilament(stock, 'PLA', '#8B4513');
      expect(mMarrom.colorMatched, isTrue);
      expect(mMarrom.filament?['id'], '3');

      // Tom próximo de vermelho (#FF0000 casa com #DC2626 cadastrado)
      final mVermelho = FilamentColorUtils.matchStockFilament(stock, 'PLA', '#FF0000');
      expect(mVermelho.colorMatched, isTrue);
      expect(mVermelho.filament?['id'], '4');

      // Casamento por perfil/marca mesmo quando estoque ainda está com cor padrão #111827
      final stockSemCor = [
        {'id': 's1', 'marca': 'ELEGOO', 'material': 'PLA MATTE', 'corNome': 'BRANCO', 'corHex': '#111827'},
        {'id': 's2', 'marca': 'ELEGOO', 'material': 'PLA BASIC', 'corNome': 'BEGE', 'corHex': '#111827'},
        {'id': 's3', 'marca': 'GENERIC', 'material': 'PLA BASIC', 'corNome': 'MARROM CAFÉ', 'corHex': '#111827'},
        {'id': 's4', 'marca': 'MASTERPRINT', 'material': 'PLA HP', 'corNome': 'VERMELHO', 'corHex': '#111827'},
      ];
      expect(
        FilamentColorUtils.matchStockFilament(
          stockSemCor,
          'PLA',
          '#FFFFFF',
          slicerVendor: 'ELEGOO',
          slicerProfileName: 'ELEGOO PLA Matte BRANCO - 115,46',
          slicerCostPerKg: 115.46,
        ).filament?['id'],
        's1',
      );
      expect(
        FilamentColorUtils.matchStockFilament(
          stockSemCor,
          'PLA',
          '#8B4513',
          slicerVendor: 'ELEGOO',
          slicerProfileName: 'GENERIC PLA MARROM - 99',
          slicerCostPerKg: 99.0,
        ).filament?['id'],
        's3',
      );
      // Cor inexistente no estoque + preço real do fatiador -> retorna null para usar preço do fatiador
      expect(
        FilamentColorUtils.matchStockFilament(
          stockSemCor,
          'PLA',
          '#00FF00',
          slicerProfileName: 'Bambu PLA Verde Neon',
          slicerCostPerKg: 135.0,
        ).filament,
        isNull,
      );

      // Auto-seleção de impressora diferenciando A1 vs A1 Mini
      final printers = [
        {'id': 'p_mini', 'nome': 'Bambu Lab A1 Mini'},
        {'id': 'p_a1', 'nome': 'Bambu Lab A1'},
        {'id': 'p_p1s', 'nome': 'Bambu Lab P1S'},
      ];
      expect(FilamentColorUtils.matchPrinter(printers, 'Bambu Lab A1')?['id'], 'p_a1');
      expect(FilamentColorUtils.matchPrinter(printers, 'Bambu Lab A1 Mini 0.4 nozzle')?['id'], 'p_mini');
    });
  });

  testWidgets('FilamentsScreen permite escolher cor por HEX/RGB/HSL/CMYK no cadastro e na edição', (tester) async {
    await tester.runAsync(() async => await DbHelper.database);

    await tester.pumpWidget(const MaterialApp(home: FilamentsScreen(initialTabIndex: 0)));
    await _pumpUntilLoaded(tester);

    // 1. Cadastrar novo carretel escolhendo cor via HEX e RGB
    await tester.tap(find.text('Novo Carretel'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Elegoo Cor Teste');

    final abrirPaleta = find.byKey(const Key('btn_abrir_paleta_cor'));
    await tester.ensureVisible(abrirPaleta);
    await tester.tap(abrirPaleta);
    await tester.pumpAndSettle();

    // Testa aba HEX
    final hexTab = find.byKey(const Key('color_model_hex'));
    await tester.ensureVisible(hexTab);
    await tester.tap(hexTab);
    await tester.pumpAndSettle();
    final hexInput = find.byKey(const Key('input_color_hex'));
    await tester.ensureVisible(hexInput);
    await tester.enterText(hexInput, '#8B4513');
    await tester.pump();

    // Testa aba RGB sobrescrevendo para vermelho puro (255, 0, 0) -> #FF0000
    final rgbTab = find.byKey(const Key('color_model_rgb'));
    await tester.ensureVisible(rgbTab);
    await tester.tap(rgbTab);
    await tester.pumpAndSettle();
    final rInput = find.byKey(const Key('input_color_r'));
    await tester.ensureVisible(rInput);
    await tester.enterText(rInput, '255');
    final gInput = find.byKey(const Key('input_color_g'));
    await tester.ensureVisible(gInput);
    await tester.enterText(gInput, '0');
    final bInput = find.byKey(const Key('input_color_b'));
    await tester.ensureVisible(bInput);
    await tester.enterText(bInput, '0');
    await tester.pump();

    // Verifica que HSL e CMYK também abrem sem erro
    final hslTab = find.byKey(const Key('color_model_hsl'));
    await tester.ensureVisible(hslTab);
    await tester.tap(hslTab);
    await tester.pumpAndSettle();
    final cmykTab = find.byKey(const Key('color_model_cmyk'));
    await tester.ensureVisible(cmykTab);
    await tester.tap(cmykTab);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_confirmar_cor')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salvar Carretel'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await _pumpUntilLoaded(tester);

    final fils = await tester.runAsync(() => DbHelper.getAll('filamentos'));
    final salvo = fils!.firstWhere((f) => f['marca'] == 'Elegoo Cor Teste');
    expect(salvo['corHex'], '#FF0000');

    // 2. Editar o filamento cadastrado para Bege (#F5F5DC) via Paleta
    final cardText = find.textContaining('#FF0000');
    await tester.scrollUntilVisible(cardText, 200, scrollable: find.byType(Scrollable).last);
    expect(cardText, findsWidgets);
    final editButtons = find.byTooltip('Editar filamento');
    await tester.ensureVisible(editButtons.last);
    await tester.tap(editButtons.last);
    await tester.pumpAndSettle();

    final abrirPaletaEdit = find.byKey(const Key('btn_abrir_paleta_cor'));
    await tester.ensureVisible(abrirPaletaEdit);
    await tester.tap(abrirPaletaEdit);
    await tester.pumpAndSettle();

    final presetBege = find.byKey(const Key('preset_#F5F5DC'));
    await tester.ensureVisible(presetBege);
    await tester.tap(presetBege);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_confirmar_cor')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salvar Alterações'));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await _pumpUntilLoaded(tester);

    final atualizado = await tester.runAsync(() => DbHelper.getById('filamentos', salvo['id']));
    expect(atualizado?['corHex'], '#F5F5DC');
  });
}
