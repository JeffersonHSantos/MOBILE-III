import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/company_settings_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/theme_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/project_photo_picker.dart';
import '../../backup/screens/backup_screen.dart';
import '../../manual/screens/manual_screen.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';
import '../../team/screens/team_workspace_screen.dart';
import 'bug_report_screen.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onOpenCalculator;

  const SettingsScreen({super.key, this.onOpenCalculator});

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
  final _validadeOrcamentoCtrl = TextEditingController(text: '15');
  final _empresaNomeCtrl = TextEditingController();
  final _pixChaveCtrl = TextEditingController();
  final _pixCidadeCtrl = TextEditingController();
  final _infinitePayCtrl = TextEditingController();

  Uint8List? _empresaLogoBytes;
  Map<String, SocialNetworkEntry> _socials = CompanySettingsService.defaultSocials();
  final Map<String, TextEditingController> _socialCtrls = {};
  List<Map<String, dynamic>> _canais = [];
  List<Map<String, dynamic>> _formas = [];
  int _bugsAbertosCount = 0;
  String _configId = 'config_default';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregar();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    _kwhCtrl.dispose();
    _maoDeObraCtrl.dispose();
    _falhaCtrl.dispose();
    _margemCtrl.dispose();
    _impostoCtrl.dispose();
    _lucroMinimoCtrl.dispose();
    _validadeOrcamentoCtrl.dispose();
    _empresaNomeCtrl.dispose();
    _pixChaveCtrl.dispose();
    _pixCidadeCtrl.dispose();
    _infinitePayCtrl.dispose();
    for (final ctrl in _socialCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _onCloudSync() {
    if (!mounted) return;
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (isCurrent) _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _isLoading = true);
    final configs = await DbHelper.getAll('configuracoes_gerais');
    final canais = await DbHelper.getAll('canais_venda');
    final formas = await DbHelper.getAll('formas_pagamento');
    final bugs = await DbHelper.getAll('bug_reports');
    final bugsAbertos = bugs.where((b) => (b['status'] ?? 'ABERTO') != 'RESOLVIDO').length;
    final company = await CompanySettingsService.load();

    _empresaNomeCtrl.text = company.empresaNome;
    _empresaLogoBytes = company.logoBytes;
    _pixChaveCtrl.text = company.pixChave;
    _pixCidadeCtrl.text = company.pixCidade;
    _infinitePayCtrl.text = company.infinitePayHandle;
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
      _validadeOrcamentoCtrl.text =
          (((c['validadeOrcamentoDias'] as num?)?.toInt() ?? 15).clamp(1, 365)).toString();
    }

    if (mounted) {
      setState(() {
        _canais = canais;
        _formas = formas;
        _bugsAbertosCount = bugsAbertos;
        _isLoading = false;
      });
    }
  }

  Future<void> _selecionarLogoEmpresa() async {
    final choice = await showPhotoSourceChooser(
      context,
      title: 'Logo da Empresa',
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

    final compressed = await ImagePasteService.compressForStorage(
      bytes,
      maxDimension: 360,
      quality: 0.85,
    );

    await CompanySettingsService.save(
      empresaNome: _empresaNomeCtrl.text,
      logoBytes: compressed,
    );
    if (mounted) {
      setState(() => _empresaLogoBytes = compressed);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Logo da empresa salva para cabeçalho e marca d\'água do PDF!'),
          backgroundColor: AppColors.success,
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
      pixChave: _pixChaveCtrl.text,
      pixCidade: _pixCidadeCtrl.text,
      infinitePayHandle: _infinitePayCtrl.text,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Identidade, Pix/InfinitePay e redes sociais salvos!'),
          backgroundColor: AppColors.success,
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
        return const Color(0xFF334155);
      case 'website':
        return AppColors.primary;
      default:
        return AppColors.primary;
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
        'validadeOrcamentoDias': (NumberParser.parseInt(_validadeOrcamentoCtrl.text, 15)).clamp(1, 365),
      },
      _configId,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configurações gerais salvas e aplicadas na precificação!'),
          backgroundColor: AppColors.success,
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
            TextFormField(
              controller: nomeCtrl,
              decoration: const InputDecoration(
                labelText: 'Nome (ex: TikTok Shop, Elo7)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: comissaoCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Comissão (%)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: fixaCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Taxa Fixa por Venda (R\$)',
                border: OutlineInputBorder(),
              ),
            ),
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
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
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
            TextFormField(
              controller: nomeCtrl,
              decoration: const InputDecoration(
                labelText: 'Nome (ex: Crédito 3x)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: taxaCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Taxa da Maquininha (%)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: diasCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Dias para cair',
                border: OutlineInputBorder(),
              ),
            ),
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
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }

  Future<void> _excluirCanalVenda(Map<String, dynamic> canal) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Canal de Venda?',
      message: 'Deseja remover "${canal['nome'] ?? 'este canal'}" da lista de canais/marketplaces?',
    );
    if (!ok) return;
    await DbHelper.delete('canais_venda', canal['id']);
    await _carregar();
  }

  Future<void> _excluirFormaPagamento(Map<String, dynamic> forma) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Forma de Pagamento?',
      message: 'Deseja remover "${forma['nome'] ?? 'esta forma'}" da lista de pagamentos?',
    );
    if (!ok) return;
    await DbHelper.delete('formas_pagamento', forma['id']);
    await _carregar();
  }

  Future<void> _restaurarDeFabrica() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.danger),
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
              backgroundColor: AppColors.dangerDark,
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
          backgroundColor: AppColors.dangerDark,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final dangerTitleColor = isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);
    final dangerBodyColor = isDark ? const Color(0xFFFECACA) : const Color(0xFF7F1D1D);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações & Taxas'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. CENTRAL DO SISTEMA: EQUIPE, BACKUP E MANUAL
                      const AppSectionHeader(
                        icon: Icons.apps_rounded,
                        iconColor: AppColors.cyan,
                        title: 'Sistema, Backup & Ajuda',
                        subtitle: 'Estúdio compartilhado, exportação segura em JSON e guia de precificação',
                      ),
                      const SizedBox(height: 12),
                      Card(
                        margin: const EdgeInsets.only(bottom: 20),
                        child: Column(
                          children: [
                            ListTile(
                              key: const Key('btn_config_equipe'),
                              leading: CircleAvatar(
                                backgroundColor: context.appTint(AppColors.success),
                                child: const Icon(Icons.groups_rounded, color: AppColors.success),
                              ),
                              title: const Text(
                                'Equipe & Estúdio Compartilhado',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                'Compartilhe estoque, orçamentos, produção e caixa por código ou link',
                                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const TeamWorkspaceScreen()),
                                );
                                await _carregar();
                              },
                            ),
                            Divider(height: 1, color: context.appBorder),
                            ListTile(
                              key: const Key('btn_config_backup'),
                              leading: CircleAvatar(
                                backgroundColor: context.appTint(AppColors.primary),
                                child: Icon(Icons.cloud_sync_rounded, color: context.appPrimary),
                              ),
                              title: const Text(
                                'Backup & Restauração (JSON)',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                'Exporte ou restaure todo o estoque, orçamentos e caixa (sem credenciais)',
                                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const BackupScreen()),
                                );
                                await _carregar();
                              },
                            ),
                            Divider(height: 1, color: context.appBorder),
                            ListTile(
                              key: const Key('btn_config_manual'),
                              leading: CircleAvatar(
                                backgroundColor: context.appTint(AppColors.cyan),
                                child: const Icon(Icons.menu_book_rounded, color: AppColors.cyan),
                              ),
                              title: const Text(
                                'Manual do Usuário',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                'Guia completo de precificação 3D, fórmulas, AMS e perguntas frequentes',
                                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (manualCtx) => ManualScreen(
                                      onBackToCalculator: () {
                                        Navigator.pop(manualCtx);
                                        widget.onOpenCalculator?.call();
                                      },
                                    ),
                                  ),
                                );
                              },
                            ),
                            Divider(height: 1, color: context.appBorder),
                            ListTile(
                              key: const Key('btn_config_relatar_bug'),
                              leading: CircleAvatar(
                                backgroundColor: context.appTint(AppColors.danger),
                                child: const Icon(Icons.bug_report_rounded, color: AppColors.danger),
                              ),
                              title: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Relatar Bugs & Diário de Testes',
                                      style: TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  if (_bugsAbertosCount > 0)
                                    AppStatusBadge(
                                      label: '$_bugsAbertosCount aberto(s)',
                                      color: AppColors.danger,
                                      compact: true,
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                'Anote erros encontrados durante o uso com print e exporte para os próximos testes',
                                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const BugReportScreen()),
                                );
                                await _carregar();
                              },
                            ),
                          ],
                        ),
                      ),

                      // 2. APARÊNCIA E IDENTIDADE DA EMPRESA
                      const Text(
                        'Aparência & Identidade da Empresa (.PDF)',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      ValueListenableBuilder<ThemeMode>(
                        valueListenable: ThemeService.themeMode,
                        builder: (context, mode, _) {
                          final isDarkMode = mode == ThemeMode.dark;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: SwitchListTile(
                              secondary: CircleAvatar(
                                backgroundColor: context.appTint(
                                  isDarkMode ? AppColors.cyanBright : AppColors.primary,
                                ),
                                child: Icon(
                                  isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                                  color: isDarkMode ? AppColors.cyanBright : AppColors.primary,
                                ),
                              ),
                              title: const Text(
                                'Modo Escuro',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                isDarkMode ? 'Tema escuro ativo' : 'Tema claro ativo',
                                style: TextStyle(color: context.appTextSecondary),
                              ),
                              value: isDarkMode,
                              onChanged: (v) => ThemeService.setDark(v),
                            ),
                          );
                        },
                      ),
                      Card(
                        margin: const EdgeInsets.only(bottom: 20),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                controller: _empresaNomeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Nome da Empresa no .PDF',
                                  hintText: 'Ex: Studio 3D Inovação',
                                  prefixIcon: Icon(Icons.business_rounded),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Container(
                                    width: 58,
                                    height: 58,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: context.appBorder),
                                      color: context.appSurfaceAlt,
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: _empresaLogoBytes != null
                                        ? Image.memory(_empresaLogoBytes!, fit: BoxFit.cover)
                                        : Icon(Icons.image_outlined, color: context.appTextSecondary),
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
                                            icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 18),
                                            label: const Text('Remover', style: TextStyle(color: AppColors.danger)),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              const Divider(),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(Icons.share_rounded, size: 18, color: context.appPrimary),
                                  const SizedBox(width: 6),
                                  const Expanded(
                                    child: Text(
                                      'Redes Sociais no Rodapé da Cotação (.PDF)',
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Selecione as redes que deseja exibir com ícones no rodapé do PDF:',
                                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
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
                                      isDense: true,
                                    ),
                                  ),
                                );
                              }),
                              const SizedBox(height: 16),
                              Divider(height: 1, color: context.appBorder),
                              const SizedBox(height: 14),
                              const Row(
                                children: [
                                  Icon(Icons.qr_code_2_rounded, size: 18, color: AppColors.success),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Recebimento Pix & InfinitePay (QR Code + Cartão)',
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Use a chave Pix da sua conta InfinitePay (taxa 0%) ou banco. O QR Code com valor exato aparece nos Orçamentos, Link Público e PDF.',
                                style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                              ),
                              const SizedBox(height: 10),
                              TextFormField(
                                key: const Key('input_empresa_pix_chave'),
                                controller: _pixChaveCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Chave Pix (CPF, CNPJ, E-mail, Telefone ou Aleatória)',
                                  hintText: 'Ex: contato@bruejeff3d.com.br ou chave da InfinitePay',
                                  prefixIcon: Icon(Icons.pix_rounded, color: AppColors.success),
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key('input_empresa_pix_cidade'),
                                      controller: _pixCidadeCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Cidade (Pix)',
                                        hintText: 'Ex: Caxias do Sul',
                                        prefixIcon: Icon(Icons.location_city_rounded, size: 18),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key('input_empresa_infinitepay'),
                                      controller: _infinitePayCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'InfiniteTag (Cartão)',
                                        hintText: r'Ex: $bruejeff3d',
                                        prefixIcon: Icon(Icons.credit_card_rounded, size: 18, color: AppColors.primary),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton.icon(
                                onPressed: _salvarIdentidadeEmpresa,
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('Salvar Empresa & Redes Sociais'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isDark ? AppColors.primaryLight : AppColors.navy,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // 3. PARÂMETROS GLOBAIS DE PRECIFICAÇÃO
                      const Text(
                        'Parâmetros Globais de Precificação',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        margin: const EdgeInsets.only(bottom: 20),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _kwhCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(labelText: 'Valor kWh (R\$)'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _maoDeObraCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(labelText: 'Mão de Obra / Hora (R\$)'),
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
                                      decoration: const InputDecoration(labelText: 'Taxa de Falha (%)'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _margemCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(labelText: 'Margem Padrão (%)'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _impostoCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(labelText: 'Imposto MEI/SN (%)'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _lucroMinimoCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Lucro Mínimo por Projeto (R\$)',
                                        hintText: 'Ex: 15.00 (0 = sem piso)',
                                        prefixIcon: Icon(Icons.savings_outlined),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key('input_validade_orcamento_dias'),
                                      controller: _validadeOrcamentoCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Validade Orçamentos (dias)',
                                        hintText: 'Ex: 7 ou 15',
                                        prefixIcon: Icon(Icons.event_available_outlined),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'Prazo rápido:',
                                    style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                  ),
                                  for (final d in const [3, 7, 15, 30])
                                    ChoiceChip(
                                      label: Text('$d dias', style: const TextStyle(fontSize: 11.5)),
                                      selected: _validadeOrcamentoCtrl.text.trim() == '$d',
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) {
                                        setState(() => _validadeOrcamentoCtrl.text = '$d');
                                      },
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Após vencer, orçamentos pendentes são encerrados automaticamente e o link pede para o cliente entrar em contato.',
                                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton.icon(
                                onPressed: _salvarConfigGeral,
                                icon: const Icon(Icons.save_rounded),
                                label: const Text('Salvar Parâmetros Gerais'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // 4. CANAIS DE VENDA / MARKETPLACES
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Canais de Venda / Marketplaces',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _adicionarCanalVenda,
                            icon: const Icon(Icons.add),
                            label: const Text('Adicionar'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Card(
                        margin: const EdgeInsets.only(bottom: 20),
                        child: Column(
                          children: _canais.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final c = entry.value;
                            return Column(
                              children: [
                                ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: context.appTint(AppColors.primary),
                                    child: Icon(Icons.storefront_rounded, color: context.appPrimary, size: 20),
                                  ),
                                  title: Text(
                                    c['nome'] ?? '',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    'Comissão: ${c['comissaoPercentual']}% | Taxa fixa: R\$ ${c['taxaFixaPorVenda']}',
                                    style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Excluir canal',
                                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                                    onPressed: () => _excluirCanalVenda(c),
                                  ),
                                ),
                                if (idx < _canais.length - 1) Divider(height: 1, color: context.appBorder),
                              ],
                            );
                          }).toList(),
                        ),
                      ),

                      // 5. FORMAS DE PAGAMENTO
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Formas de Pagamento',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _adicionarFormaPagamento,
                            icon: const Icon(Icons.add),
                            label: const Text('Adicionar'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Card(
                        margin: const EdgeInsets.only(bottom: 24),
                        child: Column(
                          children: _formas.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final f = entry.value;
                            return Column(
                              children: [
                                ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: context.appTint(AppColors.success),
                                    child: const Icon(Icons.payments_outlined, color: AppColors.successDark, size: 20),
                                  ),
                                  title: Text(
                                    f['nome'] ?? '',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    'Taxa: ${f['taxaPercentual']}% | Cai em ${f['diasParaCair']} dia(s)',
                                    style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'Excluir forma de pagamento',
                                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                                    onPressed: () => _excluirFormaPagamento(f),
                                  ),
                                ),
                                if (idx < _formas.length - 1) Divider(height: 1, color: context.appBorder),
                              ],
                            );
                          }).toList(),
                        ),
                      ),

                      // 6. MANUTENÇÃO & RESTAURAÇÃO
                      const Text(
                        'Manutenção & Restauração',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.danger),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        color: context.appTint(AppColors.danger, lightAlpha: 0.08, darkAlpha: 0.14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: context.appTintBorder(AppColors.danger, lightAlpha: 0.35, darkAlpha: 0.45),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Limpar todos os dados do aplicativo (Restaurar de Fábrica)',
                                style: TextStyle(fontWeight: FontWeight.w800, color: dangerTitleColor),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Remove todos os cadastros de estoque, impressoras, clientes, produtos, orçamentos, produção, financeiro e avarias.',
                                style: TextStyle(fontSize: 12.5, color: dangerBodyColor, height: 1.4),
                              ),
                              const SizedBox(height: 12),
                              ElevatedButton.icon(
                                onPressed: _restaurarDeFabrica,
                                icon: const Icon(Icons.restore_rounded),
                                label: const Text('Restaurar de Fábrica'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.dangerDark,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
