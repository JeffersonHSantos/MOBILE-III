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

  test('Benchmark HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27.gcode (~200MB) vs ZoomCalc3D (paridade exata)', () {
    const filePath = r'D:\code\MOBILE-III\testes precificação\HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27.gcode';
    final file = File(filePath);
    if (!file.existsSync()) return;

    final bytes = file.readAsBytesSync();
    final parsed = SlicerParserService.parseGcodeBytes(
      bytes,
      'HHAsthntHr_WnznhtWYnf_PLA_1d14h31m-27.gcode',
    );

    // Tempo real: 1d 14h 31m 16s = 2311 min (já inclui as 369 trocas AMS) e 27 peças na mesa
    expect(parsed.totalTimeMinutes, 2311);
    expect(parsed.timeIncludesChanges, isTrue);
    expect(parsed.filamentChanges, 0);
    expect(parsed.plateCopies, 27);

    // Metadados ricos extraídos do cabeçalho/config do Bambu Studio
    expect(parsed.printerModel, 'Bambu Lab A1');
    expect(parsed.printProfileName, 'MINI_JESUS');
    expect(parsed.maxHeightMm, closeTo(54.60, 0.01));
    expect(parsed.techSheet?.alturaFormatadaCm, '5,5 cm');
    expect(parsed.techSheet?.nozzleDiameterMm, closeTo(0.4, 0.01));
    expect(parsed.techSheet?.layerHeightMm, closeTo(0.16, 0.001));
    expect(parsed.techSheet?.totalLayers, 340);
    expect(parsed.techSheet?.infillDensity, '15%');
    expect(parsed.techSheet?.infillPattern, 'gyroid');
    expect(parsed.techSheet?.wallLoops, 3);
    expect(parsed.techSheet?.hasSupport, isTrue);
    expect(parsed.techSheet?.hasBrim, isTrue);

    // 4 filamentos sem arredondamento + custos/perfis vindos do Bambu Studio
    expect(parsed.totalWeightGrams, closeTo(432.03, 0.001));
    expect(parsed.filaments.length, 4);
    expect(parsed.filaments[0].weightGrams, closeTo(150.66, 0.001));
    expect(parsed.filaments[0].colorHex, '#FFFFFF');
    expect(parsed.filaments[0].costPerKg, closeTo(115.46, 0.01));
    expect(parsed.filaments[0].profileName, contains('BRANCO'));
    expect(parsed.filaments[1].weightGrams, closeTo(92.30, 0.001));
    expect(parsed.filaments[1].colorHex, '#F5F5DC');
    expect(parsed.filaments[1].costPerKg, closeTo(123.98, 0.01));
    expect(parsed.filaments[2].weightGrams, closeTo(123.12, 0.001));
    expect(parsed.filaments[2].colorHex, '#8B4513');
    expect(parsed.filaments[2].costPerKg, closeTo(99.00, 0.01));
    expect(parsed.filaments[3].weightGrams, closeTo(65.95, 0.001));
    expect(parsed.filaments[3].colorHex, '#FF0000');
    expect(parsed.filaments[3].costPerKg, closeTo(129.90, 0.01));
    expect(parsed.filaments[3].vendor, 'Masterprint');

    // Paridade exata com zoomcalc3d_backup_2026-12-10.json e CSV (125% margem)
    const precosZoomPorHex = {
      '#FFFFFF': 115.46,
      '#F5F5DC': 123.98,
      '#8B4513': 99.00,
      '#FF0000': 129.90,
    };

    final slotsZoom = parsed.filaments
        .map((pf) => FilamentCostItem(
              nomeCor: '${pf.material} ${pf.colorHex}',
              material: pf.material,
              precoPorQuilo: precosZoomPorHex[pf.colorHex.toUpperCase()] ?? 100.0,
              pesoGramas: pf.weightGrams,
              slotAms: pf.slotIndex,
              colorHex: pf.colorHex,
            ))
        .toList();

    final calcZoom = PricingCalculatorService.calculate(
      filamentos: slotsZoom,
      pesoPurgaSuporteGramas: 0.0,
      quantidadeTrocasFilamento: parsed.timeIncludesChanges ? 0 : parsed.filamentChanges,
      insumos: [],
      tempoImpressaoFatiadorMinutos: parsed.totalTimeMinutes,
      potenciaWatts: 160,
      valorKwh: 1.3,
      valorAquisicaoImpressora: 3570.0,
      vidaUtilHoras: 4000,
      custoManutencaoHora: 1.7,
      tempoMaoDeObraMinutos: 0,
      valorHoraMaoDeObra: 25.0,
      taxaFalhaPercentual: 10.0,
      margemLucroPercentual: 125.0,
      lucroMinimoProjeto: 15.0,
      taxaImpostoPercentual: 0.0,
      quantidadePecasNaMesa: parsed.plateCopies,
    );

    expect(calcZoom.tempoTotalEfetivoMinutos, 2311);
    expect(calcZoom.quantidadePecasNaMesa, 27);
    expect(calcZoom.custoTotalFilamentos, closeTo(49.5943, 0.001));
    expect(calcZoom.custoEnergia, closeTo(8.0115, 0.001));
    expect(calcZoom.custoDepreciacaoManutencao, closeTo(99.8544, 0.001));
    expect(calcZoom.custoComMargemFalha, closeTo(173.2063, 0.001));
    expect(calcZoom.lucroLiquidoEstimado, closeTo(216.5079, 0.001));
    expect(calcZoom.precoVendaDiretaSugerido, closeTo(389.7142, 0.001));
    expect(calcZoom.custoUnitarioComFalha, closeTo(173.2063 / 27, 0.001));
    expect(calcZoom.precoVendaDiretaUnitario, closeTo(389.7142 / 27, 0.001));
  });
}
