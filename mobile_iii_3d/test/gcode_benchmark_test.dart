import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/services/pricing_calculator_service.dart';
import 'package:mobile_iii_3d/services/slicer_parser_service.dart';

class _RefCase {
  final String gcodeFile;
  final int refMin;
  final double refGrams;
  final double refTotal;

  const _RefCase(this.gcodeFile, this.refMin, this.refGrams, this.refTotal);
}

void main() {
  test('Benchmark 11 arquivos .gcode reais vs ZoomCalc3D PDFs (paridade exata)', () {
    const baseDir = r'D:\code\MOBILE-III\testes precificação';
    if (!Directory(baseDir).existsSync()) {
      return;
    }

    const cases = [
      _RefCase('3_PLA_bege_2h58m.gcode', 178, 52.79, 26.67),
      _RefCase('armor, waist_PETG_1h11m.gcode', 71, 13.56, 19.18),
      _RefCase('ARVORE-NATAL-PLA-109-90-BASE.gcode', 143, 40.56, 24.26),
      _RefCase('Ash Tray_PETG_5h49m.gcode', 349, 110.62, 46.68),
      _RefCase('BANDEJA_NATAL_PLA_2h42m.gcode', 162, 45.89, 25.49),
      _RefCase('barco-almeida-petg.gcode', 426, 78.75, 49.81),
      _RefCase('BERNARDO-DUMMY.gcode', 78, 14.50, 19.57),
      _RefCase('bogen-2_PETG_3h18m.gcode', 198, 77.49, 29.18),
      _RefCase('Box_PLA_57m31s.gcode', 58, 31.13, 19.69),
      _RefCase('Pill Buddy_PETG_1h48m.gcode', 108, 19.20, 21.26),
      _RefCase('Pill Buddy_PLA_1h26m.gcode', 86, 19.72, 20.27),
    ];

    // Perfil exato de zoomcalc3d_backup_2026-12-06.json:
    const watts = 160;
    const kwh = 1.3;
    const valorImp = 3570.0;
    const vidaUtil = 4000;
    const manutencaoH = 1.7;
    const custoKg = 63.75;
    const lucroMinimo = 15.0;

    for (final c in cases) {
      final file = File('$baseDir\\${c.gcodeFile}');
      if (!file.existsSync()) continue;

      final content = file.readAsStringSync();
      final parsed = SlicerParserService.parseGcodeString(content, c.gcodeFile);

      final slots = parsed.filaments
          .map((pf) => FilamentCostItem(
                nomeCor: 'Slot ${pf.slotIndex}',
                material: pf.material,
                precoPorQuilo: custoKg,
                pesoGramas: pf.weightGrams,
                slotAms: pf.slotIndex,
              ))
          .toList();

      final calc = PricingCalculatorService.calculate(
        filamentos: slots,
        pesoPurgaSuporteGramas: parsed.purgeWeightGrams,
        quantidadeTrocasFilamento: parsed.timeIncludesChanges ? 0 : parsed.filamentChanges,
        insumos: [],
        tempoImpressaoFatiadorMinutos: parsed.totalTimeMinutes,
        potenciaWatts: watts,
        valorKwh: kwh,
        valorAquisicaoImpressora: valorImp,
        vidaUtilHoras: vidaUtil,
        custoManutencaoHora: manutencaoH,
        tempoMaoDeObraMinutos: 0,
        valorHoraMaoDeObra: 0.0,
        taxaFalhaPercentual: 0.0,
        margemLucroPercentual: 100.0,
        lucroMinimoProjeto: lucroMinimo,
        taxaImpostoPercentual: 0.0,
      );

      expect(parsed.totalTimeMinutes, c.refMin, reason: 'Tempo divergente em ${c.gcodeFile}');
      expect(parsed.totalWeightGrams, closeTo(c.refGrams, 0.01), reason: 'Peso divergente em ${c.gcodeFile}');
      expect(
        double.parse(calc.precoVendaDiretaSugerido.toStringAsFixed(2)),
        c.refTotal,
        reason: 'Preço divergente em ${c.gcodeFile}',
      );
    }
  });

  test('Benchmark ORÇAMENTO_GTA_VI.gcode.3mf (AMS 4 mesas) vs ZoomCalc3D (paridade exata)', () {
    const filePath = r'D:\code\MOBILE-III\testes precificação\ORÇAMENTO_GTA_VI.gcode.3mf';
    final file = File(filePath);
    if (!file.existsSync()) return;

    final bytes = file.readAsBytesSync();
    final parsed = SlicerParserService.parse3mfBytes(bytes, 'ORÇAMENTO_GTA_VI.gcode.3mf');

    // Tempo somado das 4 mesas: 18082 + 1432 + 3620 + 5100 = 28234s = 471 min (7h51m)
    expect(parsed.totalTimeMinutes, 471);
    expect(parsed.timeIncludesChanges, isTrue);

    // Peso total consolidado: 289.44g em 5 filamentos únicos (sem duplicar por mesa)
    expect(parsed.totalWeightGrams, closeTo(289.44, 0.01));
    expect(parsed.filaments.length, 5);
    // Deve vir na ordem exata dos slots AMS: 1, 2, 3, 4, 5
    expect(parsed.filaments.map((f) => f.slotIndex).toList(), [1, 2, 3, 4, 5]);

    final byHex = {for (final f in parsed.filaments) f.colorHex.toUpperCase(): f.weightGrams};
    expect(byHex['#000000'], closeTo(227.51, 0.01));
    expect(byHex['#EC008C'], closeTo(54.29, 0.01));
    expect(byHex['#0000FF'], closeTo(4.25, 0.01));
    expect(byHex['#F26722'], closeTo(2.07, 0.01));
    expect(byHex['#FFFFFF'], closeTo(1.32, 0.01));

    // Preços/kg exatos de zoomcalc3d_backup_2026-12-06.json
    const precosPorHex = {
      '#000000': 126.46,
      '#EC008C': 113.90,
      '#0000FF': 100.00,
      '#F26722': 100.00,
      '#FFFFFF': 115.46,
    };

    final slots = parsed.filaments
        .map((pf) => FilamentCostItem(
              nomeCor: '${pf.material} ${pf.colorHex}',
              material: pf.material,
              precoPorQuilo: precosPorHex[pf.colorHex.toUpperCase()] ?? 100.0,
              pesoGramas: pf.weightGrams,
              slotAms: pf.slotIndex,
              colorHex: pf.colorHex,
            ))
        .toList();

    // Cálculo sem embalagem (Subtotal do PDF ZoomCalc3D: R$ 127,90; Custo c/ falha: R$ 63,50)
    final calc = PricingCalculatorService.calculate(
      filamentos: slots,
      pesoPurgaSuporteGramas: parsed.purgeWeightGrams,
      quantidadeTrocasFilamento: parsed.timeIncludesChanges ? 0 : parsed.filamentChanges,
      insumos: [],
      tempoImpressaoFatiadorMinutos: parsed.totalTimeMinutes,
      potenciaWatts: 160,
      valorKwh: 1.3,
      valorAquisicaoImpressora: 3570.0,
      vidaUtilHoras: 4000,
      custoManutencaoHora: 1.7,
      tempoMaoDeObraMinutos: 0,
      valorHoraMaoDeObra: 0.0,
      taxaFalhaPercentual: 10.0,
      margemLucroPercentual: 101.4327,
      lucroMinimoProjeto: 15.0,
      taxaImpostoPercentual: 0.0,
    );

    expect(calc.custoTotalFilamentos, closeTo(35.74, 0.01));
    expect(calc.custoEnergia, closeTo(1.63, 0.01));
    expect(calc.custoComMargemFalha, closeTo(63.50, 0.01));
    expect(calc.precoVendaDiretaSugerido, closeTo(127.90, 0.01));
  });
}
