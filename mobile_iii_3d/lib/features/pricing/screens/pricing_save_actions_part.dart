part of 'pricing_calculator_screen.dart';

extension _PricingSaveAndExportActions on _PricingCalculatorScreenState {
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
    final insumosSnapshot = _insumosAdicionados.where((i) => i.quantidade > 0).map((i) {
      final match = _insumosEstoque.where((e) => e['id']?.toString() == i.insumoId);
      final categoria = match.isNotEmpty
          ? (match.first['categoria'] ?? 'ACESSORIO').toString().trim().toUpperCase()
          : 'ACESSORIO';
      return <String, dynamic>{
        'insumoId': i.insumoId,
        'nome': i.nome,
        'quantidade': i.quantidade,
        'custoUnitario': i.custoUnitario,
        'categoria': categoria,
      };
    }).toList();
    final hasAccessoryInsumos = insumosSnapshot.any(InsumoCatalogService.isCatalogAccessory);
    bool darBaixaEstoque = hasLinkedFilaments || hasLinkedInsumos;
    bool permitirCascata = true;
    bool isSaving = false;

    Map<String, double> calcularBaixaFilamentos(int qtdEstoque) {
      if (qtdEstoque <= 0) return {};
      final fator = qtdEstoque / calc.quantidadePecasNaMesa;
      final slotsVinculados = _filamentosSlots
          .where((f) => f.filamentoId != null && !f.filamentoId!.startsWith('manual_'))
          .map((f) => (filamentoId: f.filamentoId!, pesoMesa: f.pesoGramas))
          .toList();
      return DbHelper.distribuirBaixaFilamentosComPurga(
        slotsVinculados: slotsVinculados,
        pesoPurgaMesa: pesoPurgaMesa,
        fatorMultiplicador: fator,
      );
    }

    Map<String, int> calcularBaixaInsumos(int qtdEstoque) {
      if (qtdEstoque <= 0) return {};
      final fator = qtdEstoque / calc.quantidadePecasNaMesa;
      final Map<String, int> mapa = {};
      for (final ins in _insumosAdicionados) {
        if (ins.insumoId != null && ins.quantidade > 0) {
          final rounded = (ins.quantidade * fator).round();
          final qtdIns = rounded > 0 ? rounded : 1;
          mapa[ins.insumoId!] = (mapa[ins.insumoId!] ?? 0) + qtdIns;
        }
      }
      return mapa;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdDigitada = NumberParser.parseInt(estoqueProntoCtrl.text, 0).clamp(0, 999999);
          final baixaFils = calcularBaixaFilamentos(qtdDigitada);
          final baixaIns = calcularBaixaInsumos(qtdDigitada);
          final totalGramasBaixa = baixaFils.values.fold<double>(0.0, (s, g) => s + g);
          final planFils = DbHelper.planFilamentDeduction(
            demandaPorFilamentoId: baixaFils,
            filamentosEstoque: _filamentosEstoque,
            permitirCascataMesmaCor: permitirCascata,
          );
          final usaCascata = planFils.lancamentos.any((l) => l.isCascata);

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
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('badge_destino_categoria_catalogo'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: context.appTint(
                        hasAccessoryInsumos ? AppColors.purple : AppColors.primary,
                        lightAlpha: 0.09,
                        darkAlpha: 0.20,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: context.appTintBorder(
                          hasAccessoryInsumos ? AppColors.purple : AppColors.primary,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          hasAccessoryInsumos ? Icons.workspaces_rounded : Icons.view_in_ar_outlined,
                          size: 16,
                          color: hasAccessoryInsumos ? AppColors.purple : context.appPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            hasAccessoryInsumos
                                ? 'Será salvo em Conjuntos (peça + insumo acessório)'
                                : 'Será salvo em Peças',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.appTextPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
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
                                qtdDigitada <= 0
                                    ? 'Com estoque pronto em 0 un, nenhum material será descontado agora.'
                                    : (darBaixaEstoque
                                        ? (totalGramasBaixa > 0
                                            ? 'Total a abater: -${totalGramasBaixa.toStringAsFixed(2)}g'
                                            : 'Será descontado do saldo em estoque')
                                        : 'Nenhum material será descontado do estoque agora.'),
                                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                              ),
                            ),
                          ),
                          if (darBaixaEstoque && baixaFils.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            for (final item in planFils.lancamentos)
                              Padding(
                                padding: const EdgeInsets.only(left: 10, top: 2),
                                child: Text(
                                  '• ${item.label}${item.isCascata ? ' [2º carretel]' : ''}: '
                                  '-${item.descontar.toStringAsFixed(2)}g '
                                  '(restará ${item.saldoDepois.toStringAsFixed(2)}g)',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: item.isCascata ? AppColors.info : context.appTextPrimary,
                                    fontWeight: item.isCascata ? FontWeight.w700 : FontWeight.normal,
                                  ),
                                ),
                              ),
                            if (usaCascata || planFils.insuficientes.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Material(
                                type: MaterialType.transparency,
                                child: CheckboxListTile(
                                  key: const Key('chk_cascata_filamento_catalogo'),
                                  value: permitirCascata,
                                  onChanged: (v) => setDlgState(() => permitirCascata = v ?? true),
                                  contentPadding: const EdgeInsets.only(left: 6),
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  title: const Text(
                                    'Usar outros carretéis iguais (cascata) se o principal acabar',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ],
                            if (planFils.insuficientes.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                key: const Key('banner_alerta_saldo_filamento_catalogo'),
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: context.appTint(AppColors.danger, lightAlpha: 0.10, darkAlpha: 0.22),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: context.appTintBorder(AppColors.danger)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.warning_amber_rounded, size: 15, color: AppColors.danger),
                                        SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Saldo de filamento insuficiente!',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    for (final inf in planFils.insuficientes)
                                      Text(
                                        '• ${inf.label}: faltam ${inf.faltante.toStringAsFixed(2)}g '
                                        '(disp.: ${inf.disponivel.toStringAsFixed(2)}g de ${inf.solicitado.toStringAsFixed(2)}g)',
                                        style: TextStyle(fontSize: 11, color: context.appTextPrimary),
                                      ),
                                  ],
                                ),
                              ),
                            ],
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
                onPressed: isSaving
                    ? null
                    : () async {
                        setDlgState(() => isSaving = true);
                        try {
                          final nomeFinal = nomeProdCtrl.text.trim().isEmpty
                              ? (_nomeItemController.text.trim().isEmpty
                                  ? 'Produto 3D'
                                  : _nomeItemController.text.trim())
                              : nomeProdCtrl.text.trim();
                          if (nomeFinal != _nomeItemController.text.trim()) {
                            _nomeItemController.text = nomeFinal;
                          }
                          final estoqueSalvo =
                              NumberParser.parseInt(estoqueProntoCtrl.text, 0).clamp(0, 999999);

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
                    'margemLucroInsumos': _margemLucroInsumos,
                    'taxaFalha': _taxaFalha,
                    'modoArredondamento': _modoArredondamento.name,
                    'hasAccessoryInsumo': hasAccessoryInsumos,
                    if (insumosSnapshot.isNotEmpty) 'insumosSnapshot': insumosSnapshot,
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
                  double totalFaltanteGramas = 0.0;
                  int totalBaixadoInsumos = 0;
                  if (darBaixaEstoque) {
                    final mapaFils = calcularBaixaFilamentos(estoqueSalvo);
                    if (mapaFils.isNotEmpty) {
                      final resFils = await DbHelper.darBaixaEstoqueFilamentosComCascata(
                        demandaPorFilamentoId: mapaFils,
                        permitirCascataMesmaCor: permitirCascata,
                      );
                      totalBaixadoGramas = resFils.totalDescontado;
                      totalFaltanteGramas = resFils.totalFaltante;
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
                        _updateState(() {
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
                    final avisoFalta = totalFaltanteGramas > 0.009
                        ? ' Atenção: faltaram ${totalFaltanteGramas.toStringAsFixed(2)}g no estoque.'
                        : '';
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '${hasAccessoryInsumos ? 'Conjunto "$nomeFinal" salvo em Conjuntos no Catálogo' : 'Produto "$nomeFinal" salvo no Catálogo'}$detalheBaixa!$avisoFalta',
                        ),
                        backgroundColor: totalFaltanteGramas > 0.009
                            ? AppColors.warningDark
                            : const Color(0xFF10B981),
                      ),
                    );
                  }
                        } finally {
                          if (ctx.mounted) setDlgState(() => isSaving = false);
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
    final precoMesa = _precoCanalMesaExibido(calc);
    final signature =
        '${baseData.projeto}|${precoMesa.toStringAsFixed(2)}|${calc.quantidadePecasNaMesa}|${baseData.materiaisResumo}|${calc.tempoTotalEfetivoMinutos}';

    if (_lastAutoSavedSignature == signature &&
        _lastAutoSavedVendaId != null &&
        _lastAutoSavedCodigo != null) {
      final existing = await DbHelper.getById('vendas', _lastAutoSavedVendaId!);
      if (existing != null) {
        return baseData.copyWith(
          vendaId: _lastAutoSavedVendaId,
          codigoOrcamento: _lastAutoSavedCodigo,
          publicQuoteId: existing['publicQuoteId']?.toString(),
        );
      }
    }

    final vendaId = 'venda_${DateTime.now().millisecondsSinceEpoch}';
    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
    final numOrc = stamp.substring(stamp.length - 6);
    final codigo = 'ORC-$numOrc';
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
      'quantidadePecas': calc.quantidadePecasNaMesa,
      'observacoes': 'Item: ${_nomeItemController.text} | '
          '${calc.quantidadePecasNaMesa > 1 ? "Qtd: ${calc.quantidadePecasNaMesa} un (${_currencyFormat.format(unitario)}/un) | " : ""}'
          '${_fichaTecnica?.alturaFormatadaCm != null ? "Altura: ${_fichaTecnica!.alturaFormatadaCm} | " : ""}'
          'Tempo: ${calc.tempoTotalEfetivoMinutos} min | '
          'Filamentos: ${_buildResumoMateriaisConsolidado()}'
          '${_insumosAdicionados.isNotEmpty ? " | Insumos: ${_insumosAdicionados.map((i) => "${i.quantidade}x ${i.nome}").join(", ")}" : ""}',
      'filamentosJson': jsonEncode(filamentosPayload),
      'insumosJson': jsonEncode(insumosPayload),
      'composicaoCustosJson': FinanceAnalyticsService.encodeFromPricingResult(
        calc,
        impressoraId: _impressoraSelecionadaId,
        valorVendaEfetivo: precoMesa,
      ),
      if (ImagePasteService.encodeBase64IfValid(_thumbnailBytes) != null)
        'thumbnailBase64': ImagePasteService.encodeBase64IfValid(_thumbnailBytes),
    });
    CloudSyncService.dataVersion.value++;
    _lastAutoSavedSignature = signature;
    _lastAutoSavedVendaId = vendaId;
    _lastAutoSavedCodigo = codigo;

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
            final desconto = NumberParser.parseDouble(descontoCtrl.text, 0.0).clamp(0.0, precoEfetivo);
            final valorFinal = (precoEfetivo - desconto).clamp(0.0, 9999999.0);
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
                    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
                    final vendaId = 'venda_$stamp';
                    final numOrc = stamp.substring(stamp.length - 6);
                    final codigo = 'ORC-$numOrc';
                    final rawSinal = double.tryParse(sinalCtrl.text.replaceAll(',', '.')) ?? 0.0;
                    final sinal = rawSinal.clamp(0.0, 9999999.0);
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
                      'id': vendaId,
                      'codigoOrcamento': codigo,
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
                      'quantidadePecas': calc.quantidadePecasNaMesa,
                      if (sinal > 0) 'dataPagamento': DateTime.now().toIso8601String(),
                      'observacoes': 'Item: ${_nomeItemController.text} | '
                          '${calc.quantidadePecasNaMesa > 1 ? "Qtd: ${calc.quantidadePecasNaMesa} un (${_currencyFormat.format(unitarioFinal)}/un) | " : ""}'
                          '${_fichaTecnica?.alturaFormatadaCm != null ? "Altura: ${_fichaTecnica!.alturaFormatadaCm} | " : ""}'
                          'Tempo: ${calc.tempoTotalEfetivoMinutos} min | '
                          'Filamentos: ${_buildResumoMateriaisConsolidado()}'
                          '${_insumosAdicionados.isNotEmpty ? " | Insumos: ${_insumosAdicionados.map((i) => "${i.quantidade}x ${i.nome}").join(", ")}" : ""}',
                      'filamentosJson': jsonEncode(filamentosPayload),
                      'insumosJson': jsonEncode(insumosPayload),
                      'composicaoCustosJson': FinanceAnalyticsService.encodeFromPricingResult(
                        calc,
                        impressoraId: _impressoraSelecionadaId,
                        valorVendaEfetivo: valorFinal,
                      ),
                      if (ImagePasteService.encodeBase64IfValid(_thumbnailBytes) != null)
                        'thumbnailBase64': ImagePasteService.encodeBase64IfValid(_thumbnailBytes),
                    });

                    if (sinal > 0) {
                      await DbHelper.insert('movimentacoes_caixa', {
                        'tipo': 'ENTRADA',
                        'categoria': 'VENDA',
                        'referenciaId': vendaId,
                        'descricao': statusPag == 'PAGO'
                            ? 'Pagamento Adiantado $codigo'
                            : 'Sinal Orçamento $codigo',
                        'valor': sinal,
                        'dataMovimentacao': DateTime.now().toIso8601String(),
                        'status': 'PAGO',
                      });
                    }
                    CloudSyncService.dataVersion.value++;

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

  // ==========================================
  // USO PRÓPRIO / PRESENTE / BRINDE (SEM VENDA)
  // ==========================================
  Future<void> _registrarUsoProprioOuPresente(PricingCalculationResult calc) async {
    final filsAtuais = await DbHelper.getAll('filamentos');
    final insAtuais = await DbHelper.getAll('insumos');
    if (!mounted) return;
    _filamentosEstoque = filsAtuais;
    _insumosEstoque = insAtuais;

    final nomeProjeto = _nomeItemController.text.trim().isEmpty
        ? 'Impressão Interna 3D'
        : _nomeItemController.text.trim();

    // Custo direto real (filamentos + insumos + energia + desgaste/manutenção, sem lucro e sem mão de obra própria)
    final custoDiretoPadrao = (calc.custoBaseTotal - calc.custoMaoDeObra) > 0.009
        ? (calc.custoBaseTotal - calc.custoMaoDeObra)
        : calc.custoBaseTotal;
    final custoCtrl = TextEditingController(text: custoDiretoPadrao.toStringAsFixed(2));
    final obsCtrl = TextEditingController();

    String tipoSelecionado = 'USO_PROPRIO'; // 'USO_PROPRIO' ou 'PRESENTE'
    bool concluirAgora = true;

    final pesoPurga = NumberParser.parseDouble(_pesoPurgaController.text, 0.0);
    final filamentosPayload = <Map<String, dynamic>>[];
    bool purgaAplicada = false;
    double totalGramas = 0.0;
    for (final f in _filamentosSlots) {
      double pesoSlot = f.pesoGramas;
      if (!purgaAplicada && pesoPurga > 0) {
        pesoSlot += pesoPurga;
        purgaAplicada = true;
      }
      totalGramas += pesoSlot;
      if (f.filamentoId != null && !f.filamentoId!.startsWith('manual_') && pesoSlot > 0) {
        filamentosPayload.add({
          'filamentoId': f.filamentoId,
          'nome': f.nomeCor,
          'pesoGramas': pesoSlot,
        });
      }
    }
    final insumosPayload = _insumosAdicionados
        .where((i) => i.insumoId != null && i.quantidade > 0)
        .map((i) => {'insumoId': i.insumoId, 'nome': i.nome, 'quantidade': i.quantidade})
        .toList();

    final temMaterialVinculado = filamentosPayload.isNotEmpty || insumosPayload.isNotEmpty;
    bool darBaixaEstoque = temMaterialVinculado;
    bool lancarCustoNoCaixa = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final isPresente = tipoSelecionado == 'PRESENTE';
          final corTipo = isPresente ? const Color(0xFFEC4899) : const Color(0xFF8B5CF6);
          final custoAtual = NumberParser.parseDouble(custoCtrl.text, custoDiretoPadrao).clamp(0.0, 9999999.0);

          return AlertDialog(
            key: const Key('dialog_uso_proprio_presente'),
            title: Row(
              children: [
                Icon(
                  isPresente ? Icons.card_giftcard_rounded : Icons.home_repair_service_outlined,
                  color: corTipo,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Uso Próprio / Presente', style: TextStyle(fontSize: 17)),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: dlgCtx.appTint(corTipo, lightAlpha: 0.08, darkAlpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: dlgCtx.appTintBorder(corTipo)),
                    ),
                    child: Text(
                      'Receita R\$ 0,00 (não infla faturamento nem ticket médio). Registra apenas o custo real no Financeiro, as horas da máquina e a baixa dos materiais.',
                      style: TextStyle(fontSize: 12, color: dlgCtx.appTextPrimary),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Categoria',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        key: const Key('chip_tipo_uso_proprio'),
                        avatar: Icon(
                          Icons.home_repair_service_outlined,
                          size: 16,
                          color: !isPresente ? Colors.white : const Color(0xFF8B5CF6),
                        ),
                        label: const Text('Uso Próprio'),
                        selected: !isPresente,
                        selectedColor: const Color(0xFF8B5CF6),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: !isPresente ? Colors.white : dlgCtx.appTextPrimary,
                        ),
                        onSelected: (_) => setDlgState(() => tipoSelecionado = 'USO_PROPRIO'),
                      ),
                      ChoiceChip(
                        key: const Key('chip_tipo_presente'),
                        avatar: Icon(
                          Icons.card_giftcard_rounded,
                          size: 16,
                          color: isPresente ? Colors.white : const Color(0xFFEC4899),
                        ),
                        label: const Text('Presente / Brinde'),
                        selected: isPresente,
                        selectedColor: const Color(0xFFEC4899),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: isPresente ? Colors.white : dlgCtx.appTextPrimary,
                        ),
                        onSelected: (_) => setDlgState(() => tipoSelecionado = 'PRESENTE'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Situação da Impressão',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        key: const Key('chip_destino_concluir_agora'),
                        label: const Text('Já impresso (concluir agora)'),
                        selected: concluirAgora,
                        selectedColor: AppColors.success,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: concluirAgora ? Colors.white : dlgCtx.appTextPrimary,
                        ),
                        onSelected: (_) => setDlgState(() => concluirAgora = true),
                      ),
                      ChoiceChip(
                        key: const Key('chip_destino_fila'),
                        label: const Text('Enviar para Fila de Produção'),
                        selected: !concluirAgora,
                        selectedColor: AppColors.primary,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: !concluirAgora ? Colors.white : dlgCtx.appTextPrimary,
                        ),
                        onSelected: (_) => setDlgState(() => concluirAgora = false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_custo_uso_proprio'),
                    controller: custoCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Custo de Produção a Contabilizar (R\$)',
                      helperText: 'Materiais + energia + máquina (sem lucro e sem mão de obra)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const Key('input_obs_uso_proprio'),
                    controller: obsCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: isPresente
                          ? 'Para quem / motivo (opcional)'
                          : 'Observação interna (opcional)',
                      hintText: isPresente
                          ? 'Ex: Presente aniversário, brinde cliente VIP'
                          : 'Ex: Suporte de ferramentas para bancada',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (concluirAgora) ...[
                    const SizedBox(height: 8),
                    if (temMaterialVinculado)
                      CheckboxListTile(
                        key: const Key('chk_baixa_estoque_uso_proprio'),
                        value: darBaixaEstoque,
                        onChanged: (v) => setDlgState(() => darBaixaEstoque = v ?? false),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Dar baixa nos filamentos/insumos agora',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          totalGramas > 0
                              ? 'Abate ${totalGramas.toStringAsFixed(1)}g e ${insumosPayload.length} tipo(s) de insumo'
                              : 'Abate materiais vinculados do estoque',
                          style: TextStyle(fontSize: 11.5, color: dlgCtx.appTextSecondary),
                        ),
                      ),
                    CheckboxListTile(
                      key: const Key('chk_lancar_caixa_uso_proprio'),
                      value: lancarCustoNoCaixa,
                      onChanged: (v) => setDlgState(() => lancarCustoNoCaixa = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        'Registrar custo (${_currencyFormat.format(custoAtual)}) no Financeiro',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Entra como saída em "${isPresente ? 'Presente / Brinde' : 'Uso Próprio'}"',
                        style: TextStyle(fontSize: 11.5, color: dlgCtx.appTextSecondary),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text(
                      'Ao concluir a peça na Fila de Produção, os materiais serão baixados e o custo de ${_currencyFormat.format(custoAtual)} será lançado automaticamente no Financeiro.',
                      style: TextStyle(fontSize: 11.5, color: dlgCtx.appTextSecondary),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_uso_proprio'),
                onPressed: () async {
                  final custoEfetivo =
                      NumberParser.parseDouble(custoCtrl.text, custoDiretoPadrao).clamp(0.0, 9999999.0);
                  final notaExtra = obsCtrl.text.trim();
                  final rotuloTipo = isPresente ? 'Presente / Brinde' : 'Uso Próprio';
                  final prodId = 'prod_int_${DateTime.now().millisecondsSinceEpoch}';
                  final nowIso = DateTime.now().toIso8601String();

                  final obsCompleta = '[$rotuloTipo] Item: $nomeProjeto'
                      '${calc.quantidadePecasNaMesa > 1 ? ' | Qtd: ${calc.quantidadePecasNaMesa} un' : ''}'
                      ' | Tempo: ${calc.tempoTotalEfetivoMinutos} min'
                      ' | Filamentos: ${_buildResumoMateriaisConsolidado()}'
                      '${notaExtra.isNotEmpty ? ' | Obs: $notaExtra' : ''}';

                  await DbHelper.insert('historico_producao', {
                    'id': prodId,
                    'vendaId': null,
                    'produtoId': 'interno',
                    'impressoraId': _impressoraSelecionadaId ??
                        (_impressoras.isNotEmpty ? _impressoras.first['id'] : 'imp_1'),
                    'dataProducao': nowIso,
                    'quantidadeProduzida': calc.quantidadePecasNaMesa,
                    'status': concluirAgora ? 'SUCESSO' : 'AGUARDANDO_IMPRESSAO',
                    'custoTotalProducao': custoEfetivo,
                    'tempoImpressaoMinutos': calc.tempoTotalEfetivoMinutos,
                    'tipoOrdem': tipoSelecionado,
                    'filamentosJson': jsonEncode(filamentosPayload),
                    'insumosJson': jsonEncode(insumosPayload),
                    'observacoes': obsCompleta,
                  });

                  if (concluirAgora) {
                    if (darBaixaEstoque) {
                      for (final fil in filamentosPayload) {
                        final fid = fil['filamentoId']?.toString();
                        final g = (fil['pesoGramas'] as num?)?.toDouble() ?? 0.0;
                        if (fid != null && g > 0) {
                          await DbHelper.darBaixaEstoqueFilamento(
                            filamentoId: fid,
                            pesoGramas: g,
                          );
                        }
                      }
                      for (final ins in insumosPayload) {
                        final iid = ins['insumoId']?.toString();
                        final q = (ins['quantidade'] as num?)?.toInt() ?? 0;
                        if (iid != null && q > 0) {
                          await DbHelper.darBaixaEstoqueInsumo(
                            insumoId: iid,
                            quantidade: q,
                          );
                        }
                      }
                      if (mounted) {
                        final updatedFils = await DbHelper.getAll('filamentos');
                        final updatedIns = await DbHelper.getAll('insumos');
                        if (mounted) {
                          _updateState(() {
                            _filamentosEstoque = updatedFils;
                            _insumosEstoque = updatedIns;
                          });
                        }
                      }
                    }

                    if (lancarCustoNoCaixa && custoEfetivo > 0) {
                      await DbHelper.insert('movimentacoes_caixa', {
                        'tipo': 'SAIDA_DESPESA',
                        'categoria': tipoSelecionado,
                        'referenciaId': prodId,
                        'descricao': '$rotuloTipo: $nomeProjeto${notaExtra.isNotEmpty ? ' ($notaExtra)' : ''}',
                        'valor': custoEfetivo,
                        'dataMovimentacao': nowIso,
                        'status': 'PAGO',
                      });
                    }
                  }

                  CloudSyncService.dataVersion.value++;
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          concluirAgora
                              ? '$rotuloTipo "$nomeProjeto" concluído! Horas da máquina e custo registrados.'
                              : '$rotuloTipo "$nomeProjeto" enviado para a Fila de Produção!',
                        ),
                        backgroundColor: corTipo,
                      ),
                    );
                  }
                },
                icon: Icon(concluirAgora ? Icons.check_circle_outline : Icons.playlist_add_rounded, size: 18),
                label: Text(concluirAgora ? 'Concluir Agora' : 'Enviar para Fila'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: corTipo,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
