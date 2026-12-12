import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/pricing_calculator_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/filament_color_picker.dart';
import '../../../widgets/project_photo_picker.dart';

class PricingDraftState {
  static bool hasDraft = false;
  static String nomeItem = 'Novo Projeto 3D';
  static String pecasNaMesa = '1';
  static String? impressoraSelecionadaId;
  static String? canalVendaSelecionadoId;
  static String? formaPagamentoSelecionadaId;
  static String tempoImpressao = '2:00';
  static String tempoMaoDeObra = '15';
  static String trocasFilamento = '0';
  static String pesoPurga = '0.00';
  static String segundosPorTroca = '0';
  static List<FilamentCostItem> filamentosSlots = [];
  static List<InsumoCostItem> insumosAdicionados = [];
  static double margemLucro = 100.0;
  static double margemLucroInsumos = 0.0;
  static double taxaFalha = 10.0;
  static CommercialRoundingMode modoArredondamento = CommercialRoundingMode.none;
  static bool tempoFatiadorIncluiTrocas = false;
  static String? arquivoImportadoNome;
  static SlicerTechnicalSheet? fichaTecnica;
  static Uint8List? thumbnailBytes;

  static void reset() {
    hasDraft = false;
    nomeItem = 'Novo Projeto 3D';
    pecasNaMesa = '1';
    impressoraSelecionadaId = null;
    canalVendaSelecionadoId = null;
    formaPagamentoSelecionadaId = null;
    tempoImpressao = '2:00';
    tempoMaoDeObra = '15';
    trocasFilamento = '0';
    pesoPurga = '0.00';
    segundosPorTroca = '0';
    filamentosSlots = [];
    insumosAdicionados = [];
    margemLucro = 100.0;
    margemLucroInsumos = 0.0;
    taxaFalha = 10.0;
    modoArredondamento = CommercialRoundingMode.none;
    tempoFatiadorIncluiTrocas = false;
    arquivoImportadoNome = null;
    fichaTecnica = null;
    thumbnailBytes = null;
  }

  /// Carrega um produto salvo no Catálogo de Produtos de volta para a Calculadora de Precificação.
  static Future<void> loadFromCatalogProduct(Map<String, dynamic> produto) async {
    final prodId = produto['id']?.toString();
    final allFils = await DbHelper.getAll('filamentos');
    final allIns = await DbHelper.getAll('insumos');
    final prodFils = (await DbHelper.getAll('produto_filamentos'))
        .where((pf) => pf['produtoId']?.toString() == prodId)
        .toList();
    final prodIns = (await DbHelper.getAll('produto_insumos'))
        .where((pi) => pi['produtoId']?.toString() == prodId)
        .toList();

    reset();

    Map<String, dynamic> extra = {};
    final rawFicha = produto['fichaTecnicaJson']?.toString();
    if (rawFicha != null && rawFicha.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFicha);
        if (decoded is Map) extra = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }

    hasDraft = true;
    nomeItem = (produto['nome'] ?? 'Projeto 3D').toString();
    pecasNaMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999).toString();
    impressoraSelecionadaId = produto['impressoraPadraoId']?.toString();
    arquivoImportadoNome = (produto['arquivoFatiadoNome']?.toString().trim().isNotEmpty == true)
        ? produto['arquivoFatiadoNome'].toString()
        : null;

    final totalMin = (produto['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
    final trocas = (produto['quantidadeTrocasFilamento'] as num?)?.toInt() ?? 0;
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    tempoImpressao = '$h:${m.toString().padLeft(2, '0')}';
    tempoMaoDeObra = ((produto['tempoMaoDeObraMinutos'] as num?)?.toInt() ?? 0).toString();
    trocasFilamento = trocas.toString();
    pesoPurga = ((produto['pesoPurgaSuporteGramas'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    tempoFatiadorIncluiTrocas = trocas == 0 && arquivoImportadoNome != null;

    if (extra['margemLucro'] is num) {
      margemLucro = (extra['margemLucro'] as num).toDouble();
    }
    if (extra['taxaFalha'] is num) {
      taxaFalha = (extra['taxaFalha'] as num).toDouble();
    }
    if (extra['modoArredondamento'] is String) {
      final modeName = extra['modoArredondamento'].toString();
      modoArredondamento = CommercialRoundingMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => CommercialRoundingMode.none,
      );
    }
    if (extra['techSheet'] is Map) {
      fichaTecnica = SlicerTechnicalSheet.fromMap(
        Map<String, dynamic>.from(extra['techSheet'] as Map),
      );
    }
    if (extra['thumbnailBase64'] is String && (extra['thumbnailBase64'] as String).isNotEmpty) {
      try {
        thumbnailBytes = base64Decode(extra['thumbnailBase64'] as String);
      } catch (_) {
        thumbnailBytes = null;
      }
    }

    final restoredSlots = <FilamentCostItem>[];
    if (extra['filamentosSnapshot'] is List) {
      for (final raw in (extra['filamentosSnapshot'] as List)) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        restoredSlots.add(FilamentCostItem(
          filamentoId: m['filamentoId']?.toString(),
          nomeCor: (m['nomeCor'] ?? 'Filamento').toString(),
          material: (m['material'] ?? 'PLA').toString(),
          precoPorQuilo: (m['precoPorQuilo'] as num?)?.toDouble() ?? 120.0,
          pesoGramas: (m['pesoGramas'] as num?)?.toDouble() ?? 0.0,
          slotAms: (m['slotAms'] as num?)?.toInt() ?? 1,
          colorHex: m['colorHex']?.toString(),
        ));
      }
    }
    if (restoredSlots.isEmpty && prodFils.isNotEmpty) {
      for (final pf in prodFils) {
        final filId = pf['filamentoId']?.toString();
        final match = allFils.where((f) => f['id']?.toString() == filId);
        if (match.isEmpty) continue;
        final f = match.first;
        final pesoInicial = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
        final precoPago = (f['precoPago'] as num?)?.toDouble() ?? 120.0;
        final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;
        restoredSlots.add(FilamentCostItem(
          filamentoId: filId,
          nomeCor: '${f['marca']} - ${f['corNome']}',
          material: (f['material'] ?? 'PLA').toString(),
          precoPorQuilo: precoKg,
          pesoGramas: (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0,
          slotAms: (pf['slotAms'] as num?)?.toInt() ?? 1,
          colorHex: f['corHex']?.toString(),
        ));
      }
    }
    filamentosSlots = restoredSlots;

    final restoredIns = <InsumoCostItem>[];
    for (final pi in prodIns) {
      final insId = pi['insumoId']?.toString();
      final match = allIns.where((i) => i['id']?.toString() == insId);
      if (match.isEmpty) continue;
      final ins = match.first;
      final precoPacote = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
      final qtdComp = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
      final custoUnit = qtdComp > 0 ? (precoPacote / qtdComp) : 0.0;
      restoredIns.add(InsumoCostItem(
        insumoId: insId,
        nome: (ins['nome'] ?? 'Insumo').toString(),
        custoUnitario: custoUnit,
        quantidade: (pi['quantidadeUtilizada'] as num?)?.toInt() ?? 1,
      ));
    }
    insumosAdicionados = restoredIns;
  }
}

class PricingCalculatorScreen extends StatefulWidget {
  const PricingCalculatorScreen({super.key});

  @override
  State<PricingCalculatorScreen> createState() => _PricingCalculatorScreenState();
}

class _PricingCalculatorScreenState extends State<PricingCalculatorScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  // Dados carregados do banco
  List<Map<String, dynamic>> _impressoras = [];
  List<Map<String, dynamic>> _filamentosEstoque = [];
  List<Map<String, dynamic>> _insumosEstoque = [];
  List<Map<String, dynamic>> _canaisVenda = [];
  List<Map<String, dynamic>> _formasPagamento = [];
  Map<String, dynamic>? _configGeral;

  // Estado do formulário
  final _nomeItemController = TextEditingController(text: 'Novo Projeto 3D');
  final _pecasNaMesaController = TextEditingController(text: '1');
  String? _impressoraSelecionadaId;
  String? _canalVendaSelecionadoId;
  String? _formaPagamentoSelecionadaId;

  final _tempoImpressaoController = TextEditingController(text: '2:00');
  final _tempoMaoDeObraController = TextEditingController(text: '15');
  final _trocasFilamentoController = TextEditingController(text: '0');
  final _pesoPurgaController = TextEditingController(text: '0.00');
  final _segundosPorTrocaController = TextEditingController(text: '0');
  final _margemLucroController = TextEditingController(text: '100');
  final _taxaFalhaController = TextEditingController(text: '10');
  final _margemLucroInsumosController = TextEditingController(text: '0');

  // Filamentos adicionados (Slots do AMS ou monocolor)
  final List<FilamentCostItem> _filamentosSlots = [];

  // Insumos adicionados
  final List<InsumoCostItem> _insumosAdicionados = [];

  // Margens e Preço Comercial
  double _margemLucro = 100.0;
  double _margemLucroInsumos = 0.0;
  double _taxaFalha = 10.0;
  double _descontoSimuladoPct = 0.0;
  CommercialRoundingMode _modoArredondamento = CommercialRoundingMode.none;
  bool _tempoFatiadorIncluiTrocas = false;
  bool _isLoading = true;
  String? _arquivoImportadoNome;
  SlicerTechnicalSheet? _fichaTecnica;
  Uint8List? _thumbnailBytes;

  bool _restoringDraft = false;

  /// Formata gramas preservando ao menos 2 casas decimais (evita arredondar 150.66 para 150.7).
  String _formatGramsForInput(double grams) {
    final rounded2 = double.parse(grams.toStringAsFixed(2));
    if ((grams - rounded2).abs() < 0.0001) {
      return grams.toStringAsFixed(2);
    }
    return grams
        .toStringAsFixed(4)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Formata percentuais de forma limpa (ex: 100 -> "100", 12.5 -> "12,5", 101.43 -> "101,43").
  String _formatPercentForInput(double val) {
    if ((val - val.roundToDouble()).abs() < 0.0001) {
      return val.round().toString();
    }
    return val
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '')
        .replaceAll('.', ',');
  }

  void _syncPercentControllers() {
    _margemLucroController.text = _formatPercentForInput(_margemLucro);
    _taxaFalhaController.text = _formatPercentForInput(_taxaFalha);
    _margemLucroInsumosController.text = _formatPercentForInput(_margemLucroInsumos);
  }

  double _aplicarPrecoComercial(double valor) {
    return PricingCalculatorService.applyCommercialRounding(valor, _modoArredondamento);
  }

  int get _quantidadePecasNaMesa {
    final parsed = int.tryParse(_pecasNaMesaController.text.trim()) ?? 1;
    return parsed < 1 ? 1 : parsed.clamp(1, 9999);
  }

  double _precoBaseUnitarioExibido(PricingCalculationResult calc) {
    return _aplicarPrecoComercial(calc.precoVendaDiretaUnitario);
  }

  double _precoBaseMesaExibido(PricingCalculationResult calc) {
    if (calc.quantidadePecasNaMesa > 1 && _modoArredondamento != CommercialRoundingMode.none) {
      return _precoBaseUnitarioExibido(calc) * calc.quantidadePecasNaMesa;
    }
    return _aplicarPrecoComercial(calc.precoVendaDiretaSugerido);
  }

  double _precoCanalUnitarioExibido(PricingCalculationResult calc) {
    return _aplicarPrecoComercial(calc.precoMarketplaceUnitarioAvulso);
  }

  double _precoCanalMesaExibido(PricingCalculationResult calc) {
    final semTaxasCanal =
        (calc.precoMarketplaceSugerido - calc.precoVendaDiretaSugerido).abs() < 0.0001;
    if (semTaxasCanal) {
      return _precoBaseMesaExibido(calc);
    }
    return _aplicarPrecoComercial(calc.precoMarketplaceSugerido);
  }

  String _formatTempoMinutosCurto(double minutos) {
    final total = minutos.round();
    final h = total ~/ 60;
    final m = total % 60;
    if (h == 0) return '${m}min';
    if (m == 0) return '${h}h';
    return '${h}h${m.toString().padLeft(2, '0')}m';
  }

  @override
  void initState() {
    super.initState();
    _nomeItemController.addListener(_salvarRascunho);
    _pecasNaMesaController.addListener(_salvarRascunho);
    _tempoImpressaoController.addListener(_salvarRascunho);
    _tempoMaoDeObraController.addListener(_salvarRascunho);
    _trocasFilamentoController.addListener(_salvarRascunho);
    _pesoPurgaController.addListener(_salvarRascunho);
    _segundosPorTrocaController.addListener(_salvarRascunho);
    _carregarDadosIniciais();
  }

  void _salvarRascunho() {
    if (_isLoading || _restoringDraft) return;
    PricingDraftState.hasDraft = true;
    PricingDraftState.nomeItem = _nomeItemController.text;
    PricingDraftState.pecasNaMesa = _pecasNaMesaController.text;
    PricingDraftState.impressoraSelecionadaId = _impressoraSelecionadaId;
    PricingDraftState.canalVendaSelecionadoId = _canalVendaSelecionadoId;
    PricingDraftState.formaPagamentoSelecionadaId = _formaPagamentoSelecionadaId;
    PricingDraftState.tempoImpressao = _tempoImpressaoController.text;
    PricingDraftState.tempoMaoDeObra = _tempoMaoDeObraController.text;
    PricingDraftState.trocasFilamento = _trocasFilamentoController.text;
    PricingDraftState.pesoPurga = _pesoPurgaController.text;
    PricingDraftState.segundosPorTroca = _segundosPorTrocaController.text;
    PricingDraftState.filamentosSlots = List<FilamentCostItem>.from(_filamentosSlots);
    PricingDraftState.insumosAdicionados = List<InsumoCostItem>.from(_insumosAdicionados);
    PricingDraftState.margemLucro = _margemLucro;
    PricingDraftState.margemLucroInsumos = _margemLucroInsumos;
    PricingDraftState.taxaFalha = _taxaFalha;
    PricingDraftState.modoArredondamento = _modoArredondamento;
    PricingDraftState.tempoFatiadorIncluiTrocas = _tempoFatiadorIncluiTrocas;
    PricingDraftState.arquivoImportadoNome = _arquivoImportadoNome;
    PricingDraftState.fichaTecnica = _fichaTecnica;
    PricingDraftState.thumbnailBytes = _thumbnailBytes;
  }

  @override
  void dispose() {
    _salvarRascunho();
    _nomeItemController.removeListener(_salvarRascunho);
    _pecasNaMesaController.removeListener(_salvarRascunho);
    _tempoImpressaoController.removeListener(_salvarRascunho);
    _tempoMaoDeObraController.removeListener(_salvarRascunho);
    _trocasFilamentoController.removeListener(_salvarRascunho);
    _pesoPurgaController.removeListener(_salvarRascunho);
    _segundosPorTrocaController.removeListener(_salvarRascunho);
    _nomeItemController.dispose();
    _pecasNaMesaController.dispose();
    _tempoImpressaoController.dispose();
    _tempoMaoDeObraController.dispose();
    _trocasFilamentoController.dispose();
    _pesoPurgaController.dispose();
    _segundosPorTrocaController.dispose();
    _margemLucroController.dispose();
    _taxaFalhaController.dispose();
    _margemLucroInsumosController.dispose();
    super.dispose();
  }

  /// Converte "HH:MM" (ex: "2:30") ou minutos inteiros ("150") para minutos.
  int _parseTempoMinutos(String text) {
    final trimmed = text.trim();
    if (trimmed.contains(':')) {
      final parts = trimmed.split(':');
      final horas = int.tryParse(parts[0].trim()) ?? 0;
      final mins = parts.length > 1 ? (int.tryParse(parts[1].trim()) ?? 0) : 0;
      return (horas * 60) + mins;
    }
    return int.tryParse(trimmed) ?? 0;
  }

  Future<void> _carregarDadosIniciais() async {
    setState(() => _isLoading = true);
    final configs = await DbHelper.getAll('configuracoes_gerais');
    final imps = await DbHelper.getAll('impressoras');
    final fils = await DbHelper.getAll('filamentos');
    final ins = await DbHelper.getAll('insumos');
    final canais = await DbHelper.getAll('canais_venda');
    final formas = await DbHelper.getAll('formas_pagamento');

    _configGeral = configs.isNotEmpty ? configs.first : null;
    _impressoras = imps;
    _filamentosEstoque = fils;
    _insumosEstoque = ins;
    _canaisVenda = canais;
    _formasPagamento = formas;

    if (PricingDraftState.hasDraft) {
      _restoringDraft = true;
      _nomeItemController.text = PricingDraftState.nomeItem;
      _pecasNaMesaController.text = PricingDraftState.pecasNaMesa;
      _tempoImpressaoController.text = PricingDraftState.tempoImpressao;
      _tempoMaoDeObraController.text = PricingDraftState.tempoMaoDeObra;
      _trocasFilamentoController.text = PricingDraftState.trocasFilamento;
      _pesoPurgaController.text = PricingDraftState.pesoPurga;
      _segundosPorTrocaController.text = PricingDraftState.segundosPorTroca;
      _margemLucro = PricingDraftState.margemLucro;
      _margemLucroInsumos = PricingDraftState.margemLucroInsumos;
      _taxaFalha = PricingDraftState.taxaFalha;
      _modoArredondamento = PricingDraftState.modoArredondamento;
      _tempoFatiadorIncluiTrocas = PricingDraftState.tempoFatiadorIncluiTrocas;
      _arquivoImportadoNome = PricingDraftState.arquivoImportadoNome;
      _fichaTecnica = PricingDraftState.fichaTecnica;
      _thumbnailBytes = PricingDraftState.thumbnailBytes;
      _syncPercentControllers();

      if (_impressoras.any((i) => i['id'] == PricingDraftState.impressoraSelecionadaId)) {
        _impressoraSelecionadaId = PricingDraftState.impressoraSelecionadaId;
      } else if (_impressoras.isNotEmpty) {
        _impressoraSelecionadaId = _impressoras.first['id'];
      }

      if (_canaisVenda.any((c) => c['id'] == PricingDraftState.canalVendaSelecionadoId)) {
        _canalVendaSelecionadoId = PricingDraftState.canalVendaSelecionadoId;
      } else if (_canaisVenda.isNotEmpty) {
        _canalVendaSelecionadoId = _canaisVenda.first['id'];
      }

      if (_formasPagamento.any((f) => f['id'] == PricingDraftState.formaPagamentoSelecionadaId)) {
        _formaPagamentoSelecionadaId = PricingDraftState.formaPagamentoSelecionadaId;
      } else if (_formasPagamento.isNotEmpty) {
        _formaPagamentoSelecionadaId = _formasPagamento.first['id'];
      }

      // Restaura filamentos atualizando o preço/kg caso tenha sido editado no Estoque
      _filamentosSlots.clear();
      for (final slot in PricingDraftState.filamentosSlots) {
        final match = _filamentosEstoque.where((f) => f['id'] == slot.filamentoId);
        if (match.isNotEmpty) {
          final f = match.first;
          final pesoInicial = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
          final precoPago = (f['precoPago'] as num?)?.toDouble() ?? 120.0;
          final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;
          _filamentosSlots.add(FilamentCostItem(
            filamentoId: slot.filamentoId,
            nomeCor: slot.nomeCor.contains('#')
                ? slot.nomeCor
                : '${f['marca']} - ${f['corNome'] ?? 'Padrão'}',
            material: f['material'] ?? slot.material,
            precoPorQuilo: precoKg,
            pesoGramas: slot.pesoGramas,
            slotAms: slot.slotAms,
            colorHex: slot.colorHex ?? f['corHex']?.toString(),
          ));
        } else {
          _filamentosSlots.add(slot);
        }
      }

      // Restaura insumos atualizando custo unitário caso tenha sido editado no Estoque
      _insumosAdicionados.clear();
      for (final item in PricingDraftState.insumosAdicionados) {
        final match = _insumosEstoque.where((i) => i['id'] == item.insumoId);
        if (match.isNotEmpty) {
          final ins = match.first;
          final precoPacote = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
          final qtdComp = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
          final custoUnit = qtdComp > 0 ? (precoPacote / qtdComp) : 0.0;
          _insumosAdicionados.add(InsumoCostItem(
            insumoId: item.insumoId,
            nome: ins['nome'] ?? item.nome,
            custoUnitario: custoUnit,
            quantidade: item.quantidade,
          ));
        } else {
          _insumosAdicionados.add(item);
        }
      }
      _restoringDraft = false;
    } else {
      if (_configGeral != null) {
        _margemLucro = (_configGeral!['margemLucroPadraoPercentual'] as num?)?.toDouble() ?? 100.0;
        _taxaFalha = (_configGeral!['taxaFalhaPadraoPercentual'] as num?)?.toDouble() ?? 10.0;
      }
      _syncPercentControllers();

      if (_impressoras.isNotEmpty && _impressoraSelecionadaId == null) {
        _impressoraSelecionadaId = _impressoras.first['id'];
      }
      if (_canaisVenda.isNotEmpty && _canalVendaSelecionadoId == null) {
        _canalVendaSelecionadoId = _canaisVenda.first['id'];
      }
      if (_formasPagamento.isNotEmpty && _formaPagamentoSelecionadaId == null) {
        _formaPagamentoSelecionadaId = _formasPagamento.first['id'];
      }

      if (_filamentosEstoque.isNotEmpty && _filamentosSlots.isEmpty) {
        final f = _filamentosEstoque.first;
        final pesoInicial = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
        final precoPago = (f['precoPago'] as num?)?.toDouble() ?? 120.0;
        final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;

        _filamentosSlots.add(FilamentCostItem(
          filamentoId: f['id'],
          nomeCor: '${f['marca']} - ${f['corNome'] ?? 'Padrão'}',
          material: f['material'] ?? 'PLA',
          precoPorQuilo: precoKg,
          pesoGramas: 50.0,
          slotAms: 1,
          colorHex: f['corHex']?.toString(),
        ));
      }
    }

    if (mounted) {
      setState(() => _isLoading = false);
      _salvarRascunho();
    }
  }

  // ==========================================
  // MODAL: SELECIONAR E ADICIONAR FILAMENTO / SLOT AMS
  // ==========================================
  Future<void> _abrirModalAdicionarFilamento({int? editIndex}) async {
    final existing = editIndex != null ? _filamentosSlots[editIndex] : null;
    String? selectedId = existing?.filamentoId ??
        (_filamentosEstoque.isNotEmpty ? _filamentosEstoque.first['id'] as String? : null);
    if (_filamentosEstoque.isNotEmpty && !_filamentosEstoque.any((f) => f['id'] == selectedId)) {
      selectedId = _filamentosEstoque.first['id'] as String?;
    }

    bool isManual = _filamentosEstoque.isEmpty || (existing?.filamentoId?.startsWith('manual_') == true);
    String manualColorHex = FilamentColorUtils.toHex(
      FilamentColorUtils.parseHex(existing?.colorHex, fallback: const Color(0xFF4F46E5)),
    );
    final nomeManualCtrl = TextEditingController(
      text: (existing != null && isManual) ? existing.nomeCor : 'Filamento Avulso',
    );
    final precoKgManualCtrl = TextEditingController(
      text: (existing != null && isManual) ? existing.precoPorQuilo.toStringAsFixed(2) : '120.00',
    );
    final pesoCtrl = TextEditingController(
      text: existing != null ? _formatGramsForInput(existing.pesoGramas) : '35.00',
    );
    final slotCtrl = TextEditingController(
      text: (existing?.slotAms ?? (_filamentosSlots.length + 1)).toString(),
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            title: Text(existing != null ? 'Editar Filamento / Slot' : 'Adicionar Filamento / Slot AMS'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: false,
                        enabled: _filamentosEstoque.isNotEmpty,
                        label: const Text('Do Estoque'),
                        icon: const Icon(Icons.inventory_2_outlined, size: 16),
                      ),
                      const ButtonSegment(
                        value: true,
                        label: Text('Manual (R\$/kg)'),
                        icon: Icon(Icons.edit_note_rounded, size: 16),
                      ),
                    ],
                    selected: {isManual},
                    onSelectionChanged: (val) => setDlgState(() => isManual = val.first),
                  ),
                  const SizedBox(height: 12),
                  if (!isManual)
                    DropdownButtonFormField<String>(
                      value: selectedId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Escolha o Carretel do Estoque',
                        border: OutlineInputBorder(),
                      ),
                      items: _filamentosEstoque.map((f) {
                        final pesoAtual = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
                        return DropdownMenuItem<String>(
                          value: f['id'],
                          child: Row(
                            children: [
                              FilamentColorDot(hex: f['corHex']?.toString(), size: 16),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${f['marca']} • ${f['corNome']} (${f['material']}) - ${pesoAtual.toStringAsFixed(2)}g',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setDlgState(() => selectedId = val);
                      },
                    )
                  else ...[
                    TextFormField(
                      controller: nomeManualCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Descrição / Cor (opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: precoKgManualCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Valor do Filamento (R\$/kg)',
                        border: OutlineInputBorder(),
                        prefixText: 'R\$ ',
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilamentColorField(
                      selectedHex: manualColorHex,
                      onColorChanged: (hex) => setDlgState(() => manualColorHex = hex),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: pesoCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Peso Utilizado (g)',
                            border: OutlineInputBorder(),
                            suffixText: 'g',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: slotCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Slot AMS',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                onPressed: () {
                  final pesoG = NumberParser.parseDouble(
                    pesoCtrl.text,
                    existing?.pesoGramas ?? 30.0,
                  );
                  final slot = int.tryParse(slotCtrl.text) ?? 1;
                  late final FilamentCostItem novoItem;

                  if (isManual) {
                    final precoKg = NumberParser.parseDouble(precoKgManualCtrl.text, 120.0);
                    novoItem = FilamentCostItem(
                      filamentoId: existing?.filamentoId?.startsWith('manual_') == true
                          ? existing!.filamentoId
                          : 'manual_${DateTime.now().millisecondsSinceEpoch}',
                      nomeCor: nomeManualCtrl.text.trim().isEmpty ? 'Filamento Manual' : nomeManualCtrl.text.trim(),
                      material: 'Manual',
                      precoPorQuilo: precoKg,
                      pesoGramas: pesoG,
                      slotAms: slot,
                      colorHex: manualColorHex,
                    );
                  } else {
                    final fil = _filamentosEstoque.firstWhere((f) => f['id'] == selectedId);
                    final pesoInicial = (fil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
                    final precoPago = (fil['precoPago'] as num?)?.toDouble() ?? 120.0;
                    final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;

                    novoItem = FilamentCostItem(
                      filamentoId: fil['id'],
                      nomeCor: '${fil['marca']} - ${fil['corNome']}',
                      material: fil['material'] ?? 'PLA',
                      precoPorQuilo: precoKg,
                      pesoGramas: pesoG,
                      slotAms: slot,
                      colorHex: fil['corHex']?.toString() ?? existing?.colorHex,
                    );
                  }

                  setState(() {
                    if (editIndex != null) {
                      _filamentosSlots[editIndex] = novoItem;
                    } else {
                      _filamentosSlots.add(novoItem);
                    }
                  });
                  _salvarRascunho();
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                child: Text(existing != null ? 'Atualizar' : 'Adicionar'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL: SELECIONAR E ADICIONAR INSUMO / EMBALAGEM
  // ==========================================
  Future<void> _abrirModalAdicionarInsumo() async {
    if (_insumosEstoque.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhum insumo cadastrado no Estoque. Cadastre um insumo primeiro!'),
          backgroundColor: Color(0xFFD97706),
        ),
      );
      return;
    }

    String selectedId = _insumosEstoque.first['id'];
    final qtdCtrl = TextEditingController(text: '1');

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final ins = _insumosEstoque.firstWhere((i) => i['id'] == selectedId);
          final precoPacote = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
          final qtdComprada = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
          final custoUnit = qtdComprada > 0 ? (precoPacote / qtdComprada) : 0.0;

          return AlertDialog(
            title: const Text('Selecionar Insumo / Embalagem'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Escolha o Insumo do Estoque',
                      border: OutlineInputBorder(),
                    ),
                    items: _insumosEstoque.map((i) {
                      final pPct = (i['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
                      final qComp = (i['quantidadeComprada'] as num?)?.toInt() ?? 1;
                      final cUnit = qComp > 0 ? (pPct / qComp) : 0.0;
                      return DropdownMenuItem<String>(
                        value: i['id'],
                        child: Text(
                          '${i['nome']} (${_currencyFormat.format(cUnit)}/un • Saldo: ${i['quantidadeAtual']})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setDlgState(() => selectedId = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantidade Utilizada (un)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Custo unitário: ${_currencyFormat.format(custoUnit)}',
                    style: const TextStyle(color: Color(0xFF4F46E5), fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                onPressed: () {
                  final qtd = int.tryParse(qtdCtrl.text) ?? 1;
                  if (qtd <= 0) return;

                  setState(() {
                    final existingIdx = _insumosAdicionados.indexWhere((e) => e.insumoId == selectedId);
                    if (existingIdx >= 0) {
                      final old = _insumosAdicionados[existingIdx];
                      _insumosAdicionados[existingIdx] = InsumoCostItem(
                        insumoId: old.insumoId,
                        nome: old.nome,
                        custoUnitario: custoUnit,
                        quantidade: old.quantidade + qtd,
                      );
                    } else {
                      _insumosAdicionados.add(InsumoCostItem(
                        insumoId: ins['id'],
                        nome: ins['nome'] ?? 'Insumo',
                        custoUnitario: custoUnit,
                        quantidade: qtd,
                      ));
                    }
                  });
                  _salvarRascunho();
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Adicionar Insumo'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // LIMPAR TUDO NA ABA PRECIFICAÇÃO
  // ==========================================
  Future<void> _limparTudoPrecificacao() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.red),
            SizedBox(width: 8),
            Expanded(child: Text('Limpar Precificação?')),
          ],
        ),
        content: const Text(
          'Isso vai limpar o arquivo importado, nome do projeto, tempo, filamentos, insumos e restaurar as margens padrão.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Limpar Tudo'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    PricingDraftState.reset();
    _restoringDraft = true;
    setState(() {
      _arquivoImportadoNome = null;
      _nomeItemController.text = 'Novo Projeto 3D';
      _pecasNaMesaController.text = '1';
      _tempoImpressaoController.text = '0:00';
      _tempoMaoDeObraController.text = '0';
      _trocasFilamentoController.text = '0';
      _pesoPurgaController.text = '0.00';
      _segundosPorTrocaController.text = '0';
      _filamentosSlots.clear();
      _insumosAdicionados.clear();
      _margemLucro =
          (_configGeral?['margemLucroPadraoPercentual'] as num?)?.toDouble() ?? 100.0;
      _margemLucroInsumos = 0.0;
      _taxaFalha =
          (_configGeral?['taxaFalhaPadraoPercentual'] as num?)?.toDouble() ?? 10.0;
      _descontoSimuladoPct = 0.0;
      _modoArredondamento = CommercialRoundingMode.none;
      _tempoFatiadorIncluiTrocas = false;
      _fichaTecnica = null;
      _thumbnailBytes = null;
      _syncPercentControllers();
      if (_impressoras.isNotEmpty) {
        _impressoraSelecionadaId = _impressoras.first['id']?.toString();
      }
      if (_canaisVenda.isNotEmpty) {
        _canalVendaSelecionadoId = _canaisVenda.first['id']?.toString();
      }
      if (_formasPagamento.isNotEmpty) {
        _formaPagamentoSelecionadaId = _formasPagamento.first['id']?.toString();
      }
    });
    _restoringDraft = false;

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Precificação limpa com sucesso!'),
          backgroundColor: Color(0xFF475569),
        ),
      );
    }
  }

  // ==========================================
  // CARREGAR ARQUIVO .3MF / GCODE
  // ==========================================
  Future<void> _selecionarArquivo3D() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['3mf', 'gcode'],
    );

    if (files.isEmpty) return;

    final file = files.first;
    final bytes = await file.xFile.readAsBytes();

    // Recarrega impressoras e filamentos do estoque para garantir dados sempre atualizados
    final impsAtualizadas = await DbHelper.getAll('impressoras');
    final filsAtualizados = await DbHelper.getAll('filamentos');

    final name = file.name;
    SlicerParseResult parseResult;

    if (name.toLowerCase().endsWith('.3mf')) {
      parseResult = SlicerParserService.parse3mfBytes(bytes, name);
    } else {
      parseResult = SlicerParserService.parseGcodeBytes(bytes, name);
    }

    if (!mounted) return;
    final impressoraAutoNome = _aplicarParseResult(
      parseResult,
      impressorasAtualizadas: impsAtualizadas,
      filamentosAtualizados: filsAtualizados,
    );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Arquivo "$name" importado! '
          '${impressoraAutoNome != null ? "Impressora: $impressoraAutoNome • " : ""}'
          '${parseResult.plateCopies > 1 ? "${parseResult.plateCopies} peças na mesa • " : ""}'
          '${parseResult.filaments.length} filamento(s) • '
          '${parseResult.totalWeightGrams.toStringAsFixed(2)}g totais.',
        ),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  String? _aplicarParseResult(
    SlicerParseResult parseResult, {
    List<Map<String, dynamic>>? impressorasAtualizadas,
    List<Map<String, dynamic>>? filamentosAtualizados,
  }) {
    final name = parseResult.fileName;
    final cleanName = name
        .replaceAll(RegExp(r'\.gcode\.3mf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.3mf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.gcode$', caseSensitive: false), '');
    String? impressoraAutoDetectadaNome;

    setState(() {
      if (impressorasAtualizadas != null) {
        _impressoras = impressorasAtualizadas;
        final impStillExists = _impressoras.any(
          (i) => i['id']?.toString() == _impressoraSelecionadaId,
        );
        if (!impStillExists) {
          _impressoraSelecionadaId =
              _impressoras.isNotEmpty ? _impressoras.first['id']?.toString() : null;
        }
      }
      if (filamentosAtualizados != null) {
        _filamentosEstoque = filamentosAtualizados;
      }

      // 1. Auto-seleciona a impressora correspondente ao modelo do G-code / 3MF
      final matchedPrinter = FilamentColorUtils.matchPrinter(
        _impressoras,
        parseResult.printerModel,
      );
      if (matchedPrinter != null) {
        _impressoraSelecionadaId = matchedPrinter['id']?.toString();
        impressoraAutoDetectadaNome = matchedPrinter['nome']?.toString();
      }

      _arquivoImportadoNome = name;
      _nomeItemController.text = cleanName;
      _pecasNaMesaController.text = parseResult.plateCopies.toString();
      _fichaTecnica = parseResult.techSheet;
      _thumbnailBytes = parseResult.thumbnailBytes;
      if (parseResult.totalTimeMinutes > 0) {
        final h = parseResult.totalTimeMinutes ~/ 60;
        final m = parseResult.totalTimeMinutes % 60;
        _tempoImpressaoController.text = '$h:${m.toString().padLeft(2, '0')}';
      }
      _tempoFatiadorIncluiTrocas = parseResult.timeIncludesChanges;
      _trocasFilamentoController.text =
          parseResult.timeIncludesChanges ? '0' : parseResult.filamentChanges.toString();
      _pesoPurgaController.text = _formatGramsForInput(parseResult.purgeWeightGrams);

      if (parseResult.filaments.isNotEmpty) {
        _filamentosSlots.clear();
        for (final pf in parseResult.filaments) {
          final pfHex = FilamentColorUtils.toHex(
            FilamentColorUtils.parseHex(pf.colorHex),
          );

          final matchResult = FilamentColorUtils.matchStockFilament(
            _filamentosEstoque,
            pf.material,
            pfHex,
            slicerVendor: pf.vendor,
            slicerProfileName: pf.profileName,
            slicerCostPerKg: pf.costPerKg,
          );
          final matchedFil = matchResult.filament;

          if (matchedFil == null) {
            final precoFatiador = (pf.costPerKg != null && pf.costPerKg! > 0) ? pf.costPerKg! : 120.0;
            final labelPerfil = (pf.profileName != null && pf.profileName!.trim().isNotEmpty)
                ? pf.profileName!.trim()
                : '${pf.material} $pfHex';
            _filamentosSlots.add(FilamentCostItem(
              filamentoId: 'manual_slicer_${pf.slotIndex}_${DateTime.now().millisecondsSinceEpoch}',
              nomeCor: '$labelPerfil (fatiador)',
              material: pf.material,
              precoPorQuilo: precoFatiador,
              pesoGramas: pf.weightGrams,
              slotAms: pf.slotIndex,
              colorHex: pfHex,
            ));
            continue;
          }

          final pesoInicial = (matchedFil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
          final precoPago = (matchedFil['precoPago'] as num?)?.toDouble() ?? 120.0;
          final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;

          final String displayName;
          if (matchResult.colorMatched) {
            displayName = '${matchedFil['marca']} - ${matchedFil['corNome']}';
          } else {
            displayName = '${matchedFil['marca']} - ${matchedFil['corNome']} (${pf.material} $pfHex)';
          }

          _filamentosSlots.add(FilamentCostItem(
            filamentoId: matchedFil['id']?.toString(),
            nomeCor: displayName,
            material: matchedFil['material']?.toString() ?? pf.material,
            precoPorQuilo: precoKg,
            pesoGramas: pf.weightGrams,
            slotAms: pf.slotIndex,
            colorHex: pfHex,
          ));
        }
      }
    });
    _salvarRascunho();
    return impressoraAutoDetectadaNome;
  }

  /// Consolida os filamentos somando a gramatura total de cada um para exibição em cotações.
  String _buildResumoMateriaisConsolidado() {
    if (_filamentosSlots.isEmpty) return '';
    final Map<String, double> totaisPorFilamento = {};
    for (final f in _filamentosSlots) {
      final label = '${f.nomeCor} (${f.material})';
      totaisPorFilamento[label] = (totaisPorFilamento[label] ?? 0.0) + f.pesoGramas;
    }
    return totaisPorFilamento.entries
        .map((e) => '${e.key} ${e.value.toStringAsFixed(2)}g')
        .join(', ');
  }

  Color _parseColorHex(String? hex) {
    if (hex == null || hex.trim().isEmpty) return const Color(0xFF4F46E5);
    final cleaned = hex.trim().replaceAll('#', '');
    if (cleaned.length == 6) {
      final parsed = int.tryParse('FF$cleaned', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return const Color(0xFF4F46E5);
  }

  // ==========================================
  // CÁLCULO ATUALIZADO
  // ==========================================
  PricingCalculationResult _calcularResultadoParaCanal(Map<String, dynamic> canal) {
    final imp = _impressoras.firstWhere(
      (i) => i['id'] == _impressoraSelecionadaId,
      orElse: () => {
        'potenciaWatts': 150,
        'valorAquisicao': 2500.0,
        'vidaUtilHoras': 3000,
        'custoManutencaoHora': 0.80,
      },
    );

    final forma = _formasPagamento.firstWhere(
      (f) => f['id'] == _formaPagamentoSelecionadaId,
      orElse: () => {'taxaPercentual': 0.0},
    );

    final comissao = (canal['comissaoPercentual'] as num?)?.toDouble() ?? 0.0;
    final antecipacao = (canal['taxaAntecipacaoPercentual'] as num?)?.toDouble() ?? 0.0;
    final taxaFixa = (canal['taxaFixaPorVenda'] as num?)?.toDouble() ?? 0.0;
    final taxaPag = (forma['taxaPercentual'] as num?)?.toDouble() ?? 0.0;

    return PricingCalculatorService.calculate(
      filamentos: _filamentosSlots,
      pesoPurgaSuporteGramas: NumberParser.parseDouble(_pesoPurgaController.text, 0.0),
      quantidadeTrocasFilamento: int.tryParse(_trocasFilamentoController.text) ?? 0,
      segundosPorTroca: int.tryParse(_segundosPorTrocaController.text) ?? 0,
      insumos: _insumosAdicionados,
      tempoImpressaoFatiadorMinutos: _parseTempoMinutos(_tempoImpressaoController.text),
      potenciaWatts: (imp['potenciaWatts'] as num?)?.toInt() ?? 150,
      valorKwh: (_configGeral?['valorKwh'] as num?)?.toDouble() ?? 0.95,
      valorAquisicaoImpressora: (imp['valorAquisicao'] as num?)?.toDouble() ?? 2500.0,
      vidaUtilHoras: (imp['vidaUtilHoras'] as num?)?.toInt() ?? 3000,
      custoManutencaoHora: (imp['custoManutencaoHora'] as num?)?.toDouble() ?? 0.80,
      tempoMaoDeObraMinutos: int.tryParse(_tempoMaoDeObraController.text) ?? 15,
      valorHoraMaoDeObra: (_configGeral?['valorHoraMaoDeObra'] as num?)?.toDouble() ?? 25.0,
      taxaFalhaPercentual: _taxaFalha,
      margemLucroPercentual: _margemLucro,
      lucroMinimoProjeto: (_configGeral?['lucroMinimoProjeto'] as num?)?.toDouble() ?? 0.0,
      margemLucroInsumosPercentual: _margemLucroInsumos,
      comissaoMarketplacePercentual: comissao + antecipacao,
      taxaFixaMarketplace: taxaFixa,
      taxaPagamentoPercentual: taxaPag,
      taxaImpostoPercentual: (_configGeral?['taxaImpostoPercentual'] as num?)?.toDouble() ?? 6.0,
      quantidadePecasNaMesa: _quantidadePecasNaMesa,
    );
  }

  PricingCalculationResult _calcularResultado() {
    final canal = _canaisVenda.firstWhere(
      (c) => c['id'] == _canalVendaSelecionadoId,
      orElse: () => {
        'comissaoPercentual': 0.0,
        'taxaFixaPorVenda': 0.0,
        'taxaAntecipacaoPercentual': 0.0,
      },
    );
    return _calcularResultadoParaCanal(canal);
  }

  // ==========================================
  // SALVAR COMO PRODUTO NO CATÁLOGO
  // ==========================================
  Future<void> _salvarNoCatalogoProdutos(PricingCalculationResult calc) async {
    final filsAtuais = await DbHelper.getAll('filamentos');
    final insAtuais = await DbHelper.getAll('insumos');
    if (!mounted) return;
    _filamentosEstoque = filsAtuais;
    _insumosEstoque = insAtuais;

    final prodId = 'prod_${DateTime.now().millisecondsSinceEpoch}';
    final nomeProdCtrl = TextEditingController(text: _nomeItemController.text.trim());
    final eanCtrl = TextEditingController(
      text: '7893D${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
    );
    final estoqueProntoCtrl = TextEditingController(
      text: calc.quantidadePecasNaMesa.toString(),
    );
    final isLote = calc.quantidadePecasNaMesa > 1;
    final precoEfetivo = isLote
        ? _precoCanalUnitarioExibido(calc)
        : _precoCanalMesaExibido(calc);
    final pesoPurgaMesa = NumberParser.parseDouble(_pesoPurgaController.text, 0.0);

    final hasLinkedFilaments = _filamentosSlots.any(
      (f) => f.filamentoId != null && !f.filamentoId!.startsWith('manual_') && f.pesoGramas > 0,
    );
    final hasManualFilaments = _filamentosSlots.any(
      (f) => (f.filamentoId == null || f.filamentoId!.startsWith('manual_')) && f.pesoGramas > 0,
    );
    final hasLinkedInsumos = _insumosAdicionados.any(
      (i) => i.insumoId != null && i.quantidade > 0,
    );
    bool darBaixaEstoque = hasLinkedFilaments || hasLinkedInsumos;

    Map<String, double> calcularBaixaFilamentos(int qtdEstoque) {
      final fator = qtdEstoque > 0 ? (qtdEstoque / calc.quantidadePecasNaMesa) : 1.0;
      final Map<String, double> mapa = {};
      bool purgaAplicada = false;
      for (final f in _filamentosSlots) {
        if (f.filamentoId != null && !f.filamentoId!.startsWith('manual_')) {
          double pesoSlot = f.pesoGramas;
          if (!purgaAplicada && pesoPurgaMesa > 0) {
            pesoSlot += pesoPurgaMesa;
            purgaAplicada = true;
          }
          final desconto = pesoSlot * fator;
          if (desconto > 0) {
            mapa[f.filamentoId!] = (mapa[f.filamentoId!] ?? 0.0) + desconto;
          }
        }
      }
      return mapa;
    }

    Map<String, int> calcularBaixaInsumos(int qtdEstoque) {
      final fator = qtdEstoque > 0 ? (qtdEstoque / calc.quantidadePecasNaMesa) : 1.0;
      final Map<String, int> mapa = {};
      for (final ins in _insumosAdicionados) {
        if (ins.insumoId != null && ins.quantidade > 0) {
          final qtdIns = (ins.quantidade * fator).round();
          if (qtdIns > 0) {
            mapa[ins.insumoId!] = (mapa[ins.insumoId!] ?? 0) + qtdIns;
          }
        }
      }
      return mapa;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdDigitada = (int.tryParse(estoqueProntoCtrl.text.trim()) ?? 0).clamp(0, 999999);
          final baixaFils = calcularBaixaFilamentos(qtdDigitada);
          final baixaIns = calcularBaixaInsumos(qtdDigitada);
          final totalGramasBaixa = baixaFils.values.fold<double>(0.0, (s, g) => s + g);

          return AlertDialog(
            title: const Text('Salvar no Catálogo de Produtos'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    key: const Key('input_catalogo_nome_produto'),
                    controller: nomeProdCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nome do Produto no Catálogo',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isLote
                        ? 'Preço Unitário Sugerido (${calc.quantidadePecasNaMesa} na mesa): ${_currencyFormat.format(precoEfetivo)}'
                        : 'Preço Sugerido: ${_currencyFormat.format(precoEfetivo)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: eanCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Código de Barras do Produto',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const Key('input_catalogo_estoque_pronto'),
                    controller: estoqueProntoCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Estoque Pronto em Prateleira (un)',
                      helperText: isLote
                          ? 'Preenchido com o lote da mesa (${calc.quantidadePecasNaMesa} un). Ajuste se necessário.'
                          : null,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  if (hasLinkedFilaments || hasLinkedInsumos) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(8, 6, 10, 10),
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.primary, lightAlpha: 0.06, darkAlpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: context.appTintBorder(AppColors.primary, lightAlpha: 0.28, darkAlpha: 0.40),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              key: const Key('chk_baixa_filamento_catalogo'),
                              value: darBaixaEstoque,
                              onChanged: (v) => setDlgState(() => darBaixaEstoque = v ?? false),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                hasLinkedInsumos && hasLinkedFilaments
                                    ? 'Dar baixa nos filamentos e insumos usados'
                                    : hasLinkedFilaments
                                        ? 'Dar baixa nos filamentos usados nesta impressão'
                                        : 'Dar baixa nos insumos usados',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                darBaixaEstoque
                                    ? (totalGramasBaixa > 0
                                        ? 'Total a abater: -${totalGramasBaixa.toStringAsFixed(2)}g'
                                        : 'Será descontado do saldo em estoque')
                                    : 'Nenhum material será descontado do estoque agora.',
                                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                              ),
                            ),
                          ),
                          if (darBaixaEstoque && baixaFils.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            for (final entry in baixaFils.entries)
                              Builder(
                                builder: (_) {
                                  final match = _filamentosEstoque.where((f) => f['id'] == entry.key);
                                  final fil = match.isNotEmpty ? match.first : null;
                                  final nomeFil = fil != null
                                      ? '${fil['marca']} - ${fil['corNome']}'
                                      : 'Filamento';
                                  final saldoAtual = (fil?['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
                                  final saldoDepois = (saldoAtual - entry.value).clamp(0.0, 999999.0);
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 10, top: 2),
                                    child: Text(
                                      '• $nomeFil: -${entry.value.toStringAsFixed(2)}g (restará ${saldoDepois.toStringAsFixed(2)}g)',
                                      style: TextStyle(fontSize: 11.5, color: context.appTextPrimary),
                                    ),
                                  );
                                },
                              ),
                          ],
                          if (darBaixaEstoque && baixaIns.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            for (final entry in baixaIns.entries)
                              Builder(
                                builder: (_) {
                                  final match = _insumosEstoque.where((i) => i['id'] == entry.key);
                                  final ins = match.isNotEmpty ? match.first : null;
                                  final nomeIns = (ins?['nome'] ?? 'Insumo').toString();
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 10, top: 2),
                                    child: Text(
                                      '• $nomeIns: -${entry.value} un',
                                      style: TextStyle(fontSize: 11.5, color: context.appTextPrimary),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (hasManualFilaments) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Obs.: filamentos manuais (não vinculados a um carretel do Estoque) não sofrem baixa automática.',
                      style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                key: const Key('btn_confirmar_salvar_catalogo'),
                onPressed: () async {
                  final nomeFinal = nomeProdCtrl.text.trim().isEmpty
                      ? (_nomeItemController.text.trim().isEmpty
                          ? 'Produto 3D'
                          : _nomeItemController.text.trim())
                      : nomeProdCtrl.text.trim();
                  if (nomeFinal != _nomeItemController.text.trim()) {
                    _nomeItemController.text = nomeFinal;
                  }
                  final estoqueSalvo =
                      (int.tryParse(estoqueProntoCtrl.text.trim()) ?? 0).clamp(0, 999999);

                  final canal = _canaisVenda.firstWhere(
                    (c) => c['id'] == _canalVendaSelecionadoId,
                    orElse: () => {'nome': 'Venda Direta'},
                  );
                  final fp = _formasPagamento.firstWhere(
                    (f) => f['id'] == _formaPagamentoSelecionadaId,
                    orElse: () => {'nome': 'Pix'},
                  );
                  final encodedThumb = ImagePasteService.encodeBase64IfValid(_thumbnailBytes);
                  final fichaPayload = {
                    if (_fichaTecnica != null) 'techSheet': _fichaTecnica!.toMap(),
                    'thumbnailBase64': ?encodedThumb,
                    'resumoMateriais': _buildResumoMateriaisConsolidado(),
                    'canalNome': (canal['nome'] ?? 'Venda Direta').toString(),
                    'formaPagamento': (fp['nome'] ?? 'Pix').toString(),
                    'valorMesaTotal': _precoCanalMesaExibido(calc),
                    'custoBaseUnitario': calc.custoUnitarioComFalha,
                    'custoBaseTotal': calc.custoComMargemFalha,
                    'margemLucro': _margemLucro,
                    'taxaFalha': _taxaFalha,
                    'modoArredondamento': _modoArredondamento.name,
                    'filamentosSnapshot': _filamentosSlots
                        .map((f) => {
                              'filamentoId': f.filamentoId,
                              'nomeCor': f.nomeCor,
                              'material': f.material,
                              'precoPorQuilo': f.precoPorQuilo,
                              'pesoGramas': f.pesoGramas,
                              'slotAms': f.slotAms,
                              'colorHex': f.colorHex,
                            })
                        .toList(),
                  };

                  await DbHelper.insert('produtos', {
                    'id': prodId,
                    'nome': nomeFinal,
                    'impressoraPadraoId': _impressoraSelecionadaId,
                    'tempoImpressaoMinutos': calc.tempoTotalEfetivoMinutos,
                    'tempoMaoDeObraMinutos': int.tryParse(_tempoMaoDeObraController.text) ?? 15,
                    'pesoPurgaSuporteGramas': pesoPurgaMesa,
                    'quantidadeTrocasFilamento': int.tryParse(_trocasFilamentoController.text) ?? 0,
                    'estoqueProntoUnidades': estoqueSalvo,
                    'precoVendaSugerido': precoEfetivo,
                    'codigoBarrasProduto': eanCtrl.text.trim(),
                    'arquivoFatiadoNome': _arquivoImportadoNome ?? '',
                    'quantidadePecasNaMesa': calc.quantidadePecasNaMesa,
                    'fichaTecnicaJson': jsonEncode(fichaPayload),
                  });

                  for (final f in _filamentosSlots) {
                    if (f.filamentoId != null && !f.filamentoId!.startsWith('manual_')) {
                      await DbHelper.insert('produto_filamentos', {
                        'produtoId': prodId,
                        'filamentoId': f.filamentoId,
                        'pesoUtilizadoGramas': f.pesoGramas,
                        'slotAms': f.slotAms,
                      });
                    }
                  }

                  for (final ins in _insumosAdicionados) {
                    if (ins.insumoId != null) {
                      await DbHelper.insert('produto_insumos', {
                        'produtoId': prodId,
                        'insumoId': ins.insumoId,
                        'quantidadeUtilizada': ins.quantidade,
                      });
                    }
                  }

                  double totalBaixadoGramas = 0.0;
                  int totalBaixadoInsumos = 0;
                  if (darBaixaEstoque) {
                    final mapaFils = calcularBaixaFilamentos(estoqueSalvo);
                    for (final entry in mapaFils.entries) {
                      await DbHelper.darBaixaEstoqueFilamento(
                        filamentoId: entry.key,
                        pesoGramas: entry.value,
                      );
                      totalBaixadoGramas += entry.value;
                    }
                    final mapaIns = calcularBaixaInsumos(estoqueSalvo);
                    for (final entry in mapaIns.entries) {
                      await DbHelper.darBaixaEstoqueInsumo(
                        insumoId: entry.key,
                        quantidade: entry.value,
                      );
                      totalBaixadoInsumos += entry.value;
                    }
                    if (mounted) {
                      final updatedFils = await DbHelper.getAll('filamentos');
                      final updatedIns = await DbHelper.getAll('insumos');
                      if (mounted) {
                        setState(() {
                          _filamentosEstoque = updatedFils;
                          _insumosEstoque = updatedIns;
                        });
                      }
                    }
                  }
                  CloudSyncService.dataVersion.value++;

                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (mounted) {
                    final detalheBaixa = totalBaixadoGramas > 0 && totalBaixadoInsumos > 0
                        ? ' (-${totalBaixadoGramas.toStringAsFixed(2)}g de filamento e -$totalBaixadoInsumos insumo(s) do estoque)'
                        : totalBaixadoGramas > 0
                            ? ' (-${totalBaixadoGramas.toStringAsFixed(2)}g baixados do estoque de filamentos)'
                            : totalBaixadoInsumos > 0
                                ? ' (-$totalBaixadoInsumos insumo(s) baixados do estoque)'
                                : '';
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Produto "$nomeFinal" salvo no Catálogo$detalheBaixa!'),
                        backgroundColor: const Color(0xFF10B981),
                      ),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                child: const Text('Salvar Produto'),
              ),
            ],
          );
        },
      ),
    );
  }

  int get _validadeOrcamentoDias =>
      ((_configGeral?['validadeOrcamentoDias'] as num?)?.toInt() ?? 15).clamp(1, 365);

  QuoteExportData _buildExportData(PricingCalculationResult calc) {
    final canal = _canaisVenda.firstWhere(
      (c) => c['id'] == _canalVendaSelecionadoId,
      orElse: () => {'nome': 'Venda Direta'},
    );
    final fp = _formasPagamento.firstWhere(
      (f) => f['id'] == _formaPagamentoSelecionadaId,
      orElse: () => {'nome': 'Pix'},
    );
    final materiais = _buildResumoMateriaisConsolidado();

    final precoMesa = _precoCanalMesaExibido(calc);
    final precoUnit = calc.quantidadePecasNaMesa > 1
        ? precoMesa / calc.quantidadePecasNaMesa
        : null;
    final pesoTotalGramas =
        _filamentosSlots.fold<double>(0.0, (s, f) => s + f.pesoGramas) +
            NumberParser.parseDouble(_pesoPurgaController.text, 0.0);

    return QuoteExportData(
      projeto: _nomeItemController.text.trim().isEmpty
          ? 'Projeto 3D'
          : _nomeItemController.text.trim(),
      materiaisResumo: materiais,
      tempoMinutos: calc.tempoTotalEfetivoMinutos,
      valorFinal: precoMesa,
      canalNome: (canal['nome'] ?? 'Venda Direta').toString(),
      formaPagamento: (fp['nome'] ?? 'Pix').toString(),
      validadeDias: _validadeOrcamentoDias,
      quantidadePecas: calc.quantidadePecasNaMesa,
      valorUnitario: precoUnit,
      alturaMm: _fichaTecnica?.maxHeightMm,
      pesoGramas: pesoTotalGramas > 0 ? pesoTotalGramas : null,
      thumbnailBytes: _thumbnailBytes,
    );
  }

  Future<QuoteExportData> _garantirOrcamentoParaLinkInterativo(
    PricingCalculationResult calc,
    QuoteExportData baseData,
  ) async {
    final vendaId = 'venda_${DateTime.now().millisecondsSinceEpoch}';
    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
    final numOrc = stamp.substring(stamp.length - 6);
    final codigo = 'ORC-$numOrc';
    final precoMesa = _precoCanalMesaExibido(calc);
    final unitario = calc.quantidadePecasNaMesa > 1 ? precoMesa / calc.quantidadePecasNaMesa : precoMesa;

    final pesoPurga = NumberParser.parseDouble(_pesoPurgaController.text, 0.0);
    final filamentosPayload = <Map<String, dynamic>>[];
    bool purgaAplicada = false;
    for (final f in _filamentosSlots) {
      if (f.filamentoId != null && !f.filamentoId!.startsWith('manual_')) {
        double pesoTotalSlot = f.pesoGramas;
        if (!purgaAplicada && pesoPurga > 0) {
          pesoTotalSlot += pesoPurga;
          purgaAplicada = true;
        }
        filamentosPayload.add({
          'filamentoId': f.filamentoId,
          'nome': f.nomeCor,
          'pesoGramas': pesoTotalSlot,
        });
      }
    }
    final insumosPayload = _insumosAdicionados
        .where((i) => i.insumoId != null && i.quantidade > 0)
        .map((i) => {'insumoId': i.insumoId, 'nome': i.nome, 'quantidade': i.quantidade})
        .toList();

    await DbHelper.insert('vendas', {
      'id': vendaId,
      'codigoOrcamento': codigo,
      'clienteId': null,
      'canalVendaId': _canalVendaSelecionadoId,
      'formaPagamentoId': _formaPagamentoSelecionadaId,
      'dataCriacao': DateTime.now().toIso8601String(),
      'dataValidade': DateTime.now().add(Duration(days: _validadeOrcamentoDias)).toIso8601String(),
      'valorTotal': precoMesa,
      'descontoAplicado': 0.0,
      'valorJaPago': 0.0,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'statusPagamento': 'PENDENTE',
      'observacoes': 'Item: ${_nomeItemController.text} | '
          '${calc.quantidadePecasNaMesa > 1 ? "Qtd: ${calc.quantidadePecasNaMesa} un (${_currencyFormat.format(unitario)}/un) | " : ""}'
          '${_fichaTecnica?.alturaFormatadaCm != null ? "Altura: ${_fichaTecnica!.alturaFormatadaCm} | " : ""}'
          'Tempo: ${calc.tempoTotalEfetivoMinutos} min | '
          'Filamentos: ${_buildResumoMateriaisConsolidado()}'
          '${_insumosAdicionados.isNotEmpty ? " | Insumos: ${_insumosAdicionados.map((i) => "${i.quantidade}x ${i.nome}").join(", ")}" : ""}',
      'filamentosJson': jsonEncode(filamentosPayload),
      'insumosJson': jsonEncode(insumosPayload),
      if (ImagePasteService.encodeBase64IfValid(_thumbnailBytes) != null)
        'thumbnailBase64': ImagePasteService.encodeBase64IfValid(_thumbnailBytes),
    });
    CloudSyncService.dataVersion.value++;

    return baseData.copyWith(vendaId: vendaId, codigoOrcamento: codigo);
  }

  Future<void> _abrirMenuExportacaoCliente(PricingCalculationResult calc) async {
    final exportData = _buildExportData(calc);
    await QuoteExportService.showExportBottomSheet(
      context,
      exportData,
      onPrepareInteractiveLink: () => _garantirOrcamentoParaLinkInterativo(calc, exportData),
    );
  }

  // ==========================================
  // SALVAR COMO ORÇAMENTO
  // ==========================================
  Future<void> _salvarComoOrcamento(
    PricingCalculationResult calc, {
    double descontoInicial = 0.0,
  }) async {
    final clientes = await DbHelper.getAll('clientes');
    String? clienteIdSelecionado = clientes.isNotEmpty ? clientes.first['id'] : null;
    final descontoCtrl = TextEditingController(text: descontoInicial.toStringAsFixed(2));
    final sinalCtrl = TextEditingController(text: '0.00');

    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDlgState) {
            final precoEfetivo = _precoCanalMesaExibido(calc);
            final desconto = NumberParser.parseDouble(descontoCtrl.text, 0.0);
            final valorFinal = (precoEfetivo - desconto).clamp(0.0, 999999.0);
            final unitarioFinal = calc.quantidadePecasNaMesa > 1
                ? valorFinal / calc.quantidadePecasNaMesa
                : valorFinal;

            return AlertDialog(
              title: const Text('Salvar como Orçamento'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Selecione o cliente:'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: clienteIdSelecionado,
                      isExpanded: true,
                      items: clientes.map((c) {
                        return DropdownMenuItem<String>(
                          value: c['id'],
                          child: Text(c['nome'] ?? 'Sem nome'),
                        );
                      }).toList(),
                      onChanged: (val) => setDlgState(() => clienteIdSelecionado = val),
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: descontoCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Desconto (R\$)',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: sinalCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Sinal Pago (R\$)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Valor Final do Orçamento: ${_currencyFormat.format(valorFinal)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4F46E5), fontSize: 16),
                    ),
                    if (calc.quantidadePecasNaMesa > 1) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Lote com ${calc.quantidadePecasNaMesa} peças na mesa • ${_currencyFormat.format(unitarioFinal)} / un',
                        style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final numOrc = DateTime.now().millisecondsSinceEpoch.toString().substring(7);
                    final sinal = double.tryParse(sinalCtrl.text.replaceAll(',', '.')) ?? 0.0;
                    final statusPag = sinal >= valorFinal && valorFinal > 0
                        ? 'PAGO'
                        : sinal > 0
                            ? 'PARCIAL'
                            : 'PENDENTE';

                    final pesoPurga = NumberParser.parseDouble(_pesoPurgaController.text, 0.0);
                    final filamentosPayload = <Map<String, dynamic>>[];
                    bool purgaAplicada = false;
                    for (final f in _filamentosSlots) {
                      if (f.filamentoId != null && !f.filamentoId!.startsWith('manual_')) {
                        double pesoTotalSlot = f.pesoGramas;
                        if (!purgaAplicada && pesoPurga > 0) {
                          pesoTotalSlot += pesoPurga;
                          purgaAplicada = true;
                        }
                        filamentosPayload.add({
                          'filamentoId': f.filamentoId,
                          'nome': f.nomeCor,
                          'pesoGramas': pesoTotalSlot,
                        });
                      }
                    }

                    final insumosPayload = _insumosAdicionados
                        .where((i) => i.insumoId != null && i.quantidade > 0)
                        .map((i) => {
                              'insumoId': i.insumoId,
                              'nome': i.nome,
                              'quantidade': i.quantidade,
                            })
                        .toList();

                    await DbHelper.insert('vendas', {
                      'codigoOrcamento': 'ORC-$numOrc',
                      'clienteId': clienteIdSelecionado,
                      'canalVendaId': _canalVendaSelecionadoId,
                      'formaPagamentoId': _formaPagamentoSelecionadaId,
                      'dataCriacao': DateTime.now().toIso8601String(),
                      'dataValidade': DateTime.now().add(Duration(days: _validadeOrcamentoDias)).toIso8601String(),
                      'valorTotal': valorFinal,
                      'descontoAplicado': desconto,
                      'valorJaPago': sinal,
                      'statusOrcamento': 'PENDENTE',
                      'statusProducao': 'ORCAMENTO',
                      'statusPagamento': statusPag,
                      'observacoes': 'Item: ${_nomeItemController.text} | '
                          '${calc.quantidadePecasNaMesa > 1 ? "Qtd: ${calc.quantidadePecasNaMesa} un (${_currencyFormat.format(unitarioFinal)}/un) | " : ""}'
                          '${_fichaTecnica?.alturaFormatadaCm != null ? "Altura: ${_fichaTecnica!.alturaFormatadaCm} | " : ""}'
                          'Tempo: ${calc.tempoTotalEfetivoMinutos} min | '
                          'Filamentos: ${_buildResumoMateriaisConsolidado()}'
                          '${_insumosAdicionados.isNotEmpty ? " | Insumos: ${_insumosAdicionados.map((i) => "${i.quantidade}x ${i.nome}").join(", ")}" : ""}',
                      'filamentosJson': jsonEncode(filamentosPayload),
                      'insumosJson': jsonEncode(insumosPayload),
                      if (ImagePasteService.encodeBase64IfValid(_thumbnailBytes) != null)
                        'thumbnailBase64': ImagePasteService.encodeBase64IfValid(_thumbnailBytes),
                    });

                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Orçamento salvo com status PENDENTE!'),
                          backgroundColor: Color(0xFF10B981),
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Confirmar Orçamento'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final calc = _calcularResultado();
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 900;
    final isCompact = screenWidth < 560;

    final selectedImpId = _impressoras.any((i) => i['id']?.toString() == _impressoraSelecionadaId)
        ? _impressoraSelecionadaId
        : (_impressoras.isNotEmpty ? _impressoras.first['id']?.toString() : null);
    final selectedCanalId = _canaisVenda.any((c) => c['id']?.toString() == _canalVendaSelecionadoId)
        ? _canalVendaSelecionadoId
        : (_canaisVenda.isNotEmpty ? _canaisVenda.first['id']?.toString() : null);
    final selectedFormaId =
        _formasPagamento.any((f) => f['id']?.toString() == _formaPagamentoSelecionadaId)
            ? _formaPagamentoSelecionadaId
            : (_formasPagamento.isNotEmpty ? _formasPagamento.first['id']?.toString() : null);
    final totalGramasFilamentos =
        _filamentosSlots.fold<double>(0.0, (acc, f) => acc + f.pesoGramas);

    final formContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. IMPORTAÇÃO 3D & PROJETO (Estilo ZoomCalc3D)
        _SectionCard(
          icon: Icons.auto_awesome_rounded,
          title: '1. Arquivo 3D & Projeto',
          subtitle: 'Importe .3MF ou .GCODE para preencher tempo e peso',
          trailing: IconButton(
            key: const Key('btn_limpar_precificacao'),
            tooltip: 'Limpar tudo da Precificação',
            icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
            onPressed: _limparTudoPrecificacao,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: _selecionarArquivo3D,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  decoration: BoxDecoration(
                    color: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: context.appTintBorder(AppColors.primary, lightAlpha: 0.35, darkAlpha: 0.50),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      if (_thumbnailBytes != null)
                        GestureDetector(
                          onTap: () {
                            showDialog(
                              context: context,
                              builder: (ctx) => Dialog(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.memory(
                                          _thumbnailBytes!,
                                          fit: BoxFit.contain,
                                          height: 280,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _nomeItemController.text,
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                      const SizedBox(height: 6),
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Fechar'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                          child: Container(
                            key: const Key('preview_3mf_thumbnail'),
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: context.appCardBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: context.appBorder),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.memory(_thumbnailBytes!, fit: BoxFit.cover),
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.cloud_upload_outlined,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _arquivoImportadoNome ?? 'Carregar .3MF ou .GCODE',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: context.appTextPrimary,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _arquivoImportadoNome == null
                                  ? 'Bambu Studio, OrcaSlicer, PrusaSlicer ou Cura'
                                  : _thumbnailBytes != null
                                      ? 'Preview 3D carregado • toque na foto para ampliar'
                                      : 'Arquivo importado • toque para substituir',
                              style: TextStyle(
                                fontSize: 12,
                                color: context.appPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: context.appPrimary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _ResponsivePair(
                isCompact: isCompact,
                firstFlex: 3,
                secondFlex: 1,
                first: TextFormField(
                  controller: _nomeItemController,
                  decoration: InputDecoration(
                    labelText: 'Nome do Projeto / Peça',
                    prefixIcon: const Icon(Icons.view_in_ar_outlined),
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                second: TextFormField(
                  key: const Key('input_pecas_na_mesa'),
                  controller: _pecasNaMesaController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Peças na Mesa',
                    hintText: '1',
                    suffixText: 'un',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (_fichaTecnica?.printProfileName != null &&
                  _fichaTecnica!.printProfileName!.trim().isNotEmpty &&
                  _nomeItemController.text.trim() != _fichaTecnica!.printProfileName!.trim()) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    key: const Key('chip_usar_nome_perfil'),
                    avatar: const Icon(Icons.auto_fix_high_rounded, size: 15, color: Color(0xFF4F46E5)),
                    label: Text(
                      'Usar nome do perfil: "${_fichaTecnica!.printProfileName}"',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    onPressed: () {
                      setState(() => _nomeItemController.text = _fichaTecnica!.printProfileName!.trim());
                      _salvarRascunho();
                    },
                  ),
                ),
              ],
              if (_fichaTecnica != null && _fichaTecnica!.hasAnyInfo) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.description_outlined, size: 15, color: Color(0xFF4F46E5)),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Ficha Técnica do Fatiamento (uso interno • só o tamanho vai ao cliente)',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (_fichaTecnica!.alturaFormatadaCm != null)
                            _TechBadge(
                              icon: Icons.height_rounded,
                              label: 'Altura: ${_fichaTecnica!.alturaFormatadaCm}',
                              highlight: true,
                            ),
                          if (_fichaTecnica!.nozzleDiameterMm != null)
                            _TechBadge(
                              icon: Icons.radio_button_checked_rounded,
                              label: 'Bico ${_fichaTecnica!.nozzleDiameterMm}mm',
                            ),
                          if (_fichaTecnica!.layerHeightMm != null)
                            _TechBadge(
                              icon: Icons.layers_outlined,
                              label: 'Camada ${_fichaTecnica!.layerHeightMm}mm'
                                  '${_fichaTecnica!.totalLayers != null ? " (${_fichaTecnica!.totalLayers}x)" : ""}',
                            ),
                          if (_fichaTecnica!.infillDensity != null)
                            _TechBadge(
                              icon: Icons.grid_4x4_rounded,
                              label: 'Infill ${_fichaTecnica!.infillDensity}'
                                  '${_fichaTecnica!.infillPattern != null ? " ${_fichaTecnica!.infillPattern}" : ""}',
                            ),
                          if (_fichaTecnica!.wallLoops != null)
                            _TechBadge(
                              icon: Icons.border_outer_rounded,
                              label: '${_fichaTecnica!.wallLoops} paredes',
                            ),
                          if (_fichaTecnica!.hasSupport)
                            _TechBadge(
                              icon: Icons.account_tree_outlined,
                              label: 'Suporte${_fichaTecnica!.supportType != null ? ": ${_fichaTecnica!.supportType}" : ""}',
                              warning: true,
                            ),
                          if (_fichaTecnica!.hasBrim)
                            const _TechBadge(
                              icon: Icons.rounded_corner_rounded,
                              label: 'Com Brim',
                              warning: true,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. IMPRESSORA, CANAL & PAGAMENTO
        _SectionCard(
          icon: Icons.print_rounded,
          title: '2. Máquina & Canal de Venda',
          subtitle: 'Consumo energético, depreciação e taxas do canal',
          child: Column(
            children: [
              _ResponsivePair(
                isCompact: isCompact,
                firstFlex: 3,
                secondFlex: 2,
                first: DropdownButtonFormField<String>(
                  key: ValueKey('dropdown_impressora_${selectedImpId}_${_impressoras.length}'),
                  value: selectedImpId,
                  isExpanded: true,
                  hint: const Text(
                    'Nenhuma impressora no estoque (padrão)',
                    overflow: TextOverflow.ellipsis,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Impressora',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  items: _impressoras.map((i) {
                    return DropdownMenuItem<String>(
                      value: i['id']?.toString(),
                      child: Text(i['nome'] ?? '', overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: _impressoras.isEmpty
                      ? null
                      : (val) {
                          if (val == null) return;
                          setState(() => _impressoraSelecionadaId = val);
                          _salvarRascunho();
                        },
                ),
                second: TextFormField(
                  controller: _tempoImpressaoController,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                    labelText: 'Tempo Fatiador (h:min)',
                    hintText: 'Ex: 2:00 ou 1:30',
                    suffixText: 'h:min',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ??
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 12),
              _ResponsivePair(
                isCompact: isCompact,
                first: DropdownButtonFormField<String>(
                  key: ValueKey('dropdown_canal_${selectedCanalId}_${_canaisVenda.length}'),
                  value: selectedCanalId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Canal de Venda',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  items: _canaisVenda.map((c) {
                    return DropdownMenuItem<String>(
                      value: c['id']?.toString(),
                      child: Text(
                        '${c['nome']} (${c['comissaoPercentual']}%)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() => _canalVendaSelecionadoId = val);
                    _salvarRascunho();
                  },
                ),
                second: DropdownButtonFormField<String>(
                  key: ValueKey('dropdown_forma_${selectedFormaId}_${_formasPagamento.length}'),
                  value: selectedFormaId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Forma de Pagamento',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  items: _formasPagamento.map((f) {
                    return DropdownMenuItem<String>(
                      value: f['id']?.toString(),
                      child: Text(
                        '${f['nome']} (${f['taxaPercentual']}%)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() => _formaPagamentoSelecionadaId = val);
                    _salvarRascunho();
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // FOTO DA PEÇA / IMPRESSÃO (Ctrl+V ou Galeria)
        ProjectPhotoPickerCard(
          imageBytes: _thumbnailBytes,
          onChanged: (bytes) {
            setState(() => _thumbnailBytes = bytes);
            _salvarRascunho();
          },
          compact: isCompact,
        ),
        const SizedBox(height: 14),

        // 3. FILAMENTOS & AMS MULTICOR
        _SectionCard(
          icon: Icons.palette_outlined,
          title: '3. Filamentos & Slots AMS',
          subtitle: _filamentosSlots.isEmpty
              ? 'Multicor, trocas de filamento e torre de purga'
              : '${_filamentosSlots.length} filamento(s) • Total: ${totalGramasFilamentos.toStringAsFixed(2)}g',
          trailing: TextButton.icon(
            icon: const Icon(Icons.add_circle_outline, size: 18),
            label: const Text('Adicionar'),
            onPressed: () => _abrirModalAdicionarFilamento(),
          ),
          child: Builder(
            builder: (context) {
              // Calcula consumo acumulado por carretel do estoque para alertar saldo insuficiente
              final Map<String, double> consumoPorFilId = {};
              final pesoPurgaAtual = NumberParser.parseDouble(_pesoPurgaController.text, 0.0);
              bool purgaContada = false;
              for (final s in _filamentosSlots) {
                final fId = s.filamentoId;
                if (fId != null && !fId.startsWith('manual_')) {
                  double g = s.pesoGramas;
                  if (!purgaContada && pesoPurgaAtual > 0) {
                    g += pesoPurgaAtual;
                    purgaContada = true;
                  }
                  consumoPorFilId[fId] = (consumoPorFilId[fId] ?? 0.0) + g;
                }
              }

              final List<String> alertasEstoque = [];
              final Map<String, ({double saldo, double faltando})> faltasPorFilId = {};
              for (final entry in consumoPorFilId.entries) {
                final match = _filamentosEstoque.where((f) => f['id']?.toString() == entry.key);
                if (match.isEmpty) continue;
                final f = match.first;
                final saldo = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
                if (entry.value > saldo + 0.01) {
                  final faltando = entry.value - saldo;
                  faltasPorFilId[entry.key] = (saldo: saldo, faltando: faltando);
                  alertasEstoque.add(
                    '${f['marca']} - ${f['corNome']}: precisa ${entry.value.toStringAsFixed(2)}g, saldo ${saldo.toStringAsFixed(2)}g (faltam ${faltando.toStringAsFixed(2)}g)',
                  );
                }
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (alertasEstoque.isNotEmpty) ...[
                    Container(
                      key: const Key('banner_estoque_insuficiente'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.55)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Estoque insuficiente em ${alertasEstoque.length} carretel(is):',
                                  style: const TextStyle(
                                    color: Color(0xFFDC2626),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                ...alertasEstoque.map((msg) => Text(
                                      '• $msg',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                    )),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_filamentosSlots.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Nenhum filamento adicionado. Toque em "+ Adicionar".',
                        style: TextStyle(color: Color(0xFF64748B)),
                      ),
                    ),
                  ..._filamentosSlots.asMap().entries.map((entry) {
                    final index = entry.key;
                    final item = entry.value;
                    final slotColor = _parseColorHex(item.colorHex);
                    final slotTextColor =
                        slotColor.computeLuminance() > 0.55 ? const Color(0xFF0F172A) : Colors.white;
                    final faltaSlot = item.filamentoId != null ? faltasPorFilId[item.filamentoId!] : null;

                    final isDark = Theme.of(context).brightness == Brightness.dark;
                    final slotCardBg = isDark
                        ? Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)
                        : const Color(0xFFF8FAFC);
                    final slotCardBorder = faltaSlot != null
                        ? const Color(0xFFEF4444)
                        : (isDark ? Theme.of(context).dividerColor : const Color(0xFFE2E8F0));
                    final slotTitleColor = Theme.of(context).colorScheme.onSurface;
                    final slotSubtitleColor =
                        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: slotCardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: slotCardBorder,
                          width: faltaSlot != null ? 1.5 : 1.0,
                        ),
                      ),
                      child: InkWell(
                        onTap: () => _abrirModalAdicionarFilamento(editIndex: index),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: slotColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                ),
                                child: Text(
                                  '${item.slotAms}',
                                  style: TextStyle(
                                    color: slotTextColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.nomeCor,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: slotTitleColor,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${item.material} • ${_currencyFormat.format(item.precoPorQuilo)}/kg',
                                      style: TextStyle(fontSize: 11, color: slotSubtitleColor),
                                    ),
                                    if (faltaSlot != null)
                                      Text(
                                        'Saldo: ${faltaSlot.saldo.toStringAsFixed(2)}g • Faltam ${faltaSlot.faltando.toStringAsFixed(2)}g',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFDC2626),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _currencyFormat.format(item.custoTotal),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: slotTitleColor,
                                    ),
                                  ),
                                  Text(
                                    '${item.pesoGramas.toStringAsFixed(2)}g',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
                                    ),
                                  ),
                                ],
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                onPressed: () {
                                  setState(() => _filamentosSlots.removeAt(index));
                                  _salvarRascunho();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
              if (_tempoFatiadorIncluiTrocas) ...[
                const SizedBox(height: 6),
                Builder(
                  builder: (context) {
                    final trocasInformadas =
                        int.tryParse(_trocasFilamentoController.text.trim()) ?? 0;
                    final temDuplaContagem = trocasInformadas > 0;
                    final accentColor = temDuplaContagem
                        ? const Color(0xFFD97706)
                        : const Color(0xFF0284C7);
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: accentColor.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            temDuplaContagem
                                ? Icons.warning_amber_rounded
                                : Icons.info_outline_rounded,
                            size: 18,
                            color: accentColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              temDuplaContagem
                                  ? 'Atenção: o arquivo importado já inclui as trocas AMS no tempo total. Manter $trocasInformadas trocas aqui soma +${calc.tempoAdicionalTrocasMinutos} min em duplicidade.'
                                  : 'O tempo e o peso importados do fatiador já incluem as trocas do AMS e a purga. Mantenha "Trocas" e "Purga" em 0 (preencha apenas para extras).',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight:
                                    temDuplaContagem ? FontWeight.w600 : FontWeight.w500,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          if (temDuplaContagem) ...[
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: () {
                                setState(() => _trocasFilamentoController.text = '0');
                                _salvarRascunho();
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: accentColor,
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Zerar',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 8),
              if (isCompact) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _trocasFilamentoController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Trocas AMS',
                          hintText: 'Ex: 124',
                          filled: true,
                          fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _segundosPorTrocaController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Seg/Troca',
                          hintText: '0s',
                          filled: true,
                          fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _pesoPurgaController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Torre de Purga / Flush (g)',
                    hintText: 'Ex: 35.5',
                    suffixText: 'g',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _trocasFilamentoController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Trocas de Filamento',
                          hintText: 'Ex: 124',
                          filled: true,
                          fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _segundosPorTrocaController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Seg/Troca AMS',
                          hintText: '0s',
                          filled: true,
                          fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _pesoPurgaController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Purga / Flush (g)',
                          hintText: 'Ex: 35.5',
                          filled: true,
                          fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
            ],
          );
            },
          ),
        ),
        const SizedBox(height: 14),

        // 4. INSUMOS, MÃO DE OBRA & MARGEM
        _SectionCard(
          icon: Icons.tune_rounded,
          title: '4. Insumos, Mão de Obra & Margem',
          subtitle: 'Acessórios, acabamento e percentual de lucro',
          trailing: TextButton.icon(
            icon: const Icon(Icons.add_circle_outline, size: 18),
            label: const Text('Adicionar Insumo'),
            onPressed: _abrirModalAdicionarInsumo,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_insumosAdicionados.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Nenhum insumo adicionado (opcional).',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                  ),
                ),
              ..._insumosAdicionados.asMap().entries.map((entry) {
                final idx = entry.key;
                final item = entry.value;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.extension_rounded, size: 18, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.nome,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${_currencyFormat.format(item.custoUnitario)} / un',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.remove_circle_outline, size: 18),
                        onPressed: () {
                          setState(() {
                            if (item.quantidade > 1) {
                              _insumosAdicionados[idx] = InsumoCostItem(
                                insumoId: item.insumoId,
                                nome: item.nome,
                                custoUnitario: item.custoUnitario,
                                quantidade: item.quantidade - 1,
                              );
                            } else {
                              _insumosAdicionados.removeAt(idx);
                            }
                          });
                          _salvarRascunho();
                        },
                      ),
                      Text('${item.quantidade}x', style: const TextStyle(fontWeight: FontWeight.bold)),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.add_circle_outline, size: 18),
                        onPressed: () {
                          setState(() {
                            _insumosAdicionados[idx] = InsumoCostItem(
                              insumoId: item.insumoId,
                              nome: item.nome,
                              custoUnitario: item.custoUnitario,
                              quantidade: item.quantidade + 1,
                            );
                          });
                          _salvarRascunho();
                        },
                      ),
                      Text(
                        _currencyFormat.format(item.custoTotal),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                        onPressed: () {
                          setState(() => _insumosAdicionados.removeAt(idx));
                          _salvarRascunho();
                        },
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 6),
              if (_fichaTecnica != null && (_fichaTecnica!.hasSupport || _fichaTecnica!.hasBrim)) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.handyman_outlined, size: 16, color: Color(0xFFD97706)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${_fichaTecnica!.hasSupport && _fichaTecnica!.hasBrim ? "Suporte e Brim detectados" : _fichaTecnica!.hasSupport ? "Suporte detectado" : "Brim detectado"}'
                          '${_quantidadePecasNaMesa > 1 ? " em $_quantidadePecasNaMesa peças" : ""} — considere incluir tempo de limpeza/acabamento abaixo.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              _ResponsivePair(
                isCompact: isCompact,
                first: TextFormField(
                  controller: _tempoMaoDeObraController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Mão de Obra / Pós-processo (min)',
                    suffixText: 'min',
                    filled: true,
                    fillColor: Theme.of(context).inputDecorationTheme.fillColor ?? Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                second: _PercentSliderField(
                  key: const Key('field_margem_lucro'),
                  inputKey: const Key('input_margem_lucro'),
                  label: 'Margem de Lucro',
                  value: _margemLucro,
                  controller: _margemLucroController,
                  sliderMin: 0,
                  sliderMax: 400,
                  sliderDivisions: 400,
                  maxManualValue: 9999,
                  accentColor: const Color(0xFF10B981),
                  onChangedFromSlider: (val) {
                    setState(() {
                      _margemLucro = val;
                      _margemLucroController.text = _formatPercentForInput(val);
                    });
                    _salvarRascunho();
                  },
                  onChangedFromText: (val) {
                    setState(() => _margemLucro = val);
                    _salvarRascunho();
                  },
                ),
              ),
              const SizedBox(height: 10),
              _ResponsivePair(
                isCompact: isCompact,
                first: _PercentSliderField(
                  key: const Key('field_taxa_falha'),
                  inputKey: const Key('input_taxa_falha'),
                  label: 'Taxa de Risco / Falha',
                  value: _taxaFalha,
                  controller: _taxaFalhaController,
                  sliderMin: 0,
                  sliderMax: 50,
                  sliderDivisions: 50,
                  maxManualValue: 100,
                  accentColor: const Color(0xFFEF4444),
                  onChangedFromSlider: (val) {
                    setState(() {
                      _taxaFalha = val;
                      _taxaFalhaController.text = _formatPercentForInput(val);
                    });
                    _salvarRascunho();
                  },
                  onChangedFromText: (val) {
                    setState(() => _taxaFalha = val);
                    _salvarRascunho();
                  },
                ),
                second: _PercentSliderField(
                  key: const Key('field_margem_insumos'),
                  inputKey: const Key('input_margem_insumos'),
                  label: 'Lucro Extra nos Insumos',
                  prefixSign: '+',
                  value: _margemLucroInsumos,
                  controller: _margemLucroInsumosController,
                  sliderMin: 0,
                  sliderMax: 300,
                  sliderDivisions: 300,
                  maxManualValue: 9999,
                  accentColor: const Color(0xFF059669),
                  onChangedFromSlider: (val) {
                    setState(() {
                      _margemLucroInsumos = val;
                      _margemLucroInsumosController.text = _formatPercentForInput(val);
                    });
                    _salvarRascunho();
                  },
                  onChangedFromText: (val) {
                    setState(() => _margemLucroInsumos = val);
                    _salvarRascunho();
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final impAtual = _impressoras.firstWhere(
      (i) => i['id'] == _impressoraSelecionadaId,
      orElse: () => {'valorAquisicao': 2500.0, 'vidaUtilHoras': 3000, 'custoManutencaoHora': 0.80},
    );
    final valorAqImp = (impAtual['valorAquisicao'] as num?)?.toDouble() ?? 2500.0;
    final vidaUtilImp = (impAtual['vidaUtilHoras'] as num?)?.toInt() ?? 3000;
    final manutencaoHoraImp = (impAtual['custoManutencaoHora'] as num?)?.toDouble() ?? 0.80;
    final horasEfetivas = calc.tempoTotalEfetivoMinutos / 60.0;
    final custoDesgaste = (vidaUtilImp > 0 ? (valorAqImp / vidaUtilImp) : 0.0) * horasEfetivas;
    final custoManutencao = manutencaoHoraImp * horasEfetivas;

    final lucroMinConfig = (_configGeral?['lucroMinimoProjeto'] as num?)?.toDouble() ?? 0.0;
    final lucroPercentualPuro = calc.custoComMargemFalha * (_margemLucro / 100.0);
    final lucroMinAplicado = lucroMinConfig > 0 && lucroMinConfig > lucroPercentualPuro;

    final isLoteMesa = calc.quantidadePecasNaMesa > 1;
    final precoBaseUnitarioExibido = _precoBaseUnitarioExibido(calc);
    final precoBaseExibido = _precoBaseMesaExibido(calc);
    final precoCanalUnitarioExibido = _precoCanalUnitarioExibido(calc);
    final precoCanalExibido = _precoCanalMesaExibido(calc);
    final lucroExibido = precoBaseExibido - calc.custoComMargemFalha;
    final lucroUnitarioExibido = precoBaseUnitarioExibido - calc.custoUnitarioComFalha;
    final paybackUnidades = isLoteMesa
        ? (lucroUnitarioExibido > 0 ? (valorAqImp / lucroUnitarioExibido).ceil() : 0)
        : (lucroExibido > 0 ? (valorAqImp / lucroExibido).ceil() : 0);
    final paybackMesas = (isLoteMesa && lucroExibido > 0) ? (valorAqImp / lucroExibido).ceil() : 0;
    final gramasPorUnidade =
        (totalGramasFilamentos + NumberParser.parseDouble(_pesoPurgaController.text, 0.0)) /
            calc.quantidadePecasNaMesa;

    final summaryContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // CARD PRINCIPAL ESTILO ZOOMCALC3D
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF1E293B)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Topo gradiente sutil (PROJETO TOTAL + LUCRO + CUSTO + Arredondar)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F172A), Color(0xFF171E35)],
                  ),
                  border: Border(
                    top: BorderSide(color: Color(0xFF22D3EE), width: 2),
                    bottom: BorderSide(color: Color(0xFF1E293B)),
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      isLoteMesa
                          ? 'PREÇO UNITÁRIO (1 DE ${calc.quantidadePecasNaMesa} NA MESA)'
                          : 'PROJETO TOTAL',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF22D3EE),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isLoteMesa
                          ? '${_currencyFormat.format(precoBaseUnitarioExibido)} / un'
                          : _currencyFormat.format(precoBaseExibido),
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (isLoteMesa) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF22D3EE).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF22D3EE).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Mesa completa (${calc.quantidadePecasNaMesa} un): ${_currencyFormat.format(precoBaseExibido)}',
                          style: const TextStyle(
                            color: Color(0xFF67E8F9),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    if (lucroMinAplicado) ...[
                      const SizedBox(height: 6),
                      Text(
                        'LUCRO MÍNIMO DE ${_currencyFormat.format(lucroMinConfig)} APLICADO (CONFIG.)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFF59E0B),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF10B981).withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      isLoteMesa ? 'LUCRO / UN' : 'LUCRO',
                                      style: const TextStyle(
                                        color: Color(0xFF10B981),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      _currencyFormat.format(
                                        isLoteMesa ? lucroUnitarioExibido : lucroExibido,
                                      ),
                                      style: const TextStyle(
                                        color: Color(0xFF34D399),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                if (isLoteMesa) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Mesa: ${_currencyFormat.format(lucroExibido)}',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      color: Color(0xFF6EE7B7),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF334155)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      isLoteMesa ? 'CUSTO / UN' : 'CUSTO',
                                      style: const TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      _currencyFormat.format(
                                        isLoteMesa
                                            ? calc.custoUnitarioComFalha
                                            : calc.custoComMargemFalha,
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                if (isLoteMesa) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Mesa: ${_currencyFormat.format(calc.custoComMargemFalha)}',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFA855F7).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFA855F7).withValues(
                            alpha: _modoArredondamento != CommercialRoundingMode.none ? 0.75 : 0.35,
                          ),
                        ),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.local_offer_rounded, size: 13, color: Color(0xFFD8B4FE)),
                              SizedBox(width: 4),
                              Text(
                                'Preço Comercial:',
                                style: TextStyle(
                                  color: Color(0xFFD8B4FE),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          _CommercialPriceChip(
                            key: const Key('chip_preco_exato'),
                            label: 'Exato',
                            selected: _modoArredondamento == CommercialRoundingMode.none,
                            onTap: () {
                              setState(() => _modoArredondamento = CommercialRoundingMode.none);
                              _salvarRascunho();
                            },
                          ),
                          _CommercialPriceChip(
                            key: const Key('chip_preco_90'),
                            label: ',90',
                            selected: _modoArredondamento == CommercialRoundingMode.ending90,
                            onTap: () {
                              setState(() => _modoArredondamento = CommercialRoundingMode.ending90);
                              _salvarRascunho();
                            },
                          ),
                          _CommercialPriceChip(
                            key: const Key('chip_preco_99'),
                            label: ',99',
                            selected: _modoArredondamento == CommercialRoundingMode.ending99,
                            onTap: () {
                              setState(() => _modoArredondamento = CommercialRoundingMode.ending99);
                              _salvarRascunho();
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // COMPOSIÇÃO COM PONTOS COLORIDOS
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'COMPOSIÇÃO',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        Text(
                          'TOTAL',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _ZoomCompRow(
                      dotColor: const Color(0xFF3B82F6),
                      label: 'Filamento${calc.custoPurgaSuporte > 0 ? " (+ Purga)" : ""}',
                      value: _currencyFormat.format(calc.custoTotalFilamentos),
                    ),
                    _ZoomCompRow(
                      dotColor: const Color(0xFFF59E0B),
                      label: 'Energia',
                      value: _currencyFormat.format(calc.custoEnergia),
                    ),
                    _ZoomCompRow(
                      dotColor: const Color(0xFFD946EF),
                      label: 'Desgaste',
                      value: _currencyFormat.format(custoDesgaste),
                    ),
                    _ZoomCompRow(
                      dotColor: const Color(0xFFEAB308),
                      label: 'Manutenção',
                      value: _currencyFormat.format(custoManutencao),
                    ),
                    if (calc.custoInsumos > 0)
                      _ZoomCompRow(
                        dotColor: const Color(0xFF10B981),
                        label: 'Insumos & Embalagens',
                        value: _currencyFormat.format(calc.custoInsumos),
                      ),
                    if (calc.custoMaoDeObra > 0)
                      _ZoomCompRow(
                        dotColor: const Color(0xFF22D3EE),
                        label: 'Mão de Obra',
                        value: _currencyFormat.format(calc.custoMaoDeObra),
                      ),
                    if (_taxaFalha > 0)
                      _ZoomCompRow(
                        dotColor: const Color(0xFFEF4444),
                        label: 'Risco / Falha (${_formatPercentForInput(_taxaFalha)}%)',
                        value: _currencyFormat.format(calc.custoComMargemFalha - calc.custoBaseTotal),
                      ),
                    const Divider(color: Color(0xFF1E293B), height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isLoteMesa ? 'CUSTO DA MESA (${calc.quantidadePecasNaMesa} UN)' : 'CUSTO FINAL',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          _currencyFormat.format(calc.custoComMargemFalha),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    if (isLoteMesa) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Custo por peça (${gramasPorUnidade.toStringAsFixed(2)}g • ${_formatTempoMinutosCurto(calc.tempoUnitarioMinutos)}/un)',
                            style: const TextStyle(
                              color: Color(0xFF67E8F9),
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '${_currencyFormat.format(calc.custoUnitarioComFalha)}/un',
                            style: const TextStyle(
                              color: Color(0xFF22D3EE),
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (calc.tempoAdicionalTrocasMinutos > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        '+${calc.tempoAdicionalTrocasMinutos} min pelas trocas no AMS (Total: ${calc.tempoTotalEfetivoMinutos} min)',
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFFF59E0B)),
                      ),
                    ],
                  ],
                ),
              ),

              // ROI (PAYBACK)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF131C31),
                  border: Border(
                    top: BorderSide(color: Color(0xFF1E293B)),
                    left: BorderSide(color: Color(0xFFF59E0B), width: 3),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Row(
                        children: [
                          Icon(Icons.track_changes_rounded, color: Color(0xFFF59E0B), size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ROI (PAYBACK)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'Pague a impressora vendendo:',
                                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              paybackUnidades > 0 ? '$paybackUnidades UNID.' : '-',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          if (isLoteMesa && paybackMesas > 0)
                            Text(
                              '($paybackMesas ${paybackMesas == 1 ? "mesa" : "mesas"})',
                              style: const TextStyle(
                                color: Color(0xFFF59E0B),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // BOTÕES DE EXPORTAÇÃO ESTILO ZOOMCALC3D
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => QuoteExportService.shareViaWhatsApp(
                              context,
                              _buildExportData(calc),
                            ),
                            icon: const Icon(Icons.chat_rounded, size: 15, color: Color(0xFF34D399)),
                            label: const Text('WhatsApp', style: TextStyle(fontSize: 11.5, color: Colors.white)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF334155)),
                              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('btn_pricing_share_link'),
                            onPressed: () {
                              final data = _buildExportData(calc);
                              QuoteExportService.shareViaLink(
                                context,
                                data,
                                onPrepareInteractiveLink: () =>
                                    _garantirOrcamentoParaLinkInterativo(calc, data),
                              );
                            },
                            icon: const Icon(Icons.link_rounded, size: 15, color: Color(0xFF38BDF8)),
                            label: const Text('Link', style: TextStyle(fontSize: 11.5, color: Colors.white)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF334155)),
                              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => QuoteExportService.exportPdf(
                              context,
                              _buildExportData(calc),
                            ),
                            icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                            label: const Text('.PDF', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF06B6D4),
                              foregroundColor: const Color(0xFF090D16),
                              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: () => _salvarComoOrcamento(calc),
                      icon: const Icon(Icons.request_quote_rounded, size: 18),
                      label: const Text('Salvar como Orçamento'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _salvarNoCatalogoProdutos(calc),
                      icon: const Icon(Icons.inventory_rounded, size: 17, color: Color(0xFF94A3B8)),
                      label: const Text(
                        'Salvar no Catálogo de Produtos',
                        style: TextStyle(color: Color(0xFFE2E8F0)),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF334155)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // PREÇO PARA VENDER EM MARKETPLACE (ANUNCIE POR / VOCÊ RECEBE)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF1E293B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.storefront_rounded, color: Color(0xFFF59E0B), size: 16),
                  SizedBox(width: 6),
                  Text(
                    'PREÇO NO CANAL SELECIONADO',
                    style: TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1120),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF1E293B)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isLoteMesa ? 'ANUNCIE POR (UNITÁRIO AVULSO)' : 'ANUNCIE POR',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isLoteMesa
                          ? '${_currencyFormat.format(precoCanalUnitarioExibido)} / un'
                          : _currencyFormat.format(precoCanalExibido),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (isLoteMesa) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Lote completo (${calc.quantidadePecasNaMesa} un)',
                            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                          ),
                          Text(
                            _currencyFormat.format(precoCanalExibido),
                            style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isLoteMesa ? 'Você recebe líquido (un / mesa)' : 'Você recebe líquido',
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        ),
                        Text(
                          isLoteMesa
                              ? '${_currencyFormat.format(precoBaseUnitarioExibido)} • ${_currencyFormat.format(precoBaseExibido)}'
                              : _currencyFormat.format(precoBaseExibido),
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // DETALHAMENTO VISUAL (BARRAS COLORIDAS POR PERCENTUAL)
        _DetalhamentoVisualCard(
          total: precoBaseExibido,
          material: calc.custoTotalFilamentos + calc.custoInsumos,
          energia: calc.custoEnergia,
          desgaste: custoDesgaste,
          manutencao: custoManutencao,
          lucro: lucroExibido,
          currencyFormat: _currencyFormat,
        ),
        const SizedBox(height: 14),

        // SIMULADOR RÁPIDO DE DESCONTO (IMPACTO NO LUCRO LÍQUIDO)
        _buildSimuladorDescontoCard(
          calc: calc,
          precoReferencia: precoCanalExibido,
          precoBaseSemDesconto: precoBaseExibido,
          lucroMinConfig: lucroMinConfig,
        ),

        // COMPARADOR MULTI-CANAL (MESMO LUCRO LÍQUIDO EM CADA PLATAFORMA)
        if (_canaisVenda.length > 1) ...[
          const SizedBox(height: 14),
          _buildComparadorCanaisCard(isLoteMesa: isLoteMesa),
        ],
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Precificação & AMS Multicor'),
        actions: [
          IconButton(
            tooltip: 'Recarregar dados do estoque',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _carregarDadosIniciais,
          ),
          IconButton(
            tooltip: 'Importar arquivo .3MF / GCODE',
            icon: const Icon(Icons.file_upload_rounded),
            onPressed: _selecionarArquivo3D,
          ),
        ],
      ),
      body: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: formContent,
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(0, 20, 20, 20),
                    child: summaryContent,
                  ),
                ),
              ],
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  formContent,
                  const SizedBox(height: 14),
                  summaryContent,
                  const SizedBox(height: 16),
                ],
              ),
            ),
      bottomNavigationBar: isWide
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isLoteMesa
                                ? 'Unitário (${calc.quantidadePecasNaMesa} un: ${_currencyFormat.format(precoCanalExibido)})'
                                : 'Preço Canal',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            isLoteMesa
                                ? '${_currencyFormat.format(precoCanalUnitarioExibido)} / un'
                                : _currencyFormat.format(precoCanalExibido),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Exportar WhatsApp / PDF / Link',
                      onPressed: () => _abrirMenuExportacaoCliente(calc),
                      icon: Icon(Icons.share_rounded, color: context.appPrimary),
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _salvarComoOrcamento(calc),
                      icon: const Icon(Icons.request_quote_rounded, size: 18),
                      label: const Text('Orçamento'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildSimuladorDescontoCard({
    required PricingCalculationResult calc,
    required double precoReferencia,
    required double precoBaseSemDesconto,
    required double lucroMinConfig,
  }) {
    const opcoes = [0.0, 5.0, 10.0, 15.0, 20.0];
    final descontoReais = precoReferencia * (_descontoSimuladoPct / 100.0);
    final precoComDesconto = (precoReferencia - descontoReais).clamp(0.0, 9999999.0);
    final liquidoComDesconto = (precoBaseSemDesconto - descontoReais);
    final novoLucro = liquidoComDesconto - calc.custoComMargemFalha;
    final prejuizo = novoLucro < 0;
    final abaixoMinimo = !prejuizo && lucroMinConfig > 0 && novoLucro < lucroMinConfig;
    final statusColor = prejuizo
        ? AppColors.danger
        : abaixoMinimo
            ? AppColors.warning
            : AppColors.success;

    return Container(
      key: const Key('card_simulador_desconto'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.discount_outlined, color: Color(0xFF22D3EE), size: 16),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'SIMULADOR DE DESCONTO',
                  style: TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: opcoes.map((pct) {
              final selected = (_descontoSimuladoPct - pct).abs() < 0.01;
              return InkWell(
                key: Key('chip_desconto_${pct.toInt()}'),
                onTap: () => setState(() => _descontoSimuladoPct = pct),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.cyan.withValues(alpha: 0.25)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? AppColors.cyanBright : const Color(0xFF334155),
                    ),
                  ),
                  child: Text(
                    pct == 0 ? 'Sem desc.' : '-${pct.toInt()}%',
                    style: TextStyle(
                      color: selected ? Colors.white : const Color(0xFFCBD5E1),
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_descontoSimuladoPct > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1120),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor.withValues(alpha: 0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Preço c/ desconto',
                          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        ),
                      ),
                      Text(
                        _currencyFormat.format(precoComDesconto),
                        style: tabularStyle(
                          const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          prejuizo
                              ? 'Prejuízo estimado!'
                              : abaixoMinimo
                                  ? 'Lucro abaixo do mínimo!'
                                  : 'Novo lucro líquido',
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        _currencyFormat.format(novoLucro),
                        style: tabularStyle(
                          TextStyle(color: statusColor, fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('btn_aplicar_desconto_orcamento'),
                    onPressed: () => _salvarComoOrcamento(calc, descontoInicial: descontoReais),
                    icon: const Icon(Icons.request_quote_outlined, size: 16, color: AppColors.cyanBright),
                    label: Text(
                      'Gerar Orçamento (-${_currencyFormat.format(descontoReais)})',
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF334155)),
                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComparadorCanaisCard({required bool isLoteMesa}) {
    return Container(
      key: const Key('card_comparador_canais'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.compare_arrows_rounded, color: Color(0xFFA855F7), size: 17),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'COMPARADOR MULTI-CANAL (MESMO LUCRO)',
                  style: TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Toque em qualquer canal para alternar instantaneamente:',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
          ),
          const SizedBox(height: 10),
          ..._canaisVenda.map((canal) {
            final resCanal = _calcularResultadoParaCanal(canal);
            final precoExibido = isLoteMesa
                ? _precoCanalUnitarioExibido(resCanal)
                : _precoCanalMesaExibido(resCanal);
            final comissao = (canal['comissaoPercentual'] as num?)?.toDouble() ?? 0.0;
            final taxaFixa = (canal['taxaFixaPorVenda'] as num?)?.toDouble() ?? 0.0;
            final selected = canal['id'] == _canalVendaSelecionadoId;

            final resumoTaxas = (comissao == 0 && taxaFixa == 0)
                ? 'Sem comissão'
                : '${comissao.toStringAsFixed(0)}%${taxaFixa > 0 ? " + R\$ ${taxaFixa.toStringAsFixed(0)}" : ""}';

            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: InkWell(
                key: Key('row_comparador_canal_${canal['id']}'),
                onTap: () {
                  setState(() => _canalVendaSelecionadoId = canal['id']?.toString());
                  _salvarRascunho();
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.primary.withValues(alpha: 0.22)
                        : const Color(0xFF0B1120),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected ? AppColors.primarySoft : const Color(0xFF1E293B),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (canal['nome'] ?? 'Canal').toString(),
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                fontSize: 12.5,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              resumoTaxas,
                              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isLoteMesa
                            ? '${_currencyFormat.format(precoExibido)}/un'
                            : _currencyFormat.format(precoExibido),
                        style: tabularStyle(
                          TextStyle(
                            color: selected ? AppColors.cyanBright : const Color(0xFFE2E8F0),
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  const _SectionCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).cardColor;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.appTint(AppColors.primary),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: context.appPrimary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: onSurface,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _ResponsivePair extends StatelessWidget {
  final bool isCompact;
  final Widget first;
  final Widget second;
  final int firstFlex;
  final int secondFlex;

  const _ResponsivePair({
    required this.isCompact,
    required this.first,
    required this.second,
    this.firstFlex = 1,
    this.secondFlex = 1,
  });

  @override
  Widget build(BuildContext context) {
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          const SizedBox(height: 10),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: firstFlex, child: first),
        const SizedBox(width: 12),
        Expanded(flex: secondFlex, child: second),
      ],
    );
  }
}

class _ZoomCompRow extends StatelessWidget {
  final Color dotColor;
  final String label;
  final String value;

  const _ZoomCompRow({
    required this.dotColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Color(0xFFE2E8F0),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetalhamentoVisualCard extends StatelessWidget {
  final double total;
  final double material;
  final double energia;
  final double desgaste;
  final double manutencao;
  final double lucro;
  final NumberFormat currencyFormat;

  const _DetalhamentoVisualCard({
    required this.total,
    required this.material,
    required this.energia,
    required this.desgaste,
    required this.manutencao,
    required this.lucro,
    required this.currencyFormat,
  });

  @override
  Widget build(BuildContext context) {
    final safeTotal = total > 0 ? total : 1.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: Color(0xFFA855F7), size: 17),
              SizedBox(width: 6),
              Text(
                'DETALHAMENTO VISUAL',
                style: TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _VisualBarItem(
            label: 'MATERIAL',
            amount: material,
            pct: (material / safeTotal).clamp(0.0, 1.0),
            color: const Color(0xFF3B82F6),
            currencyFormat: currencyFormat,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _VisualBarItem(
                  label: 'ENERGIA',
                  amount: energia,
                  pct: (energia / safeTotal).clamp(0.0, 1.0),
                  color: const Color(0xFFF59E0B),
                  currencyFormat: currencyFormat,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _VisualBarItem(
                  label: 'DESGASTE',
                  amount: desgaste,
                  pct: (desgaste / safeTotal).clamp(0.0, 1.0),
                  color: const Color(0xFFD946EF),
                  currencyFormat: currencyFormat,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _VisualBarItem(
            label: 'MANUTENÇÃO',
            amount: manutencao,
            pct: (manutencao / safeTotal).clamp(0.0, 1.0),
            color: const Color(0xFFEAB308),
            currencyFormat: currencyFormat,
          ),
          const SizedBox(height: 10),
          _VisualBarItem(
            label: 'LUCRO LÍQUIDO',
            amount: lucro,
            pct: (lucro / safeTotal).clamp(0.0, 1.0),
            color: const Color(0xFF10B981),
            currencyFormat: currencyFormat,
          ),
        ],
      ),
    );
  }
}

class _VisualBarItem extends StatelessWidget {
  final String label;
  final double amount;
  final double pct;
  final Color color;
  final NumberFormat currencyFormat;

  const _VisualBarItem({
    required this.label,
    required this.amount,
    required this.pct,
    required this.color,
    required this.currencyFormat,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            Flexible(
              child: Text(
                '${currencyFormat.format(amount)} (${(pct * 100).toStringAsFixed(1)}%)',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 5,
            backgroundColor: const Color(0xFF1E293B),
            color: color,
          ),
        ),
      ],
    );
  }
}

class _PercentSliderField extends StatelessWidget {
  final Key? inputKey;
  final String label;
  final String prefixSign;
  final double value;
  final TextEditingController controller;
  final double sliderMin;
  final double sliderMax;
  final int sliderDivisions;
  final double maxManualValue;
  final Color accentColor;
  final ValueChanged<double> onChangedFromSlider;
  final ValueChanged<double> onChangedFromText;

  const _PercentSliderField({
    super.key,
    this.inputKey,
    required this.label,
    this.prefixSign = '',
    required this.value,
    required this.controller,
    required this.sliderMin,
    required this.sliderMax,
    required this.sliderDivisions,
    required this.maxManualValue,
    required this.accentColor,
    required this.onChangedFromSlider,
    required this.onChangedFromText,
  });

  @override
  Widget build(BuildContext context) {
    final sliderValue = value.clamp(sliderMin, sliderMax).toDouble();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: TextField(
                  key: inputKey,
                  controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: accentColor,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixText: prefixSign.isEmpty ? null : prefixSign,
                    prefixStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: accentColor,
                    ),
                    suffixText: '%',
                    suffixStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: accentColor,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    filled: true,
                    fillColor: isDark
                        ? Colors.black.withValues(alpha: 0.25)
                        : Colors.white.withValues(alpha: 0.9),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: accentColor.withValues(alpha: 0.45)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: accentColor, width: 1.6),
                    ),
                  ),
                  onChanged: (raw) {
                    final parsed = NumberParser.tryParseDouble(raw);
                    if (parsed != null) {
                      onChangedFromText(parsed.clamp(0.0, maxManualValue).toDouble());
                    } else if (raw.trim().isEmpty) {
                      onChangedFromText(0.0);
                    }
                  },
                ),
              ),
            ],
          ),
          Slider(
            value: sliderValue,
            min: sliderMin,
            max: sliderMax,
            divisions: sliderDivisions,
            activeColor: accentColor,
            onChanged: onChangedFromSlider,
          ),
        ],
      ),
    );
  }
}

class _CommercialPriceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CommercialPriceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFA855F7).withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xFFD8B4FE)
                : const Color(0xFF475569),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFFCBD5E1),
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _TechBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlight;
  final bool warning;

  const _TechBadge({
    required this.icon,
    required this.label,
    this.highlight = false,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color color;
    if (warning) {
      color = const Color(0xFFD97706);
    } else if (highlight) {
      color = const Color(0xFF0284C7);
    } else {
      color = const Color(0xFF4F46E5);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
