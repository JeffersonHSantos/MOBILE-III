import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../widgets/app_ui.dart';
import '../../team/screens/team_workspace_screen.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _isExporting = false;
  bool _isImporting = false;
  bool _isMigratingLegacy = false;
  bool _hasLegacyWebData = false;
  String? _ultimoArquivoSalvo;
  String? _ultimoArquivoImportado;
  String? _ultimoResumoImportacao;

  @override
  void initState() {
    super.initState();
    _checkLegacyWebData();
  }

  Future<void> _checkLegacyWebData() async {
    final hasLegacy = await DbHelper.hasLegacyUnscopedWebData();
    if (mounted) {
      setState(() => _hasLegacyWebData = hasLegacy);
    }
  }

  Future<void> _migrarDadosLegados() async {
    setState(() => _isMigratingLegacy = true);
    try {
      final resumo = await DbHelper.importLegacyUnscopedWebData();
      if (CloudSyncService.isCloudEnabledForUser) {
        await CloudSyncService.syncNow(forcePushLocal: true);
      }
      if (!mounted) return;
      final total = resumo.values.fold<int>(0, (s, v) => s + v);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Migração concluída! $total registros importados para a sua conta.'),
          backgroundColor: AppColors.success,
        ),
      );
      setState(() => _hasLegacyWebData = false);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao migrar dados antigos: $e'), backgroundColor: AppColors.dangerDark),
        );
      }
    } finally {
      if (mounted) setState(() => _isMigratingLegacy = false);
    }
  }

  Future<void> _exportarArquivoJson() async {
    setState(() => _isExporting = true);
    try {
      final jsonStr = await DbHelper.exportarBancoJson();
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final stamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
      final fileName = 'backup_3d_erp_$stamp.json';

      await FilePicker.saveFile(
        dialogTitle: 'Salvar Backup JSON',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );

      if (mounted) {
        setState(() {
          _isExporting = false;
          _ultimoArquivoSalvo = fileName;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup "$fileName" exportado com sucesso!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao exportar backup: $e'), backgroundColor: AppColors.dangerDark),
        );
      }
    }
  }

  Future<void> _importarArquivoJson() async {
    setState(() => _isImporting = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );

      if (files.isEmpty) {
        if (mounted) setState(() => _isImporting = false);
        return;
      }

      final file = files.first;
      final bytes = await file.xFile.readAsBytes();
      final content = utf8.decode(bytes);
      final resumo = await DbHelper.importarBancoJson(content);
      final qtdOrc = resumo['vendas'] ?? 0;
      final qtdCaixa = resumo['movimentacoes_caixa'] ?? 0;
      final qtdFil = resumo['filamentos'] ?? 0;
      final qtdImp = resumo['impressoras'] ?? 0;
      final resumoTexto =
          '$qtdOrc orçamento(s) • $qtdCaixa caixa/payback • $qtdFil filamento(s) • $qtdImp impressora(s)';

      if (mounted) {
        setState(() {
          _isImporting = false;
          _ultimoArquivoImportado = file.name;
          _ultimoResumoImportacao = resumoTexto;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup "${file.name}" restaurado! $resumoTexto'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isImporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao importar arquivo JSON: $e'), backgroundColor: AppColors.dangerDark),
        );
      }
    }
  }

  Widget _buildCloudSyncCard(BuildContext context) {
    return ValueListenableBuilder<CloudSyncStatus>(
      valueListenable: CloudSyncService.status,
      builder: (context, syncStatus, _) {
        final isFirebaseAccount = CloudSyncService.isCloudEnabledForUser;
        final isSyncing = syncStatus == CloudSyncStatus.syncing;
        final lastAt = CloudSyncService.lastSyncedAt.value;
        final message = CloudSyncService.statusMessage.value;
        final activeWs = CloudSyncService.activeWorkspace.value;

        final (badgeLabel, badgeColor, icon) = switch (syncStatus) {
          CloudSyncStatus.synced => ('Sincronizado', AppColors.success, Icons.cloud_done_rounded),
          CloudSyncStatus.syncing => ('Sincronizando...', AppColors.cyan, Icons.cloud_sync_rounded),
          CloudSyncStatus.firestoreNotEnabled => (
              'Ativar Firestore',
              AppColors.warningDark,
              Icons.cloud_off_rounded,
            ),
          CloudSyncStatus.error => ('Modo Offline', AppColors.warningDark, Icons.cloud_off_rounded),
          CloudSyncStatus.localOnly => ('Conta Local', AppColors.primary, Icons.devices_rounded),
        };

        return Card(
          key: const Key('card_cloud_sync_status'),
          margin: const EdgeInsets.only(bottom: 18),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: context.appTint(badgeColor),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(icon, color: badgeColor, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Nuvem Firebase por Conta (Firestore)',
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            isFirebaseAccount
                                ? (activeWs != null
                                    ? 'Estúdio ativo: ${activeWs.name} (${activeWs.memberUids.length} membro${activeWs.memberUids.length == 1 ? '' : 's'}) • sincronização em tempo real.'
                                    : 'Seus dados ficam isolados na sua conta e sincronizam entre dispositivos.')
                                : 'Entre com uma conta cadastrada (E-mail, Google, Apple ou GitHub) para sincronizar na nuvem.',
                            style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppStatusBadge(label: badgeLabel, color: badgeColor, compact: true),
                  ],
                ),
                if (message != null && message.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    message,
                    style: TextStyle(fontSize: 12.5, color: context.appTextSecondary, height: 1.4),
                  ),
                ],
                if (lastAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Última sincronização: ${DateFormat('dd/MM/yyyy HH:mm:ss').format(lastAt)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.success,
                    ),
                  ),
                ],
                if (isFirebaseAccount) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        key: const Key('btn_cloud_sync_now'),
                        onPressed: isSyncing
                            ? null
                            : () async {
                                final ok = await CloudSyncService.syncNow();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Sincronização com o Firebase concluída!'
                                          : (CloudSyncService.statusMessage.value ??
                                              'Não foi possível sincronizar agora.'),
                                    ),
                                    backgroundColor: ok ? AppColors.success : AppColors.warningDark,
                                  ),
                                );
                              },
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: Text(isSyncing ? 'Sincronizando...' : 'Sincronizar Agora'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const Key('btn_cloud_force_push'),
                        onPressed: isSyncing
                            ? null
                            : () async {
                                final ok = await CloudSyncService.syncNow(forcePushLocal: true);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Snapshot local enviado para o Firebase com sucesso!'
                                          : (CloudSyncService.statusMessage.value ??
                                              'Não foi possível enviar os dados agora.'),
                                    ),
                                    backgroundColor: ok ? AppColors.success : AppColors.warningDark,
                                  ),
                                );
                              },
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: const Text('Enviar Local → Nuvem'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const TeamWorkspaceScreen()),
                          );
                        },
                        icon: const Icon(Icons.groups_rounded, size: 18),
                        label: const Text('Equipe & Convites'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final infoBg = context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.14);
    final infoBorder = context.appTintBorder(AppColors.primary);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup & Restauração (.JSON)'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. NUVEM FIREBASE POR CONTA
                _buildCloudSyncCard(context),

                if (_hasLegacyWebData)
                  Card(
                    margin: const EdgeInsets.only(bottom: 18),
                    color: context.appTint(AppColors.warningDark, lightAlpha: 0.08, darkAlpha: 0.16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: context.appTintBorder(AppColors.warningDark)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Dados antigos encontrados neste navegador',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Encontramos cadastros salvos antes da separação por conta. Você pode trazê-los para a sua conta atual com 1 clique.',
                            style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                          ),
                          const SizedBox(height: 10),
                          ElevatedButton.icon(
                            onPressed: _isMigratingLegacy ? null : _migrarDadosLegados,
                            icon: const Icon(Icons.move_to_inbox_rounded, size: 18),
                            label: Text(
                              _isMigratingLegacy
                                  ? 'Migrando dados...'
                                  : 'Importar Dados Antigos para Minha Conta',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.warningDark,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // 2. INFO BACKUP JSON OFFLINE
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: infoBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: infoBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.shield_outlined, color: AppColors.cyanBright, size: 32),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Backup Completo em Arquivo .JSON',
                              style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Salve um arquivo .json com todo seu estoque, impressoras, clientes, produtos, orçamentos (pendentes, aprovados, recusados e cancelados), produção, caixa/payback, avarias e dados da empresa. Por segurança, login e senha nunca são salvos no backup.',
                              style: TextStyle(color: context.appTextSecondary, fontSize: 12.5, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Card Exportar
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.download_rounded, color: AppColors.cyanBright),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '1. Exportar Backup (.JSON)',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Gera e baixa um arquivo .json contendo todos os dados da conta atual para guardar em segurança.',
                          style: TextStyle(color: context.appTextSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _isExporting ? null : _exportarArquivoJson,
                          icon: const Icon(Icons.save_alt_rounded),
                          label: Text(_isExporting ? 'Salvando arquivo...' : 'Salvar Arquivo de Backup (.JSON)'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                        if (_ultimoArquivoSalvo != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Último backup exportado: $_ultimoArquivoSalvo',
                            style: const TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Card Importar
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.upload_file_rounded, color: AppColors.purple),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '2. Importar / Restaurar Backup (.JSON)',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Selecione um arquivo .json de backup salvo anteriormente para restaurar seus dados (se conectado ao Firebase, envia automaticamente para sua nuvem).',
                          style: TextStyle(color: context.appTextSecondary, fontSize: 13),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: _isImporting ? null : _importarArquivoJson,
                          icon: const Icon(Icons.folder_open_rounded),
                          label: Text(_isImporting ? 'Importando arquivo...' : 'Selecionar Arquivo .JSON para Importar'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                        if (_ultimoArquivoImportado != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Último arquivo importado: $_ultimoArquivoImportado',
                            style: const TextStyle(color: AppColors.success, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          if (_ultimoResumoImportacao != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Restaurado: $_ultimoResumoImportacao (login preservado)',
                              style: TextStyle(color: context.appTextSecondary, fontSize: 12),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
