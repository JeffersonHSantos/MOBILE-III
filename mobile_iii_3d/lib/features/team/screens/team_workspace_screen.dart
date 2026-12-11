import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../services/cloud_sync_service.dart';
import '../../../widgets/app_ui.dart';

class TeamWorkspaceScreen extends StatefulWidget {
  const TeamWorkspaceScreen({super.key});

  @override
  State<TeamWorkspaceScreen> createState() => _TeamWorkspaceScreenState();
}

class _TeamWorkspaceScreenState extends State<TeamWorkspaceScreen> {
  final _inviteCodeCtrl = TextEditingController();
  String _selectedRole = 'editor';
  bool _isGeneratingInvite = false;
  bool _isAcceptingInvite = false;
  bool _isBusyMemberAction = false;
  WorkspaceInvite? _latestInvite;

  @override
  void initState() {
    super.initState();
    final pending = CloudSyncService.pendingInviteCode;
    if (pending != null && pending.trim().isNotEmpty) {
      _inviteCodeCtrl.text = pending.trim();
    }
  }

  @override
  void dispose() {
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  void _showMessage(String text, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? AppColors.dangerDark : AppColors.success,
      ),
    );
  }

  Future<void> _abrirDialogRenomear(WorkspaceInfo ws) async {
    final ctrl = TextEditingController(text: ws.name);
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.edit_rounded, color: AppColors.primary),
              SizedBox(width: 8),
              Expanded(child: Text('Nome do Estúdio')),
            ],
          ),
          content: TextFormField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Nome exibido para a equipe',
              hintText: 'Ex: Estúdio 3D Família',
              prefixIcon: Icon(Icons.storefront_rounded),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDlgState(() => saving = true);
                      final err = await CloudSyncService.renameWorkspace(ctrl.text);
                      if (!ctx.mounted) return;
                      if (err != null) {
                        setDlgState(() => saving = false);
                        _showMessage(err, isError: true);
                        return;
                      }
                      Navigator.pop(ctx);
                      _showMessage('Nome do estúdio atualizado!');
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: Text(saving ? 'Salvando...' : 'Salvar'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _gerarConvite() async {
    setState(() => _isGeneratingInvite = true);
    final (invite, error) = await CloudSyncService.generateInviteCode(role: _selectedRole);
    if (!mounted) return;
    setState(() {
      _isGeneratingInvite = false;
      if (invite != null) _latestInvite = invite;
    });
    if (error != null) {
      _showMessage(error, isError: true);
    } else if (invite != null) {
      _showMessage('Código ${invite.code} gerado! Válido por 24 horas.');
    }
  }

  Future<void> _copiarTexto(String text, String feedback) async {
    await Clipboard.setData(ClipboardData(text: text));
    _showMessage(feedback);
  }

  Future<void> _enviarWhatsApp(WorkspaceInvite invite) async {
    final msg = CloudSyncService.buildWhatsAppInviteMessage(invite);
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      await _copiarTexto(msg, 'Convite copiado! Cole no WhatsApp para enviar.');
    }
  }

  Future<void> _aceitarConvite() async {
    final raw = _inviteCodeCtrl.text.trim();
    if (raw.isEmpty) {
      _showMessage('Digite o código de convite (ex.: 3D-K9M4P2).', isError: true);
      return;
    }

    setState(() => _isAcceptingInvite = true);
    final err = await CloudSyncService.acceptInviteCode(raw);
    if (!mounted) return;
    setState(() => _isAcceptingInvite = false);

    if (err != null) {
      _showMessage(err, isError: true);
    } else {
      _inviteCodeCtrl.clear();
      _latestInvite = null;
      CloudSyncService.pendingInviteCode = null;
      final wsName = CloudSyncService.activeWorkspace.value?.name ?? 'Estúdio Compartilhado';
      _showMessage('Conectado ao estúdio "$wsName"! Dados sincronizados.');
    }
  }

  Future<void> _removerMembro(WorkspaceMember member) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Remover acesso de ${member.nome}?',
      message:
          '${member.nome} (${member.email}) deixará de visualizar e sincronizar os dados deste estúdio e voltará automaticamente ao estúdio pessoal.',
      confirmLabel: 'Remover acesso',
    );
    if (!ok) return;

    setState(() => _isBusyMemberAction = true);
    final err = await CloudSyncService.removeMember(member.uid);
    if (!mounted) return;
    setState(() => _isBusyMemberAction = false);

    if (err != null) {
      _showMessage(err, isError: true);
    } else {
      _showMessage('${member.nome} foi removido(a) do estúdio.');
    }
  }

  Future<void> _sairDoEstudio(WorkspaceInfo ws) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Sair de "${ws.name}"?',
      message:
          'Você voltará para o seu estúdio pessoal. Os dados compartilhados continuarão intactos para o dono do estúdio.',
      confirmLabel: 'Sair do estúdio',
    );
    if (!ok) return;

    setState(() => _isBusyMemberAction = true);
    final err = await CloudSyncService.leaveCurrentWorkspace();
    if (!mounted) return;
    setState(() => _isBusyMemberAction = false);

    if (err != null) {
      _showMessage(err, isError: true);
    } else {
      _showMessage('Você voltou para o seu estúdio pessoal.');
    }
  }

  Color _roleColor(String role) {
    switch (role) {
      case 'owner':
        return AppColors.purple;
      case 'viewer':
        return AppColors.warningDark;
      default:
        return AppColors.cyan;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Equipe & Estúdio Compartilhado'),
      ),
      body: ValueListenableBuilder<WorkspaceInfo?>(
        valueListenable: CloudSyncService.activeWorkspace,
        builder: (context, ws, _) {
          return ValueListenableBuilder<CloudSyncStatus>(
            valueListenable: CloudSyncService.status,
            builder: (context, syncStatus, _) {
              final isCloud = CloudSyncService.isCloudEnabledForUser;
              final activeUid = CloudSyncService.activeUid;
              final isOwner = isCloud && ws != null && ws.isOwner(activeUid);
              final userRole = isCloud && ws != null ? ws.roleFor(activeUid) : 'owner';
              final userRoleLabel = switch (userRole) {
                'owner' => 'Dono',
                'viewer' => 'Visualizador',
                _ => 'Editor',
              };
              final isSyncing = syncStatus == CloudSyncStatus.syncing;
              final lastAt = CloudSyncService.lastSyncedAt.value;

              final (badgeLabel, badgeColor, badgeIcon) = switch (syncStatus) {
                CloudSyncStatus.synced => ('Sincronizado', AppColors.success, Icons.cloud_done_rounded),
                CloudSyncStatus.syncing => ('Sincronizando...', AppColors.cyan, Icons.cloud_sync_rounded),
                CloudSyncStatus.firestoreNotEnabled => (
                    'Verificar Regras',
                    AppColors.warningDark,
                    Icons.cloud_off_rounded,
                  ),
                CloudSyncStatus.error => ('Modo Offline', AppColors.warningDark, Icons.cloud_off_rounded),
                CloudSyncStatus.localOnly => ('Conta Local', AppColors.primary, Icons.devices_rounded),
              };

              final members = ws?.members ?? const <WorkspaceMember>[];

              return SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. ESTÚDIO ATIVO
                        Card(
                          key: const Key('card_studio_ativo'),
                          margin: const EdgeInsets.only(bottom: 18),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(11),
                                      decoration: BoxDecoration(
                                        gradient: AppColors.accentGradient,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: const Icon(
                                        Icons.hub_rounded,
                                        color: Colors.white,
                                        size: 24,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  ws?.name ?? 'Estúdio Local',
                                                  style: const TextStyle(
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              if (isOwner)
                                                IconButton(
                                                  key: const Key('btn_renomear_estudio'),
                                                  tooltip: 'Renomear estúdio',
                                                  icon: Icon(
                                                    Icons.edit_outlined,
                                                    size: 19,
                                                    color: context.appPrimary,
                                                  ),
                                                  onPressed: () => _abrirDialogRenomear(ws),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 6,
                                            children: [
                                              AppStatusBadge(
                                                label: userRoleLabel,
                                                color: _roleColor(userRole),
                                                icon: userRole == 'owner'
                                                    ? Icons.workspace_premium_rounded
                                                    : Icons.person_rounded,
                                                compact: true,
                                              ),
                                              AppStatusBadge(
                                                label:
                                                    '${members.isEmpty ? 1 : members.length} ${members.length == 1 || members.isEmpty ? 'membro' : 'membros'}',
                                                color: AppColors.primary,
                                                icon: Icons.groups_rounded,
                                                compact: true,
                                              ),
                                              AppStatusBadge(
                                                label: badgeLabel,
                                                color: badgeColor,
                                                icon: badgeIcon,
                                                compact: true,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (!isCloud) ...[
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: context.appTint(AppColors.warningDark, lightAlpha: 0.08, darkAlpha: 0.16),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: context.appTintBorder(AppColors.warningDark)),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.info_outline_rounded, color: AppColors.warningDark, size: 19),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Você está em uma conta local/offline. Entre com E-mail/Senha, Google ou GitHub para sincronizar na nuvem e compartilhar seu estúdio em tempo real.',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: context.appTextPrimary,
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (isCloud && userRole == 'viewer') ...[
                                  const SizedBox(height: 14),
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: context.appTint(AppColors.cyan, lightAlpha: 0.08, darkAlpha: 0.16),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: context.appTintBorder(AppColors.cyan)),
                                    ),
                                    child: Text(
                                      'Seu acesso neste estúdio é de Visualizador (somente leitura). Você acompanha estoque, orçamentos, produção e caixa sem alterar os dados.',
                                      style: TextStyle(fontSize: 12.5, color: context.appTextPrimary, height: 1.4),
                                    ),
                                  ),
                                ],
                                if (lastAt != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'Última sincronização em tempo real: ${DateFormat('dd/MM/yyyy HH:mm:ss').format(lastAt)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.success,
                                    ),
                                  ),
                                ],
                                if (isCloud) ...[
                                  const SizedBox(height: 14),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: OutlinedButton.icon(
                                      onPressed: isSyncing
                                          ? null
                                          : () async {
                                              final ok = await CloudSyncService.syncNow();
                                              _showMessage(
                                                ok
                                                    ? 'Estúdio sincronizado com o Firebase!'
                                                    : (CloudSyncService.statusMessage.value ??
                                                        'Não foi possível sincronizar agora.'),
                                                isError: !ok,
                                              );
                                            },
                                      icon: const Icon(Icons.sync_rounded, size: 18),
                                      label: Text(isSyncing ? 'Sincronizando...' : 'Sincronizar Agora'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        // 2. MEMBROS CONECTADOS
                        const AppSectionHeader(
                          icon: Icons.groups_rounded,
                          iconColor: AppColors.primary,
                          title: 'Membros Conectados',
                          subtitle: 'Cada pessoa usa o próprio login e compartilha os mesmos dados do estúdio',
                        ),
                        const SizedBox(height: 10),
                        Card(
                          margin: const EdgeInsets.only(bottom: 18),
                          child: Column(
                            children: [
                              if (members.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    'Nenhum membro conectado ainda.',
                                    style: TextStyle(color: context.appTextSecondary),
                                  ),
                                )
                              else
                                for (int i = 0; i < members.length; i++) ...[
                                  if (i > 0) Divider(height: 1, color: context.appBorder),
                                  ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: context.appTint(_roleColor(members[i].role)),
                                      child: Text(
                                        members[i].nome.trim().isNotEmpty
                                            ? members[i].nome.trim()[0].toUpperCase()
                                            : 'M',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: _roleColor(members[i].role),
                                        ),
                                      ),
                                    ),
                                    title: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            members[i].nome +
                                                ((isCloud && members[i].uid == activeUid) ? ' (Você)' : ''),
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        AppStatusBadge(
                                          label: members[i].roleLabel,
                                          color: _roleColor(members[i].role),
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                    subtitle: Text(
                                      members[i].email.isNotEmpty ? members[i].email : 'Conta local',
                                      style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                                    ),
                                    trailing: (isOwner && members[i].uid != activeUid)
                                        ? IconButton(
                                            tooltip: 'Remover membro',
                                            icon: const Icon(Icons.person_remove_outlined, color: AppColors.danger),
                                            onPressed: _isBusyMemberAction
                                                ? null
                                                : () => _removerMembro(members[i]),
                                          )
                                        : null,
                                  ),
                                ],
                              if (isCloud && !isOwner && ws != null) ...[
                                Divider(height: 1, color: context.appBorder),
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: OutlinedButton.icon(
                                    key: const Key('btn_sair_estudio'),
                                    onPressed: _isBusyMemberAction ? null : () => _sairDoEstudio(ws),
                                    icon: const Icon(Icons.logout_rounded, color: AppColors.danger, size: 18),
                                    label: const Text(
                                      'Sair deste Estúdio (voltar ao meu pessoal)',
                                      style: TextStyle(color: AppColors.danger),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: AppColors.danger),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        // 3. CONVIDAR PESSOA (DONO DO ESTÚDIO OU PREVIEW EM MODO LOCAL)
                        if (isOwner || !isCloud) ...[
                          const AppSectionHeader(
                            icon: Icons.person_add_alt_1_rounded,
                            iconColor: AppColors.cyan,
                            title: 'Convidar para o seu Estúdio',
                            subtitle: 'Gere um código de uso único (24h) para enviar por WhatsApp ou copiar',
                          ),
                          const SizedBox(height: 10),
                          Card(
                            margin: const EdgeInsets.only(bottom: 18),
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Text(
                                    'Permissão do convidado',
                                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                  const SizedBox(height: 8),
                                  SegmentedButton<String>(
                                    segments: const [
                                      ButtonSegment<String>(
                                        value: 'editor',
                                        icon: Icon(Icons.edit_rounded, size: 16),
                                        label: Text('Editor'),
                                      ),
                                      ButtonSegment<String>(
                                        value: 'viewer',
                                        icon: Icon(Icons.visibility_rounded, size: 16),
                                        label: Text('Visualizador'),
                                      ),
                                    ],
                                    selected: {_selectedRole},
                                    onSelectionChanged: (sel) {
                                      setState(() => _selectedRole = sel.first);
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _selectedRole == 'editor'
                                        ? 'Editor: pode cadastrar/editar estoque, orçamentos, fila de produção, catálogo e caixa.'
                                        : 'Visualizador: acompanha tudo em tempo real, sem permissão de alterar ou excluir dados.',
                                    style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                                  ),
                                  const SizedBox(height: 14),
                                  ElevatedButton.icon(
                                    key: const Key('btn_gerar_convite'),
                                    onPressed: (!isCloud || _isGeneratingInvite) ? null : _gerarConvite,
                                    icon: _isGeneratingInvite
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                          )
                                        : const Icon(Icons.vpn_key_rounded, size: 18),
                                    label: Text(
                                      _isGeneratingInvite
                                          ? 'Gerando código...'
                                          : 'Gerar Código de Convite (24h)',
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 13),
                                    ),
                                  ),
                                  if (_latestInvite != null) ...[
                                    const SizedBox(height: 16),
                                    Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: context.appTint(AppColors.cyan, lightAlpha: 0.08, darkAlpha: 0.16),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: context.appTintBorder(AppColors.cyan)),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            'CÓDIGO GERADO (USO ÚNICO • 24H)',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.8,
                                              color: context.appTextSecondary,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          SelectableText(
                                            _latestInvite!.code,
                                            style: tabularStyle(
                                              const TextStyle(
                                                fontSize: 28,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 2.2,
                                              ),
                                              color: context.isDark ? AppColors.cyanBright : AppColors.primary,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Expira em ${DateFormat('dd/MM às HH:mm').format(_latestInvite!.expiresAt)} • Perfil: ${_latestInvite!.role == 'viewer' ? 'Visualizador' : 'Editor'}',
                                            style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                            textAlign: TextAlign.center,
                                          ),
                                          const SizedBox(height: 14),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            alignment: WrapAlignment.center,
                                            children: [
                                              OutlinedButton.icon(
                                                onPressed: () => _copiarTexto(
                                                  _latestInvite!.code,
                                                  'Código ${_latestInvite!.code} copiado!',
                                                ),
                                                icon: const Icon(Icons.copy_rounded, size: 17),
                                                label: const Text('Copiar Código'),
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: () => _copiarTexto(
                                                  CloudSyncService.buildInviteLink(_latestInvite!.code),
                                                  'Link de convite copiado!',
                                                ),
                                                icon: const Icon(Icons.link_rounded, size: 17),
                                                label: const Text('Copiar Link'),
                                              ),
                                              ElevatedButton.icon(
                                                onPressed: () => _enviarWhatsApp(_latestInvite!),
                                                icon: const Icon(Icons.chat_rounded, size: 17),
                                                label: const Text('Enviar no WhatsApp'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(0xFF16A34A),
                                                  foregroundColor: Colors.white,
                                                ),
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
                        ],

                        // 4. ENTRAR EM UM ESTÚDIO COM CÓDIGO
                        const AppSectionHeader(
                          icon: Icons.login_rounded,
                          iconColor: AppColors.purple,
                          title: 'Entrar em um Estúdio com Código',
                          subtitle: 'Recebeu um convite? Conecte sua conta ao estúdio compartilhado',
                        ),
                        const SizedBox(height: 10),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  key: const Key('input_codigo_convite'),
                                  controller: _inviteCodeCtrl,
                                  textCapitalization: TextCapitalization.characters,
                                  decoration: const InputDecoration(
                                    labelText: 'Código de Convite',
                                    hintText: 'Ex: 3D-K9M4P2',
                                    prefixIcon: Icon(Icons.confirmation_number_outlined),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  key: const Key('btn_aceitar_convite'),
                                  onPressed: _isAcceptingInvite ? null : _aceitarConvite,
                                  icon: _isAcceptingInvite
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                        )
                                      : const Icon(Icons.group_add_rounded, size: 18),
                                  label: Text(_isAcceptingInvite ? 'Conectando...' : 'Entrar no Estúdio'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.purple,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 13),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Seu estúdio pessoal continua salvo na nuvem com segurança — você pode sair do estúdio compartilhado e voltar ao seu quando quiser.',
                                  style: TextStyle(fontSize: 12, color: context.appTextSecondary, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
