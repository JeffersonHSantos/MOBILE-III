import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/finance_analytics_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/insumo_catalog_service.dart';
import '../../../services/pricing_calculator_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/filament_color_picker.dart';
import '../../../widgets/project_photo_picker.dart';
import '../models/pricing_draft_state.dart';
import '../widgets/pricing_ui_components.dart';

export '../models/pricing_draft_state.dart';

part 'pricing_slicer_actions_part.dart';
part 'pricing_save_actions_part.dart';
part 'pricing_form_sections_part.dart';
part 'pricing_summary_sections_part.dart';

class PricingCalculatorScreen extends StatefulWidget {
  const PricingCalculatorScreen({super.key});

  @override
  State<PricingCalculatorScreen> createState() => _PricingCalculatorScreenState();
}

class _PricingCalculatorScreenState extends State<PricingCalculatorScreen> {
  void _updateState(VoidCallback fn) => setState(fn);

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
  String? _lastAutoSavedSignature;
  String? _lastAutoSavedVendaId;
  String? _lastAutoSavedCodigo;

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

    final formContent = _buildFormContent(
      context,
      calc: calc,
      isCompact: isCompact,
      selectedImpId: selectedImpId,
      selectedCanalId: selectedCanalId,
      selectedFormaId: selectedFormaId,
      totalGramasFilamentos: totalGramasFilamentos,
    );

    final isLoteMesa = calc.quantidadePecasNaMesa > 1;
    final precoCanalUnitarioExibido = _precoCanalUnitarioExibido(calc);
    final precoCanalExibido = _precoCanalMesaExibido(calc);

    final summaryContent = _buildSummaryContent(
      context,
      calc: calc,
      totalGramasFilamentos: totalGramasFilamentos,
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
                      tooltip: 'Exportar Orçamento Completo / WhatsApp / PDF / Link',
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
}
