import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import 'auth_service.dart';
import 'cloud_sync_service.dart';
import 'company_settings_service.dart';
import 'image_paste_service.dart';

class PublicQuoteKitItem {
  final String nome;
  final int quantidade;
  final double precoUnitario;

  const PublicQuoteKitItem({
    required this.nome,
    required this.quantidade,
    required this.precoUnitario,
  });

  double get subtotal => precoUnitario * quantidade;

  Map<String, dynamic> toMap() => {
        'nome': nome,
        'quantidade': quantidade,
        'precoUnitario': double.parse(precoUnitario.toStringAsFixed(2)),
      };

  static PublicQuoteKitItem fromMap(Map<String, dynamic> map) {
    return PublicQuoteKitItem(
      nome: (map['nome'] ?? 'Peça 3D').toString(),
      quantidade: ((map['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999),
      precoUnitario: (map['precoUnitario'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// Modelo comercial público (sem custos internos) exibido na página `/orcamento`.
/// Suporta tanto propostas interativas do Firebase (`?id=...`) quanto links offline (`?q=...`).
class PublicQuoteData {
  final String? id;
  final String? codigoOrcamento;
  final String projeto;
  final String? clienteNome;
  final String materiaisResumo;
  final double? pesoGramas;
  final int tempoMinutos;
  final double valorFinal;
  final double? valorOriginalSemDesconto;
  final List<PublicQuoteKitItem> kitItems;
  final int quantidadePecas;
  final double? valorUnitario;
  final double? alturaMm;
  final String canalNome;
  final String formaPagamento;
  final int validadeDias;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final Uint8List? thumbnailBytes;
  final String status; // PENDENTE | APROVADO | RECUSADO | CANCELADO
  final DateTime? clientDecisionAt;
  final String? clientDecisionBy;
  final String? clientDecisionNote;
  final String? empresaNome;
  final Uint8List? empresaLogoBytes;
  final String? empresaWhatsApp;
  final String? empresaPixChave;
  final String? empresaPixCidade;
  final String? empresaInfinitePay;
  final List<Map<String, String>> empresaRedes;
  final bool isCatalogItem;
  final int? estoqueDisponivel;

  const PublicQuoteData({
    this.id,
    this.codigoOrcamento,
    required this.projeto,
    this.clienteNome,
    required this.materiaisResumo,
    this.pesoGramas,
    required this.tempoMinutos,
    required this.valorFinal,
    this.valorOriginalSemDesconto,
    this.kitItems = const [],
    this.quantidadePecas = 1,
    this.valorUnitario,
    this.alturaMm,
    this.canalNome = 'Venda Direta',
    this.formaPagamento = 'Pix',
    this.validadeDias = 15,
    this.createdAt,
    this.expiresAt,
    this.thumbnailBytes,
    this.status = 'PENDENTE',
    this.clientDecisionAt,
    this.clientDecisionBy,
    this.clientDecisionNote,
    this.empresaNome,
    this.empresaLogoBytes,
    this.empresaWhatsApp,
    this.empresaPixChave,
    this.empresaPixCidade,
    this.empresaInfinitePay,
    this.empresaRedes = const [],
    this.isCatalogItem = false,
    this.estoqueDisponivel,
  });

  bool get isInteractive => id != null && id!.isNotEmpty;
  bool get isSingleCatalogOffer => isCatalogItem && kitItems.isEmpty;
  bool get isReadyToBuy => isCatalogItem && (estoqueDisponivel ?? 0) >= quantidadePecas;

  bool get isExpired {
    if (status == 'EXPIRADO') return true;
    if (status != 'PENDENTE') return false;
    if (expiresAt == null) return false;
    return expiresAt!.isBefore(DateTime.now());
  }

  bool get isClosedOrExpired => status == 'EXPIRADO' || status == 'CANCELADO' || isExpired;

  /// Dias restantes até o vencimento (0 = vence hoje, < 0 = já venceu).
  int? get diasRestantes {
    if (expiresAt == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expDay = DateTime(expiresAt!.year, expiresAt!.month, expiresAt!.day);
    return expDay.difference(today).inDays;
  }

  String? get alturaFormatadaCm {
    if (alturaMm == null || alturaMm! <= 0) return null;
    final cm = alturaMm! / 10.0;
    return '${cm.toStringAsFixed(1).replaceAll('.', ',')} cm';
  }

  String get tempoFormatado {
    final h = tempoMinutos ~/ 60;
    final m = tempoMinutos % 60;
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}min';
  }

  PublicQuoteData copyWith({
    String? status,
    DateTime? clientDecisionAt,
    String? clientDecisionBy,
    String? clientDecisionNote,
  }) {
    return PublicQuoteData(
      id: id,
      codigoOrcamento: codigoOrcamento,
      projeto: projeto,
      clienteNome: clienteNome,
      materiaisResumo: materiaisResumo,
      pesoGramas: pesoGramas,
      tempoMinutos: tempoMinutos,
      valorFinal: valorFinal,
      valorOriginalSemDesconto: valorOriginalSemDesconto,
      kitItems: kitItems,
      quantidadePecas: quantidadePecas,
      valorUnitario: valorUnitario,
      alturaMm: alturaMm,
      canalNome: canalNome,
      formaPagamento: formaPagamento,
      validadeDias: validadeDias,
      createdAt: createdAt,
      expiresAt: expiresAt,
      thumbnailBytes: thumbnailBytes,
      status: status ?? this.status,
      clientDecisionAt: clientDecisionAt ?? this.clientDecisionAt,
      clientDecisionBy: clientDecisionBy ?? this.clientDecisionBy,
      clientDecisionNote: clientDecisionNote ?? this.clientDecisionNote,
      empresaNome: empresaNome,
      empresaLogoBytes: empresaLogoBytes,
      empresaWhatsApp: empresaWhatsApp,
      empresaPixChave: empresaPixChave,
      empresaPixCidade: empresaPixCidade,
      empresaInfinitePay: empresaInfinitePay,
      empresaRedes: empresaRedes,
      isCatalogItem: isCatalogItem,
      estoqueDisponivel: estoqueDisponivel,
    );
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is String && raw.trim().isNotEmpty) return DateTime.tryParse(raw.trim());
    return null;
  }

  static PublicQuoteData? fromFirestoreDoc(String docId, Map<String, dynamic> map) {
    final projeto = (map['projeto'] ?? '').toString().trim();
    final valor = (map['valorFinal'] as num?)?.toDouble();
    if (projeto.isEmpty || valor == null) return null;

    final redes = <Map<String, String>>[];
    final rawRedes = map['empresaRedes'];
    if (rawRedes is List) {
      for (final item in rawRedes) {
        if (item is Map) {
          final k = (item['key'] ?? '').toString().trim();
          final l = (item['label'] ?? '').toString().trim();
          final h = (item['handle'] ?? '').toString().trim();
          if (h.isNotEmpty) {
            redes.add({'key': k, 'label': l, 'handle': h});
          }
        }
      }
    }

    final kitItems = <PublicQuoteKitItem>[];
    final rawKit = map['kitItems'];
    if (rawKit is List) {
      for (final item in rawKit) {
        if (item is Map) {
          kitItems.add(PublicQuoteKitItem.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }

    final qtd = ((map['quantidadePecas'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    return PublicQuoteData(
      id: docId,
      codigoOrcamento: map['codigoOrcamento']?.toString(),
      projeto: projeto,
      clienteNome: map['clienteNome']?.toString(),
      materiaisResumo: (map['materiaisResumo'] ?? '').toString().trim(),
      pesoGramas: (map['pesoGramas'] as num?)?.toDouble(),
      tempoMinutos: (map['tempoMinutos'] as num?)?.toInt() ?? 0,
      valorFinal: valor,
      valorOriginalSemDesconto: (map['valorOriginalSemDesconto'] as num?)?.toDouble(),
      kitItems: kitItems,
      quantidadePecas: qtd,
      valorUnitario: (map['valorUnitario'] as num?)?.toDouble(),
      alturaMm: (map['alturaMm'] as num?)?.toDouble(),
      canalNome: (map['canalNome'] ?? 'Venda Direta').toString(),
      formaPagamento: (map['formaPagamento'] ?? 'Pix').toString(),
      validadeDias: ((map['validadeDias'] as num?)?.toInt() ?? 15).clamp(1, 365),
      createdAt: _parseDate(map['createdAtIso'] ?? map['createdAt']),
      expiresAt: _parseDate(map['expiresAt']),
      thumbnailBytes: ImagePasteService.decodeBase64Safe(map['thumbnailBase64']),
      status: (map['status'] ?? 'PENDENTE').toString().toUpperCase(),
      clientDecisionAt: _parseDate(map['clientDecisionAt']),
      clientDecisionBy: map['clientDecisionBy']?.toString(),
      clientDecisionNote: map['clientDecisionNote']?.toString(),
      empresaNome: map['empresaNome']?.toString(),
      empresaLogoBytes: ImagePasteService.decodeBase64Safe(map['empresaLogoBase64']),
      empresaWhatsApp: map['empresaWhatsApp']?.toString(),
      empresaPixChave: map['empresaPixChave']?.toString(),
      empresaPixCidade: map['empresaPixCidade']?.toString(),
      empresaInfinitePay: map['empresaInfinitePay']?.toString(),
      empresaRedes: redes,
      isCatalogItem: map['isCatalogItem'] == true,
      estoqueDisponivel: (map['estoqueDisponivel'] as num?)?.toInt(),
    );
  }

  /// Decodifica o formato compacto offline `?q=<base64url>` (retrocompatível).
  static PublicQuoteData? tryDecode(String? encodedQ) {
    if (encodedQ == null || encodedQ.trim().isEmpty) return null;
    try {
      final normalized = base64Url.normalize(encodedQ.trim());
      final jsonStr = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final projeto = (map['p'] ?? '').toString().trim();
      final valor = (map['v'] as num?)?.toDouble();
      if (projeto.isEmpty || valor == null || !valor.isFinite || valor < 0) return null;

      final qtd = ((map['q'] as num?)?.toInt() ?? 1).clamp(1, 9999);
      final isCat = map['cat'] == 1 || map['cat'] == true;
      final estRaw = (map['est'] as num?)?.toInt();
      final est = estRaw?.clamp(0, 999999);
      final rawG = (map['g'] as num?)?.toDouble();
      final rawH = (map['h'] as num?)?.toDouble();
      final rawVu = (map['vu'] as num?)?.toDouble();
      final rawCod = (map['c'] ?? '').toString().trim();
      return PublicQuoteData(
        codigoOrcamento: rawCod.isEmpty ? null : rawCod,
        projeto: projeto.length > 200 ? projeto.substring(0, 200) : projeto,
        materiaisResumo: (map['m'] ?? '').toString().trim(),
        pesoGramas: (rawG != null && rawG.isFinite && rawG > 0) ? rawG : null,
        tempoMinutos: ((map['t'] as num?)?.toInt() ?? 0).clamp(0, 999999),
        valorFinal: valor,
        quantidadePecas: isCat ? 1 : qtd,
        valorUnitario: isCat ? null : ((rawVu != null && rawVu.isFinite && rawVu >= 0) ? rawVu : null),
        alturaMm: (rawH != null && rawH.isFinite && rawH > 0) ? rawH : null,
        formaPagamento: (map['fp'] ?? 'Pix').toString().trim(),
        validadeDias: ((map['val'] as num?)?.toInt() ?? 15).clamp(1, 365),
        expiresAt: _parseDate(map['exp']),
        isCatalogItem: isCat,
        estoqueDisponivel: est,
      );
    } catch (_) {
      return null;
    }
  }

  static PublicQuoteData? fromUri(Uri uri) {
    final direct = uri.queryParameters['q'];
    if (direct != null && direct.isNotEmpty) {
      return tryDecode(direct);
    }
    if (uri.fragment.contains('?')) {
      final fragUri = Uri.tryParse(uri.fragment);
      if (fragUri != null) {
        return tryDecode(fragUri.queryParameters['q']);
      }
    }
    return null;
  }
}

class PublishedPublicQuote {
  final String url;
  final String? publicQuoteId;
  final bool isInteractiveCloud;

  const PublishedPublicQuote({
    required this.url,
    required this.publicQuoteId,
    required this.isInteractiveCloud,
  });
}

/// Gerencia publicação, leitura e resposta do cliente em `public_quotes/{quoteId}` no Firestore.
class PublicQuoteService {
  static const String hostingBaseUrl = 'https://mobile-iii-3d.web.app';

  static String generatePublicQuoteId([Random? rng]) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = rng ?? Random.secure();
    final buf = StringBuffer('Q');
    for (int i = 0; i < 7; i++) {
      buf.write(chars[random.nextInt(chars.length)]);
    }
    return buf.toString();
  }

  static String buildInteractiveUrl(String quoteId, {bool isReadyToBuy = false}) {
    final path = isReadyToBuy ? 'comprar' : 'orcamento';
    return '$hostingBaseUrl/$path?id=${Uri.encodeComponent(quoteId.trim())}';
  }

  /// Extrai somente dígitos de um WhatsApp informado em Configurações para montar `https://wa.me/...`.
  static String? normalizeWhatsAppDigits(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) return null;
    if (digits.length == 10 || digits.length == 11) {
      return '55$digits';
    }
    return digits;
  }

  /// Publica a proposta comercial (com foto e identidade do estúdio, sem custos internos) no Firestore.
  static Future<PublishedPublicQuote?> publishInteractiveQuote({
    required String projeto,
    required String materiaisResumo,
    required int tempoMinutos,
    required double valorFinal,
    double? valorOriginalSemDesconto,
    List<PublicQuoteKitItem> kitItems = const [],
    required String canalNome,
    required String formaPagamento,
    int validadeDias = 15,
    int quantidadePecas = 1,
    double? valorUnitario,
    double? alturaMm,
    double? pesoGramas,
    Uint8List? thumbnailBytes,
    String? vendaId,
    String? codigoOrcamento,
    String? clienteNome,
    String? existingPublicQuoteId,
    String initialStatus = 'PENDENTE',
    bool isCatalogItem = false,
    int? estoqueDisponivel,
  }) async {
    final wsId = CloudSyncService.activeWorkspaceId;
    final uid = CloudSyncService.activeUid;
    if (!CloudSyncService.isCloudEnabledForUser ||
        !CloudSyncService.canEditCurrentWorkspace ||
        wsId == null ||
        uid == null) {
      return null;
    }

    try {
      final company = await CompanySettingsService.load();
      final quoteId = (existingPublicQuoteId != null && existingPublicQuoteId.trim().isNotEmpty)
          ? existingPublicQuoteId.trim()
          : generatePublicQuoteId();

      // Comprime foto e logo para garantir que o documento fique bem abaixo de 1 MiB no Firestore
      Uint8List? safeThumb = thumbnailBytes;
      if (safeThumb != null && safeThumb.length > 260000) {
        safeThumb = await ImagePasteService.compressForStorage(safeThumb, maxDimension: 640, quality: 0.78);
      }
      Uint8List? safeLogo = company.logoBytes;
      if (safeLogo != null && safeLogo.length > 160000) {
        safeLogo = await ImagePasteService.compressForStorage(safeLogo, maxDimension: 320, quality: 0.80);
      }

      final activeSocials = company.activeSocials
          .map((s) => {'key': s.key, 'label': s.label, 'handle': s.handle.trim()})
          .toList();
      final whatsappEntry = company.socials['whatsapp'];
      final whatsappHandle = (whatsappEntry != null && whatsappEntry.enabled && whatsappEntry.handle.trim().isNotEmpty)
          ? whatsappEntry.handle.trim()
          : null;

      final now = DateTime.now();
      final expiresAt = now.add(Duration(days: validadeDias.clamp(1, 365)));

      final payload = <String, dynamic>{
        'id': quoteId,
        'workspaceId': wsId,
        'vendaId': vendaId,
        'codigoOrcamento': codigoOrcamento,
        'createdByUid': uid,
        'projeto': projeto.trim().isEmpty ? 'Projeto 3D' : projeto.trim(),
        'clienteNome': (clienteNome != null &&
                clienteNome.trim().isNotEmpty &&
                !clienteNome.toLowerCase().contains('avulso'))
            ? clienteNome.trim()
            : null,
        'materiaisResumo': materiaisResumo.trim(),
        'pesoGramas': pesoGramas != null && pesoGramas > 0 ? double.parse(pesoGramas.toStringAsFixed(2)) : null,
        'tempoMinutos': tempoMinutos,
        'valorFinal': double.parse(valorFinal.toStringAsFixed(2)),
        if (valorOriginalSemDesconto != null && valorOriginalSemDesconto > valorFinal)
          'valorOriginalSemDesconto': double.parse(valorOriginalSemDesconto.toStringAsFixed(2)),
        if (kitItems.isNotEmpty)
          'kitItems': kitItems.map((e) => e.toMap()).toList(),
        'quantidadePecas': (isCatalogItem && kitItems.isEmpty) ? 1 : quantidadePecas.clamp(1, 9999),
        'valorUnitario': (isCatalogItem && kitItems.isEmpty)
            ? null
            : ((valorUnitario != null && quantidadePecas > 1)
                ? double.parse(valorUnitario.toStringAsFixed(2))
                : null),
        if (isCatalogItem) 'isCatalogItem': true,
        'estoqueDisponivel': ?estoqueDisponivel,
        'alturaMm': (alturaMm != null && alturaMm > 0) ? double.parse(alturaMm.toStringAsFixed(1)) : null,
        'canalNome': canalNome,
        'formaPagamento': formaPagamento,
        'validadeDias': validadeDias.clamp(1, 365),
        'createdAtIso': now.toIso8601String(),
        'expiresAt': Timestamp.fromDate(expiresAt),
        'thumbnailBase64': ImagePasteService.encodeBase64IfValid(safeThumb, maxBytes: 340000),
        'empresaNome': company.empresaNome,
        'empresaLogoBase64': ImagePasteService.encodeBase64IfValid(safeLogo, maxBytes: 180000),
        'empresaWhatsApp': whatsappHandle,
        if (company.pixChave.trim().isNotEmpty) 'empresaPixChave': company.pixChave.trim(),
        if (company.pixCidade.trim().isNotEmpty) 'empresaPixCidade': company.pixCidade.trim(),
        if (company.infinitePayHandle.trim().isNotEmpty)
          'empresaInfinitePay': company.infinitePayHandle.trim(),
        'empresaRedes': activeSocials,
        'status': initialStatus.toUpperCase(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance
          .collection('public_quotes')
          .doc(quoteId)
          .set(payload, SetOptions(merge: true));

      if (vendaId != null && vendaId.trim().isNotEmpty) {
        final venda = await DbHelper.getById('vendas', vendaId);
        if (venda != null && venda['publicQuoteId'] != quoteId) {
          final updated = Map<String, dynamic>.from(venda);
          updated['publicQuoteId'] = quoteId;
          final thumbB64 = payload['thumbnailBase64'];
          if (thumbB64 is String && thumbB64.isNotEmpty && (updated['thumbnailBase64'] ?? '').toString().isEmpty) {
            updated['thumbnailBase64'] = thumbB64;
          }
          await DbHelper.update('vendas', updated, vendaId);
          CloudSyncService.dataVersion.value++;
        }
        await CloudSyncService.refreshPublicQuoteListeners();
      }

      final readyToBuy = isCatalogItem && (estoqueDisponivel ?? 0) >= quantidadePecas;
      return PublishedPublicQuote(
        url: buildInteractiveUrl(quoteId, isReadyToBuy: readyToBuy),
        publicQuoteId: quoteId,
        isInteractiveCloud: true,
      );
    } catch (e) {
      debugPrint('Aviso ao publicar proposta interativa no Firestore: $e');
      return null;
    }
  }

  /// Carrega uma proposta pública pelo ID curto (`/orcamento?id=Q7K4M9P2`).
  static Future<PublicQuoteData?> fetchById(String quoteId) async {
    final cleaned = quoteId.trim();
    if (cleaned.isEmpty || !AuthService.isFirebaseReady) return null;
    try {
      final snap = await FirebaseFirestore.instance.collection('public_quotes').doc(cleaned).get();
      if (!snap.exists || snap.data() == null) return null;
      return PublicQuoteData.fromFirestoreDoc(snap.id, snap.data()!);
    } catch (e) {
      debugPrint('Aviso ao carregar proposta pública ($cleaned): $e');
      return null;
    }
  }

  /// Registra a aprovação ou recusa do cliente (sem login!) direto no documento público.
  static Future<String?> submitClientDecision({
    required String quoteId,
    required bool approved,
    String? clientName,
    String? note,
  }) async {
    final cleaned = quoteId.trim();
    if (cleaned.isEmpty || !AuthService.isFirebaseReady) {
      return 'Conexão com o servidor indisponível.';
    }
    try {
      await FirebaseFirestore.instance.collection('public_quotes').doc(cleaned).update({
        'status': approved ? 'APROVADO' : 'RECUSADO',
        'clientDecisionAt': FieldValue.serverTimestamp(),
        'clientDecisionBy': (clientName ?? '').trim(),
        'clientDecisionNote': (note ?? '').trim(),
      });
      return null;
    } catch (e) {
      debugPrint('Erro ao enviar decisão do cliente ($cleaned): $e');
      return 'Não foi possível registrar sua resposta. Talvez este orçamento já tenha sido respondido.';
    }
  }

  /// Mantém o status da proposta pública sincronizado quando o gestor altera no ERP.
  static Future<void> syncStatusFromErp(String? publicQuoteId, String newStatus) async {
    if (publicQuoteId == null ||
        publicQuoteId.trim().isEmpty ||
        !CloudSyncService.isCloudEnabledForUser ||
        !CloudSyncService.canEditCurrentWorkspace) {
      return;
    }
    try {
      await FirebaseFirestore.instance.collection('public_quotes').doc(publicQuoteId.trim()).update({
        'status': newStatus.toUpperCase(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Aviso ao sincronizar status ERP → proposta pública: $e');
    }
  }

  /// Renova a validade de uma proposta pública vencida, reativando o mesmo link no Firestore.
  static Future<void> renewPublicQuote(
    String? publicQuoteId, {
    required int validadeDias,
  }) async {
    if (publicQuoteId == null ||
        publicQuoteId.trim().isEmpty ||
        !CloudSyncService.isCloudEnabledForUser ||
        !CloudSyncService.canEditCurrentWorkspace) {
      return;
    }
    try {
      final now = DateTime.now();
      final newExpires = now.add(Duration(days: validadeDias.clamp(1, 365)));
      await FirebaseFirestore.instance.collection('public_quotes').doc(publicQuoteId.trim()).update({
        'status': 'PENDENTE',
        'validadeDias': validadeDias.clamp(1, 365),
        'expiresAt': Timestamp.fromDate(newExpires),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Aviso ao renovar proposta pública ($publicQuoteId): $e');
    }
  }
}
