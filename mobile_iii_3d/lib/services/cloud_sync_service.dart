import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/db_helper.dart';
import 'auth_service.dart';
import 'company_settings_service.dart';

enum CloudSyncStatus {
  localOnly,
  syncing,
  synced,
  firestoreNotEnabled,
  error,
}

class WorkspaceMember {
  final String uid;
  final String nome;
  final String email;
  final String role; // 'owner', 'editor', 'viewer'

  const WorkspaceMember({
    required this.uid,
    required this.nome,
    required this.email,
    required this.role,
  });

  String get roleLabel {
    switch (role) {
      case 'owner':
        return 'Dono';
      case 'viewer':
        return 'Visualizador';
      default:
        return 'Editor';
    }
  }
}

class WorkspaceInfo {
  final String id;
  final String name;
  final String ownerUid;
  final List<String> memberUids;
  final List<WorkspaceMember> members;

  const WorkspaceInfo({
    required this.id,
    required this.name,
    required this.ownerUid,
    required this.memberUids,
    required this.members,
  });

  bool isOwner(String? uid) => uid != null && uid == ownerUid;

  String roleFor(String? uid) {
    if (uid == null) return 'viewer';
    if (uid == ownerUid) return 'owner';
    for (final m in members) {
      if (m.uid == uid) return m.role;
    }
    return 'editor';
  }

  bool canEdit(String? uid) => roleFor(uid) != 'viewer';
}

class WorkspaceInvite {
  final String code;
  final String workspaceId;
  final String workspaceName;
  final String role;
  final DateTime expiresAt;

  const WorkspaceInvite({
    required this.code,
    required this.workspaceId,
    required this.workspaceName,
    required this.role,
    required this.expiresAt,
  });
}

class ClientQuoteDecisionEvent {
  final String vendaId;
  final String codigoOrcamento;
  final String status; // APROVADO | RECUSADO
  final String feedback;
  final DateTime timestamp;

  const ClientQuoteDecisionEvent({
    required this.vendaId,
    required this.codigoOrcamento,
    required this.status,
    required this.feedback,
    required this.timestamp,
  });
}

/// Sincronização híbrida (offline-first) baseada em Estúdio Compartilhado (`workspaces/{workspaceId}`).
///
/// Estrutura na nuvem (protegida por `firestore.rules`):
/// - `users/{uid}` -> perfil individual + `activeWorkspaceId` + `personalWorkspaceId`
/// - `workspaces/{workspaceId}` -> metadados do estúdio (`name`, `ownerUid`, `memberUids`, `members`)
/// - `workspaces/{workspaceId}/{table}/{rowId}` -> documentos operacionais (filamentos, vendas, produtos, caixa...)
/// - `workspaces/{workspaceId}/meta/empresa_config` -> identidade visual do estúdio (logo, nome, redes)
/// - `invites/{code}` -> convite temporário (24h, uso único, não-listável)
class CloudSyncService {
  static final ValueNotifier<CloudSyncStatus> status = ValueNotifier(CloudSyncStatus.localOnly);
  static final ValueNotifier<DateTime?> lastSyncedAt = ValueNotifier(null);
  static final ValueNotifier<String?> statusMessage = ValueNotifier(null);
  static final ValueNotifier<WorkspaceInfo?> activeWorkspace = ValueNotifier(null);
  static final ValueNotifier<int> dataVersion = ValueNotifier(0);
  static final ValueNotifier<int> pendingOfflineOpsCount = ValueNotifier(0);
  static final ValueNotifier<ClientQuoteDecisionEvent?> lastClientQuoteEvent = ValueNotifier(null);

  static const String _offlineQueuePrefsKey = 'cloud_sync_offline_queue_v1';
  static final Map<String, Map<String, dynamic>> _offlineQueue = {};
  static bool _offlineQueueLoaded = false;
  static bool _isFlushingOfflineQueue = false;
  static Timer? _offlineRetryTimer;

  /// Código de convite capturado de um link `/convite?c=3D-XXXXXX` antes do login.
  static String? pendingInviteCode;

  static String? _activeUid;
  static String? _activeWorkspaceId;
  static Map<String, dynamic>? _activeUser;
  static bool _isSyncing = false;
  static String? _lastLocalChangeToken;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _workspaceSub;
  static final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>> _publicQuoteSubs = {};

  static String? get activeUid => _activeUid;
  static String? get activeWorkspaceId => _activeWorkspaceId;
  static bool get isCloudEnabledForUser => _activeUid != null && AuthService.isFirebaseReady;
  static bool get canEditCurrentWorkspace {
    final ws = activeWorkspace.value;
    if (ws == null || _activeUid == null) return true;
    return ws.canEdit(_activeUid);
  }

  /// Gera um código de convite legível e sem caracteres ambíguos (ex.: `3D-K9M4P2`).
  static String generateReadableInviteCode([Random? rng]) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = rng ?? Random.secure();
    final buf = StringBuffer('3D-');
    for (int i = 0; i < 6; i++) {
      buf.write(chars[random.nextInt(chars.length)]);
    }
    return buf.toString();
  }

  /// Normaliza um código digitado pelo usuário (aceita com ou sem prefixo `3D-` e minúsculas).
  static String normalizeInviteCode(String raw) {
    final cleaned = raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return '';
    if (cleaned.startsWith('3D-')) return cleaned;
    if (cleaned.length == 6 && RegExp(r'^[A-Z0-9]{6}$').hasMatch(cleaned)) {
      return '3D-$cleaned';
    }
    return cleaned;
  }

  static String buildInviteLink(String code) {
    final normalized = normalizeInviteCode(code);
    return 'https://mobile-iii-3d.web.app/convite?c=${Uri.encodeComponent(normalized)}';
  }

  static String buildWhatsAppInviteMessage(WorkspaceInvite invite) {
    final link = buildInviteLink(invite.code);
    final roleTxt = invite.role == 'viewer' ? 'Visualizador' : 'Editor';
    return '''*CONVITE — ESTÚDIO 3D COMPARTILHADO*
━━━━━━━━━━━━━━━━━━
Você foi convidado(a) para acessar o estúdio *${invite.workspaceName}* como *$roleTxt*!

*Código de convite:* `${invite.code}`
*Link direto:* $link

Como entrar:
1. Abra o app e crie sua conta (ou entre com Google/GitHub).
2. Vá em *Config. → Equipe & Estúdio Compartilhado*.
3. Digite o código *${invite.code}* e toque em *Entrar no Estúdio*.
_(Válido por 24 horas • uso único)_''';
  }

  static String computeLocalUserScope(Map<String, dynamic> user) {
    final provider = (user['provider'] ?? 'local').toString().toLowerCase();
    final idStr = (user['id'] ?? '').toString().trim();
    final emailStr = (user['email'] ?? '').toString().trim().toLowerCase();

    if (provider != 'local' && idStr.isNotEmpty) {
      return 'fb_$idStr';
    }
    final base = emailStr.isNotEmpty ? emailStr : idStr;
    return 'local_${base.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}';
  }

  /// Conecta o usuário logado ao seu espaço local e ao Estúdio (Workspace) no Firestore.
  static Future<void> attachUser(Map<String, dynamic> user) async {
    _activeUser = Map<String, dynamic>.from(user);
    final fbUser = AuthService.currentFirebaseUser;
    final provider = (user['provider'] ?? 'local').toString().toLowerCase();

    if (fbUser != null && provider != 'local') {
      _activeUid = fbUser.uid;
      final personalWsId = 'ws_${fbUser.uid}';
      _activeWorkspaceId = personalWsId;

      await DbHelper.setActiveUserScope(personalWsId);
      CompanySettingsService.setActiveUserScope(personalWsId);
      _bindWriteHooks();

      await _resolveAndSyncWorkspace(user: user);

      // Se o usuário chegou por um link de convite `/convite?c=...`, tenta aceitar automaticamente
      if (pendingInviteCode != null && pendingInviteCode!.trim().isNotEmpty) {
        final codeToAccept = pendingInviteCode!;
        pendingInviteCode = null;
        await acceptInviteCode(codeToAccept);
      }
    } else {
      _activeUid = null;
      _activeWorkspaceId = null;
      _unbindWriteHooks();
      await _workspaceSub?.cancel();
      _workspaceSub = null;

      final scope = computeLocalUserScope(user);
      await DbHelper.setActiveUserScope(scope);
      CompanySettingsService.setActiveUserScope(scope);

      activeWorkspace.value = WorkspaceInfo(
        id: scope,
        name: 'Estúdio Local (${user['nome'] ?? 'Offline'})',
        ownerUid: scope,
        memberUids: [scope],
        members: [
          WorkspaceMember(
            uid: scope,
            nome: (user['nome'] ?? 'Usuário').toString(),
            email: (user['email'] ?? '').toString(),
            role: 'owner',
          ),
        ],
      );
      status.value = CloudSyncStatus.localOnly;
      statusMessage.value = 'Conta local — dados isolados neste dispositivo.';
    }
  }

  /// Desconecta a conta ativa (chamado no logout).
  static Future<void> detachUser() async {
    _activeUid = null;
    _activeWorkspaceId = null;
    _activeUser = null;
    _lastLocalChangeToken = null;
    _unbindWriteHooks();
    await _workspaceSub?.cancel();
    _workspaceSub = null;
    await _cancelPublicQuoteListeners();
    activeWorkspace.value = null;
    lastClientQuoteEvent.value = null;
    CompanySettingsService.setActiveUserScope(null);
    await DbHelper.setActiveUserScope(null);
    status.value = CloudSyncStatus.localOnly;
    statusMessage.value = null;
    lastSyncedAt.value = null;
  }

  static void _bindWriteHooks() {
    DbHelper.onRowUpserted = (table, id, row) {
      unawaited(pushRow(table, id, row));
    };
    DbHelper.onRowDeleted = (table, id) {
      unawaited(deleteRow(table, id));
    };
    DbHelper.onFullSnapshotChanged = () {
      unawaited(syncNow(forcePushLocal: true));
    };
    CompanySettingsService.onSaved = (exportedMap) {
      unawaited(pushCompanySettings(exportedMap));
    };
  }

  static void _unbindWriteHooks() {
    DbHelper.onRowUpserted = null;
    DbHelper.onRowDeleted = null;
    DbHelper.onFullSnapshotChanged = null;
    CompanySettingsService.onSaved = null;
  }

  static DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  static DocumentReference<Map<String, dynamic>> _workspaceDoc(String wsId) =>
      FirebaseFirestore.instance.collection('workspaces').doc(wsId);

  static DocumentReference<Map<String, dynamic>> _inviteDoc(String code) =>
      FirebaseFirestore.instance.collection('invites').doc(code);

  static WorkspaceInfo _parseWorkspaceDoc(String id, Map<String, dynamic> data) {
    final ownerUid = (data['ownerUid'] ?? '').toString();
    final memberUids = (data['memberUids'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        [if (ownerUid.isNotEmpty) ownerUid];

    final members = <WorkspaceMember>[];
    final rawMembers = data['members'];
    if (rawMembers is Map) {
      for (final entry in rawMembers.entries) {
        if (entry.value is Map) {
          final m = Map<String, dynamic>.from(entry.value as Map);
          final uid = entry.key.toString();
          if (!memberUids.contains(uid)) continue;
          members.add(WorkspaceMember(
            uid: uid,
            nome: (m['nome'] ?? 'Membro').toString(),
            email: (m['email'] ?? '').toString(),
            role: uid == ownerUid ? 'owner' : (m['role'] ?? 'editor').toString(),
          ));
        }
      }
    }
    // Garante que o dono apareça primeiro na lista
    members.sort((a, b) {
      if (a.uid == ownerUid) return -1;
      if (b.uid == ownerUid) return 1;
      return a.nome.compareTo(b.nome);
    });

    return WorkspaceInfo(
      id: id,
      name: (data['name'] ?? 'Meu Estúdio 3D').toString(),
      ownerUid: ownerUid,
      memberUids: memberUids,
      members: members,
    );
  }

  static Map<String, dynamic> _sanitizeForFirestore(Map<String, dynamic> raw) {
    final cleaned = <String, dynamic>{};
    for (final entry in raw.entries) {
      final v = entry.value;
      if (v == null || v is String || v is num || v is bool) {
        cleaned[entry.key] = v;
      } else if (v is Map) {
        cleaned[entry.key] = _sanitizeForFirestore(Map<String, dynamic>.from(v));
      } else if (v is List) {
        cleaned[entry.key] = v;
      } else {
        cleaned[entry.key] = v.toString();
      }
    }
    return cleaned;
  }

  static void _handleFirestoreError(Object error, String action) {
    final msg = error.toString();
    debugPrint('Aviso CloudSync ($action): $msg');

    if (msg.contains('Cloud Firestore API has not been used')) {
      status.value = CloudSyncStatus.firestoreNotEnabled;
      statusMessage.value =
          'O Cloud Firestore ainda não está ativado no projeto Firebase.';
    } else if (msg.contains('PERMISSION_DENIED') || msg.contains('permission-denied')) {
      status.value = CloudSyncStatus.firestoreNotEnabled;
      statusMessage.value =
          'Permissão recusada no Firestore ($action). Recarregue a página ou faça login novamente.';
    } else if (msg.contains('NOT_FOUND') || msg.contains('not-found')) {
      status.value = CloudSyncStatus.firestoreNotEnabled;
      statusMessage.value =
          'Estúdio não encontrado na nuvem ($action). Toque em Sincronizar Agora para recriar.';
    } else {
      status.value = CloudSyncStatus.error;
      statusMessage.value =
          'Sincronização pausada (modo offline ativo). Os dados continuam salvos localmente.';
    }
  }

  static Future<void> _resolveAndSyncWorkspace({Map<String, dynamic>? user}) async {
    final uid = _activeUid;
    if (uid == null || !AuthService.isFirebaseReady) return;
    if (_isSyncing) return;

    _isSyncing = true;
    status.value = CloudSyncStatus.syncing;
    statusMessage.value = 'Conectando ao seu estúdio na nuvem...';

    try {
      final personalWsId = 'ws_$uid';
      final nome = (user?['nome'] ?? AuthService.currentFirebaseUser?.displayName ?? 'Maker').toString();
      final email = (user?['email'] ?? AuthService.currentFirebaseUser?.email ?? '').toString();
      final provider = (user?['provider'] ?? 'firebase').toString();

      final userSnap = await _userDoc(uid).get();
      String targetWsId = personalWsId;
      if (userSnap.exists) {
        final savedWs = userSnap.data()?['activeWorkspaceId']?.toString();
        if (savedWs != null && savedWs.isNotEmpty) {
          targetWsId = savedWs;
        }
      }

      DocumentSnapshot<Map<String, dynamic>>? wsSnap;
      try {
        wsSnap = await _workspaceDoc(targetWsId).get();
      } catch (_) {
        wsSnap = null;
      }

      // Se o estúdio compartilhado não existe mais ou o usuário foi removido, volta ao pessoal
      final stillMember = wsSnap != null &&
          wsSnap.exists &&
          ((wsSnap.data()?['memberUids'] as List?)?.contains(uid) ?? false);

      if (!stillMember) {
        targetWsId = personalWsId;
        wsSnap = await _workspaceDoc(personalWsId).get();
        if (!wsSnap.exists) {
          final defaultName = 'Estúdio de ${nome.split(' ').first}';
          await _workspaceDoc(personalWsId).set({
            'id': personalWsId,
            'name': defaultName,
            'ownerUid': uid,
            'memberUids': [uid],
            'members': {
              uid: {
                'nome': nome,
                'email': email,
                'role': 'owner',
              },
            },
            'initialized': false,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
          wsSnap = await _workspaceDoc(personalWsId).get();
        }
      }

      await _userDoc(uid).set({
        'uid': uid,
        'nome': nome,
        'email': email,
        'provider': provider,
        'personalWorkspaceId': personalWsId,
        'activeWorkspaceId': targetWsId,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      _activeWorkspaceId = targetWsId;
      if (wsSnap.exists && wsSnap.data() != null) {
        activeWorkspace.value = _parseWorkspaceDoc(targetWsId, wsSnap.data()!);
      }

      await DbHelper.setActiveUserScope(targetWsId);
      CompanySettingsService.setActiveUserScope(targetWsId);

      final cloudInitialized = wsSnap.exists && (wsSnap.data()?['initialized'] == true);
      await flushOfflineQueue(targetWsId);
      if (cloudInitialized) {
        await _pullAllFromCloud(targetWsId);
      } else if (canEditCurrentWorkspace) {
        await _pushAllToCloud(targetWsId);
      }

      _listenWorkspaceUpdates(targetWsId);
      unawaited(refreshPublicQuoteListeners());

      status.value = CloudSyncStatus.synced;
      lastSyncedAt.value = DateTime.now();
      statusMessage.value =
          'Estúdio "${activeWorkspace.value?.name ?? '3D'}" sincronizado na nuvem.';
      dataVersion.value++;
    } catch (e) {
      _handleFirestoreError(e, 'resolveAndSyncWorkspace');
    } finally {
      _isSyncing = false;
    }
  }

  static void _listenWorkspaceUpdates(String wsId) {
    _workspaceSub?.cancel();
    _workspaceSub = _workspaceDoc(wsId).snapshots().listen(
      (snap) async {
        if (!snap.exists || snap.data() == null) return;
        final data = snap.data()!;
        final info = _parseWorkspaceDoc(wsId, data);

        // Se o dono removeu este usuário do estúdio compartilhado, volta ao pessoal
        if (_activeUid != null && !info.memberUids.contains(_activeUid)) {
          await leaveCurrentWorkspace(alreadyRemovedFromServer: true);
          return;
        }

        activeWorkspace.value = info;

        final remoteToken = data['lastChangeToken']?.toString();
        if (remoteToken != null &&
            remoteToken.isNotEmpty &&
            remoteToken != _lastLocalChangeToken &&
            !_isSyncing) {
          _lastLocalChangeToken = remoteToken;
          try {
            await _pullAllFromCloud(wsId);
            lastSyncedAt.value = DateTime.now();
            status.value = CloudSyncStatus.synced;
            dataVersion.value++;
            unawaited(refreshPublicQuoteListeners());
          } catch (e) {
            debugPrint('Aviso no pull em tempo real: $e');
          }
        }
      },
      onError: (Object e) {
        debugPrint('Aviso listener workspace ($wsId): $e');
      },
    );
  }

  /// Sincronização manual (puxar da nuvem ou forçar envio do estado local).
  static Future<bool> syncNow({
    Map<String, dynamic>? user,
    bool forcePushLocal = false,
  }) async {
    final uid = _activeUid;
    final wsId = _activeWorkspaceId;
    if (uid == null || wsId == null || !AuthService.isFirebaseReady) {
      status.value = CloudSyncStatus.localOnly;
      return false;
    }
    if (_isSyncing) return false;

    _isSyncing = true;
    status.value = CloudSyncStatus.syncing;
    statusMessage.value = 'Sincronizando com o Firebase...';

    try {
      DocumentSnapshot<Map<String, dynamic>>? wsSnap;
      try {
        wsSnap = await _workspaceDoc(wsId).get();
      } catch (_) {
        wsSnap = null;
      }
      if (wsSnap == null || !wsSnap.exists) {
        _isSyncing = false;
        await _resolveAndSyncWorkspace(user: user ?? _activeUser);
        if (forcePushLocal && _activeWorkspaceId != null && status.value == CloudSyncStatus.synced) {
          return await syncNow(user: user, forcePushLocal: true);
        }
        return status.value == CloudSyncStatus.synced;
      }

      if (wsSnap.data() != null) {
        activeWorkspace.value = _parseWorkspaceDoc(wsId, wsSnap.data()!);
      }
      final cloudInitialized = wsSnap.data()?['initialized'] == true;
      await flushOfflineQueue(wsId);

      if (!forcePushLocal && cloudInitialized) {
        await _pullAllFromCloud(wsId);
      } else if (canEditCurrentWorkspace) {
        await _pushAllToCloud(wsId);
      }

      status.value = CloudSyncStatus.synced;
      lastSyncedAt.value = DateTime.now();
      statusMessage.value =
          'Estúdio "${activeWorkspace.value?.name ?? '3D'}" sincronizado na nuvem.';
      dataVersion.value++;
      unawaited(refreshPublicQuoteListeners());
      return true;
    } catch (e) {
      _handleFirestoreError(e, 'syncNow');
      return false;
    } finally {
      _isSyncing = false;
    }
  }

  static Future<void> _pullAllFromCloud(String wsId) async {
    final wsRef = _workspaceDoc(wsId);
    final Map<String, dynamic> snapshotMap = {};

    for (final table in DbHelper.backupTables) {
      final querySnap = await wsRef.collection(table).get();
      snapshotMap[table] = querySnap.docs.map((d) {
        final data = Map<String, dynamic>.from(d.data());
        data['id'] ??= d.id;
        return data;
      }).toList();
    }

    final empresaDoc = await wsRef.collection('meta').doc('empresa_config').get();
    if (empresaDoc.exists && empresaDoc.data() != null) {
      snapshotMap['empresa_config'] = Map<String, dynamic>.from(empresaDoc.data()!);
    }

    DbHelper.suppressSyncHooks = true;
    CompanySettingsService.suppressSyncHook = true;
    try {
      await DbHelper.importarBancoJson(jsonEncode(snapshotMap));
    } finally {
      DbHelper.suppressSyncHooks = false;
      CompanySettingsService.suppressSyncHook = false;
    }
  }

  static Future<void> _pushAllToCloud(String wsId) async {
    if (!canEditCurrentWorkspace) return;
    final firestore = FirebaseFirestore.instance;
    final wsRef = _workspaceDoc(wsId);
    final token = 'tok_${DateTime.now().microsecondsSinceEpoch}';
    _lastLocalChangeToken = token;

    for (final table in DbHelper.backupTables) {
      final localRows = await DbHelper.getAll(table);
      final colRef = wsRef.collection(table);

      final existingSnap = await colRef.get();
      final localIds = localRows
          .map((r) => (r['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet();

      final ops = <void Function(WriteBatch)>[];
      for (final doc in existingSnap.docs) {
        if (!localIds.contains(doc.id)) {
          ops.add((b) => b.delete(doc.reference));
        }
      }
      for (final row in localRows) {
        final rowId = (row['id'] ?? '').toString();
        if (rowId.isEmpty) continue;
        ops.add((b) => b.set(colRef.doc(rowId), _sanitizeForFirestore(row)));
      }

      for (int i = 0; i < ops.length; i += 400) {
        final batch = firestore.batch();
        final end = (i + 400 < ops.length) ? i + 400 : ops.length;
        for (int j = i; j < end; j++) {
          ops[j](batch);
        }
        await batch.commit();
      }
    }

    try {
      final empresaMap = await CompanySettingsService.exportMap();
      await wsRef
          .collection('meta')
          .doc('empresa_config')
          .set(_sanitizeForFirestore(empresaMap));
    } catch (_) {}

    await wsRef.update({
      'initialized': true,
      'lastChangeToken': token,
      'lastUpdatedByUid': _activeUid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> _ensureOfflineQueueLoaded() async {
    if (_offlineQueueLoaded) return;
    _offlineQueueLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_offlineQueuePrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is Map) {
              _offlineQueue[entry.key.toString()] =
                  Map<String, dynamic>.from(entry.value as Map);
            }
          }
        }
      }
      pendingOfflineOpsCount.value = _offlineQueue.length;
    } catch (_) {}
  }

  static Future<void> _persistOfflineQueue() async {
    pendingOfflineOpsCount.value = _offlineQueue.length;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_offlineQueue.isEmpty) {
        await prefs.remove(_offlineQueuePrefsKey);
      } else {
        await prefs.setString(_offlineQueuePrefsKey, jsonEncode(_offlineQueue));
      }
    } catch (_) {}
  }

  static void _scheduleOfflineRetry() {
    _offlineRetryTimer?.cancel();
    if (_offlineQueue.isEmpty) return;
    _offlineRetryTimer = Timer(const Duration(seconds: 20), () {
      final wsId = _activeWorkspaceId;
      if (wsId != null) {
        unawaited(flushOfflineQueue(wsId));
      }
    });
  }

  static Future<void> enqueueOfflineOp({
    required String workspaceId,
    required String op, // 'set' | 'delete'
    required String table,
    required String id,
    Map<String, dynamic>? data,
  }) async {
    await _ensureOfflineQueueLoaded();
    final key = '$workspaceId::$table::$id';
    _offlineQueue[key] = {
      'workspaceId': workspaceId,
      'op': op,
      'table': table,
      'id': id,
      if (data != null) 'data': _sanitizeForFirestore(data),
      'queuedAt': DateTime.now().toIso8601String(),
    };
    await _persistOfflineQueue();
    _scheduleOfflineRetry();
  }

  static Future<void> clearOfflineQueue() async {
    _offlineRetryTimer?.cancel();
    _offlineQueue.clear();
    _offlineQueueLoaded = true;
    await _persistOfflineQueue();
  }

  /// Reenvia automaticamente alterações feitas enquanto estava offline assim que a conexão volta.
  static Future<int> flushOfflineQueue([String? workspaceIdOverride]) async {
    await _ensureOfflineQueueLoaded();
    if (_offlineQueue.isEmpty || _isFlushingOfflineQueue) return 0;
    final wsId = workspaceIdOverride ?? _activeWorkspaceId;
    if (wsId == null || !isCloudEnabledForUser || !canEditCurrentWorkspace) {
      return 0;
    }

    final matchingKeys = _offlineQueue.entries
        .where((e) => e.value['workspaceId']?.toString() == wsId)
        .map((e) => e.key)
        .toList();
    if (matchingKeys.isEmpty) return 0;

    _isFlushingOfflineQueue = true;
    int flushed = 0;
    try {
      final token = 'tok_${DateTime.now().microsecondsSinceEpoch}';
      _lastLocalChangeToken = token;
      for (final key in matchingKeys) {
        final item = _offlineQueue[key];
        if (item == null) continue;
        final op = (item['op'] ?? 'set').toString();
        final table = (item['table'] ?? '').toString();
        final id = (item['id'] ?? '').toString();
        if (table.isEmpty || id.isEmpty) {
          _offlineQueue.remove(key);
          continue;
        }
        if (op == 'delete') {
          await _workspaceDoc(wsId).collection(table).doc(id).delete();
        } else {
          final rawData = item['data'];
          if (rawData is Map) {
            await _workspaceDoc(wsId)
                .collection(table)
                .doc(id)
                .set(_sanitizeForFirestore(Map<String, dynamic>.from(rawData)));
          }
        }
        _offlineQueue.remove(key);
        flushed++;
      }

      if (flushed > 0) {
        await _workspaceDoc(wsId).update({
          'initialized': true,
          'lastChangeToken': token,
          'lastUpdatedByUid': _activeUid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        status.value = CloudSyncStatus.synced;
        lastSyncedAt.value = DateTime.now();
        statusMessage.value = '$flushed alteração(ões) offline sincronizadas na nuvem!';
      }
      await _persistOfflineQueue();
      return flushed;
    } catch (e) {
      await _persistOfflineQueue();
      _scheduleOfflineRetry();
      _handleFirestoreError(e, 'flushOfflineQueue');
      return flushed;
    } finally {
      _isFlushingOfflineQueue = false;
    }
  }

  static Future<void> pushRow(String table, String id, Map<String, dynamic> data) async {
    final wsId = _activeWorkspaceId;
    if (wsId == null ||
        !isCloudEnabledForUser ||
        !canEditCurrentWorkspace ||
        !DbHelper.backupTables.contains(table)) {
      return;
    }
    try {
      await flushOfflineQueue(wsId);
      final token = 'tok_${DateTime.now().microsecondsSinceEpoch}';
      _lastLocalChangeToken = token;
      await _workspaceDoc(wsId).collection(table).doc(id).set(_sanitizeForFirestore(data));
      await _workspaceDoc(wsId).update({
        'initialized': true,
        'lastChangeToken': token,
        'lastUpdatedByUid': _activeUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      status.value = CloudSyncStatus.synced;
      lastSyncedAt.value = DateTime.now();
    } catch (e) {
      await enqueueOfflineOp(
        workspaceId: wsId,
        op: 'set',
        table: table,
        id: id,
        data: data,
      );
      _handleFirestoreError(e, 'pushRow($table/$id)');
    }
  }

  static Future<void> deleteRow(String table, String id) async {
    final wsId = _activeWorkspaceId;
    if (wsId == null ||
        !isCloudEnabledForUser ||
        !canEditCurrentWorkspace ||
        !DbHelper.backupTables.contains(table)) {
      return;
    }
    try {
      await flushOfflineQueue(wsId);
      final token = 'tok_${DateTime.now().microsecondsSinceEpoch}';
      _lastLocalChangeToken = token;
      await _workspaceDoc(wsId).collection(table).doc(id).delete();
      await _workspaceDoc(wsId).update({
        'lastChangeToken': token,
        'lastUpdatedByUid': _activeUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      status.value = CloudSyncStatus.synced;
      lastSyncedAt.value = DateTime.now();
    } catch (e) {
      await enqueueOfflineOp(
        workspaceId: wsId,
        op: 'delete',
        table: table,
        id: id,
      );
      _handleFirestoreError(e, 'deleteRow($table/$id)');
    }
  }

  static Future<void> pushCompanySettings(Map<String, dynamic> map) async {
    final wsId = _activeWorkspaceId;
    if (wsId == null || !isCloudEnabledForUser || !canEditCurrentWorkspace) return;
    try {
      final token = 'tok_${DateTime.now().microsecondsSinceEpoch}';
      _lastLocalChangeToken = token;
      await _workspaceDoc(wsId)
          .collection('meta')
          .doc('empresa_config')
          .set(_sanitizeForFirestore(map));
      await _workspaceDoc(wsId).update({
        'lastChangeToken': token,
        'lastUpdatedByUid': _activeUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      status.value = CloudSyncStatus.synced;
      lastSyncedAt.value = DateTime.now();
    } catch (e) {
      _handleFirestoreError(e, 'pushCompanySettings');
    }
  }

  // ==========================================
  // EQUIPE & ESTÚDIO COMPARTILHADO (CONVITES)
  // ==========================================

  /// Renomeia o estúdio ativo (somente o dono).
  static Future<String?> renameWorkspace(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.length < 2) return 'Informe um nome com pelo menos 2 caracteres.';
    final wsId = _activeWorkspaceId;
    final ws = activeWorkspace.value;
    if (wsId == null || ws == null || !ws.isOwner(_activeUid)) {
      return 'Apenas o dono do estúdio pode alterar o nome.';
    }
    if (!isCloudEnabledForUser) return 'Entre com uma conta na nuvem para gerenciar o estúdio.';

    try {
      await _workspaceDoc(wsId).update({
        'name': trimmed,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      return 'Não foi possível renomear o estúdio: $e';
    }
  }

  /// Gera um código de convite de uso único (validade 24h) para compartilhar o estúdio.
  static Future<(WorkspaceInvite?, String?)> generateInviteCode({
    String role = 'editor',
  }) async {
    final uid = _activeUid;
    final wsId = _activeWorkspaceId;
    final ws = activeWorkspace.value;
    if (!isCloudEnabledForUser || uid == null || wsId == null || ws == null) {
      return (null, 'Entre com uma conta Firebase (E-mail, Google ou GitHub) para gerar convites.');
    }
    if (!ws.isOwner(uid)) {
      return (null, 'Apenas o dono do estúdio pode gerar códigos de convite.');
    }

    try {
      final code = generateReadableInviteCode();
      final expiresAt = DateTime.now().add(const Duration(hours: 24));
      final creatorName = (_activeUser?['nome'] ?? AuthService.currentFirebaseUser?.displayName ?? 'Dono').toString();

      await _inviteDoc(code).set({
        'code': code,
        'workspaceId': wsId,
        'workspaceName': ws.name,
        'createdByUid': uid,
        'createdByName': creatorName,
        'role': role == 'viewer' ? 'viewer' : 'editor',
        'used': false,
        'createdAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(expiresAt),
      });

      return (
        WorkspaceInvite(
          code: code,
          workspaceId: wsId,
          workspaceName: ws.name,
          role: role == 'viewer' ? 'viewer' : 'editor',
          expiresAt: expiresAt,
        ),
        null,
      );
    } catch (e) {
      return (null, 'Erro ao gerar código de convite: $e');
    }
  }

  /// Aceita um código de convite e conecta o usuário atual ao Estúdio compartilhado.
  static Future<String?> acceptInviteCode(String rawCode) async {
    final uid = _activeUid;
    if (!isCloudEnabledForUser || uid == null) {
      return 'Entre com uma conta Firebase (E-mail, Google ou GitHub) antes de aceitar um convite.';
    }

    final code = normalizeInviteCode(rawCode);
    if (code.isEmpty) return 'Digite um código de convite válido (ex.: 3D-K9M4P2).';

    try {
      final invSnap = await _inviteDoc(code).get();
      if (!invSnap.exists || invSnap.data() == null) {
        return 'Código de convite não encontrado. Verifique se foi digitado corretamente.';
      }
      final inv = invSnap.data()!;
      if (inv['used'] == true) {
        return 'Este código de convite já foi utilizado.';
      }
      final exp = inv['expiresAt'];
      if (exp is Timestamp && exp.toDate().isBefore(DateTime.now())) {
        return 'Este código de convite expirou. Peça um novo código ao dono do estúdio.';
      }

      final targetWsId = (inv['workspaceId'] ?? '').toString();
      if (targetWsId.isEmpty) return 'Convite inválido.';
      if (targetWsId == _activeWorkspaceId) {
        return 'Você já está conectado(a) a este estúdio!';
      }

      final role = (inv['role'] ?? 'editor').toString();
      final nome = (_activeUser?['nome'] ?? AuthService.currentFirebaseUser?.displayName ?? 'Membro').toString();
      final email = (_activeUser?['email'] ?? AuthService.currentFirebaseUser?.email ?? '').toString();

      // 1 & 2. Adiciona o usuário ao estúdio e consome o convite no MESMO WriteBatch atômico
      //        (exigido pelas Firestore Rules via getAfter() para impedir reuso do mesmo código!)
      final batch = FirebaseFirestore.instance.batch();
      batch.update(_workspaceDoc(targetWsId), {
        'memberUids': FieldValue.arrayUnion([uid]),
        'members.$uid': {
          'nome': nome,
          'email': email,
          'role': role,
        },
        'lastAcceptedInviteCode': code,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.update(_inviteDoc(code), {
        'used': true,
        'usedByUid': uid,
        'usedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();

      // 3. Atualiza o estúdio ativo do usuário e baixa todos os dados compartilhados
      await _userDoc(uid).set({
        'activeWorkspaceId': targetWsId,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await _resolveAndSyncWorkspace(user: _activeUser);
      return null;
    } catch (e) {
      debugPrint('Erro ao aceitar convite ($code): $e');
      return 'Não foi possível aceitar o convite: $e';
    }
  }

  /// Remove o acesso de um membro convidado (somente o dono).
  static Future<String?> removeMember(String memberUid) async {
    final uid = _activeUid;
    final wsId = _activeWorkspaceId;
    final ws = activeWorkspace.value;
    if (!isCloudEnabledForUser || uid == null || wsId == null || ws == null) {
      return 'Sessão em nuvem indisponível.';
    }
    if (!ws.isOwner(uid)) {
      return 'Apenas o dono do estúdio pode remover membros.';
    }
    if (memberUid == uid) {
      return 'O dono não pode remover a si mesmo.';
    }

    try {
      await _workspaceDoc(wsId).update({
        'memberUids': FieldValue.arrayRemove([memberUid]),
        'members.$memberUid': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      return 'Não foi possível remover o membro: $e';
    }
  }

  /// Permite a um membro convidado sair do estúdio compartilhado e voltar ao próprio estúdio pessoal.
  static Future<String?> leaveCurrentWorkspace({bool alreadyRemovedFromServer = false}) async {
    final uid = _activeUid;
    final wsId = _activeWorkspaceId;
    final ws = activeWorkspace.value;
    if (!isCloudEnabledForUser || uid == null || wsId == null) {
      return 'Sessão em nuvem indisponível.';
    }
    if (ws != null && ws.isOwner(uid)) {
      return 'Você é o dono deste estúdio.';
    }

    try {
      if (!alreadyRemovedFromServer) {
        await _workspaceDoc(wsId).update({
          'memberUids': FieldValue.arrayRemove([uid]),
          'members.$uid': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final personalWsId = 'ws_$uid';
      await _userDoc(uid).set({
        'activeWorkspaceId': personalWsId,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await _resolveAndSyncWorkspace(user: _activeUser);
      return null;
    } catch (e) {
      return 'Não foi possível sair do estúdio: $e';
    }
  }

  // ==========================================
  // RESPOSTA DO CLIENTE EM TEMPO REAL (PUBLIC QUOTES)
  // ==========================================
  static Future<void> _cancelPublicQuoteListeners() async {
    for (final sub in _publicQuoteSubs.values) {
      await sub.cancel();
    }
    _publicQuoteSubs.clear();
  }

  /// Monitora em tempo real todos os orçamentos PENDENTES com link público ativo.
  /// Quando o cliente aprova ou recusa no celular, move automaticamente para Aprovados/Recusados.
  static Future<void> refreshPublicQuoteListeners() async {
    if (!isCloudEnabledForUser || !canEditCurrentWorkspace) {
      await _cancelPublicQuoteListeners();
      return;
    }

    try {
      final vendas = await DbHelper.getAll('vendas');
      final activePending = <String, String>{};
      for (final v in vendas) {
        final statusOrc = (v['statusOrcamento'] ?? 'PENDENTE').toString().toUpperCase();
        final pqId = (v['publicQuoteId'] ?? '').toString().trim();
        final vendaId = (v['id'] ?? '').toString().trim();
        if (statusOrc == 'PENDENTE' && pqId.isNotEmpty && vendaId.isNotEmpty) {
          activePending[pqId] = vendaId;
        }
      }

      // Cancela listeners de orçamentos que não estão mais pendentes
      final toRemove = _publicQuoteSubs.keys.where((k) => !activePending.containsKey(k)).toList();
      for (final key in toRemove) {
        await _publicQuoteSubs.remove(key)?.cancel();
      }

      for (final entry in activePending.entries) {
        final pqId = entry.key;
        final vendaId = entry.value;
        if (_publicQuoteSubs.containsKey(pqId)) continue;

        final sub = FirebaseFirestore.instance
            .collection('public_quotes')
            .doc(pqId)
            .snapshots()
            .listen(
          (snap) async {
            if (!snap.exists || snap.data() == null) return;
            final data = snap.data()!;
            final remoteStatus = (data['status'] ?? 'PENDENTE').toString().toUpperCase();
            if (remoteStatus != 'APROVADO' && remoteStatus != 'RECUSADO') return;

            final applied = await applyClientDecisionLocally(
              vendaId: vendaId,
              newStatus: remoteStatus,
              clientName: data['clientDecisionBy']?.toString(),
              note: data['clientDecisionNote']?.toString(),
            );
            if (applied) {
              await _publicQuoteSubs.remove(pqId)?.cancel();
            }
          },
          onError: (Object e) {
            debugPrint('Aviso listener proposta pública ($pqId): $e');
          },
        );
        _publicQuoteSubs[pqId] = sub;
      }
    } catch (e) {
      debugPrint('Aviso ao atualizar listeners de propostas públicas: $e');
    }
  }

  /// Aplica a decisão do cliente (`APROVADO` / `RECUSADO`) sobre o orçamento pendente no ERP.
  static Future<bool> applyClientDecisionLocally({
    required String vendaId,
    required String newStatus,
    String? clientName,
    String? note,
  }) async {
    final normalized = newStatus.trim().toUpperCase();
    if (normalized != 'APROVADO' && normalized != 'RECUSADO') return false;

    final venda = await DbHelper.getById('vendas', vendaId);
    if (venda == null) return false;
    final currentStatus = (venda['statusOrcamento'] ?? 'PENDENTE').toString().toUpperCase();
    if (currentStatus != 'PENDENTE') return false;

    final cleanName = (clientName ?? '').trim();
    final cleanNote = (note ?? '').trim();
    final actionWord = normalized == 'APROVADO' ? 'Aprovado' : 'Recusado';
    final whoPart = cleanName.isNotEmpty ? ' ($cleanName)' : '';
    final notePart = cleanNote.isNotEmpty ? ': $cleanNote' : '';
    final feedback = '$actionWord pelo cliente via link$whoPart$notePart';

    final updated = Map<String, dynamic>.from(venda);
    updated['statusOrcamento'] = normalized;
    updated['clientFeedback'] = feedback;
    await DbHelper.update('vendas', updated, vendaId);

    lastClientQuoteEvent.value = ClientQuoteDecisionEvent(
      vendaId: vendaId,
      codigoOrcamento: (venda['codigoOrcamento'] ?? 'Orçamento').toString(),
      status: normalized,
      feedback: feedback,
      timestamp: DateTime.now(),
    );
    dataVersion.value++;
    return true;
  }
}
