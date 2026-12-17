part of 'products_screen.dart';

extension _ProductsScreenInsumosPart on _ProductsScreenState {
  List<Map<String, dynamic>> _pedidosAprovadosAguardandoInsumo(Map<String, dynamic> insumo) {
    final insId = (insumo['id'] ?? '').toString();
    if (insId.isEmpty) return const [];
    return _vendas.where((v) {
      if (!OrderWorkflowService.isAguardandoEncaminhamento(v)) return false;
      return InsumoCatalogService.extractInsumoIdFromProductId(v['produtoId']) == insId;
    }).toList();
  }

  Future<void> _abrirAcaoPedidoAprovadoInsumo(
    Map<String, dynamic> insumo,
    List<Map<String, dynamic>> pedidos,
  ) async {
    final estoque = ((insumo['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: Key('dialog_pedidos_insumo_${insumo['id']}'),
        title: Text('Pedidos Aprovados • ${insumo['nome']}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  estoque > 0
                      ? 'Saldo em estoque: $estoque un. Separe do estoque ou cancele o pedido:'
                      : 'Sem unidades em estoque (0 un). Faça entrada no estoque ou cancele o pedido:',
                  style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
                ),
                const SizedBox(height: 12),
                for (final ped in pedidos) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ctx.appSurfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ctx.appBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              (ped['codigoOrcamento'] ?? 'ORC').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                            ),
                            Text(
                              _currencyFormat.format(OrderWorkflowService.valorTotal(ped)),
                              style: tabularStyle(
                                TextStyle(fontWeight: FontWeight.w800, color: ctx.appPrimary),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (estoque >= OrderWorkflowService.extractQuantidadePecas(ped))
                              ElevatedButton.icon(
                                key: Key('btn_cat_atender_est_${ped['id']}'),
                                onPressed: () async {
                                  final res = await OrderWorkflowService.fulfillApprovedQuoteFromStock(ped);
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  await _carregarProdutos();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(res.message),
                                        backgroundColor: res.ok ? AppColors.success : AppColors.warningDark,
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.inventory_2_rounded, size: 16),
                                label: const Text('Atender do Estoque'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.success,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            OutlinedButton.icon(
                              key: Key('btn_cat_cancelar_ped_${ped['id']}'),
                              onPressed: () async {
                                await OrderWorkflowService.cancelOrder(orcamento: ped);
                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                await _carregarProdutos();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Pedido "${ped['codigoOrcamento'] ?? ''}" cancelado.'),
                                      backgroundColor: AppColors.dangerDark,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.cancel_outlined, size: 16, color: AppColors.danger),
                              label: const Text('Cancelar', style: TextStyle(color: AppColors.danger)),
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
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
        ],
      ),
    );
  }

  Future<void> _editarPrecoInsumo(Map<String, dynamic> insumo) async {
    final custoUnit = InsumoCatalogService.unitCost(insumo);
    final custoMin = InsumoCatalogService.minimumSellingPrice(insumo);
    final precoAtual = InsumoCatalogService.effectiveSellingPrice(insumo);
    final precoCtrl = TextEditingController(text: precoAtual.toStringAsFixed(2));

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final digitado = NumberParser.parseDouble(precoCtrl.text, -1.0);
          final invalido = precoCtrl.text.trim().isEmpty || digitado + 0.0001 < custoMin;
          final lucro = (!invalido ? (digitado - custoUnit) : 0.0).clamp(0.0, double.infinity);
          final margemPct = custoUnit > 0 ? (lucro / custoUnit) * 100.0 : 0.0;

          void aplicarMultiplicador(double fator) {
            final calc = double.parse((custoUnit * fator).toStringAsFixed(2));
            final safe = calc < custoMin ? custoMin : calc;
            precoCtrl.text = safe.toStringAsFixed(2);
            setDlgState(() {});
          }

          return AlertDialog(
            key: Key('dialog_preco_insumo_${insumo['id']}'),
            title: Row(
              children: [
                const Icon(Icons.sell_outlined, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Preço Avulso • ${insumo['nome'] ?? 'Acessório'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.appTint(AppColors.info, lightAlpha: 0.09, darkAlpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.appTintBorder(AppColors.info)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.shield_outlined, size: 17, color: AppColors.info),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Custo piso: ${_currencyFormat.format(custoMin)} / un (o valor de venda não pode ficar abaixo do custo).',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_preco_avulso_insumo'),
                    controller: precoCtrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Preço de Venda Avulso (R\$)',
                      prefixText: 'R\$ ',
                      errorText: invalido
                          ? 'Mínimo permitido: ${_currencyFormat.format(custoMin)} (valor de custo)'
                          : null,
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('Custo (0%)', style: TextStyle(fontSize: 11.5)),
                        onPressed: () => aplicarMultiplicador(1.0),
                      ),
                      ActionChip(
                        label: const Text('+50%', style: TextStyle(fontSize: 11.5)),
                        onPressed: () => aplicarMultiplicador(1.5),
                      ),
                      ActionChip(
                        label: const Text('+100%', style: TextStyle(fontSize: 11.5)),
                        onPressed: () => aplicarMultiplicador(2.0),
                      ),
                      ActionChip(
                        label: const Text('+200%', style: TextStyle(fontSize: 11.5)),
                        onPressed: () => aplicarMultiplicador(3.0),
                      ),
                    ],
                  ),
                  if (!invalido) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.success, lightAlpha: 0.09, darkAlpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.appTintBorder(AppColors.success)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Lucro unitário:',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '+${_currencyFormat.format(lucro)} (+${margemPct.toStringAsFixed(0)}%)',
                            style: tabularStyle(
                              const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.successDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_salvar_preco_insumo'),
                onPressed: invalido
                    ? null
                    : () async {
                        final safePrice = InsumoCatalogService.clampSellingPrice(digitado, insumo);
                        final updated = Map<String, dynamic>.from(insumo);
                        updated['precoVendaAvulso'] = safePrice;
                        await DbHelper.update('insumos', updated, insumo['id'].toString());
                        CloudSyncService.dataVersion.value++;
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarProdutos(silent: true);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Preço avulso de "${insumo['nome']}" salvo em ${_currencyFormat.format(safePrice)}!',
                              ),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Salvar Preço'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _abrirModalDarEntradaInsumo(Map<String, dynamic> insumo) async {
    final nome = (insumo['nome'] ?? 'Acessório').toString();
    final saldoAtual = (insumo['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final custoUnit = InsumoCatalogService.unitCost(insumo);
    final qtdCtrl = TextEditingController(text: '10');
    final valorPagoCtrl = TextEditingController(text: (custoUnit * 10).toStringAsFixed(2));

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtd = NumberParser.parseInt(qtdCtrl.text, 0);
          return AlertDialog(
            key: Key('dialog_entrada_insumo_${insumo['id']}'),
            title: Text('Dar Entrada • $nome'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Saldo atual: $saldoAtual un • Custo atual: ${_currencyFormat.format(custoUnit)}/un',
                    style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_entrada_insumo_qtd'),
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Quantidade comprada / adicionada (un)'),
                    onChanged: (val) {
                      final q = NumberParser.parseInt(val, 0);
                      if (q > 0) {
                        valorPagoCtrl.text = (q * custoUnit).toStringAsFixed(2);
                      }
                      setDlgState(() {});
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: valorPagoCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Valor pago nesta entrada (R\$)',
                      prefixText: 'R\$ ',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_entrada_insumo'),
                onPressed: qtd <= 0
                    ? null
                    : () async {
                        final valorAdicional = NumberParser.parseDouble(valorPagoCtrl.text, 0.0);
                        await DbHelper.darEntradaEstoqueInsumo(
                          insumoId: insumo['id'].toString(),
                          quantidade: qtd,
                          valorPagoAdicional: valorAdicional > 0 ? valorAdicional : null,
                        );
                        // Garante que o preço de venda nunca fique abaixo do novo custo médio
                        final refreshed = await DbHelper.getById('insumos', insumo['id'].toString());
                        if (refreshed != null) {
                          final saved = InsumoCatalogService.savedSellingPrice(refreshed);
                          if (saved != null && InsumoCatalogService.isPriceBelowCost(saved, refreshed)) {
                            final up = Map<String, dynamic>.from(refreshed);
                            up['precoVendaAvulso'] = InsumoCatalogService.minimumSellingPrice(refreshed);
                            await DbHelper.update('insumos', up, insumo['id'].toString());
                          }
                        }
                        CloudSyncService.dataVersion.value++;
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarProdutos(silent: true);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text('+$qtd un adicionadas ao estoque de "$nome"!'),
                              backgroundColor: const Color(0xFF16A34A),
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.add_box_rounded, size: 18),
                label: const Text('Confirmar Entrada'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _abrirModalDarBaixaInsumo(Map<String, dynamic> insumo) async {
    final estoqueAtual = (insumo['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final nomeIns = (insumo['nome'] ?? 'Acessório').toString();

    if (estoqueAtual <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$nomeIns" está sem unidades disponíveis em estoque para baixa.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    final custoUnit = InsumoCatalogService.unitCost(insumo);
    final custoMin = InsumoCatalogService.minimumSellingPrice(insumo);
    final precoSugerido = InsumoCatalogService.effectiveSellingPrice(insumo);

    String tipoBaixa = 'VENDA'; // VENDA | USO_PROPRIO | PRESENTE | AVARIA
    final qtdCtrl = TextEditingController(text: '1');
    final valorUnitCtrl = TextEditingController(text: precoSugerido.toStringAsFixed(2));
    final clienteCtrl = TextEditingController();
    final obsCtrl = TextEditingController();
    String motivoAvaria = 'Quebra / Defeito';
    bool pagoAgora = true;
    bool lancarCustoCaixa = custoUnit > 0;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtd = NumberParser.parseInt(qtdCtrl.text, 0);
          final excedeSaldo = qtd > estoqueAtual;
          final rawUnit = NumberParser.parseDouble(valorUnitCtrl.text, -1.0);
          final abaixoCusto = tipoBaixa == 'VENDA' && (valorUnitCtrl.text.trim().isEmpty || rawUnit + 0.0001 < custoMin);
          final invalido = qtd <= 0 || excedeSaldo || abaixoCusto;
          final custoTotal = qtd > 0 ? double.parse((custoUnit * qtd).toStringAsFixed(2)) : 0.0;
          final vendaTotal = (qtd > 0 && rawUnit > 0) ? double.parse((rawUnit * qtd).toStringAsFixed(2)) : 0.0;

          final Color confirmColor;
          final String confirmLabel;
          switch (tipoBaixa) {
            case 'USO_PROPRIO':
              confirmColor = const Color(0xFF7C3AED);
              confirmLabel = 'Confirmar Uso Próprio';
              break;
            case 'PRESENTE':
              confirmColor = const Color(0xFFEC4899);
              confirmLabel = 'Confirmar Presente';
              break;
            case 'AVARIA':
              confirmColor = AppColors.dangerDark;
              confirmLabel = 'Registrar Avaria';
              break;
            default:
              confirmColor = pagoAgora ? const Color(0xFF16A34A) : AppColors.warningDark;
              confirmLabel = pagoAgora ? 'Confirmar Venda' : 'Registrar Pendente';
          }

          return AlertDialog(
            key: Key('dialog_baixa_insumo_${insumo['id']}'),
            title: Text('Dar Baixa • $nomeIns'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Disponível em estoque: $estoqueAtual un • Custo piso: ${_currencyFormat.format(custoMin)}/un',
                    style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                  ),
                  const SizedBox(height: 12),
                  _buildBaixaModeSelector(
                    selected: tipoBaixa,
                    includeAvaria: true,
                    onSelected: (novo) => setDlgState(() => tipoBaixa = novo),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_baixa_qtd'),
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantidade',
                      errorText: excedeSaldo
                          ? 'Máximo disponível: $estoqueAtual un'
                          : (qtd <= 0 ? 'Informe uma quantidade válida' : null),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  if (tipoBaixa == 'VENDA') ...[
                    TextFormField(
                      key: const Key('input_baixa_valor_unit'),
                      controller: valorUnitCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Valor Unitário da Venda (R\$)',
                        prefixText: 'R\$ ',
                        helperText: 'Mínimo permitido (custo): ${_currencyFormat.format(custoMin)}',
                        errorText: abaixoCusto
                            ? 'Não pode descer abaixo do custo (${_currencyFormat.format(custoMin)})'
                            : null,
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    if (!invalido) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Total da venda: ${_currencyFormat.format(vendaTotal)} (Lucro: +${_currencyFormat.format((vendaTotal - custoTotal).clamp(0.0, double.infinity))})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.successDark,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    _buildBaixaClienteField(
                      controller: clienteCtrl,
                      onChanged: () => setDlgState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _buildBaixaPagamentoSelector(
                      dialogCtx: context,
                      pagoAgora: pagoAgora,
                      valorTotal: vendaTotal,
                      onChanged: (v) => setDlgState(() => pagoAgora = v),
                    ),
                  ] else if (tipoBaixa == 'USO_PROPRIO' || tipoBaixa == 'PRESENTE') ...[
                    TextFormField(
                      key: const Key('input_baixa_obs'),
                      controller: obsCtrl,
                      decoration: InputDecoration(
                        labelText: tipoBaixa == 'PRESENTE'
                            ? 'Para quem / Observação (Opcional)'
                            : 'Observação (Opcional)',
                        hintText: tipoBaixa == 'PRESENTE'
                            ? 'Ex: Brinde cliente, presente...'
                            : 'Ex: Uso no estúdio / pessoal...',
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      key: const Key('chk_baixa_lancar_caixa'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: lancarCustoCaixa,
                      activeColor: confirmColor,
                      title: Text(
                        tipoBaixa == 'PRESENTE'
                            ? 'Lançar custo no Caixa (Presente / Brinde)'
                            : 'Lançar custo no Caixa (Uso Próprio)',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Custo estimado: ${_currencyFormat.format(custoTotal)}',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                      ),
                      onChanged: (v) => setDlgState(() => lancarCustoCaixa = v ?? false),
                    ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      value: motivoAvaria,
                      decoration: const InputDecoration(labelText: 'Motivo da Avaria / Perda'),
                      items: const [
                        DropdownMenuItem(value: 'Quebra / Defeito', child: Text('Quebra / Defeito')),
                        DropdownMenuItem(value: 'Perda / Extravio', child: Text('Perda / Extravio')),
                        DropdownMenuItem(value: 'Oxidação / Umidade', child: Text('Oxidação / Umidade')),
                        DropdownMenuItem(value: 'Outro', child: Text('Outro')),
                      ],
                      onChanged: (v) => setDlgState(() => motivoAvaria = v ?? 'Quebra / Defeito'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Custo estimado da perda: ${_currencyFormat.format(custoTotal)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: isSaving ? null : () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                key: const Key('btn_confirmar_baixa_catalogo'),
                onPressed: (invalido || isSaving)
                    ? null
                    : () async {
                        setDlgState(() => isSaving = true);
                        try {
                          final obs = obsCtrl.text.trim();
                          final obsSufixo = obs.isNotEmpty ? ' ($obs)' : '';

                          if (tipoBaixa == 'VENDA') {
                            final safeUnit = InsumoCatalogService.clampSellingPrice(rawUnit, insumo);
                            final total = double.parse((safeUnit * qtd).toStringAsFixed(2));
                            await DbHelper.darBaixaManualInsumo(
                              insumoId: insumo['id'].toString(),
                              insumoNome: nomeIns,
                              quantidade: qtd,
                              registrarVendaNoCaixa: true,
                              valorVendaTotal: total,
                              observacoes: 'Catálogo',
                              clienteNome: clienteCtrl.text.trim(),
                              statusPagamento: pagoAgora ? 'PAGO' : 'PENDENTE',
                            );
                          } else if (tipoBaixa == 'USO_PROPRIO' || tipoBaixa == 'PRESENTE') {
                            await DbHelper.darBaixaEstoqueInsumo(
                              insumoId: insumo['id'].toString(),
                              quantidade: qtd,
                            );
                            if (lancarCustoCaixa && custoTotal > 0) {
                              final rotulo = tipoBaixa == 'PRESENTE' ? 'Presente / Brinde' : 'Uso Próprio';
                              await DbHelper.insert('movimentacoes_caixa', {
                                'tipo': 'SAIDA_DESPESA',
                                'categoria': tipoBaixa,
                                'referenciaId': insumo['id'].toString(),
                                'descricao': '$rotulo (Insumo): ${qtd}x $nomeIns$obsSufixo',
                                'valor': custoTotal,
                                'dataMovimentacao': DateTime.now().toIso8601String(),
                                'status': 'PAGO',
                              });
                            }
                          } else {
                            await DbHelper.registrarAvaria(
                              tipoItem: 'INSUMO',
                              itemId: insumo['id'].toString(),
                              itemNome: nomeIns,
                              quantidadePerdida: qtd.toDouble(),
                              unidade: 'un',
                              custoEstimadoPerda: custoTotal,
                              motivo: motivoAvaria,
                            );
                          }

                          CloudSyncService.dataVersion.value++;
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _carregarProdutos(silent: true);
                          if (mounted) {
                            final msg = switch (tipoBaixa) {
                              'VENDA' => pagoAgora
                                  ? 'Venda registrada (${qtd}x $nomeIns) e lançada no caixa!'
                                  : 'Baixa registrada (${qtd}x $nomeIns) em Financeiro → Pendentes de Pagamento!',
                              'USO_PROPRIO' => 'Baixa de Uso Próprio registrada (${qtd}x $nomeIns)!',
                              'PRESENTE' => 'Baixa de Presente registrada (${qtd}x $nomeIns)!',
                              _ => 'Baixa por avaria registrada (${qtd}x $nomeIns)!',
                            };
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text(msg), backgroundColor: confirmColor),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setDlgState(() => isSaving = false);
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: confirmColor,
                  foregroundColor: Colors.white,
                ),
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _renomearInsumo(Map<String, dynamic> insumo) async {
    final nomeAtual = (insumo['nome'] ?? '').toString();
    final nomeCtrl = TextEditingController(text: nomeAtual);
    String? erro;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          Future<void> salvar() async {
            final novoNome = nomeCtrl.text.trim();
            if (novoNome.isEmpty) {
              setDlgState(() => erro = 'Informe um nome para o acessório.');
              return;
            }
            final insId = insumo['id'].toString();
            final updated = Map<String, dynamic>.from(insumo);
            updated['nome'] = novoNome;
            await DbHelper.update('insumos', updated, insId);

            // Mantém o nome do insumo sincronizado em Conjuntos/Kits que o contenham
            for (final outro in _produtos) {
              final extraOutro = _parseFichaExtra(outro);
              if (extraOutro['isKit'] != true) continue;
              final rawItems = extraOutro['kitItems'];
              if (rawItems is! List) continue;
              bool alterouKit = false;
              final novosItens = <Map<String, dynamic>>[];
              for (final raw in rawItems) {
                if (raw is! Map) continue;
                final m = Map<String, dynamic>.from(raw);
                if (BundleService.extractKitItemInsumoId(m) == insId) {
                  m['nome'] = novoNome;
                  alterouKit = true;
                }
                novosItens.add(m);
              }
              if (alterouKit) {
                final updatedExtra = Map<String, dynamic>.from(extraOutro);
                updatedExtra['kitItems'] = novosItens;
                updatedExtra['resumoMateriais'] =
                    'Conjunto: ${novosItens.map((i) => "${i['quantidade'] ?? 1}x ${i['nome']}").join(" + ")}';
                final kitUpdated = Map<String, dynamic>.from(outro);
                kitUpdated['fichaTecnicaJson'] = jsonEncode(updatedExtra);
                await DbHelper.update('produtos', kitUpdated, outro['id'].toString());
              }
            }

            CloudSyncService.dataVersion.value++;
            await _carregarProdutos(silent: true);
            if (!ctx.mounted) return;
            Navigator.pop(ctx);
            if (mounted) {
              ScaffoldMessenger.of(this.context).showSnackBar(
                SnackBar(
                  content: Text('Nome atualizado para "$novoNome"!'),
                  backgroundColor: AppColors.success,
                ),
              );
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.drive_file_rename_outline_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(child: Text('Renomear Acessório')),
              ],
            ),
            content: TextFormField(
              key: const Key('input_novo_nome_produto'),
              controller: nomeCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nome do acessório',
                errorText: erro,
                prefixIcon: const Icon(Icons.label_outline_rounded),
              ),
              onChanged: (_) {
                if (erro != null) setDlgState(() => erro = null);
              },
              onFieldSubmitted: (_) => salvar(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_renomear_produto'),
                onPressed: salvar,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Salvar Nome'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _escolherFotoRapidaInsumo(Map<String, dynamic> insumo) async {
    final choice = await showPhotoSourceChooser(
      context,
      title: 'Foto • ${insumo['nome'] ?? 'Acessório'}',
      showPasteOption: true,
    );
    if (choice == null || !mounted) return;

    Uint8List? bytes;
    if (choice == 'CAMERA') {
      bytes = await ImagePasteService.captureImageFromCamera();
    } else if (choice == 'GALLERY') {
      bytes = await ImagePasteService.pickImageFromGallery();
    } else if (choice == 'PASTE') {
      bytes = await ImagePasteService.pasteImageFromClipboard();
    }
    if (bytes == null || bytes.isEmpty || !mounted) return;

    final encoded = ImagePasteService.encodeBase64IfValid(bytes);
    if (encoded == null) return;
    final updated = Map<String, dynamic>.from(insumo);
    updated['thumbnailBase64'] = encoded;
    await DbHelper.update('insumos', updated, insumo['id'].toString());
    CloudSyncService.dataVersion.value++;
    await _carregarProdutos(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Foto do acessório salva no catálogo!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _editarFotoInsumo(Map<String, dynamic> insumo) async {
    Uint8List? fotoBytes = InsumoCatalogService.decodeThumbnail(insumo);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.photo_camera_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Foto • ${insumo['nome'] ?? 'Acessório'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: ProjectPhotoPickerCard(
              imageBytes: fotoBytes,
              title: 'Foto do Acessório no Catálogo',
              subtitle: 'Dê Ctrl+V para colar uma imagem ou escolha da galeria/câmera.',
              onChanged: (bytes) => setDlgState(() => fotoBytes = bytes),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton.icon(
              key: const Key('btn_salvar_foto_produto'),
              onPressed: () async {
                final encoded = ImagePasteService.encodeBase64IfValid(fotoBytes);
                final updated = Map<String, dynamic>.from(insumo);
                updated['thumbnailBase64'] = encoded;
                await DbHelper.update('insumos', updated, insumo['id'].toString());
                CloudSyncService.dataVersion.value++;
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarProdutos(silent: true);
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                      content: Text('Foto do acessório atualizada no catálogo!'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Salvar Foto'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _duplicarInsumo(Map<String, dynamic> insumo) async {
    final nomeAtual = (insumo['nome'] ?? 'Acessório').toString().trim();
    final novoNome = '$nomeAtual (Cópia)';
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final copia = Map<String, dynamic>.from(insumo);
    copia['id'] = 'ins_${stamp}_dup';
    copia['nome'] = novoNome;
    copia['quantidadeAtual'] = 0;
    copia['codigoBarrasEan'] = '';
    await DbHelper.insert('insumos', copia);
    CloudSyncService.dataVersion.value++;
    await _carregarProdutos(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$novoNome" criado com estoque inicial 0!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _mostrarEtiquetaCodigoBarrasInsumo(Map<String, dynamic> insumo) async {
    final rawCode = (insumo['codigoBarrasEan'] ?? '').toString().trim();
    final idStr = (insumo['id'] ?? '').toString();
    final code = rawCode.isNotEmpty
        ? rawCode
        : (idStr.length >= 8 ? idStr.substring(0, 8) : idStr);
    final preco = InsumoCatalogService.effectiveSellingPrice(insumo);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Etiqueta do Acessório'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(insumo['nome'] ?? 'Acessório', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 6),
            Text(
              _currencyFormat.format(preco),
              style: tabularStyle(
                TextStyle(fontSize: 18, color: ctx.appPrimary, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: BarcodeWidget(
                barcode: Barcode.code128(),
                data: code.isEmpty ? 'INSUMO' : code,
                width: 220,
                height: 80,
                drawText: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
        ],
      ),
    );
  }

  Future<void> _excluirInsumo(Map<String, dynamic> insumo) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Acessório?',
      message:
          'Deseja remover "${insumo['nome'] ?? 'este acessório'}" permanentemente do Catálogo e do Estoque de Insumos?',
    );
    if (!ok) return;
    await DbHelper.delete('insumos', insumo['id'].toString());
    CloudSyncService.dataVersion.value++;
    await _carregarProdutos(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"${insumo['nome']}" removido do catálogo e do estoque.'),
          backgroundColor: AppColors.dangerDark,
        ),
      );
    }
  }

  Future<void> _enviarOrcamentoDoCatalogoInsumo(Map<String, dynamic> insumo) async {
    final nome = (insumo['nome'] ?? 'Acessório').toString();
    final estoque = ((insumo['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    final precoVenda = InsumoCatalogService.effectiveSellingPrice(insumo);
    final thumbBytes = InsumoCatalogService.decodeThumbnail(insumo);

    final exportData = QuoteExportData(
      projeto: nome,
      materiaisResumo: 'Acessório avulso',
      tempoMinutos: 0,
      valorFinal: precoVenda,
      canalNome: 'Venda Direta',
      formaPagamento: 'Pix',
      validadeDias: _validadePadraoDias,
      quantidadePecas: 1,
      thumbnailBytes: thumbBytes,
      isCatalogItem: true,
      estoqueDisponivel: estoque,
    );

    await QuoteExportService.showExportBottomSheet(
      context,
      exportData,
      onPrepareInteractiveLink: () async {
        final created = await OrderWorkflowService.createQuoteFromCatalogInsumo(
          insumo: insumo,
          valorTotal: precoVenda,
          validadeDias: _validadePadraoDias,
          quantidade: 1,
          thumbnailBytes: thumbBytes,
          observacoes: 'Item: $nome | Acessório avulso | Estoque: $estoque un',
        );
        return exportData.copyWith(vendaId: created.vendaId, codigoOrcamento: created.codigoOrcamento);
      },
    );
  }

  Widget _buildInsumoCard(BuildContext context, Map<String, dynamic> ins) {
    final id = (ins['id'] ?? '').toString();
    final nome = (ins['nome'] ?? 'Acessório').toString();
    final estoque = ((ins['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    final custoUnit = InsumoCatalogService.unitCost(ins);
    final custoMin = InsumoCatalogService.minimumSellingPrice(ins);
    final precoVenda = InsumoCatalogService.effectiveSellingPrice(ins);
    final temPrecoDefinido = InsumoCatalogService.hasCustomSellingPrice(ins);
    final margemPct = InsumoCatalogService.profitMarginPercent(ins);
    final thumbBytes = InsumoCatalogService.decodeThumbnail(ins);
    final pedidosAguardando = _pedidosAprovadosAguardandoInsumo(ins);
    final codigo = (ins['codigoBarrasEan'] ?? '').toString().trim();

    return Card(
      key: Key('card_insumo_catalogo_$id'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (thumbBytes != null) ...[
                  InkWell(
                    onTap: () => _editarFotoInsumo(ins),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      key: Key('thumb_insumo_$id'),
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: context.appSurfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.appBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.memory(thumbBytes, fit: BoxFit.cover),
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else ...[
                  InkWell(
                    key: Key('btn_placeholder_foto_insumo_$id'),
                    onTap: () => _escolherFotoRapidaInsumo(ins),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.cyan, lightAlpha: 0.10, darkAlpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.appBorder),
                      ),
                      child: const Icon(
                        Icons.add_a_photo_outlined,
                        size: 21,
                        color: AppColors.cyan,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => _renomearInsumo(ins),
                              borderRadius: BorderRadius.circular(6),
                              child: Text(
                                nome,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            key: Key('btn_preco_insumo_$id'),
                            onTap: () => _editarPrecoInsumo(ins),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${_currencyFormat.format(precoVenda)}/un',
                                    style: tabularStyle(
                                      TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 17,
                                        color: context.appPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(Icons.edit_outlined, size: 14, color: context.appPrimary),
                                ],
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            key: Key('menu_acoes_insumo_$id'),
                            tooltip: 'Mais opções',
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.more_vert_rounded,
                              color: context.appTextSecondary,
                            ),
                            onSelected: (acao) {
                              switch (acao) {
                                case 'preco':
                                  _editarPrecoInsumo(ins);
                                  break;
                                case 'renomear':
                                  _renomearInsumo(ins);
                                  break;
                                case 'foto':
                                  _editarFotoInsumo(ins);
                                  break;
                                case 'duplicar':
                                  _duplicarInsumo(ins);
                                  break;
                                case 'etiqueta':
                                  _mostrarEtiquetaCodigoBarrasInsumo(ins);
                                  break;
                                case 'excluir':
                                  _excluirInsumo(ins);
                                  break;
                              }
                            },
                            itemBuilder: (ctx) => [
                              const PopupMenuItem(
                                value: 'preco',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.sell_outlined, size: 20),
                                  title: Text('Definir / Editar Preço'),
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'renomear',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.drive_file_rename_outline_rounded, size: 20),
                                  title: Text('Renomear'),
                                ),
                              ),
                              PopupMenuItem(
                                value: 'foto',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.add_a_photo_outlined, size: 20),
                                  title: Text(thumbBytes != null ? 'Trocar Foto' : 'Adicionar Foto'),
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'duplicar',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.copy_all_rounded, size: 20),
                                  title: Text('Duplicar Insumo'),
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'etiqueta',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.qr_code_2_rounded, size: 20),
                                  title: Text('Etiqueta / Código de Barras'),
                                ),
                              ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'excluir',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
                                  title: Text('Excluir', style: TextStyle(color: AppColors.danger)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Custo: ${_currencyFormat.format(custoUnit)}/un | Cód: ${codigo.isNotEmpty ? codigo : '-'}',
                        style: TextStyle(color: context.appTextSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                const AppStatusBadge(
                  label: 'INSUMO • ACESSÓRIO',
                  color: AppColors.cyan,
                  icon: Icons.extension_outlined,
                  compact: true,
                ),
                AppStatusBadge(
                  label: 'Custo piso: ${_currencyFormat.format(custoMin)}',
                  color: AppColors.info,
                  icon: Icons.shield_outlined,
                  compact: true,
                ),
                if (temPrecoDefinido && margemPct > 0.5)
                  AppStatusBadge(
                    label: '+${margemPct.toStringAsFixed(0)}% margem',
                    color: AppColors.success,
                    compact: true,
                  )
                else
                  InkWell(
                    onTap: () => _editarPrecoInsumo(ins),
                    borderRadius: BorderRadius.circular(12),
                    child: const AppStatusBadge(
                      label: 'Definir preço avulso',
                      color: AppColors.warningDark,
                      icon: Icons.edit_outlined,
                      compact: true,
                    ),
                  ),
              ],
            ),
            if (pedidosAguardando.isNotEmpty) ...[
              const SizedBox(height: 10),
              InkWell(
                key: Key('banner_pedidos_insumo_$id'),
                onTap: () => _abrirAcaoPedidoAprovadoInsumo(ins, pedidosAguardando),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: context.appTint(
                      estoque > 0 ? AppColors.success : AppColors.warningDark,
                      lightAlpha: 0.10,
                      darkAlpha: 0.20,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: context.appTintBorder(
                        estoque > 0 ? AppColors.success : AppColors.warningDark,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.inventory_2_rounded,
                        size: 16,
                        color: estoque > 0 ? AppColors.success : AppColors.warningDark,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${pedidosAguardando.length} pedido(s) aprovado(s) aguardando separação',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.appTextPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: context.appTextSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppStatusBadge(
                    label: estoque > 0 ? 'Estoque: $estoque un' : 'Sem estoque (0 un)',
                    color: estoque > 0 ? AppColors.primary : AppColors.warningDark,
                    icon: estoque > 0 ? Icons.inventory_2_outlined : Icons.hourglass_empty_rounded,
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ElevatedButton.icon(
                        key: Key('btn_dar_entrada_insumo_$id'),
                        onPressed: () => _abrirModalDarEntradaInsumo(ins),
                        icon: const Icon(Icons.add_box_outlined, size: 17),
                        label: const Text('Dar Entrada'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                      ElevatedButton.icon(
                        key: Key('btn_dar_baixa_insumo_$id'),
                        onPressed: () => _abrirModalDarBaixaInsumo(ins),
                        icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                        label: const Text('Dar Baixa'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                      OutlinedButton.icon(
                        key: Key('btn_enviar_orcamento_insumo_$id'),
                        onPressed: () => _enviarOrcamentoDoCatalogoInsumo(ins),
                        icon: const Icon(Icons.share_rounded, size: 17),
                        label: const Text('Compartilhar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
