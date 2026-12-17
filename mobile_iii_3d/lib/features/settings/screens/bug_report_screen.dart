import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/project_photo_picker.dart';

class BugReportScreen extends StatefulWidget {
  const BugReportScreen({super.key});

  static const List<String> modulosDisponiveis = [
    'Precificação',
    'Catálogo de Produtos',
    'Orçamentos',
    'Fila de Produção',
    'Estoque / Filamentos',
    'Financeiro / Caixa',
    'Avarias',
    'Clientes',
    'Configurações / Backup',
    'Login / Nuvem',
    'Outro',
  ];

  static String currentPlatformLabel() {
    if (kIsWeb) return 'Web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }

  /// Gera um relatório limpo em Markdown pronto para colar nos próximos testes e correções.
  static String buildMarkdownReport(List<Map<String, dynamic>> reports) {
    if (reports.isEmpty) {
      return '# Relatório de Bugs — Bru e Jeff 3D\n\nNenhum bug registrado.';
    }
    final df = DateFormat('dd/MM/yyyy HH:mm');
    final buf = StringBuffer()
      ..writeln('# Relatório de Bugs — Bru e Jeff 3D')
      ..writeln('Total de relatos: ${reports.length}')
      ..writeln();

    for (int i = 0; i < reports.length; i++) {
      final r = reports[i];
      final titulo = (r['titulo'] ?? 'Sem título').toString().trim();
      final modulo = (r['modulo'] ?? 'Outro').toString().trim();
      final grav = (r['gravidade'] ?? 'MEDIO').toString().trim().toUpperCase();
      final status = (r['status'] ?? 'ABERTO').toString().trim().toUpperCase();
      final desc = (r['descricao'] ?? '').toString().trim();
      final passos = (r['passos'] ?? '').toString().trim();
      final plat = (r['plataforma'] ?? '').toString().trim();
      final dt = DateTime.tryParse((r['dataCriacao'] ?? '').toString());
      final dtStr = dt != null ? df.format(dt) : '';
      final temFoto = (r['fotoBase64'] ?? '').toString().trim().isNotEmpty;

      buf.writeln('## ${i + 1}. [$grav] $titulo');
      buf.writeln(
        '- **Módulo:** $modulo | **Status:** $status'
        '${plat.isNotEmpty ? ' | **Plataforma:** $plat' : ''}'
        '${dtStr.isNotEmpty ? ' | **Data:** $dtStr' : ''}'
        '${temFoto ? ' | **Print anexado:** Sim' : ''}',
      );
      if (desc.isNotEmpty) {
        buf.writeln('- **Descrição:** $desc');
      }
      if (passos.isNotEmpty) {
        buf.writeln('- **Passos para reproduzir:** $passos');
      }
      buf.writeln();
    }
    return buf.toString().trimRight();
  }

  @override
  State<BugReportScreen> createState() => _BugReportScreenState();
}

class _BugReportScreenState extends State<BugReportScreen> {
  final _dateFormat = DateFormat('dd/MM/yyyy HH:mm');
  List<Map<String, dynamic>> _reports = [];
  String _filtroStatus = 'TODOS'; // TODOS | ABERTO | EM_TESTE | RESOLVIDO
  bool _isLoading = true;
  bool _suppressSyncReload = false;

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregar();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted && !_suppressSyncReload) _carregar();
  }

  void _notifyOtherScreens() {
    _suppressSyncReload = true;
    try {
      CloudSyncService.dataVersion.value++;
    } finally {
      _suppressSyncReload = false;
    }
  }

  Future<void> _carregar() async {
    setState(() => _isLoading = true);
    try {
      final rows = List<Map<String, dynamic>>.from(await DbHelper.getAll('bug_reports'));
      rows.sort((a, b) {
        final da = DateTime.tryParse((a['dataCriacao'] ?? '').toString()) ?? DateTime(2000);
        final db = DateTime.tryParse((b['dataCriacao'] ?? '').toString()) ?? DateTime(2000);
        return db.compareTo(da);
      });
      if (!mounted) return;
      setState(() {
        _reports = rows;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Color _colorForSeverity(String raw) {
    switch (raw.toUpperCase()) {
      case 'CRITICO':
        return AppColors.dangerDark;
      case 'ALTO':
        return AppColors.danger;
      case 'MEDIO':
        return AppColors.warningDark;
      default:
        return AppColors.info;
    }
  }

  String _labelForSeverity(String raw) {
    switch (raw.toUpperCase()) {
      case 'CRITICO':
        return 'Crítico';
      case 'ALTO':
        return 'Alto';
      case 'MEDIO':
        return 'Médio';
      default:
        return 'Baixo';
    }
  }

  Color _colorForStatus(String raw) {
    switch (raw.toUpperCase()) {
      case 'RESOLVIDO':
        return AppColors.success;
      case 'EM_TESTE':
        return AppColors.info;
      default:
        return AppColors.warningDark;
    }
  }

  String _labelForStatus(String raw) {
    switch (raw.toUpperCase()) {
      case 'RESOLVIDO':
        return 'Resolvido';
      case 'EM_TESTE':
        return 'Em Teste';
      default:
        return 'Aberto';
    }
  }

  Future<void> _abrirModalNovoBug([Map<String, dynamic>? existente]) async {
    final isEdicao = existente != null;
    final tituloCtrl = TextEditingController(text: (existente?['titulo'] ?? '').toString());
    final descCtrl = TextEditingController(text: (existente?['descricao'] ?? '').toString());
    final passosCtrl = TextEditingController(text: (existente?['passos'] ?? '').toString());
    String modulo = (existente?['modulo'] ?? BugReportScreen.modulosDisponiveis.first).toString();
    if (!BugReportScreen.modulosDisponiveis.contains(modulo)) {
      modulo = BugReportScreen.modulosDisponiveis.first;
    }
    String gravidade = (existente?['gravidade'] ?? 'MEDIO').toString().toUpperCase();
    if (!const ['CRITICO', 'ALTO', 'MEDIO', 'BAIXO'].contains(gravidade)) {
      gravidade = 'MEDIO';
    }
    Uint8List? fotoBytes = ImagePasteService.decodeBase64Safe(existente?['fotoBase64']);
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final tituloVazio = tituloCtrl.text.trim().isEmpty;
          return AlertDialog(
            key: const Key('dialog_relatar_bug'),
            title: Row(
              children: [
                const Icon(Icons.bug_report_rounded, color: AppColors.danger),
                const SizedBox(width: 8),
                Expanded(child: Text(isEdicao ? 'Editar Relato de Bug' : 'Relatar Bug')),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Anote qualquer erro ou comportamento estranho enquanto usa o app. Esses relatos servem de base para os próximos testes e correções.',
                      style: TextStyle(fontSize: 12, color: dlgCtx.appTextSecondary),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('input_bug_titulo'),
                      controller: tituloCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Resumo do problema *',
                        hintText: 'Ex: Desconto de filamento não atualizou ao salvar',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            key: const Key('dropdown_bug_modulo'),
                            value: modulo,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Tela / Módulo',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: BugReportScreen.modulosDisponiveis
                                .map(
                                  (m) => DropdownMenuItem<String>(
                                    value: m,
                                    child: Text(m, overflow: TextOverflow.ellipsis),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setDlgState(() => modulo = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            key: const Key('dropdown_bug_gravidade'),
                            value: gravidade,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Gravidade',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: 'CRITICO', child: Text('Crítico')),
                              DropdownMenuItem(value: 'ALTO', child: Text('Alto')),
                              DropdownMenuItem(value: 'MEDIO', child: Text('Médio')),
                              DropdownMenuItem(value: 'BAIXO', child: Text('Baixo')),
                            ],
                            onChanged: (v) {
                              if (v != null) setDlgState(() => gravidade = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('input_bug_descricao'),
                      controller: descCtrl,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'O que aconteceu? (Detalhes)',
                        hintText: 'Explique o que você esperava e o que o app fez...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('input_bug_passos'),
                      controller: passosCtrl,
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Passos para reproduzir (Opcional)',
                        hintText: '1. Abri Precificação  2. Coloquei 50 un  3. Cliquei em Salvar',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ProjectPhotoPickerCard(
                      imageBytes: fotoBytes,
                      title: 'Print / Foto do erro (Opcional)',
                      subtitle: 'Cole com Ctrl+V ou escolha um print da galeria',
                      onChanged: (bytes) => setDlgState(() => fotoBytes = bytes),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton.icon(
                key: const Key('btn_salvar_relato_bug'),
                onPressed: (tituloVazio || isSaving)
                    ? null
                    : () async {
                        setDlgState(() => isSaving = true);
                        try {
                          final encodedFoto = ImagePasteService.encodeBase64IfValid(fotoBytes);
                          final payload = <String, dynamic>{
                            'titulo': tituloCtrl.text.trim(),
                            'modulo': modulo,
                            'gravidade': gravidade,
                            'descricao': descCtrl.text.trim(),
                            'passos': passosCtrl.text.trim(),
                            'status': isEdicao ? (existente['status'] ?? 'ABERTO') : 'ABERTO',
                            'fotoBase64': encodedFoto,
                            'plataforma': isEdicao
                                ? (existente['plataforma'] ?? BugReportScreen.currentPlatformLabel())
                                : BugReportScreen.currentPlatformLabel(),
                            'dataCriacao': isEdicao
                                ? (existente['dataCriacao'] ?? DateTime.now().toIso8601String())
                                : DateTime.now().toIso8601String(),
                          };
                          if (isEdicao) {
                            await DbHelper.update('bug_reports', payload, existente['id'].toString());
                          } else {
                            await DbHelper.insert('bug_reports', payload);
                          }
                          _notifyOtherScreens();
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _carregar();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isEdicao
                                      ? 'Relato atualizado!'
                                      : 'Bug registrado! Use "Copiar Abertos" para compartilhar nos próximos testes.',
                                ),
                                backgroundColor: AppColors.success,
                              ),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setDlgState(() => isSaving = false);
                        }
                      },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: Text(isEdicao ? 'Salvar Alterações' : 'Registrar Bug'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.dangerDark,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _alterarStatus(Map<String, dynamic> report, String novoStatus) async {
    final up = Map<String, dynamic>.from(report)..['status'] = novoStatus;
    await DbHelper.update('bug_reports', up, report['id'].toString());
    _notifyOtherScreens();
    await _carregar();
  }

  Future<void> _excluir(Map<String, dynamic> report) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Relato?',
      message: 'Deseja remover o relato "${report['titulo'] ?? ''}"?',
    );
    if (!ok) return;
    await DbHelper.delete('bug_reports', report['id'].toString());
    _notifyOtherScreens();
    await _carregar();
  }

  Future<void> _copiarRelatorio(List<Map<String, dynamic>> lista, String label) async {
    if (lista.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhum relato disponível para copiar.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }
    final md = BugReportScreen.buildMarkdownReport(lista);
    await Clipboard.setData(ClipboardData(text: md));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$label (${lista.length} relato(s)) copiado em Markdown!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _exportarJson() async {
    if (_reports.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhum relato salvo para exportar.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }
    final cleanList = _reports.map((r) {
      final copy = Map<String, dynamic>.from(r);
      copy.remove('fotoBase64');
      return copy;
    }).toList();
    final jsonStr = const JsonEncoder.withIndent('  ').convert({
      'exportadoEm': DateTime.now().toIso8601String(),
      'total': cleanList.length,
      'relatos': cleanList,
    });
    await Clipboard.setData(ClipboardData(text: jsonStr));
    try {
      final stamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
      await FilePicker.saveFile(
        dialogTitle: 'Exportar Relatos de Bugs (.JSON)',
        fileName: 'relatos_bugs_3d_$stamp.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: Uint8List.fromList(utf8.encode(jsonStr)),
      );
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Relatos exportados em JSON e copiados (${_reports.length} item(ns))!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final abertos = _reports.where((r) => (r['status'] ?? 'ABERTO') == 'ABERTO').toList();
    final emTeste = _reports.where((r) => r['status'] == 'EM_TESTE').toList();
    final resolvidos = _reports.where((r) => r['status'] == 'RESOLVIDO').toList();

    final filtrados = _filtroStatus == 'TODOS'
        ? _reports
        : _reports.where((r) => (r['status'] ?? 'ABERTO') == _filtroStatus).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Relatar Bugs & Testes'),
        actions: [
          IconButton(
            key: const Key('btn_copiar_bugs_abertos'),
            tooltip: 'Copiar bugs abertos (Markdown)',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: () => _copiarRelatorio(
              abertos.isNotEmpty ? abertos : _reports,
              abertos.isNotEmpty ? 'Relatório de bugs abertos' : 'Relatório de bugs',
            ),
          ),
          IconButton(
            key: const Key('btn_exportar_bugs_json'),
            tooltip: 'Exportar relatos (.JSON)',
            icon: const Icon(Icons.download_rounded),
            onPressed: _exportarJson,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('btn_novo_relato_bug'),
        onPressed: () => _abrirModalNovoBug(),
        backgroundColor: AppColors.dangerDark,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.bug_report_rounded),
        label: const Text('Relatar Bug'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: context.appCardBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: context.appBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: context.appTint(AppColors.danger),
                                  child: const Icon(Icons.pest_control_rounded, color: AppColors.danger),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Diário de Bugs & Próximos Testes',
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                      ),
                                      Text(
                                        'Registre problemas encontrados durante o uso e copie tudo em 1 clique.',
                                        style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                AppStatusBadge(
                                  label: '${abertos.length} aberto(s)',
                                  color: AppColors.warningDark,
                                  compact: true,
                                ),
                                AppStatusBadge(
                                  label: '${emTeste.length} em teste',
                                  color: AppColors.info,
                                  compact: true,
                                ),
                                AppStatusBadge(
                                  label: '${resolvidos.length} resolvido(s)',
                                  color: AppColors.success,
                                  compact: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        height: 40,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final f in const [
                              ('TODOS', 'Todos'),
                              ('ABERTO', 'Abertos'),
                              ('EM_TESTE', 'Em Teste'),
                              ('RESOLVIDO', 'Resolvidos'),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  key: Key('chip_bug_filtro_${f.$1}'),
                                  label: Text(f.$2),
                                  selected: _filtroStatus == f.$1,
                                  selectedColor: AppColors.primary,
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _filtroStatus == f.$1 ? Colors.white : context.appTextPrimary,
                                  ),
                                  onSelected: (_) => setState(() => _filtroStatus = f.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filtrados.isEmpty
                          ? const AppEmptyState(
                              icon: Icons.verified_outlined,
                              title: 'Nenhum bug nesta categoria.',
                              subtitle:
                                  'Toque em "Relatar Bug" sempre que encontrar algo inesperado para guiarmos os próximos testes.',
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                              itemCount: filtrados.length,
                              itemBuilder: (context, idx) {
                                final r = filtrados[idx];
                                final id = r['id'].toString();
                                final grav = (r['gravidade'] ?? 'MEDIO').toString();
                                final status = (r['status'] ?? 'ABERTO').toString();
                                final dt = DateTime.tryParse((r['dataCriacao'] ?? '').toString());
                                final thumb = ImagePasteService.decodeBase64Safe(r['fotoBase64']);
                                final sevColor = _colorForSeverity(grav);
                                final stColor = _colorForStatus(status);

                                return Card(
                                  key: Key('card_bug_$id'),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            if (thumb != null) ...[
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(8),
                                                child: Image.memory(
                                                  thumb,
                                                  width: 48,
                                                  height: 48,
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                            ],
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    (r['titulo'] ?? 'Sem título').toString(),
                                                    style: const TextStyle(
                                                      fontWeight: FontWeight.w800,
                                                      fontSize: 14.5,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 4,
                                                    children: [
                                                      AppStatusBadge(
                                                        label: _labelForSeverity(grav),
                                                        color: sevColor,
                                                        compact: true,
                                                      ),
                                                      AppStatusBadge(
                                                        label: (r['modulo'] ?? 'Outro').toString(),
                                                        color: AppColors.primary,
                                                        compact: true,
                                                      ),
                                                      AppStatusBadge(
                                                        label: _labelForStatus(status),
                                                        color: stColor,
                                                        compact: true,
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Editar relato',
                                              icon: Icon(Icons.edit_outlined, size: 19, color: context.appPrimary),
                                              onPressed: () => _abrirModalNovoBug(r),
                                            ),
                                            IconButton(
                                              tooltip: 'Excluir relato',
                                              icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                                              onPressed: () => _excluir(r),
                                            ),
                                          ],
                                        ),
                                        if ((r['descricao'] ?? '').toString().trim().isNotEmpty) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            r['descricao'].toString().trim(),
                                            style: const TextStyle(fontSize: 13),
                                          ),
                                        ],
                                        if ((r['passos'] ?? '').toString().trim().isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            'Passos: ${r['passos'].toString().trim()}',
                                            style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                                          ),
                                        ],
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${r['plataforma'] ?? ''}${dt != null ? ' • ${_dateFormat.format(dt)}' : ''}',
                                                style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                                              ),
                                            ),
                                            TextButton.icon(
                                              onPressed: () => _copiarRelatorio([r], 'Relato'),
                                              icon: const Icon(Icons.copy_rounded, size: 15),
                                              label: const Text('Copiar', style: TextStyle(fontSize: 12)),
                                            ),
                                            const SizedBox(width: 4),
                                            if (status != 'RESOLVIDO')
                                              FilledButton.tonalIcon(
                                                key: Key('btn_resolver_bug_$id'),
                                                onPressed: () => _alterarStatus(r, 'RESOLVIDO'),
                                                icon: const Icon(Icons.check_rounded, size: 15),
                                                label: const Text('Resolvido', style: TextStyle(fontSize: 12)),
                                              )
                                            else
                                              OutlinedButton.icon(
                                                onPressed: () => _alterarStatus(r, 'ABERTO'),
                                                icon: const Icon(Icons.replay_rounded, size: 15),
                                                label: const Text('Reabrir', style: TextStyle(fontSize: 12)),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
