import 'dart:convert';
import '../database/db_helper.dart';
import 'cloud_sync_service.dart';

class FilamentCalibrationData {
  static const List<String> defaultTests = [
    'Dinâmica de Fluxo (K)',
    'Vazão (Flow)',
    'Benchy (Barco)',
    'Torre Temp.',
    'Retração',
  ];

  final bool calibrado;
  final String? dataCalibracao;
  final double? fatorK;
  final double? vazaoFlowRatio;
  final int? tempBicoC;
  final int? tempMesaC;
  final double? velVolumetricaMax;
  final String? retracaoNotas;
  final List<String> testesRealizados;
  final double totalGramasCalibracao;
  final double totalCustoCalibracao;

  const FilamentCalibrationData({
    this.calibrado = false,
    this.dataCalibracao,
    this.fatorK,
    this.vazaoFlowRatio,
    this.tempBicoC,
    this.tempMesaC,
    this.velVolumetricaMax,
    this.retracaoNotas,
    this.testesRealizados = const [],
    this.totalGramasCalibracao = 0.0,
    this.totalCustoCalibracao = 0.0,
  });

  bool get hasAnySpec =>
      fatorK != null ||
      vazaoFlowRatio != null ||
      tempBicoC != null ||
      tempMesaC != null ||
      velVolumetricaMax != null ||
      (retracaoNotas != null && retracaoNotas!.trim().isNotEmpty) ||
      testesRealizados.isNotEmpty;

  String resumoCurto() {
    final parts = <String>[];
    if (fatorK != null) {
      parts.add('K: ${fatorK!.toStringAsFixed(3)}');
    }
    if (vazaoFlowRatio != null) {
      parts.add('Vazão: ${vazaoFlowRatio!.toStringAsFixed(2)}');
    }
    if (tempBicoC != null && tempMesaC != null) {
      parts.add('${tempBicoC!}°C / ${tempMesaC!}°C');
    } else if (tempBicoC != null) {
      parts.add('Bico ${tempBicoC!}°C');
    } else if (tempMesaC != null) {
      parts.add('Mesa ${tempMesaC!}°C');
    }
    if (velVolumetricaMax != null) {
      parts.add('${velVolumetricaMax!.toStringAsFixed(1)} mm³/s');
    }
    return parts.join(' • ');
  }

  FilamentCalibrationData copyWith({
    bool? calibrado,
    String? dataCalibracao,
    double? fatorK,
    double? vazaoFlowRatio,
    int? tempBicoC,
    int? tempMesaC,
    double? velVolumetricaMax,
    String? retracaoNotas,
    List<String>? testesRealizados,
    double? totalGramasCalibracao,
    double? totalCustoCalibracao,
  }) {
    return FilamentCalibrationData(
      calibrado: calibrado ?? this.calibrado,
      dataCalibracao: dataCalibracao ?? this.dataCalibracao,
      fatorK: fatorK ?? this.fatorK,
      vazaoFlowRatio: vazaoFlowRatio ?? this.vazaoFlowRatio,
      tempBicoC: tempBicoC ?? this.tempBicoC,
      tempMesaC: tempMesaC ?? this.tempMesaC,
      velVolumetricaMax: velVolumetricaMax ?? this.velVolumetricaMax,
      retracaoNotas: retracaoNotas ?? this.retracaoNotas,
      testesRealizados: testesRealizados ?? this.testesRealizados,
      totalGramasCalibracao: totalGramasCalibracao ?? this.totalGramasCalibracao,
      totalCustoCalibracao: totalCustoCalibracao ?? this.totalCustoCalibracao,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'calibrado': calibrado,
      if (dataCalibracao != null) 'dataCalibracao': dataCalibracao,
      if (fatorK != null) 'fatorK': fatorK,
      if (vazaoFlowRatio != null) 'vazaoFlowRatio': vazaoFlowRatio,
      if (tempBicoC != null) 'tempBicoC': tempBicoC,
      if (tempMesaC != null) 'tempMesaC': tempMesaC,
      if (velVolumetricaMax != null) 'velVolumetricaMax': velVolumetricaMax,
      if (retracaoNotas != null && retracaoNotas!.trim().isNotEmpty)
        'retracaoNotas': retracaoNotas!.trim(),
      'testesRealizados': testesRealizados,
      'totalGramasCalibracao': double.parse(totalGramasCalibracao.toStringAsFixed(2)),
      'totalCustoCalibracao': double.parse(totalCustoCalibracao.toStringAsFixed(2)),
    };
  }

  String encode() => jsonEncode(toMap());

  static FilamentCalibrationData decode(dynamic raw) {
    if (raw == null) return const FilamentCalibrationData();
    Map<String, dynamic>? map;
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is Map) {
          map = Map<String, dynamic>.from(parsed);
        }
      } catch (_) {
        return const FilamentCalibrationData();
      }
    }
    if (map == null) return const FilamentCalibrationData();

    final rawTests = map['testesRealizados'];
    final tests = <String>[];
    if (rawTests is List) {
      for (final t in rawTests) {
        final s = t?.toString().trim() ?? '';
        if (s.isNotEmpty) tests.add(s);
      }
    }

    return FilamentCalibrationData(
      calibrado: map['calibrado'] == true,
      dataCalibracao: map['dataCalibracao']?.toString(),
      fatorK: (map['fatorK'] as num?)?.toDouble(),
      vazaoFlowRatio: (map['vazaoFlowRatio'] as num?)?.toDouble(),
      tempBicoC: (map['tempBicoC'] as num?)?.toInt(),
      tempMesaC: (map['tempMesaC'] as num?)?.toInt(),
      velVolumetricaMax: (map['velVolumetricaMax'] as num?)?.toDouble(),
      retracaoNotas: map['retracaoNotas']?.toString(),
      testesRealizados: tests,
      totalGramasCalibracao: (map['totalGramasCalibracao'] as num?)?.toDouble() ?? 0.0,
      totalCustoCalibracao: (map['totalCustoCalibracao'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class FilamentCalibrationService {
  /// Salva a ficha técnica de calibração no cadastro do filamento.
  static Future<FilamentCalibrationData> salvarFicha({
    required Map<String, dynamic> filamento,
    required FilamentCalibrationData ficha,
  }) async {
    final id = filamento['id']?.toString();
    if (id == null || id.isEmpty) return ficha;

    final atual = await DbHelper.getById('filamentos', id) ?? Map<String, dynamic>.from(filamento);
    final updated = Map<String, dynamic>.from(atual);
    final fichaFinal = ficha.calibrado && (ficha.dataCalibracao == null || ficha.dataCalibracao!.isEmpty)
        ? ficha.copyWith(dataCalibracao: DateTime.now().toIso8601String())
        : ficha;
    updated['calibracaoJson'] = fichaFinal.encode();
    await DbHelper.update('filamentos', updated, id);
    CloudSyncService.dataVersion.value++;
    return fichaFinal;
  }

  /// Registra o consumo real de uma rodada de calibração (Benchy, fluxo K, vazão, torre),
  /// atualiza a ficha técnica, abate gramas do carretel, soma horas na máquina e lança o
  /// custo em `CALIBRACAO` (abatendo da Caixinha de Manutenção & Calibração, nunca de Avarias).
  static Future<({FilamentCalibrationData ficha, double custoRegistrado})> registrarConsumo({
    required Map<String, dynamic> filamento,
    required FilamentCalibrationData fichaBase,
    required double gramasGastas,
    int tempoMinutos = 0,
    String? impressoraId,
    String? descricaoTestes,
    bool darBaixaNoCarretel = true,
    bool lancarNoFinanceiro = true,
    bool marcarComoCalibrado = true,
    double custoKwh = 0.95,
    int potenciaWatts = 150,
  }) async {
    final id = filamento['id']?.toString();
    if (id == null || id.isEmpty) {
      return (ficha: fichaBase, custoRegistrado: 0.0);
    }

    final pesoInicial = (filamento['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
    final precoPago = (filamento['precoPago'] as num?)?.toDouble() ?? 100.0;
    final custoPorGrama = pesoInicial > 0 ? (precoPago / pesoInicial) : 0.10;
    final custoMaterial = gramasGastas.clamp(0.0, 99999.0) * custoPorGrama;
    final custoEnergia = tempoMinutos > 0
        ? (potenciaWatts / 1000.0) * (tempoMinutos / 60.0) * custoKwh
        : 0.0;
    final custoTotal = double.parse((custoMaterial + custoEnergia).toStringAsFixed(2));
    final nowIso = DateTime.now().toIso8601String();

    final fichaAtualizada = fichaBase.copyWith(
      calibrado: marcarComoCalibrado ? true : fichaBase.calibrado,
      dataCalibracao: nowIso,
      totalGramasCalibracao: fichaBase.totalGramasCalibracao + gramasGastas.clamp(0.0, 99999.0),
      totalCustoCalibracao: fichaBase.totalCustoCalibracao + custoTotal,
    );

    // 1. Persiste ficha atualizada primeiro para manter calibracaoJson intacta
    final atual = await DbHelper.getById('filamentos', id) ?? Map<String, dynamic>.from(filamento);
    final updated = Map<String, dynamic>.from(atual);
    updated['calibracaoJson'] = fichaAtualizada.encode();
    await DbHelper.update('filamentos', updated, id);

    // 2. Abate gramas do carretel
    if (darBaixaNoCarretel && gramasGastas > 0) {
      await DbHelper.darBaixaEstoqueFilamento(
        filamentoId: id,
        pesoGramas: gramasGastas,
      );
    }

    final nomeFil = '${filamento['marca'] ?? ''} ${filamento['corNome'] ?? ''}'.trim();
    final testesTexto = (descricaoTestes != null && descricaoTestes.trim().isNotEmpty)
        ? descricaoTestes.trim()
        : (fichaAtualizada.testesRealizados.isNotEmpty
            ? fichaAtualizada.testesRealizados.join(', ')
            : 'Calibração de filamento');

    // 3. Lança despesa em CALIBRACAO (desconta da Caixinha de Manutenção & Calibração)
    if (lancarNoFinanceiro && custoTotal > 0) {
      await DbHelper.insert('movimentacoes_caixa', {
        'tipo': 'SAIDA_DESPESA',
        'categoria': 'CALIBRACAO',
        'referenciaId': id,
        'descricao': 'Calibração $nomeFil (${gramasGastas.toStringAsFixed(1)}g • $testesTexto)',
        'valor': custoTotal,
        'dataMovimentacao': nowIso,
        'status': 'PAGO',
      });
    }

    // 4. Registra horas da impressora no histórico de produção
    if (tempoMinutos > 0 || gramasGastas > 0) {
      await DbHelper.insert('historico_producao', {
        'id': 'prod_cal_${DateTime.now().millisecondsSinceEpoch}',
        'vendaId': null,
        'produtoId': 'calibracao',
        'impressoraId': impressoraId ?? 'imp_1',
        'dataProducao': nowIso,
        'quantidadeProduzida': 1,
        'status': 'SUCESSO',
        'custoTotalProducao': custoTotal,
        'tempoImpressaoMinutos': tempoMinutos,
        'tipoOrdem': 'CALIBRACAO',
        'filamentosJson': jsonEncode([
          {
            'filamentoId': id,
            'nome': nomeFil,
            'pesoGramas': gramasGastas,
          },
        ]),
        'observacoes': '[Calibração] $nomeFil (${filamento['material'] ?? ''}) | '
            '${gramasGastas.toStringAsFixed(1)}g'
            '${tempoMinutos > 0 ? ' | Tempo: $tempoMinutos min' : ''}'
            ' | $testesTexto',
      });
    }

    CloudSyncService.dataVersion.value++;
    return (ficha: fichaAtualizada, custoRegistrado: custoTotal);
  }
}
