part of 'pricing_calculator_screen.dart';

extension _PricingFormSections on _PricingCalculatorScreenState {
  Widget _buildFormContent(
    BuildContext context, {
    required PricingCalculationResult calc,
    required bool isCompact,
    required String? selectedImpId,
    required String? selectedCanalId,
    required String? selectedFormaId,
    required double totalGramasFilamentos,
  }) {    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. IMPORTAÇÃO 3D & PROJETO (Estilo ZoomCalc3D)
        PricingSectionCard(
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
              PricingResponsivePair(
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
                  onChanged: (_) => _updateState(() {}),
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
                      _updateState(() => _nomeItemController.text = _fichaTecnica!.printProfileName!.trim());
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
                            PricingTechBadge(
                              icon: Icons.height_rounded,
                              label: 'Altura: ${_fichaTecnica!.alturaFormatadaCm}',
                              highlight: true,
                            ),
                          if (_fichaTecnica!.nozzleDiameterMm != null)
                            PricingTechBadge(
                              icon: Icons.radio_button_checked_rounded,
                              label: 'Bico ${_fichaTecnica!.nozzleDiameterMm}mm',
                            ),
                          if (_fichaTecnica!.layerHeightMm != null)
                            PricingTechBadge(
                              icon: Icons.layers_outlined,
                              label: 'Camada ${_fichaTecnica!.layerHeightMm}mm'
                                  '${_fichaTecnica!.totalLayers != null ? " (${_fichaTecnica!.totalLayers}x)" : ""}',
                            ),
                          if (_fichaTecnica!.infillDensity != null)
                            PricingTechBadge(
                              icon: Icons.grid_4x4_rounded,
                              label: 'Infill ${_fichaTecnica!.infillDensity}'
                                  '${_fichaTecnica!.infillPattern != null ? " ${_fichaTecnica!.infillPattern}" : ""}',
                            ),
                          if (_fichaTecnica!.wallLoops != null)
                            PricingTechBadge(
                              icon: Icons.border_outer_rounded,
                              label: '${_fichaTecnica!.wallLoops} paredes',
                            ),
                          if (_fichaTecnica!.hasSupport)
                            PricingTechBadge(
                              icon: Icons.account_tree_outlined,
                              label: 'Suporte${_fichaTecnica!.supportType != null ? ": ${_fichaTecnica!.supportType}" : ""}',
                              warning: true,
                            ),
                          if (_fichaTecnica!.hasBrim)
                            const PricingTechBadge(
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
        PricingSectionCard(
          icon: Icons.print_rounded,
          title: '2. Máquina & Canal de Venda',
          subtitle: 'Consumo energético, depreciação e taxas do canal',
          child: Column(
            children: [
              PricingResponsivePair(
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
                          _updateState(() => _impressoraSelecionadaId = val);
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
                  onChanged: (_) => _updateState(() {}),
                ),
              ),
              const SizedBox(height: 12),
              PricingResponsivePair(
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
                    _updateState(() => _canalVendaSelecionadoId = val);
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
                    _updateState(() => _formaPagamentoSelecionadaId = val);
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
            _updateState(() => _thumbnailBytes = bytes);
            _salvarRascunho();
          },
          compact: isCompact,
        ),
        const SizedBox(height: 14),

        // 3. FILAMENTOS & AMS MULTICOR
        PricingSectionCard(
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
                        : (Theme.of(context).inputDecorationTheme.fillColor ?? const Color(0xFFEAE0D0));
                    final slotCardBorder = faltaSlot != null
                        ? const Color(0xFFEF4444)
                        : Theme.of(context).dividerColor;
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
                                  _updateState(() => _filamentosSlots.removeAt(index));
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
                                _updateState(() => _trocasFilamentoController.text = '0');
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
                        onChanged: (_) => _updateState(() {}),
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
                        onChanged: (_) => _updateState(() {}),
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
                  onChanged: (_) => _updateState(() {}),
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
                        onChanged: (_) => _updateState(() {}),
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
                        onChanged: (_) => _updateState(() {}),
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
                        onChanged: (_) => _updateState(() {}),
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
        PricingSectionCard(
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
                    color: Theme.of(context).inputDecorationTheme.fillColor ?? const Color(0xFFEAE0D0),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).dividerColor),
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
                          _updateState(() {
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
                          _updateState(() {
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
                          _updateState(() => _insumosAdicionados.removeAt(idx));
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
              PricingResponsivePair(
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
                  onChanged: (_) => _updateState(() {}),
                ),
                second: PricingPercentSliderField(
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
                    _updateState(() {
                      _margemLucro = val;
                      _margemLucroController.text = _formatPercentForInput(val);
                    });
                    _salvarRascunho();
                  },
                  onChangedFromText: (val) {
                    _updateState(() => _margemLucro = val);
                    _salvarRascunho();
                  },
                ),
              ),
              const SizedBox(height: 10),
              PricingResponsivePair(
                isCompact: isCompact,
                first: PricingPercentSliderField(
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
                    _updateState(() {
                      _taxaFalha = val;
                      _taxaFalhaController.text = _formatPercentForInput(val);
                    });
                    _salvarRascunho();
                  },
                  onChangedFromText: (val) {
                    _updateState(() => _taxaFalha = val);
                    _salvarRascunho();
                  },
                ),
                second: PricingPercentSliderField(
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
                    _updateState(() {
                      _margemLucroInsumos = val;
                      _margemLucroInsumosController.text = _formatPercentForInput(val);
                    });
                    _salvarRascunho();
                  },
                  onChangedFromText: (val) {
                    _updateState(() => _margemLucroInsumos = val);
                    _salvarRascunho();
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
