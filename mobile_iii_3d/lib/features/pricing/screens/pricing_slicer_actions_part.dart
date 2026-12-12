part of 'pricing_calculator_screen.dart';

extension _PricingSlicerAndCatalogActions on _PricingCalculatorScreenState {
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

                  _updateState(() {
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

                  _updateState(() {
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
    _updateState(() {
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

    _updateState(() {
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
}
