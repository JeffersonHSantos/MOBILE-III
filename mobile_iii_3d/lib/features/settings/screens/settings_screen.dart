import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../database/db_helper.dart';
import '../../../services/company_settings_service.dart';
import '../../../services/theme_service.dart';
import '../../../utils/number_parser.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _kwhCtrl = TextEditingController();
  final _maoDeObraCtrl = TextEditingController();
  final _falhaCtrl = TextEditingController();
  final _margemCtrl = TextEditingController();
  final _impostoCtrl = TextEditingController();
  final _lucroMinimoCtrl = TextEditingController();
  final _empresaNomeCtrl = TextEditingController();

  Uint8List? _empresaLogoBytes;
  Map<String, SocialNetworkEntry> _socials = CompanySettingsService.defaultSocials();
  final Map<String, TextEditingController> _socialCtrls = {};
  List<Map<String, dynamic>> _canais = [];
  List<Map<String, dynamic>> _formas = [];
  String _configId = 'config_default';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _kwhCtrl.dispose();
    _maoDeObraCtrl.dispose();
    _falhaCtrl.dispose();
    _margemCtrl.dispose();
    _impostoCtrl.dispose();
    _lucroMinimoCtrl.dispose();
    _empresaNomeCtrl.dispose();
    for (final ctrl in _socialCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() => _isLoading = true);
    final configs = await DbHelper.getAll('configuracoes_gerais');
    final canais = await DbHelper.getAll('canais_venda');
    final formas = await DbHelper.getAll('formas_pagamento');
    final company = await CompanySettingsService.load();

    _empresaNomeCtrl.text = company.empresaNome;
    _empresaLogoBytes = company.logoBytes;
    _socials = Map<String, SocialNetworkEntry>.from(company.socials);
    for (final entry in _socials.entries) {
      _socialCtrls.putIfAbsent(entry.key, () => TextEditingController());
      _socialCtrls[entry.key]!.text = entry.value.handle;
    }

    if (configs.isNotEmpty) {
      final c = configs.first;
      _configId = c['id'] ?? 'config_default';
      _kwhCtrl.text = ((c['valorKwh'] as num?)?.toDouble() ?? 0.95).toStringAsFixed(2);
      _maoDeObraCtrl.text = ((c['valorHoraMaoDeObra'] as num?)?.toDouble() ?? 25.0).toStringAsFixed(2);
      _falhaCtrl.text = ((c['taxaFalhaPadraoPercentual'] as num?)?.toDouble() ?? 10.0).toStringAsFixed(1);
      _margemCtrl.text = ((c['margemLucroPadraoPercentual'] as num?)?.toDouble() ?? 100.0).toStringAsFixed(1);
      _impostoCtrl.text = ((c['taxaImpostoPercentual'] as num?)?.toDouble() ?? 6.0).toStringAsFixed(1);
      _lucroMinimoCtrl.text = ((c['lucroMinimoProjeto'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    }

    if (mounted) {
      setState(() {
        _canais = canais;
        _formas = formas;
        _isLoading = false;
      });
    }
  }

  Future<void> _selecionarLogoEmpresa() async {
    final files = await FilePicker.pickFiles(
      type: FileType.image,
    );
    if (files.isEmpty) return;
    final bytes = await files.first.xFile.readAsBytes();
    if (bytes.isEmpty) return;

    await CompanySettingsService.save(
      empresaNome: _empresaNomeCtrl.text,
      logoBytes: bytes,
    );
    if (mounted) {
      setState(() => _empresaLogoBytes = bytes);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Logo da empresa salva para cabeçalho e marca d\'água do PDF!'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    }
  }

  Future<void> _removerLogoEmpresa() async {
    await CompanySettingsService.save(
      empresaNome: _empresaNomeCtrl.text,
      clearLogo: true,
    );
    if (mounted) {
      setState(() => _empresaLogoBytes = null);
    }
  }

  Future<void> _salvarIdentidadeEmpresa() async {
    final updatedSocials = <String, SocialNetworkEntry>{};
    for (final entry in _socials.entries) {
      updatedSocials[entry.key] = entry.value.copyWith(
        handle: _socialCtrls[entry.key]?.text.trim() ?? entry.value.handle,
      );
    }
    _socials = updatedSocials;

    await CompanySettingsService.save(
      empresaNome: _empresaNomeCtrl.text,
      logoBytes: _empresaLogoBytes,
      socials: _socials,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Identidade e redes sociais salvas para os orçamentos em .PDF!'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    }
  }

  IconData _iconForSocial(String key) {
    switch (key) {
      case 'instagram':
        return Icons.camera_alt_outlined;
      case 'whatsapp':
        return Icons.chat_rounded;
      case 'facebook':
        return Icons.facebook_rounded;
      case 'discord':
        return Icons.headset_mic_rounded;
      case 'tiktok':
        return Icons.music_note_rounded;
      case 'website':
        return Icons.language_rounded;
      default:
        return Icons.link_rounded;
    }
  }

  Color _colorForSocial(String key) {
    switch (key) {
      case 'instagram':
        return const Color(0xFFE1306C);
      case 'whatsapp':
        return const Color(0xFF16A34A);
      case 'facebook':
        return const Color(0xFF1877F2);
      case 'discord':
        return const Color(0xFF5865F2);
      case 'tiktok':
        return const Color(0xFF111827);
      case 'website':
        return const Color(0xFF4F46E5);
      default:
        return const Color(0xFF4F46E5);
    }
  }

  Future<void> _salvarConfigGeral() async {
    await DbHelper.update(
      'configuracoes_gerais',
      {
        'valorKwh': NumberParser.parseDouble(_kwhCtrl.text, 0.95),
        'valorHoraMaoDeObra': NumberParser.parseDouble(_maoDeObraCtrl.text, 25.0),
        'taxaFalhaPadraoPercentual': NumberParser.parseDouble(_falhaCtrl.text, 10.0),
        'margemLucroPadraoPercentual': NumberParser.parseDouble(_margemCtrl.text, 100.0),
        'taxaImpostoPercentual': NumberParser.parseDouble(_impostoCtrl.text, 6.0),
        'lucroMinimoProjeto': NumberParser.parseDouble(_lucroMinimoCtrl.text, 0.0),
      },
      _configId,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configurações gerais salvas e aplicadas na precificação!'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    }
  }

  Future<void> _adicionarCanalVenda() async {
    final nomeCtrl = TextEditingController();
    final comissaoCtrl = TextEditingController(text: '14.0');
    final fixaCtrl = TextEditingController(text: '4.0');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Novo Canal de Venda / Marketplace'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(controller: nomeCtrl, decoration: const InputDecoration(labelText: 'Nome (ex: TikTok Shop, Elo7)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextFormField(controller: comissaoCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Comissão (%)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextFormField(controller: fixaCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Taxa Fixa por Venda (R\$)', border: OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () async {
              if (nomeCtrl.text.trim().isEmpty) return;
              await DbHelper.insert('canais_venda', {
                'nome': nomeCtrl.text.trim(),
                'comissaoPercentual': double.tryParse(comissaoCtrl.text.replaceAll(',', '.')) ?? 0.0,
                'taxaFixaPorVenda': double.tryParse(fixaCtrl.text.replaceAll(',', '.')) ?? 0.0,
                'taxaAntecipacaoPercentual': 0.0,
              });
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _carregar();
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  Future<void> _adicionarFormaPagamento() async {
    final nomeCtrl = TextEditingController();
    final taxaCtrl = TextEditingController(text: '4.5');
    final diasCtrl = TextEditingController(text: '30');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nova Forma de Pagamento'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(controller: nomeCtrl, decoration: const InputDecoration(labelText: 'Nome (ex: Crédito 3x)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextFormField(controller: taxaCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Taxa da Maquininha (%)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextFormField(controller: diasCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dias para cair', border: OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () async {
              if (nomeCtrl.text.trim().isEmpty) return;
              await DbHelper.insert('formas_pagamento', {
                'nome': nomeCtrl.text.trim(),
                'taxaPercentual': double.tryParse(taxaCtrl.text.replaceAll(',', '.')) ?? 0.0,
                'diasParaCair': int.tryParse(diasCtrl.text) ?? 0,
              });
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _carregar();
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  Future<void> _restaurarDeFabrica() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red),
            SizedBox(width: 8),
            Expanded(child: Text('Restaurar de Fábrica?')),
          ],
        ),
        content: const Text(
          'Esta ação vai apagar TODOS os filamentos, insumos, impressoras, clientes, produtos, orçamentos, produção, movimentações de caixa e avarias, além de restaurar as taxas padrão.\n\nEssa operação não pode ser desfeita.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_forever_rounded, size: 18),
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

    await DbHelper.limparTodosDados();
    PricingDraftState.reset();
    await CompanySettingsService.save(
      empresaNome: 'Minha Impressão 3D',
      clearLogo: true,
      clearSocials: true,
    );
    await _carregar();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aplicativo restaurado de fábrica! Todas as tabelas foram limpas.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações & Taxas'),
        backgroundColor: const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Aparência & Identidade da Empresa (.PDF)', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeService.themeMode,
                    builder: (context, mode, _) {
                      final isDark = mode == ThemeMode.dark;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: SwitchListTile(
                          secondary: Icon(
                            isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                            color: const Color(0xFF4F46E5),
                          ),
                          title: const Text('Modo Escuro Futurista', style: TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(isDark ? 'Tema escuro ativo' : 'Tema claro ativo'),
                          value: isDark,
                          onChanged: (v) => ThemeService.setDark(v),
                        ),
                      );
                    },
                  ),
                  Card(
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _empresaNomeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Nome da Empresa no .PDF',
                              hintText: 'Ex: Studio 3D Inovação',
                              prefixIcon: Icon(Icons.business_rounded),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFCBD5E1)),
                                  color: const Color(0xFFF8FAFC),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: _empresaLogoBytes != null
                                    ? Image.memory(_empresaLogoBytes!, fit: BoxFit.cover)
                                    : const Icon(Icons.image_outlined, color: Color(0xFF94A3B8)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    ElevatedButton.icon(
                                      onPressed: _selecionarLogoEmpresa,
                                      icon: const Icon(Icons.upload_file_rounded, size: 18),
                                      label: const Text('Logo / Marca d\'Água'),
                                    ),
                                    if (_empresaLogoBytes != null)
                                      TextButton.icon(
                                        onPressed: _removerLogoEmpresa,
                                        icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                                        label: const Text('Remover', style: TextStyle(color: Colors.red)),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Divider(),
                          const SizedBox(height: 8),
                          const Row(
                            children: [
                              Icon(Icons.share_rounded, size: 18, color: Color(0xFF4F46E5)),
                              SizedBox(width: 6),
                              Text(
                                'Redes Sociais no Rodapé da Cotação (.PDF)',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Selecione as redes que deseja exibir com ícones no rodapé do PDF:',
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _socials.values.map((s) {
                              final color = _colorForSocial(s.key);
                              return FilterChip(
                                selected: s.enabled,
                                avatar: Icon(
                                  _iconForSocial(s.key),
                                  size: 16,
                                  color: s.enabled ? Colors.white : color,
                                ),
                                label: Text(
                                  s.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: s.enabled ? Colors.white : null,
                                  ),
                                ),
                                selectedColor: color,
                                checkmarkColor: Colors.white,
                                onSelected: (selected) {
                                  setState(() {
                                    _socials[s.key] = s.copyWith(enabled: selected);
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          ..._socials.values.where((s) => s.enabled).map((s) {
                            final ctrl = _socialCtrls.putIfAbsent(
                              s.key,
                              () => TextEditingController(text: s.handle),
                            );
                            return Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: TextFormField(
                                controller: ctrl,
                                decoration: InputDecoration(
                                  labelText: s.label,
                                  hintText: s.placeholder,
                                  prefixIcon: Icon(
                                    _iconForSocial(s.key),
                                    color: _colorForSocial(s.key),
                                    size: 18,
                                  ),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            );
                          }),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: _salvarIdentidadeEmpresa,
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('Salvar Empresa & Redes Sociais'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Text('Parâmetros Globais de Precificação', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _kwhCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Valor kWh (R\$)', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _maoDeObraCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Mão de Obra / Hora (R\$)', border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _falhaCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Taxa de Falha (%)', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _margemCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Margem Padrão (%)', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _impostoCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Imposto MEI/SN (%)', border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _lucroMinimoCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Lucro Mínimo por Projeto (R\$)',
                      hintText: 'Ex: 15.00 (0 = sem piso mínimo)',
                      prefixIcon: Icon(Icons.savings_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    onPressed: _salvarConfigGeral,
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('Salvar Parâmetros Gerais'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                  const Divider(height: 36),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Canais de Venda / Marketplaces', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      TextButton.icon(onPressed: _adicionarCanalVenda, icon: const Icon(Icons.add), label: const Text('Adicionar')),
                    ],
                  ),
                  ..._canais.map((c) => ListTile(
                        leading: const Icon(Icons.storefront_rounded, color: Color(0xFF4F46E5)),
                        title: Text(c['nome'] ?? ''),
                        subtitle: Text('Comissão: ${c['comissaoPercentual']}% | Taxa fixa: R\$ ${c['taxaFixaPorVenda']}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: () async {
                            await DbHelper.delete('canais_venda', c['id']);
                            _carregar();
                          },
                        ),
                      )),
                  const Divider(height: 30),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Formas de Pagamento', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      TextButton.icon(onPressed: _adicionarFormaPagamento, icon: const Icon(Icons.add), label: const Text('Adicionar')),
                    ],
                  ),
                  ..._formas.map((f) => ListTile(
                        leading: const Icon(Icons.payments_outlined, color: Color(0xFF059669)),
                        title: Text(f['nome'] ?? ''),
                        subtitle: Text('Taxa: ${f['taxaPercentual']}% | Cai em ${f['diasParaCair']} dia(s)'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: () async {
                            await DbHelper.delete('formas_pagamento', f['id']);
                            _carregar();
                          },
                        ),
                      )),
                  const Divider(height: 36),

                  const Text(
                    'Manutenção & Restauração',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.red),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    color: const Color(0xFFFEF2F2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFFFECACA)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Limpar todos os dados do aplicativo (Restaurar de Fábrica)',
                            style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF991B1B)),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Remove todos os cadastros de estoque, impressoras, clientes, produtos, orçamentos, produção, financeiro e avarias.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF7F1D1D)),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: _restaurarDeFabrica,
                            icon: const Icon(Icons.restore_rounded),
                            label: const Text('Restaurar de Fábrica'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
