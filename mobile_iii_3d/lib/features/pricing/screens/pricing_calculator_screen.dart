import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/pricing_calculator_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';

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
  bool _isLoading = true;
  String? _arquivoImportadoNome;

  @override
  void initState() {
    super.initState();
    _carregarDadosIniciais();
  }

  @override
  void dispose() {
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
      ));
    }

    if (mounted) {
      setState(() => _isLoading = false);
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
                    );
                  }

                  setState(() {
                    if (editIndex != null) {
                      _filamentosSlots[editIndex] = novoItem;
                    } else {
                      _filamentosSlots.add(novoItem);
                    }
                  });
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

    final name = file.name;
    SlicerParseResult parseResult;

    if (name.toLowerCase().endsWith('.3mf')) {
      parseResult = SlicerParserService.parse3mfBytes(bytes, name);
    } else {
      final content = String.fromCharCodes(bytes);
      parseResult = SlicerParserService.parseGcodeString(content, name);
    }

    setState(() {
      _arquivoImportadoNome = name;
      _nomeItemController.text = name.replaceAll('.3mf', '').replaceAll('.gcode', '');
      if (parseResult.totalTimeMinutes > 0) {
        final h = parseResult.totalTimeMinutes ~/ 60;
        final m = parseResult.totalTimeMinutes % 60;
        _tempoImpressaoController.text = '$h:${m.toString().padLeft(2, '0')}';
      }
      _trocasFilamentoController.text = parseResult.filamentChanges.toString();
      _pesoPurgaController.text = parseResult.purgeWeightGrams.toStringAsFixed(1);

      if (parseResult.filaments.isNotEmpty) {
        _filamentosSlots.clear();
        for (final pf in parseResult.filaments) {
          final matchedFil = _filamentosEstoque.firstWhere(
            (f) =>
                f['material'].toString().toLowerCase() == pf.material.toLowerCase() ||
                f['corNome'].toString().toLowerCase().contains(pf.material.toLowerCase()),
            orElse: () => _filamentosEstoque.isNotEmpty
                ? _filamentosEstoque.first
                : {
                    'id': null,
                    'precoPago': 120.0,
                    'pesoInicialGramas': 1000.0,
                    'corNome': 'Slot ${pf.slotIndex}',
                    'marca': 'Genérico',
                    'material': pf.material,
                  },
          );

          final pesoInicial = (matchedFil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
          final precoPago = (matchedFil['precoPago'] as num?)?.toDouble() ?? 120.0;
          final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;

          _filamentosSlots.add(FilamentCostItem(
            filamentoId: matchedFil['id'],
            nomeCor: '${matchedFil['marca'] ?? ''} - ${matchedFil['corNome']} (${pf.material})',
            material: pf.material,
            precoPorQuilo: precoKg,
            pesoGramas: pf.weightGrams,
            slotAms: pf.slotIndex,
          ));
        }
      }
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Arquivo "$name" importado! '
            '${parseResult.filaments.length} cor(es), ${parseResult.filamentChanges} trocas.',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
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
    final materiais = _filamentosSlots
        .map((f) => '${f.nomeCor} (${f.material}) ${f.pesoGramas.toStringAsFixed(0)}g')
        .join(', ');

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
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Exportar Orçamento ao Cliente',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Envia apenas o projeto e o valor final (${_currencyFormat.format(calc.precoMarketplaceSugerido)}), sem expor seus custos.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        QuoteExportService.shareViaWhatsApp(context, exportData);
                      },
                      icon: const Icon(Icons.chat_rounded, size: 18),
                      label: const Text('WhatsApp'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        QuoteExportService.exportPdf(context, exportData);
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('.PDF'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        QuoteExportService.shareViaLink(context, exportData);
                      },
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Link'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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
                          'Filamentos: ${_filamentosSlots.map((f) => "${f.nomeCor} ${f.pesoGramas}g").join(", ")}'
                          '${_insumosAdicionados.isNotEmpty ? " | Insumos: ${_insumosAdicionados.map((i) => "${i.quantidade}x ${i.nome}").join(", ")}" : ""}',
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

    final formContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. IMPORTAÇÃO 3D & PROJETO (Estilo ZoomCalc3D)
        _SectionCard(
          icon: Icons.auto_awesome_rounded,
          title: '1. Arquivo 3D & Projeto',
          subtitle: 'Importe .3MF ou .GCODE para preencher tempo e peso',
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
                  value: _impressoraSelecionadaId,
                  isExpanded: true,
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
                      value: i['id'],
                      child: Text(i['nome'] ?? '', overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _impressoraSelecionadaId = val),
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
                  value: _canalVendaSelecionadoId,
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
                      value: c['id'],
                      child: Text(
                        '${c['nome']} (${c['comissaoPercentual']}%)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _canalVendaSelecionadoId = val),
                ),
                second: DropdownButtonFormField<String>(
                  value: _formaPagamentoSelecionadaId,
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
                      value: f['id'],
                      child: Text(
                        '${f['nome']} (${f['taxaPercentual']}%)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _formaPagamentoSelecionadaId = val),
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
          subtitle: 'Multicor, trocas de filamento e torre de purga',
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

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: InkWell(
                    onTap: () => _abrirModalAdicionarFilamento(editIndex: index),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: const Color(0xFF4F46E5),
                            child: Text(
                              '${item.slotAms}',
                              style: const TextStyle(
                                color: Colors.white,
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
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${item.material} • ${_currencyFormat.format(item.precoPorQuilo)}/kg',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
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
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                '${item.pesoGramas.toStringAsFixed(1)}g',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF4F46E5)),
                              ),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                            onPressed: () {
                              setState(() => _filamentosSlots.removeAt(index));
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
                        },
                      ),
                      Text(
                        _currencyFormat.format(item.custoTotal),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                        onPressed: () => setState(() => _insumosAdicionados.removeAt(idx)),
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
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Margem de Lucro',
                            style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                          ),
                          Text(
                            '${_margemLucro.toInt()}%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF4F46E5),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _margemLucro,
                        min: 10,
                        max: 400,
                        divisions: 39,
                        onChanged: (val) => setState(() => _margemLucro = val),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Lucro Adicional nos Insumos (ex: velas, ímãs)',
                            style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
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
                      onChanged: (val) => setState(() => _margemLucroInsumos = val),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final summaryContent = Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).dividerColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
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
                child: const Icon(Icons.analytics_outlined, color: Color(0xFF4F46E5), size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Resumo da Precificação',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _CostBreakdownBar(calc: calc),
          const SizedBox(height: 14),
          _ResumoRow(
            label: 'Filamentos (Peça)',
            valor: _currencyFormat.format(calc.custoFilamentosImpressos),
          ),
          _ResumoRow(
            label: 'Torre Purga & Flush (${_pesoPurgaController.text}g)',
            valor: _currencyFormat.format(calc.custoPurgaSuporte),
            isAlert: (double.tryParse(_pesoPurgaController.text) ?? 0) > 0,
          ),
          _ResumoRow(
            label: _margemLucroInsumos > 0
                ? 'Insumos & Embalagens (+${_margemLucroInsumos.toInt()}% lucro)'
                : 'Insumos & Embalagens',
            valor: _currencyFormat.format(calc.custoInsumos),
          ),
          _ResumoRow(
            label: 'Energia Elétrica',
            valor: _currencyFormat.format(calc.custoEnergia),
          ),
          _ResumoRow(
            label: 'Depreciação + Manutenção',
            valor: _currencyFormat.format(calc.custoDepreciacaoManutencao),
          ),
          _ResumoRow(
            label: 'Mão de Obra',
            valor: _currencyFormat.format(calc.custoMaoDeObra),
          ),
          const Divider(height: 20),
          _ResumoRow(
            label: 'Custo Base Total',
            valor: _currencyFormat.format(calc.custoBaseTotal),
            isBold: true,
          ),
          _ResumoRow(
            label: 'Custo c/ Falha (${_taxaFalha.toInt()}%)',
            valor: _currencyFormat.format(calc.custoComMargemFalha),
          ),
          if (calc.tempoAdicionalTrocasMinutos > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '+${calc.tempoAdicionalTrocasMinutos} min pelas trocas no AMS (Total: ${calc.tempoTotalEfetivoMinutos} min)',
                style: const TextStyle(fontSize: 12, color: Color(0xFFD97706)),
              ),
            ),
          const SizedBox(height: 12),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFC7D2FE)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Preço Venda Direta / Base',
                  style: TextStyle(color: Color(0xFF4F46E5), fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  _currencyFormat.format(calc.precoVendaDiretaSugerido),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E1B4B),
                  ),
                ),
                Text(
                  'Lucro líquido: ${_currencyFormat.format(calc.lucroLiquidoEstimado)}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF059669), fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Preço Final no Canal Selecionado (c/ Taxas & Imposto)',
                  style: TextStyle(color: Color(0xFFC7D2FE), fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  _currencyFormat.format(calc.precoMarketplaceSugerido),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          const Text(
            'Exportar Orçamento ao Cliente',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => QuoteExportService.shareViaWhatsApp(
                    context,
                    _buildExportData(calc),
                  ),
                  icon: const Icon(Icons.chat_rounded, size: 16),
                  label: const Text('WhatsApp', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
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
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('.PDF', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => QuoteExportService.shareViaLink(
                    context,
                    _buildExportData(calc),
                  ),
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Link', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          ElevatedButton.icon(
            onPressed: () => _salvarComoOrcamento(calc),
            icon: const Icon(Icons.request_quote_rounded),
            label: const Text('Salvar como Orçamento'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _salvarNoCatalogoProdutos(calc),
            icon: const Icon(Icons.inventory_rounded),
            label: const Text('Salvar no Catálogo de Produtos'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4F46E5),
              side: const BorderSide(color: Color(0xFF4F46E5)),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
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

class _CostBreakdownBar extends StatelessWidget {
  final PricingCalculationResult calc;

  const _CostBreakdownBar({required this.calc});

  @override
  Widget build(BuildContext context) {
    final total = calc.custoBaseTotal;
    if (total <= 0) return const SizedBox.shrink();

    final segments = [
      (calc.custoFilamentosImpressos + calc.custoPurgaSuporte, const Color(0xFF4F46E5), 'Filamento'),
      (calc.custoEnergia, const Color(0xFFF59E0B), 'Energia'),
      (calc.custoDepreciacaoManutencao, const Color(0xFF10B981), 'Máquina'),
      (calc.custoMaoDeObra, const Color(0xFF06B6D4), 'Mão de Obra'),
      (calc.custoInsumos, const Color(0xFFEC4899), 'Insumos'),
    ].where((s) => s.$1 > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 8,
            child: Row(
              children: segments.map((seg) {
                final flex = ((seg.$1 / total) * 1000).round().clamp(1, 1000);
                return Expanded(
                  flex: flex,
                  child: Container(color: seg.$2),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: segments.map((seg) {
            final pct = ((seg.$1 / total) * 100).toStringAsFixed(0);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: seg.$2, shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                Text(
                  '${seg.$3} ($pct%)',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                ),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _ResumoRow extends StatelessWidget {
  final String label;
  final String valor;
  final bool isBold;
  final bool isAlert;

  const _ResumoRow({
    required this.label,
    required this.valor,
    this.isBold = false,
    this.isAlert = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
                color: isAlert ? const Color(0xFFD97706) : const Color(0xFF4B5563),
                fontSize: 13,
              ),
            ),
          ),
          Text(
            valor,
            style: TextStyle(
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: isAlert ? const Color(0xFFD97706) : const Color(0xFF111827),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
