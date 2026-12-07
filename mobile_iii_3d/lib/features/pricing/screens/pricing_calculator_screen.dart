import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/pricing_calculator_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';

class PricingDraftState {
  static bool hasDraft = false;
  static String nomeItem = 'Novo Projeto 3D';
  static String? impressoraSelecionadaId;
  static String? canalVendaSelecionadoId;
  static String? formaPagamentoSelecionadaId;
  static String tempoImpressao = '2:00';
  static String tempoMaoDeObra = '15';
  static String trocasFilamento = '0';
  static String pesoPurga = '0.0';
  static String segundosPorTroca = '75';
  static List<FilamentCostItem> filamentosSlots = [];
  static List<InsumoCostItem> insumosAdicionados = [];
  static double margemLucro = 100.0;
  static double margemLucroInsumos = 0.0;
  static double taxaFalha = 10.0;
  static String? arquivoImportadoNome;

  static void reset() {
    hasDraft = false;
    nomeItem = 'Novo Projeto 3D';
    impressoraSelecionadaId = null;
    canalVendaSelecionadoId = null;
    formaPagamentoSelecionadaId = null;
    tempoImpressao = '2:00';
    tempoMaoDeObra = '15';
    trocasFilamento = '0';
    pesoPurga = '0.0';
    segundosPorTroca = '75';
    filamentosSlots = [];
    insumosAdicionados = [];
    margemLucro = 100.0;
    margemLucroInsumos = 0.0;
    taxaFalha = 10.0;
    arquivoImportadoNome = null;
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
  String? _impressoraSelecionadaId;
  String? _canalVendaSelecionadoId;
  String? _formaPagamentoSelecionadaId;

  final _tempoImpressaoController = TextEditingController(text: '2:00');
  final _tempoMaoDeObraController = TextEditingController(text: '15');
  final _trocasFilamentoController = TextEditingController(text: '0');
  final _pesoPurgaController = TextEditingController(text: '0.0');
  final _segundosPorTrocaController = TextEditingController(text: '75');

  // Filamentos adicionados (Slots do AMS ou monocolor)
  final List<FilamentCostItem> _filamentosSlots = [];

  // Insumos adicionados
  final List<InsumoCostItem> _insumosAdicionados = [];

  // Margens
  double _margemLucro = 100.0;
  double _margemLucroInsumos = 0.0;
  double _taxaFalha = 10.0;
  bool _arredondarPreco = false;
  bool _isLoading = true;
  String? _arquivoImportadoNome;

  bool _restoringDraft = false;

  @override
  void initState() {
    super.initState();
    _nomeItemController.addListener(_salvarRascunho);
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
    PricingDraftState.arquivoImportadoNome = _arquivoImportadoNome;
  }

  @override
  void dispose() {
    _salvarRascunho();
    _nomeItemController.removeListener(_salvarRascunho);
    _tempoImpressaoController.removeListener(_salvarRascunho);
    _tempoMaoDeObraController.removeListener(_salvarRascunho);
    _trocasFilamentoController.removeListener(_salvarRascunho);
    _pesoPurgaController.removeListener(_salvarRascunho);
    _segundosPorTrocaController.removeListener(_salvarRascunho);
    _nomeItemController.dispose();
    _tempoImpressaoController.dispose();
    _tempoMaoDeObraController.dispose();
    _trocasFilamentoController.dispose();
    _pesoPurgaController.dispose();
    _segundosPorTrocaController.dispose();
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
      _tempoImpressaoController.text = PricingDraftState.tempoImpressao;
      _tempoMaoDeObraController.text = PricingDraftState.tempoMaoDeObra;
      _trocasFilamentoController.text = PricingDraftState.trocasFilamento;
      _pesoPurgaController.text = PricingDraftState.pesoPurga;
      _segundosPorTrocaController.text = PricingDraftState.segundosPorTroca;
      _margemLucro = PricingDraftState.margemLucro;
      _margemLucroInsumos = PricingDraftState.margemLucroInsumos;
      _taxaFalha = PricingDraftState.taxaFalha;
      _arquivoImportadoNome = PricingDraftState.arquivoImportadoNome;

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
    final nomeManualCtrl = TextEditingController(
      text: (existing != null && isManual) ? existing.nomeCor : 'Filamento Avulso',
    );
    final precoKgManualCtrl = TextEditingController(
      text: (existing != null && isManual) ? existing.precoPorQuilo.toStringAsFixed(2) : '120.00',
    );
    final pesoCtrl = TextEditingController(
      text: existing != null ? existing.pesoGramas.toStringAsFixed(1) : '35.0',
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
                          child: Text(
                            '${f['marca']} • ${f['corNome']} (${f['material']}) - ${pesoAtual.toStringAsFixed(0)}g',
                            overflow: TextOverflow.ellipsis,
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
                  final pesoG = double.tryParse(pesoCtrl.text.replaceAll(',', '.')) ?? 30.0;
                  final slot = int.tryParse(slotCtrl.text) ?? 1;
                  late final FilamentCostItem novoItem;

                  if (isManual) {
                    final precoKg = double.tryParse(precoKgManualCtrl.text.replaceAll(',', '.')) ?? 120.0;
                    novoItem = FilamentCostItem(
                      filamentoId: existing?.filamentoId?.startsWith('manual_') == true
                          ? existing!.filamentoId
                          : 'manual_${DateTime.now().millisecondsSinceEpoch}',
                      nomeCor: nomeManualCtrl.text.trim().isEmpty ? 'Filamento Manual' : nomeManualCtrl.text.trim(),
                      material: 'Manual',
                      precoPorQuilo: precoKg,
                      pesoGramas: pesoG,
                      slotAms: slot,
                      colorHex: existing?.colorHex,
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
      _tempoImpressaoController.text = '0:00';
      _tempoMaoDeObraController.text = '0';
      _trocasFilamentoController.text = '0';
      _pesoPurgaController.text = '0.0';
      _segundosPorTrocaController.text = '75';
      _filamentosSlots.clear();
      _insumosAdicionados.clear();
      _margemLucro =
          (_configGeral?['margemLucroPadraoPercentual'] as num?)?.toDouble() ?? 100.0;
      _margemLucroInsumos = 0.0;
      _taxaFalha =
          (_configGeral?['taxaFalhaPadraoPercentual'] as num?)?.toDouble() ?? 10.0;
      _arredondarPreco = false;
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
      final content = utf8.decode(bytes, allowMalformed: true);
      parseResult = SlicerParserService.parseGcodeString(content, name);
    }

    if (!mounted) return;
    _aplicarParseResult(
      parseResult,
      impressorasAtualizadas: impsAtualizadas,
      filamentosAtualizados: filsAtualizados,
    );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Arquivo "$name" importado! '
          '${parseResult.filaments.length} filamento(s) • '
          '${parseResult.totalWeightGrams.toStringAsFixed(2)}g totais.',
        ),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  void _aplicarParseResult(
    SlicerParseResult parseResult, {
    List<Map<String, dynamic>>? impressorasAtualizadas,
    List<Map<String, dynamic>>? filamentosAtualizados,
  }) {
    final name = parseResult.fileName;
    final cleanName = name
        .replaceAll(RegExp(r'\.gcode\.3mf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.3mf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\.gcode$', caseSensitive: false), '');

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

      _arquivoImportadoNome = name;
      _nomeItemController.text = cleanName;
      if (parseResult.totalTimeMinutes > 0) {
        final h = parseResult.totalTimeMinutes ~/ 60;
        final m = parseResult.totalTimeMinutes % 60;
        _tempoImpressaoController.text = '$h:${m.toString().padLeft(2, '0')}';
      }
      _trocasFilamentoController.text =
          parseResult.timeIncludesChanges ? '0' : parseResult.filamentChanges.toString();
      _pesoPurgaController.text = parseResult.purgeWeightGrams.toStringAsFixed(1);

      if (parseResult.filaments.isNotEmpty) {
        _filamentosSlots.clear();
        for (final pf in parseResult.filaments) {
          final pfHex = pf.colorHex.trim().toUpperCase();
          final pfMat = pf.material.trim().toLowerCase();

          // 1. Tenta casar por material + cor exata no estoque
          Map<String, dynamic>? exactMatch;
          for (final f in _filamentosEstoque) {
            final fMat = (f['material'] ?? '').toString().trim().toLowerCase();
            final fHex = (f['corHex'] ?? '').toString().trim().toUpperCase();
            if (fMat == pfMat && fHex.isNotEmpty && fHex == pfHex) {
              exactMatch = f;
              break;
            }
          }

          // 2. Fallback: casa por material ou primeiro filamento do estoque
          final matchedFil = exactMatch ??
              _filamentosEstoque.firstWhere(
                (f) =>
                    f['material'].toString().toLowerCase() == pfMat ||
                    f['corNome'].toString().toLowerCase().contains(pfMat),
                orElse: () => _filamentosEstoque.isNotEmpty
                    ? _filamentosEstoque.first
                    : {
                        'id': null,
                        'precoPago': 120.0,
                        'pesoInicialGramas': 1000.0,
                        'corNome': pfHex,
                        'marca': pf.material,
                        'material': pf.material,
                      },
              );

          final pesoInicial = (matchedFil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
          final precoPago = (matchedFil['precoPago'] as num?)?.toDouble() ?? 120.0;
          final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;

          final String displayName;
          if (matchedFil['id'] == null) {
            displayName = '${pf.material} $pfHex';
          } else if (exactMatch != null) {
            displayName = '${matchedFil['marca']} - ${matchedFil['corNome']}';
          } else {
            displayName = '${matchedFil['marca']} - ${matchedFil['corNome']} (${pf.material} $pfHex)';
          }

          _filamentosSlots.add(FilamentCostItem(
            filamentoId: matchedFil['id']?.toString(),
            nomeCor: displayName,
            material: pf.material,
            precoPorQuilo: precoKg,
            pesoGramas: pf.weightGrams,
            slotAms: pf.slotIndex,
            colorHex: pfHex,
          ));
        }
      }
    });
    _salvarRascunho();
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
  PricingCalculationResult _calcularResultado() {
    final imp = _impressoras.firstWhere(
      (i) => i['id'] == _impressoraSelecionadaId,
      orElse: () => {
        'potenciaWatts': 150,
        'valorAquisicao': 2500.0,
        'vidaUtilHoras': 3000,
        'custoManutencaoHora': 0.80,
      },
    );

    final canal = _canaisVenda.firstWhere(
      (c) => c['id'] == _canalVendaSelecionadoId,
      orElse: () => {
        'comissaoPercentual': 0.0,
        'taxaFixaPorVenda': 0.0,
        'taxaAntecipacaoPercentual': 0.0,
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
      pesoPurgaSuporteGramas: double.tryParse(_pesoPurgaController.text.replaceAll(',', '.')) ?? 0.0,
      quantidadeTrocasFilamento: int.tryParse(_trocasFilamentoController.text) ?? 0,
      segundosPorTroca: int.tryParse(_segundosPorTrocaController.text) ?? 75,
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
    );
  }

  // ==========================================
  // SALVAR COMO PRODUTO NO CATÁLOGO
  // ==========================================
  Future<void> _salvarNoCatalogoProdutos(PricingCalculationResult calc) async {
    final prodId = 'prod_${DateTime.now().millisecondsSinceEpoch}';
    final eanCtrl = TextEditingController(text: '7893D${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}');
    final estoqueProntoCtrl = TextEditingController(text: '0');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Salvar no Catálogo de Produtos'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Produto: ${_nomeItemController.text}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Preço Sugerido: ${_currencyFormat.format(calc.precoMarketplaceSugerido)}'),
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
              controller: estoqueProntoCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Estoque Pronto em Prateleira (un)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () async {
              await DbHelper.insert('produtos', {
                'id': prodId,
                'nome': _nomeItemController.text.trim(),
                'impressoraPadraoId': _impressoraSelecionadaId,
                'tempoImpressaoMinutos': calc.tempoTotalEfetivoMinutos,
                'tempoMaoDeObraMinutos': int.tryParse(_tempoMaoDeObraController.text) ?? 15,
                'pesoPurgaSuporteGramas': double.tryParse(_pesoPurgaController.text) ?? 0.0,
                'quantidadeTrocasFilamento': int.tryParse(_trocasFilamentoController.text) ?? 0,
                'estoqueProntoUnidades': int.tryParse(estoqueProntoCtrl.text) ?? 0,
                'precoVendaSugerido': calc.precoMarketplaceSugerido,
                'codigoBarrasProduto': eanCtrl.text.trim(),
                'arquivoFatiadoNome': _arquivoImportadoNome ?? '',
              });

              for (final f in _filamentosSlots) {
                if (f.filamentoId != null) {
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

              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Produto salvo no Catálogo com receita de filamentos e insumos!'),
                    backgroundColor: Color(0xFF10B981),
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
      ),
    );
  }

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

    return QuoteExportData(
      projeto: _nomeItemController.text.trim().isEmpty
          ? 'Projeto 3D'
          : _nomeItemController.text.trim(),
      materiaisResumo: materiais,
      tempoMinutos: calc.tempoTotalEfetivoMinutos,
      valorFinal: calc.precoMarketplaceSugerido,
      canalNome: (canal['nome'] ?? 'Venda Direta').toString(),
      formaPagamento: (fp['nome'] ?? 'Pix').toString(),
    );
  }

  Future<void> _abrirMenuExportacaoCliente(PricingCalculationResult calc) async {
    final exportData = _buildExportData(calc);
    await QuoteExportService.showExportBottomSheet(context, exportData);
  }

  // ==========================================
  // SALVAR COMO ORÇAMENTO
  // ==========================================
  Future<void> _salvarComoOrcamento(PricingCalculationResult calc) async {
    final clientes = await DbHelper.getAll('clientes');
    String? clienteIdSelecionado = clientes.isNotEmpty ? clientes.first['id'] : null;
    final descontoCtrl = TextEditingController(text: '0.00');
    final sinalCtrl = TextEditingController(text: '0.00');

    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDlgState) {
            final desconto = double.tryParse(descontoCtrl.text.replaceAll(',', '.')) ?? 0.0;
            final valorFinal = (calc.precoMarketplaceSugerido - desconto).clamp(0.0, 999999.0);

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

                    final pesoPurga =
                        double.tryParse(_pesoPurgaController.text.replaceAll(',', '.')) ?? 0.0;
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
                      'dataValidade': DateTime.now().add(const Duration(days: 15)).toIso8601String(),
                      'valorTotal': valorFinal,
                      'descontoAplicado': desconto,
                      'valorJaPago': sinal,
                      'statusOrcamento': 'PENDENTE',
                      'statusProducao': 'ORCAMENTO',
                      'statusPagamento': statusPag,
                      'observacoes': 'Item: ${_nomeItemController.text} | '
                          'Tempo: ${calc.tempoTotalEfetivoMinutos} min | '
                          'Filamentos: ${_buildResumoMateriaisConsolidado()}'
                          '${_insumosAdicionados.isNotEmpty ? " | Insumos: ${_insumosAdicionados.map((i) => "${i.quantidade}x ${i.nome}").join(", ")}" : ""}',
                      'filamentosJson': jsonEncode(filamentosPayload),
                      'insumosJson': jsonEncode(insumosPayload),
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
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFFA5B4FC),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4F46E5),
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
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E1B4B),
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _arquivoImportadoNome == null
                                  ? 'Bambu Studio, OrcaSlicer, PrusaSlicer ou Cura'
                                  : 'Arquivo importado • toque para substituir',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Color(0xFF4F46E5),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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

                final isDark = Theme.of(context).brightness == Brightness.dark;
                final slotCardBg = isDark
                    ? Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)
                    : const Color(0xFFF8FAFC);
                final slotCardBorder =
                    isDark ? Theme.of(context).dividerColor : const Color(0xFFE2E8F0);
                final slotTitleColor = Theme.of(context).colorScheme.onSurface;
                final slotSubtitleColor =
                    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: slotCardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: slotCardBorder),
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
                          hintText: '75s',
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
                          hintText: '75s',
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
                second: Container(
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
                          Text(
                            'Margem de Lucro',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                          Text(
                            '${_margemLucro.toInt()}%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _margemLucro,
                        min: 10,
                        max: 400,
                        divisions: 39,
                        activeColor: const Color(0xFF10B981),
                        onChanged: (val) {
                          setState(() => _margemLucro = val);
                          _salvarRascunho();
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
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
                            'Lucro Adicional nos Insumos (ex: velas, ímãs)',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                        Text(
                          '+${_margemLucroInsumos.toInt()}%',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _margemLucroInsumos,
                      min: 0,
                      max: 300,
                      divisions: 30,
                      activeColor: const Color(0xFF059669),
                      onChanged: (val) {
                        setState(() => _margemLucroInsumos = val);
                        _salvarRascunho();
                      },
                    ),
                  ],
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

    final precoBaseExibido = _arredondarPreco
        ? calc.precoVendaDiretaSugerido.ceilToDouble()
        : calc.precoVendaDiretaSugerido;
    final precoCanalExibido = _arredondarPreco
        ? calc.precoMarketplaceSugerido.ceilToDouble()
        : calc.precoMarketplaceSugerido;
    final lucroExibido = precoBaseExibido - calc.custoComMargemFalha;
    final paybackUnidades = lucroExibido > 0 ? (valorAqImp / lucroExibido).ceil() : 0;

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
                    const Text(
                      'PROJETO TOTAL',
                      style: TextStyle(
                        color: Color(0xFF22D3EE),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _currencyFormat.format(precoBaseExibido),
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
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
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'LUCRO',
                                  style: TextStyle(
                                    color: Color(0xFF10B981),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _currencyFormat.format(lucroExibido),
                                  style: const TextStyle(
                                    color: Color(0xFF34D399),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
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
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'CUSTO',
                                  style: TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _currencyFormat.format(calc.custoComMargemFalha),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => setState(() => _arredondarPreco = !_arredondarPreco),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: _arredondarPreco
                              ? const Color(0xFFA855F7).withValues(alpha: 0.25)
                              : const Color(0xFFA855F7).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFFA855F7).withValues(alpha: _arredondarPreco ? 0.9 : 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.bolt_rounded, size: 14, color: Color(0xFFD8B4FE)),
                            const SizedBox(width: 4),
                            Text(
                              _arredondarPreco ? 'Preço Arredondado' : 'Arredondar Preço',
                              style: const TextStyle(
                                color: Color(0xFFD8B4FE),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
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
                        label: 'Risco / Falha (${_taxaFalha.toInt()}%)',
                        value: _currencyFormat.format(calc.custoComMargemFalha - calc.custoBaseTotal),
                      ),
                    const Divider(color: Color(0xFF1E293B), height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'CUSTO FINAL',
                          style: TextStyle(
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
                    const Row(
                      children: [
                        Icon(Icons.track_changes_rounded, color: Color(0xFFF59E0B), size: 18),
                        SizedBox(width: 8),
                        Column(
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
                            ),
                          ],
                        ),
                      ],
                    ),
                    Text(
                      paybackUnidades > 0 ? '$paybackUnidades UNID.' : '-',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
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
                            onPressed: () => QuoteExportService.shareViaLink(
                              context,
                              _buildExportData(calc),
                            ),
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
                    const Text(
                      'ANUNCIE POR',
                      style: TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _currencyFormat.format(precoCanalExibido),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Você recebe líquido',
                          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        ),
                        Text(
                          _currencyFormat.format(precoBaseExibido),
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
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Precificação & AMS Multicor'),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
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
                          const Text(
                            'Preço Canal',
                            style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                          ),
                          Text(
                            _currencyFormat.format(calc.precoMarketplaceSugerido),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E1B4B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Exportar WhatsApp / PDF / Link',
                      onPressed: () => _abrirMenuExportacaoCliente(calc),
                      icon: const Icon(Icons.share_rounded, color: Color(0xFF4F46E5)),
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
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: const Color(0xFF4F46E5), size: 18),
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
