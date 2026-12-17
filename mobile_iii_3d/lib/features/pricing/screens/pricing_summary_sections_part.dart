part of 'pricing_calculator_screen.dart';

extension _PricingSummarySections on _PricingCalculatorScreenState {
  Widget _buildSummaryContent(
    BuildContext context, {
    required PricingCalculationResult calc,
    required double totalGramasFilamentos,
  }) {    final impAtual = _impressoras.firstWhere(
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

    return Column(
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
                          PricingCommercialPriceChip(
                            key: const Key('chip_preco_exato'),
                            label: 'Exato',
                            selected: _modoArredondamento == CommercialRoundingMode.none,
                            onTap: () {
                              _updateState(() => _modoArredondamento = CommercialRoundingMode.none);
                              _salvarRascunho();
                            },
                          ),
                          PricingCommercialPriceChip(
                            key: const Key('chip_preco_90'),
                            label: ',90',
                            selected: _modoArredondamento == CommercialRoundingMode.ending90,
                            onTap: () {
                              _updateState(() => _modoArredondamento = CommercialRoundingMode.ending90);
                              _salvarRascunho();
                            },
                          ),
                          PricingCommercialPriceChip(
                            key: const Key('chip_preco_99'),
                            label: ',99',
                            selected: _modoArredondamento == CommercialRoundingMode.ending99,
                            onTap: () {
                              _updateState(() => _modoArredondamento = CommercialRoundingMode.ending99);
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
                    PricingZoomCompRow(
                      dotColor: const Color(0xFF3B82F6),
                      label: 'Filamento${calc.custoPurgaSuporte > 0 ? " (+ Purga)" : ""}',
                      value: _currencyFormat.format(calc.custoTotalFilamentos),
                    ),
                    PricingZoomCompRow(
                      dotColor: const Color(0xFFF59E0B),
                      label: 'Energia',
                      value: _currencyFormat.format(calc.custoEnergia),
                    ),
                    PricingZoomCompRow(
                      dotColor: const Color(0xFFD946EF),
                      label: 'Desgaste',
                      value: _currencyFormat.format(custoDesgaste),
                    ),
                    PricingZoomCompRow(
                      dotColor: const Color(0xFFEAB308),
                      label: 'Manutenção',
                      value: _currencyFormat.format(custoManutencao),
                    ),
                    if (calc.custoInsumos > 0)
                      PricingZoomCompRow(
                        dotColor: const Color(0xFF10B981),
                        label: 'Insumos & Embalagens',
                        value: _currencyFormat.format(calc.custoInsumos),
                      ),
                    if (calc.custoMaoDeObra > 0)
                      PricingZoomCompRow(
                        dotColor: const Color(0xFF22D3EE),
                        label: 'Mão de Obra',
                        value: _currencyFormat.format(calc.custoMaoDeObra),
                      ),
                    if (_taxaFalha > 0)
                      PricingZoomCompRow(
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
                    ElevatedButton(
                      key: const Key('btn_pricing_orcamento_completo'),
                      onPressed: () async {
                        final data = _buildExportData(calc);
                        await QuoteExportService.shareCompleteBudget(
                          context,
                          data,
                          onPrepareInteractiveLink: () =>
                              _garantirOrcamentoParaLinkInterativo(calc, data),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.auto_awesome_rounded, size: 18),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'ORÇAMENTO COMPLETO',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                Text(
                                  _thumbnailBytes != null && _thumbnailBytes!.isNotEmpty
                                      ? 'WhatsApp: Mensagem + Link + Foto juntos'
                                      : 'WhatsApp: Mensagem + Link (+ foto) juntos',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final data = _buildExportData(calc);
                              final prepared =
                                  await _garantirOrcamentoParaLinkInterativo(calc, data);
                              if (!context.mounted) return;
                              await QuoteExportService.shareViaWhatsApp(context, prepared);
                            },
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
                            key: const Key('btn_pricing_share_pdf'),
                            onPressed: () async {
                              final data = _buildExportData(calc);
                              await QuoteExportService.exportPdf(
                                context,
                                data,
                                onPrepareInteractiveLink: () =>
                                    _garantirOrcamentoParaLinkInterativo(calc, data),
                              );
                            },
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
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('btn_uso_proprio_presente'),
                      onPressed: () => _registrarUsoProprioOuPresente(calc),
                      icon: const Icon(Icons.card_giftcard_rounded, size: 17, color: Color(0xFFF472B6)),
                      label: const Text(
                        'Uso Próprio / Presente (Sem Venda)',
                        style: TextStyle(color: Color(0xFFFCE7F3)),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: const Color(0xFFEC4899).withValues(alpha: 0.55)),
                        backgroundColor: const Color(0xFFEC4899).withValues(alpha: 0.08),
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
        PricingDetalhamentoVisualCard(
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

    // Calcula o líquido real recebido no canal selecionado (comissão % cai junto com o desconto!)
    final canalAtual = _canaisVenda.firstWhere(
      (c) => c['id'] == _canalVendaSelecionadoId,
      orElse: () => const {'comissaoPercentual': 0.0, 'taxaFixaPorVenda': 0.0},
    );
    final fpAtual = _formasPagamento.firstWhere(
      (f) => f['id'] == _formaPagamentoSelecionadaId,
      orElse: () => const {'taxaPercentual': 0.0},
    );
    final comissaoPct = (canalAtual['comissaoPercentual'] as num?)?.toDouble() ?? 0.0;
    final taxaFixaCanal = (canalAtual['taxaFixaPorVenda'] as num?)?.toDouble() ?? 0.0;
    final taxaPagPct = (fpAtual['taxaPercentual'] as num?)?.toDouble() ?? 0.0;
    final impostoPct = (_configGeral?['taxaImpostoPercentual'] as num?)?.toDouble() ?? 0.0;
    final totalDeducoes = (comissaoPct + taxaPagPct + impostoPct) / 100.0;
    final hasChannelFees = totalDeducoes > 0.0001 || taxaFixaCanal > 0.0001;

    final liquidoComDesconto = hasChannelFees && totalDeducoes < 1.0
        ? (precoComDesconto * (1.0 - totalDeducoes)) - taxaFixaCanal
        : (precoBaseSemDesconto - descontoReais);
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
                onTap: () => _updateState(() => _descontoSimuladoPct = pct),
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
                  _updateState(() => _canalVendaSelecionadoId = canal['id']?.toString());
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
