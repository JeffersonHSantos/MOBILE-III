import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:url_launcher/url_launcher.dart';
import '../widgets/app_ui.dart';
import 'company_settings_service.dart';
import 'image_paste_service.dart';
import 'pdf_share_service.dart';
import 'pdf_share_stub.dart' if (dart.library.js_interop) 'pdf_share_web.dart';
import 'pix_service.dart';
import 'public_quote_service.dart';

class QuoteExportData {
  final String projeto;
  final String materiaisResumo;
  final int tempoMinutos;
  final double valorFinal;
  final double? valorOriginalSemDesconto;
  final List<PublicQuoteKitItem> kitItems;
  final String canalNome;
  final String formaPagamento;
  final int validadeDias;
  final int quantidadePecas;
  final double? valorUnitario;
  final double? alturaMm;
  final double? pesoGramas;
  final Uint8List? thumbnailBytes;
  final String? vendaId;
  final String? codigoOrcamento;
  final String? clienteNome;
  final String? clienteTelefoneWhatsapp;
  final String? publicQuoteId;
  final String statusOrcamento;
  final bool isCatalogItem;
  final int? estoqueDisponivel;

  const QuoteExportData({
    required this.projeto,
    required this.materiaisResumo,
    required this.tempoMinutos,
    required this.valorFinal,
    this.valorOriginalSemDesconto,
    this.kitItems = const [],
    required this.canalNome,
    required this.formaPagamento,
    this.validadeDias = 15,
    this.quantidadePecas = 1,
    this.valorUnitario,
    this.alturaMm,
    this.pesoGramas,
    this.thumbnailBytes,
    this.vendaId,
    this.codigoOrcamento,
    this.clienteNome,
    this.clienteTelefoneWhatsapp,
    this.publicQuoteId,
    this.statusOrcamento = 'PENDENTE',
    this.isCatalogItem = false,
    this.estoqueDisponivel,
  });

  QuoteExportData copyWith({
    String? vendaId,
    String? codigoOrcamento,
    String? publicQuoteId,
    String? clienteNome,
    String? clienteTelefoneWhatsapp,
    Uint8List? thumbnailBytes,
    bool? isCatalogItem,
    int? estoqueDisponivel,
  }) {
    return QuoteExportData(
      projeto: projeto,
      materiaisResumo: materiaisResumo,
      tempoMinutos: tempoMinutos,
      valorFinal: valorFinal,
      valorOriginalSemDesconto: valorOriginalSemDesconto,
      kitItems: kitItems,
      canalNome: canalNome,
      formaPagamento: formaPagamento,
      validadeDias: validadeDias,
      quantidadePecas: quantidadePecas,
      valorUnitario: valorUnitario,
      alturaMm: alturaMm,
      pesoGramas: pesoGramas,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      vendaId: vendaId ?? this.vendaId,
      codigoOrcamento: codigoOrcamento ?? this.codigoOrcamento,
      clienteNome: clienteNome ?? this.clienteNome,
      clienteTelefoneWhatsapp: clienteTelefoneWhatsapp ?? this.clienteTelefoneWhatsapp,
      publicQuoteId: publicQuoteId ?? this.publicQuoteId,
      statusOrcamento: statusOrcamento,
      isCatalogItem: isCatalogItem ?? this.isCatalogItem,
      estoqueDisponivel: estoqueDisponivel ?? this.estoqueDisponivel,
    );
  }

  /// Verdadeiro quando o compartilhamento é de uma peça individual do catálogo
  /// (nunca deve exibir quantidade de lote nem valor total de lote — apenas o preço unitário e o estoque).
  bool get isSingleCatalogOffer => isCatalogItem && kitItems.isEmpty;

  String? get estoqueResumoTexto {
    final est = estoqueDisponivel;
    if (est == null) return null;
    if (est <= 0) return 'Sob encomenda (sem estoque no momento)';
    if (est == 1) return '1 unidade disponível (última unidade!)';
    if (est <= 3) return '$est unidades disponíveis (últimas unidades!)';
    return '$est unidades disponíveis (pronta entrega)';
  }

  String? get estoqueBadgeCurto {
    final est = estoqueDisponivel;
    if (est == null) return null;
    if (est <= 0) return 'Sob encomenda';
    if (est == 1) return 'Última unidade em estoque!';
    if (est <= 3) return 'Últimas $est un em estoque!';
    return 'Em estoque: $est un';
  }

  String? get alturaFormatadaCm {
    if (alturaMm == null || alturaMm! <= 0) return null;
    final cm = alturaMm! / 10.0;
    return '${cm.toStringAsFixed(1).replaceAll('.', ',')} cm';
  }
}

class QuoteExportService {
  static final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  static String _formatTempo(int minutos) {
    final h = minutos ~/ 60;
    final m = minutos % 60;
    if (h == 0) return '$m min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}min';
  }

  /// Sanitiza caracteres fora da tabela WinAnsi/Latin-1 da fonte padrão Helvetica do PDF.
  static String _pdfSafe(String text) {
    return text
        .replaceAll('•', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('…', '...')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'[^\x20-\x7E\xA0-\xFF\n]'), '');
  }

  /// Gera mensagem comercial para o cliente (sem expor custos internos/margem).
  static String buildWhatsAppMessage(QuoteExportData data) {
    final tempo = _formatTempo(data.tempoMinutos);
    final valor = _currency.format(data.valorFinal);
    final isCatalogSingle = data.isSingleCatalogOffer;
    final linhaQtd = (!isCatalogSingle && data.quantidadePecas > 1)
        ? '\n*Quantidade:* ${data.quantidadePecas} unidades'
            '${data.valorUnitario != null ? " (${_currency.format(data.valorUnitario!)} / un)" : ""}'
        : '';
    final linhaEstoque = data.estoqueResumoTexto != null
        ? '\n*Estoque:* ${data.estoqueResumoTexto}'
        : '';
    final alturaCm = data.alturaFormatadaCm;
    final linhaTamanho = alturaCm != null ? '\n*Tamanho aproximado (altura):* $alturaCm' : '';
    final linhasKit = data.kitItems.isNotEmpty
        ? '\n*Itens do Conjunto:*\n${data.kitItems.map((i) => '  • ${i.quantidade}x ${i.nome}').join('\n')}'
        : '';
    final linhaDesconto = (data.valorOriginalSemDesconto != null &&
            data.valorOriginalSemDesconto! > data.valorFinal + 0.01)
        ? '\n*De:* ~${_currency.format(data.valorOriginalSemDesconto!)}~ (Economia de ${_currency.format(data.valorOriginalSemDesconto! - data.valorFinal)})'
        : '';
    final mostrarTempo = data.tempoMinutos > 0 &&
        !(isCatalogSingle && (data.estoqueDisponivel ?? 0) > 0);
    final linhaTempo = mostrarTempo ? '\n*Tempo estimado de produção:* $tempo' : '';
    final tituloHeader = isCatalogSingle
        ? '*CATÁLOGO DE IMPRESSÃO 3D*'
        : '*ORÇAMENTO DE IMPRESSÃO 3D*';
    final labelValor = isCatalogSingle ? '*Valor:*' : '*Valor Final:*';
    final codigoLimpo = (data.codigoOrcamento ?? '').trim();
    final linhaCodigo = codigoLimpo.isNotEmpty ? '*Código:* $codigoLimpo\n' : '';

    return '''$tituloHeader
━━━━━━━━━━━━━━━━━━━━
$linhaCodigo*Projeto:* ${data.projeto}$linhasKit$linhaQtd$linhaEstoque$linhaTamanho
*Material/Cores:* ${data.materiaisResumo.isEmpty ? 'Conforme especificação' : data.materiaisResumo}$linhaTempo
*Forma de pagamento:* ${data.formaPagamento} (${data.canalNome})
━━━━━━━━━━━━━━━━━━━━$linhaDesconto
$labelValor $valor
_Validade do orçamento: ${data.validadeDias} dias._''';
  }

  /// Gera a mensagem comercial completa do WhatsApp seguida diretamente pelo link do orçamento.
  /// Usada tanto no modo **ORÇAMENTO COMPLETO** (com a foto do produto) quanto no envio do **.PDF**.
  static String buildCompleteWhatsAppMessage(
    QuoteExportData data, {
    String? link,
  }) {
    final base = buildWhatsAppMessage(data);
    final cleanLink = (link ?? '').trim();
    if (cleanLink.isEmpty) return base;
    return '$base\n$cleanLink';
  }

  static String _safeFileSlug(String projeto) {
    final safeName = projeto
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return safeName.isEmpty ? 'projeto_3d' : safeName;
  }

  static Future<void> _copyToClipboardSafe(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }

  static Future<T> _runWithPreparationDialog<T>(
    BuildContext context,
    String label,
    Future<T> Function() task,
  ) async {
    BuildContext? dialogCtx;
    ModalRoute<dynamic>? dialogRoute;
    bool finished = false;

    void dismissDialog() {
      final ctx = dialogCtx;
      final route = dialogRoute;
      dialogCtx = null;
      dialogRoute = null;
      if (ctx != null && ctx.mounted) {
        if (route != null && route.isActive) {
          Navigator.of(ctx).removeRoute(route);
        } else if (Navigator.of(ctx).canPop()) {
          Navigator.of(ctx).pop();
        }
      }
    }

    // Só exibe o indicador se a preparação demorar mais de 180ms (evita piscar e race em cache/offline).
    final timer = Timer(const Duration(milliseconds: 180), () {
      if (finished || !context.mounted) return;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          final route = ModalRoute.of(ctx);
          if (finished) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted && route != null && route.isActive) {
                Navigator.of(ctx).removeRoute(route);
              }
            });
            return const SizedBox.shrink();
          }
          dialogCtx = ctx;
          dialogRoute = route;
          return PopScope(
            canPop: false,
            child: AlertDialog(
              content: Row(
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    });

    try {
      return await task();
    } finally {
      finished = true;
      timer.cancel();
      dismissDialog();
    }
  }

  static Future<({
    QuoteExportData data,
    String link,
    bool isInteractive,
    bool autoSavedPending,
  })> _prepareQuoteAndLink(
    QuoteExportData data, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
    bool publishInteractive = true,
  }) async {
    var effectiveData = data;
    bool autoSavedPending = false;
    if (onPrepareInteractiveLink != null) {
      try {
        final prepared = await onPrepareInteractiveLink();
        autoSavedPending = data.vendaId == null && prepared.vendaId != null;
        effectiveData = prepared;
      } catch (_) {}
    }

    PublishedPublicQuote? published;
    if (publishInteractive) {
      published = await PublicQuoteService.publishInteractiveQuote(
        projeto: effectiveData.projeto,
        materiaisResumo: effectiveData.materiaisResumo,
        tempoMinutos: effectiveData.tempoMinutos,
        valorFinal: effectiveData.valorFinal,
        valorOriginalSemDesconto: effectiveData.valorOriginalSemDesconto,
        kitItems: effectiveData.kitItems,
        canalNome: effectiveData.canalNome,
        formaPagamento: effectiveData.formaPagamento,
        validadeDias: effectiveData.validadeDias,
        quantidadePecas: effectiveData.isSingleCatalogOffer ? 1 : effectiveData.quantidadePecas,
        valorUnitario: effectiveData.isSingleCatalogOffer ? null : effectiveData.valorUnitario,
        alturaMm: effectiveData.alturaMm,
        pesoGramas: effectiveData.isSingleCatalogOffer ? null : effectiveData.pesoGramas,
        thumbnailBytes: effectiveData.thumbnailBytes,
        vendaId: effectiveData.vendaId,
        codigoOrcamento: effectiveData.codigoOrcamento,
        clienteNome: effectiveData.clienteNome,
        existingPublicQuoteId: effectiveData.publicQuoteId,
        initialStatus: effectiveData.statusOrcamento,
        isCatalogItem: effectiveData.isCatalogItem,
        estoqueDisponivel: effectiveData.estoqueDisponivel,
      );
    }

    if (published != null && published.publicQuoteId != null) {
      effectiveData = effectiveData.copyWith(publicQuoteId: published.publicQuoteId);
    }

    final existingId = (effectiveData.publicQuoteId ?? '').trim();
    final bool isInteractive =
        (published != null && published.isInteractiveCloud) || existingId.isNotEmpty;

    final String link;
    if (published != null) {
      link = published.url;
    } else if (existingId.isNotEmpty) {
      final readyToBuy = effectiveData.isCatalogItem &&
          (effectiveData.estoqueDisponivel ?? 0) >= effectiveData.quantidadePecas;
      link = PublicQuoteService.buildInteractiveUrl(
        existingId,
        isReadyToBuy: readyToBuy,
      );
    } else {
      link = buildShareableLink(effectiveData);
    }

    return (
      data: effectiveData,
      link: link,
      isInteractive: isInteractive,
      autoSavedPending: autoSavedPending,
    );
  }

  /// Abre WhatsApp Web/App com a mensagem pronta e copia para área de transferência como fallback.
  static Future<void> shareViaWhatsApp(
    BuildContext context,
    QuoteExportData data,
  ) async {
    final msg = buildWhatsAppMessage(data);
    await Clipboard.setData(ClipboardData(text: msg));

    final phone = PublicQuoteService.normalizeWhatsAppDigits(data.clienteTelefoneWhatsapp);
    final uri = PdfShareService.buildWhatsAppMessageUri(
      message: msg,
      whatsAppPhoneDigits: phone,
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          launched
              ? 'WhatsApp aberto com o orçamento (texto também copiado)!'
              : 'Orçamento copiado! Cole no WhatsApp para enviar ao cliente.',
        ),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
  }

  /// **ORÇAMENTO COMPLETO**: publica/resolve o link interativo, monta a mensagem completa
  /// do WhatsApp + link e entrega **Foto do produto + Mensagem + Link** juntos para o WhatsApp.
  static Future<void> shareCompleteBudget(
    BuildContext context,
    QuoteExportData data, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
    bool showLoadingDialog = true,
  }) async {
    Future<({
      QuoteExportData data,
      String link,
      bool isInteractive,
      bool autoSavedPending,
    })> prepareTask() => _prepareQuoteAndLink(
          data,
          onPrepareInteractiveLink: onPrepareInteractiveLink,
          publishInteractive: true,
        );

    final prepared = showLoadingDialog
        ? await _runWithPreparationDialog(
            context,
            'Preparando orçamento completo...',
            prepareTask,
          )
        : await prepareTask();

    final effectiveData = prepared.data;
    final link = prepared.link;
    final completeMessage = buildCompleteWhatsAppMessage(effectiveData, link: link);
    final phoneDigits =
        PublicQuoteService.normalizeWhatsAppDigits(effectiveData.clienteTelefoneWhatsapp);

    unawaited(_copyToClipboardSafe(completeMessage));

    if (!context.mounted) return;

    Uint8List? currentPhoto = effectiveData.thumbnailBytes;
    final codLimpo = (effectiveData.codigoOrcamento ?? '').trim();
    final codPrefix = codLimpo.isNotEmpty ? '$codLimpo • ' : '';
    final shareTitle = 'Orçamento — $codPrefix${effectiveData.projeto}';
    final directImageShare = PdfShareService.supportsDirectImageShare;
    final supportsCopyPhoto = PdfShareService.supportsClipboardImageWrite;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (modalCtx, setSheetState) {
          final isDark = Theme.of(modalCtx).brightness == Brightness.dark;
          final boxBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
          final boxBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
          final hasPhoto = currentPhoto != null && currentPhoto!.isNotEmpty;
          final mediaInfo =
              hasPhoto ? PdfShareService.detectImageMediaInfo(currentPhoto!) : null;
          final photoFileName = hasPhoto
              ? 'foto_${_safeFileSlug(effectiveData.projeto)}.${mediaInfo!.extension}'
              : '';

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.auto_awesome_rounded,
                          color: Color(0xFF16A34A),
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ORÇAMENTO COMPLETO',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$codPrefix${effectiveData.projeto} • ${_currency.format(effectiveData.valorFinal)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: modalCtx.appTextSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (prepared.isInteractive) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.38),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(Icons.bolt_rounded, size: 15, color: Color(0xFF10B981)),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              prepared.autoSavedPending && codLimpo.isNotEmpty
                                  ? 'Salvo automaticamente em Orçamentos como $codLimpo! O link já permite aprovar/recusar ao vivo.'
                                  : 'Link interativo incluído! O cliente vê os detalhes e pode aprovar ou recusar ao vivo.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // CARD DA FOTO DO PRODUTO
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: boxBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: hasPhoto
                            ? const Color(0xFF16A34A).withValues(alpha: 0.45)
                            : boxBorder,
                      ),
                    ),
                    child: hasPhoto
                        ? Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  currentPhoto!,
                                  width: 58,
                                  height: 58,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 58,
                                    height: 58,
                                    color: boxBorder.withValues(alpha: 0.35),
                                    child: const Icon(Icons.image_outlined, size: 24),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Foto do produto anexada',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$photoFileName • ${PdfShareService.formatByteSize(currentPhoto!.length)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: modalCtx.appTextSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: const Key('btn_complete_trocar_foto'),
                                tooltip: 'Trocar foto',
                                onPressed: () async {
                                  final picked = await ImagePasteService.pickImageFromGallery();
                                  if (picked != null && picked.isNotEmpty && modalCtx.mounted) {
                                    setSheetState(() => currentPhoto = picked);
                                  }
                                },
                                icon: const Icon(Icons.photo_library_outlined, size: 19),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  color: Color(0xFFF59E0B),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Sem foto anexada neste orçamento',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Adicione uma foto agora ou envie só mensagem + link.',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: modalCtx.appTextSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                key: const Key('btn_complete_anexar_foto'),
                                onPressed: () async {
                                  final picked = await ImagePasteService.pickImageFromGallery();
                                  if (picked != null && picked.isNotEmpty && modalCtx.mounted) {
                                    setSheetState(() => currentPhoto = picked);
                                  }
                                },
                                child: const Text('Anexar'),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Mensagem + Link que serão enviados:',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: modalCtx.appTextSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 150),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: boxBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: boxBorder),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        completeMessage,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    key: const Key('btn_complete_enviar_whatsapp'),
                    onPressed: () async {
                      if (hasPhoto && directImageShare) {
                        // IMPORTANTE: shareMediaToApps DEVE ser o primeiro await no toque para
                        // preservar a ativação do gesto exigida pelo Web Share API mobile.
                        final photoBytes = currentPhoto!;
                        final outcome = await PdfShareService.shareMediaToApps(
                          bytes: photoBytes,
                          fileName: photoFileName,
                          mimeType: mediaInfo!.mimeType,
                          title: shareTitle,
                          text: completeMessage,
                        );
                        try {
                          await Clipboard.setData(ClipboardData(text: completeMessage));
                        } catch (_) {}
                        if (!sheetCtx.mounted) return;
                        if (outcome == PlatformPdfShareOutcome.shared) {
                          Navigator.pop(sheetCtx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Orçamento completo enviado (foto + mensagem + link)!',
                                ),
                                backgroundColor: Color(0xFF16A34A),
                              ),
                            );
                          }
                          return;
                        }
                        if (outcome == PlatformPdfShareOutcome.sharedFileOnly) {
                          Navigator.pop(sheetCtx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: const Text(
                                  'Foto enviada! A mensagem + link foram copiados — cole na conversa ou abra o WhatsApp.',
                                ),
                                backgroundColor: AppColors.info,
                                action: SnackBarAction(
                                  label: 'Abrir WhatsApp',
                                  textColor: Colors.white,
                                  onPressed: () {
                                    final uri = PdfShareService.buildWhatsAppMessageUri(
                                      message: completeMessage,
                                      whatsAppPhoneDigits: phoneDigits,
                                    );
                                    launchUrl(uri, mode: LaunchMode.externalApplication);
                                  },
                                ),
                              ),
                            );
                          }
                          return;
                        }
                        if (outcome == PlatformPdfShareOutcome.cancelled) {
                          return;
                        }
                        // Fallback se navegador retornou unsupported -> segue fluxo desktop abaixo
                      }

                      if (hasPhoto) {
                        await PdfShareService.downloadFile(
                          bytes: currentPhoto!,
                          fileName: photoFileName,
                          mimeType: mediaInfo!.mimeType,
                        );
                      }
                      await Clipboard.setData(ClipboardData(text: completeMessage));
                      final uri = PdfShareService.buildWhatsAppMessageUri(
                        message: completeMessage,
                        whatsAppPhoneDigits: phoneDigits,
                      );
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                      if (!sheetCtx.mounted) return;
                      Navigator.pop(sheetCtx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              hasPhoto
                                  ? 'Foto baixada e WhatsApp aberto com a mensagem + link! Basta anexar a foto na conversa.'
                                  : 'WhatsApp aberto com a mensagem completa + link!',
                            ),
                            backgroundColor: const Color(0xFF16A34A),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.chat_rounded, size: 19),
                    label: Text(
                      hasPhoto
                          ? (directImageShare
                              ? 'Enviar no WhatsApp (Foto + Mensagem + Link)'
                              : 'Abrir WhatsApp + Baixar Foto')
                          : 'Enviar no WhatsApp (Mensagem + Link)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('btn_complete_copiar_texto'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: completeMessage));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Mensagem + link copiados!'),
                                backgroundColor: Color(0xFF0284C7),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('Copiar Texto', style: TextStyle(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                          ),
                        ),
                      ),
                      if (hasPhoto && supportsCopyPhoto) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('btn_complete_copiar_foto'),
                            onPressed: () async {
                              final copied = await PdfShareService.copyImageToClipboard(
                                bytes: currentPhoto!,
                                mimeType: mediaInfo!.mimeType,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    copied
                                        ? 'Foto copiada! Cole com Ctrl+V direto no WhatsApp Web.'
                                        : 'Não foi possível copiar a foto. Use "Baixar Foto".',
                                  ),
                                  backgroundColor: copied ? AppColors.success : AppColors.warning,
                                ),
                              );
                            },
                            icon: const Icon(Icons.image_outlined, size: 16),
                            label: const Text('Copiar Foto', style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                            ),
                          ),
                        ),
                      ],
                      if (hasPhoto) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('btn_complete_baixar_foto'),
                            onPressed: () async {
                              await PdfShareService.downloadFile(
                                bytes: currentPhoto!,
                                fileName: photoFileName,
                                mimeType: mediaInfo!.mimeType,
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Foto "$photoFileName" baixada!'),
                                  backgroundColor: AppColors.primary,
                                ),
                              );
                            },
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text('Baixar Foto', style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (hasPhoto && directImageShare) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const Key('btn_complete_abrir_wa'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: completeMessage));
                        final uri = PdfShareService.buildWhatsAppMessageUri(
                          message: completeMessage,
                          whatsAppPhoneDigits: phoneDigits,
                        );
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text(
                        'Abrir WhatsApp só com a mensagem + link',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                  if (kIsWeb && !directImageShare && hasPhoto) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Dica: no celular (Android/iOS), o botão verde envia a foto + mensagem + link juntos no WhatsApp. No computador, use "Copiar Foto" e cole com Ctrl+V no WhatsApp Web!',
                      style: TextStyle(
                        fontSize: 11,
                        color: modalCtx.appTextSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Gera link compartilhável com os dados públicos do orçamento (fallback offline).
  static String buildShareableLink(QuoteExportData data) {
    final isCatalogSingle = data.isSingleCatalogOffer;
    final payload = {
      'p': data.projeto,
      if (data.codigoOrcamento != null && data.codigoOrcamento!.trim().isNotEmpty)
        'c': data.codigoOrcamento!.trim(),
      'm': data.materiaisResumo,
      't': data.tempoMinutos,
      'v': double.parse(data.valorFinal.toStringAsFixed(2)),
      if (!isCatalogSingle && data.quantidadePecas > 1) 'q': data.quantidadePecas,
      if (!isCatalogSingle && data.valorUnitario != null && data.quantidadePecas > 1)
        'vu': double.parse(data.valorUnitario!.toStringAsFixed(2)),
      if (data.isCatalogItem) 'cat': 1,
      if (data.estoqueDisponivel != null) 'est': data.estoqueDisponivel,
      if (data.alturaMm != null && data.alturaMm! > 0)
        'h': double.parse(data.alturaMm!.toStringAsFixed(1)),
      if (!isCatalogSingle && data.pesoGramas != null && data.pesoGramas! > 0)
        'g': double.parse(data.pesoGramas!.toStringAsFixed(2)),
      'fp': data.formaPagamento,
      'val': data.validadeDias,
      'exp': DateTime.now().add(Duration(days: data.validadeDias.clamp(1, 365))).toIso8601String(),
    };
    final encoded = base64Url.encode(utf8.encode(jsonEncode(payload)));
    return 'https://mobile-iii-3d.web.app/orcamento?q=$encoded';
  }

  /// Copia e exibe o link compartilhável do orçamento ao cliente.
  /// Quando conectado ao Firebase, publica uma proposta interativa curta (`/orcamento?id=...`)
  /// com foto da peça e botões Aprovar/Recusar sincronizados com o ERP.
  static Future<void> shareViaLink(
    BuildContext context,
    QuoteExportData data, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
  }) async {
    final prepared = await _prepareQuoteAndLink(
      data,
      onPrepareInteractiveLink: onPrepareInteractiveLink,
      publishInteractive: true,
    );
    final effectiveData = prepared.data;
    final autoSavedPending = prepared.autoSavedPending;
    final isInteractive = prepared.isInteractive;
    final link = prepared.link;
    await Clipboard.setData(ClipboardData(text: link));

    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final subtitleColor = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
        final boxBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
        final boxBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
        final linkTextColor = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0F172A);
        final summaryColor = isDark ? Colors.white : const Color(0xFF1E1B4B);

        return AlertDialog(
          title: Row(
            children: [
              Icon(
                isInteractive ? Icons.verified_rounded : Icons.link_rounded,
                color: isInteractive ? const Color(0xFF10B981) : const Color(0xFF22D3EE),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(isInteractive ? 'Link Interativo do Orçamento' : 'Link do Orçamento'),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isInteractive) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(Icons.bolt_rounded, size: 16, color: Color(0xFF10B981)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          autoSavedPending && effectiveData.codigoOrcamento != null
                              ? 'Salvo automaticamente em Orçamentos (Pendentes) como ${effectiveData.codigoOrcamento}! Quando o cliente aprovar ou recusar, o status muda sozinho.'
                              : 'Com foto, marca do estúdio e botões Aprovar/Recusar sincronizados ao vivo!',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Link copiado para a área de transferência. Apenas os dados comerciais finais são exibidos ao cliente:',
                style: TextStyle(fontSize: 13, color: subtitleColor),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: boxBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: boxBorder),
                ),
                child: SelectableText(
                  link,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: linkTextColor,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Resumo: ${(effectiveData.codigoOrcamento ?? '').trim().isNotEmpty ? '${effectiveData.codigoOrcamento!.trim()} • ' : ''}${effectiveData.projeto} • ${_currency.format(effectiveData.valorFinal)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: summaryColor,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Link copiado novamente!'),
                      backgroundColor: Color(0xFF0284C7),
                    ),
                  );
                }
              },
              child: const Text('Copiar & Fechar'),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                final estoqueTag = effectiveData.estoqueBadgeCurto != null
                    ? ' • ${effectiveData.estoqueBadgeCurto}'
                    : '';
                final codLimpo = (effectiveData.codigoOrcamento ?? '').trim();
                final codTag = codLimpo.isNotEmpty ? ' *$codLimpo*' : '';
                final waText = effectiveData.isSingleCatalogOffer
                    ? 'Olá! Segue o link do produto$codTag (*${effectiveData.projeto}* — ${_currency.format(effectiveData.valorFinal)}$estoqueTag):\n$link\n\nVocê pode visualizar os detalhes e confirmar direto pelo link!'
                    : 'Olá! Segue a proposta interativa do seu orçamento$codTag de impressão 3D (*${effectiveData.projeto}* — ${_currency.format(effectiveData.valorFinal)}):\n$link\n\nVocê pode visualizar os detalhes e aprovar direto pelo link!';
                final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(waText)}');
                await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              icon: const Icon(Icons.chat_rounded, size: 17),
              label: const Text('Enviar no WhatsApp'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Gera os bytes do PDF comercial executivo (testável isoladamente).
  static Future<Uint8List> buildPdfBytes(
    QuoteExportData data, {
    String? overrideCompanyName,
    Uint8List? overrideCompanyLogoBytes,
    List<Map<String, String>>? overrideSocials,
    String? overridePixChave,
    String? overridePixCidade,
    String? overrideInfinitePay,
  }) async {
    final company = await CompanySettingsService.load();
    final pixChave = (overridePixChave != null && overridePixChave.trim().isNotEmpty)
        ? overridePixChave.trim()
        : company.pixChave.trim();
    final pixCidade = (overridePixCidade != null && overridePixCidade.trim().isNotEmpty)
        ? overridePixCidade.trim()
        : company.pixCidade.trim();
    final infinitePayHandle = (overrideInfinitePay != null && overrideInfinitePay.trim().isNotEmpty)
        ? overrideInfinitePay.trim()
        : company.infinitePayHandle.trim();
    final empresaNome = (overrideCompanyName != null && overrideCompanyName.trim().isNotEmpty)
        ? overrideCompanyName.trim()
        : company.empresaNome;
    final logoBytes = overrideCompanyLogoBytes ?? company.logoBytes;
    final activeSocialsList = overrideSocials ??
        company.activeSocials
            .map((s) => {'key': s.key, 'label': s.label, 'handle': s.handle.trim()})
            .toList();

    final doc = pw.Document();
    final agora = DateFormat('dd/MM/yyyy').format(DateTime.now());
    final horaAgora = DateFormat('HH:mm').format(DateTime.now());
    final validade = DateFormat('dd/MM/yyyy')
        .format(DateTime.now().add(Duration(days: data.validadeDias)));

    pw.MemoryImage? logoImage;
    if (logoBytes != null && logoBytes.isNotEmpty) {
      try {
        logoImage = pw.MemoryImage(logoBytes);
      } catch (_) {
        logoImage = null;
      }
    }
    pw.MemoryImage? thumbImage;
    if (data.thumbnailBytes != null && data.thumbnailBytes!.isNotEmpty) {
      try {
        thumbImage = pw.MemoryImage(data.thumbnailBytes!);
      } catch (_) {
        thumbImage = null;
      }
    }

    final navy = PdfColor.fromHex('#0F172A');
    final slateDark = PdfColor.fromHex('#1E293B');
    final indigo = PdfColor.fromHex('#4F46E5');
    final indigoSoft = PdfColor.fromHex('#EEF2FF');
    final cyan = PdfColor.fromHex('#06B6D4');
    final cyanBright = PdfColor.fromHex('#22D3EE');
    final emerald = PdfColor.fromHex('#10B981');
    final surface = PdfColor.fromHex('#F8FAFC');
    final surfaceAlt = PdfColor.fromHex('#F1F5F9');
    final border = PdfColor.fromHex('#E2E8F0');
    final textPrimary = PdfColor.fromHex('#0F172A');
    final textMuted = PdfColor.fromHex('#64748B');

    final hasDiscount = data.valorOriginalSemDesconto != null &&
        data.valorOriginalSemDesconto! > data.valorFinal + 0.01;
    final economia = hasDiscount ? (data.valorOriginalSemDesconto! - data.valorFinal) : 0.0;
    final isKit = data.kitItems.isNotEmpty;
    final isCatalogSingle = data.isSingleCatalogOffer;
    final clienteValido = data.clienteNome != null &&
        data.clienteNome!.trim().isNotEmpty &&
        !data.clienteNome!.toLowerCase().contains('avulso');

    final amberFg = PdfColor.fromHex('#B45309');
    final amberBg = PdfColor.fromHex('#FEF3C7');
    final emeraldFg = PdfColor.fromHex('#047857');
    final emeraldBg = PdfColor.fromHex('#D1FAE5');

    pw.Widget? buildStockBadge() {
      final badgeText = data.estoqueBadgeCurto;
      final est = data.estoqueDisponivel;
      if (badgeText == null || est == null) return null;
      if (est <= 0) {
        return _pdfBadge(_pdfSafe(badgeText), textMuted, surfaceAlt);
      }
      if (est <= 3) {
        return _pdfBadge(_pdfSafe(badgeText), amberFg, amberBg);
      }
      return _pdfBadge(_pdfSafe(badgeText), emeraldFg, emeraldBg);
    }

    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          buildBackground: logoImage != null
              ? (pw.Context ctx) => pw.FullPage(
                    ignoreMargins: true,
                    child: pw.Center(
                      child: pw.Opacity(
                        opacity: 0.045,
                        child: pw.Image(
                          logoImage!,
                          width: 260,
                          height: 260,
                          fit: pw.BoxFit.contain,
                        ),
                      ),
                    ),
                  )
              : null,
        ),
        footer: (pw.Context ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.SizedBox(height: 10),
            pw.Divider(color: border, thickness: 0.8),
            pw.SizedBox(height: 8),
            if (activeSocialsList.isNotEmpty) ...[
              pw.Wrap(
                spacing: 10,
                runSpacing: 6,
                children: activeSocialsList.map((s) {
                  return pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: pw.BoxDecoration(
                      color: surface,
                      borderRadius: pw.BorderRadius.circular(9),
                      border: pw.Border.all(color: border),
                    ),
                    child: pw.Row(
                      mainAxisSize: pw.MainAxisSize.min,
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.SvgImage(
                          svg: _socialSvgIcon(s['key'] ?? ''),
                          width: 11,
                          height: 11,
                        ),
                        pw.SizedBox(width: 4),
                        pw.Text(
                          _pdfSafe((s['handle'] ?? '').trim()),
                          style: pw.TextStyle(
                            fontSize: 8.8,
                            fontWeight: pw.FontWeight.bold,
                            color: slateDark,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              pw.SizedBox(height: 7),
            ],
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  _pdfSafe('$empresaNome - Orçamento válido por ${data.validadeDias} dias.'),
                  style: pw.TextStyle(fontSize: 8.5, color: textMuted),
                ),
                pw.Text(
                  'Emitido em $agora',
                  style: pw.TextStyle(fontSize: 8.5, color: textMuted),
                ),
              ],
            ),
          ],
        ),
        build: (pw.Context ctx) {
          final stockBadge = buildStockBadge();
          return [
            // 1. FAIXA SUPERIOR DE IDENTIDADE + CABEÇALHO EXECUTIVO
            pw.Container(
              decoration: pw.BoxDecoration(
                color: navy,
                borderRadius: pw.BorderRadius.circular(12),
              ),
              child: pw.ClipRRect(
                horizontalRadius: 12,
                verticalRadius: 12,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          flex: 3,
                          child: pw.Container(height: 5, color: indigo),
                        ),
                        pw.Expanded(
                          flex: 2,
                          child: pw.Container(height: 5, color: cyan),
                        ),
                      ],
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.fromLTRB(18, 16, 18, 16),
                      child: pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Expanded(
                            child: pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.center,
                              children: [
                                if (logoImage != null) ...[
                                  pw.Container(
                                    width: 48,
                                    height: 48,
                                    padding: const pw.EdgeInsets.all(4),
                                    decoration: pw.BoxDecoration(
                                      color: PdfColors.white,
                                      borderRadius: pw.BorderRadius.circular(10),
                                    ),
                                    child: pw.Center(
                                      child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                                    ),
                                  ),
                                  pw.SizedBox(width: 12),
                                ],
                                pw.Expanded(
                                  child: pw.Column(
                                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                                    children: [
                                      pw.Text(
                                        isKit
                                            ? 'PROPOSTA COMERCIAL - CONJUNTO 3D'
                                            : isCatalogSingle
                                                ? 'PRODUTO DO CATÁLOGO - IMPRESSÃO 3D'
                                                : 'PROPOSTA COMERCIAL - IMPRESSÃO 3D',
                                        style: pw.TextStyle(
                                          color: cyanBright,
                                          fontSize: 8.5,
                                          fontWeight: pw.FontWeight.bold,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                      pw.SizedBox(height: 3),
                                      pw.Text(
                                        _pdfSafe(empresaNome),
                                        style: pw.TextStyle(
                                          color: PdfColors.white,
                                          fontSize: 16,
                                          fontWeight: pw.FontWeight.bold,
                                        ),
                                      ),
                                      if (clienteValido) ...[
                                        pw.SizedBox(height: 2),
                                        pw.Text(
                                          _pdfSafe('Preparado para: ${data.clienteNome!.trim()}'),
                                          style: pw.TextStyle(
                                            color: PdfColor.fromHex('#C7D2FE'),
                                            fontSize: 9.5,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          pw.SizedBox(width: 12),
                          pw.Container(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: pw.BoxDecoration(
                              color: slateDark,
                              borderRadius: pw.BorderRadius.circular(8),
                              border: pw.Border.all(color: PdfColor.fromHex('#334155')),
                            ),
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.end,
                              children: [
                                if (data.codigoOrcamento != null &&
                                    data.codigoOrcamento!.trim().isNotEmpty) ...[
                                  pw.Text(
                                    _pdfSafe(data.codigoOrcamento!.trim()),
                                    style: pw.TextStyle(
                                      color: cyanBright,
                                      fontSize: 10,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                  pw.SizedBox(height: 2),
                                ],
                                pw.Text(
                                  'Emissão: $agora às $horaAgora',
                                  style: const pw.TextStyle(
                                    color: PdfColors.white,
                                    fontSize: 8.5,
                                  ),
                                ),
                                pw.SizedBox(height: 2),
                                pw.Text(
                                  'Válido até: $validade',
                                  style: pw.TextStyle(
                                    color: PdfColor.fromHex('#CBD5E1'),
                                    fontSize: 8.5,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            pw.SizedBox(height: 16),

            // 2. HERO DO PROJETO COM FOTO EM DESTAQUE
            // Usa pw.Stack + pw.Positioned(top: 0, bottom: 0) para a barra lateral (nunca Row.stretch
            // dentro de Column sem altura limitada, que causava height = double.infinity e ocultava o corpo).
            pw.Container(
              decoration: pw.BoxDecoration(
                color: surface,
                borderRadius: pw.BorderRadius.circular(10),
                border: pw.Border.all(color: border),
              ),
              child: pw.ClipRRect(
                horizontalRadius: 10,
                verticalRadius: 10,
                child: pw.Stack(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.fromLTRB(18, 14, 14, 14),
                      child: pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        children: [
                          if (thumbImage != null) ...[
                            pw.Container(
                              width: 112,
                              height: 112,
                              padding: const pw.EdgeInsets.all(5),
                              decoration: pw.BoxDecoration(
                                color: PdfColors.white,
                                borderRadius: pw.BorderRadius.circular(10),
                                border: pw.Border.all(color: border),
                              ),
                              child: pw.Center(
                                child: pw.Image(thumbImage, fit: pw.BoxFit.contain),
                              ),
                            ),
                            pw.SizedBox(width: 14),
                          ],
                          pw.Expanded(
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text(
                                  isKit
                                      ? 'CONJUNTO / KIT PERSONALIZADO'
                                      : isCatalogSingle
                                          ? 'PRODUTO DO CATÁLOGO'
                                          : 'PROJETO / PEÇA',
                                  style: pw.TextStyle(
                                    color: indigo,
                                    fontSize: 8.5,
                                    fontWeight: pw.FontWeight.bold,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                pw.SizedBox(height: 4),
                                pw.Text(
                                  _pdfSafe(data.projeto),
                                  style: pw.TextStyle(
                                    color: textPrimary,
                                    fontSize: 16.5,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                                pw.SizedBox(height: 8),
                                pw.Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (isKit) ...[
                                      _pdfBadge(
                                        '${data.kitItems.fold<int>(0, (s, i) => s + i.quantidade)} itens no conjunto',
                                        indigo,
                                        indigoSoft,
                                      ),
                                      ?stockBadge,
                                    ] else if (isCatalogSingle) ...[
                                      ?stockBadge,
                                    ] else if (data.quantidadePecas > 1)
                                      _pdfBadge(
                                        'Lote: ${data.quantidadePecas} unidades',
                                        indigo,
                                        indigoSoft,
                                      )
                                    else
                                      _pdfBadge('1 unidade', indigo, indigoSoft),
                                    if (data.alturaFormatadaCm != null)
                                      _pdfBadge(
                                        'Altura: ${data.alturaFormatadaCm}',
                                        PdfColor.fromHex('#0369A1'),
                                        PdfColor.fromHex('#E0F2FE'),
                                      ),
                                    if (!isCatalogSingle &&
                                        data.pesoGramas != null &&
                                        data.pesoGramas! > 0)
                                      _pdfBadge(
                                        'Peso: ${data.pesoGramas!.toStringAsFixed(1).replaceAll('.', ',')} g',
                                        PdfColor.fromHex('#0F766E'),
                                        PdfColor.fromHex('#CCFBF1'),
                                      ),
                                    if (hasDiscount)
                                      _pdfBadge(
                                        'Economia: ${_currency.format(economia)}',
                                        emeraldFg,
                                        emeraldBg,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      child: pw.Container(width: 4, color: indigo),
                    ),
                  ],
                ),
              ),
            ),

            // 3. TABELA DE ITENS DO CONJUNTO (quando for Kit/Conjunto)
            if (isKit) ...[
              pw.SizedBox(height: 14),
              pw.Text(
                'ITENS INCLUÍDOS NO CONJUNTO',
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                  color: textMuted,
                  letterSpacing: 0.7,
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: border),
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Column(
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: pw.BoxDecoration(
                        color: indigoSoft,
                        borderRadius: const pw.BorderRadius.only(
                          topLeft: pw.Radius.circular(8),
                          topRight: pw.Radius.circular(8),
                        ),
                      ),
                      child: pw.Row(
                        children: [
                          pw.Expanded(
                            flex: 5,
                            child: pw.Text(
                              'Peça / Produto',
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: navy,
                              ),
                            ),
                          ),
                          pw.Expanded(
                            flex: 1,
                            child: pw.Text(
                              'Qtd',
                              textAlign: pw.TextAlign.center,
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: navy,
                              ),
                            ),
                          ),
                          pw.Expanded(
                            flex: 2,
                            child: pw.Text(
                              'Unitário',
                              textAlign: pw.TextAlign.right,
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: navy,
                              ),
                            ),
                          ),
                          pw.Expanded(
                            flex: 2,
                            child: pw.Text(
                              'Subtotal',
                              textAlign: pw.TextAlign.right,
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: navy,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (int i = 0; i < data.kitItems.length; i++)
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: pw.BoxDecoration(
                          color: i.isOdd ? surface : PdfColors.white,
                          border: pw.Border(
                            top: pw.BorderSide(color: border, width: 0.6),
                          ),
                        ),
                        child: pw.Row(
                          children: [
                            pw.Expanded(
                              flex: 5,
                              child: pw.Text(
                                _pdfSafe(data.kitItems[i].nome),
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                            pw.Expanded(
                              flex: 1,
                              child: pw.Text(
                                '${data.kitItems[i].quantidade}x',
                                textAlign: pw.TextAlign.center,
                                style: pw.TextStyle(fontSize: 9.5, color: textMuted),
                              ),
                            ),
                            pw.Expanded(
                              flex: 2,
                              child: pw.Text(
                                _currency.format(data.kitItems[i].precoUnitario),
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(fontSize: 9.5, color: textMuted),
                              ),
                            ),
                            pw.Expanded(
                              flex: 2,
                              child: pw.Text(
                                _currency.format(data.kitItems[i].subtotal),
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],

            pw.SizedBox(height: 14),

            // 4. GRADE 2x2 DE ESPECIFICAÇÕES COMERCIAIS
            pw.Text(
              isCatalogSingle ? 'ESPECIFICAÇÕES DO PRODUTO' : 'ESPECIFICAÇÕES DO PEDIDO',
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
                color: textMuted,
                letterSpacing: 0.7,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: _pdfSpecCard(
                    label: 'MATERIAL / CORES',
                    value: _pdfSafe(
                      data.materiaisResumo.isEmpty
                          ? 'Conforme especificação'
                          : data.materiaisResumo,
                    ),
                    border: border,
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: _pdfSpecCard(
                    label: data.estoqueResumoTexto != null
                        ? 'DISPONIBILIDADE EM ESTOQUE'
                        : (data.tempoMinutos > 0 ? 'TEMPO ESTIMADO' : 'VALIDADE'),
                    value: _pdfSafe(
                      data.estoqueResumoTexto ??
                          (data.tempoMinutos > 0
                              ? _formatTempo(data.tempoMinutos)
                              : '${data.validadeDias} dias (até $validade)'),
                    ),
                    border: border,
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: _pdfSpecCard(
                    label: 'PAGAMENTO / CANAL',
                    value: _pdfSafe('${data.formaPagamento} (${data.canalNome})'),
                    border: border,
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: _pdfSpecCard(
                    label: (!isCatalogSingle && data.quantidadePecas > 1 && data.valorUnitario != null)
                        ? 'QUANTIDADE / UNITÁRIO'
                        : (isCatalogSingle &&
                                (data.estoqueDisponivel ?? 0) <= 0 &&
                                data.tempoMinutos > 0)
                            ? 'TEMPO ESTIMADO DE PRODUÇÃO'
                            : 'VALIDADE DA PROPOSTA',
                    value: _pdfSafe(
                      (!isCatalogSingle && data.quantidadePecas > 1 && data.valorUnitario != null)
                          ? '${data.quantidadePecas} un - ${_currency.format(data.valorUnitario!)} / un'
                          : (isCatalogSingle &&
                                  (data.estoqueDisponivel ?? 0) <= 0 &&
                                  data.tempoMinutos > 0)
                              ? _formatTempo(data.tempoMinutos)
                              : '${data.validadeDias} dias (até $validade)',
                    ),
                    border: border,
                    textPrimary: textPrimary,
                    textMuted: textMuted,
                  ),
                ),
              ],
            ),

            pw.SizedBox(height: 16),

            // 5. CARD DE INVESTIMENTO TOTAL / VALOR DO PRODUTO (DESTAQUE EXECUTIVO)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              decoration: pw.BoxDecoration(
                color: navy,
                borderRadius: pw.BorderRadius.circular(12),
                border: pw.Border.all(color: indigo, width: 1.5),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          isCatalogSingle
                              ? 'VALOR DO PRODUTO'
                              : isKit
                                  ? 'VALOR FINAL DO CONJUNTO'
                                  : 'VALOR FINAL DO ORÇAMENTO',
                          style: pw.TextStyle(
                            fontSize: 9.5,
                            fontWeight: pw.FontWeight.bold,
                            color: cyanBright,
                            letterSpacing: 0.9,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        if (hasDiscount)
                          pw.Text(
                            _pdfSafe(
                              'Valor avulso: ${_currency.format(data.valorOriginalSemDesconto!)}  |  Desconto no conjunto: -${_currency.format(economia)}',
                            ),
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: pw.FontWeight.bold,
                              color: emerald,
                            ),
                          )
                        else if (!isCatalogSingle &&
                            data.quantidadePecas > 1 &&
                            data.valorUnitario != null)
                          pw.Text(
                            _pdfSafe(
                              '${data.quantidadePecas}x de ${_currency.format(data.valorUnitario!)} (${data.formaPagamento})',
                            ),
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              color: PdfColor.fromHex('#C7D2FE'),
                            ),
                          )
                        else if (isCatalogSingle && data.estoqueBadgeCurto != null)
                          pw.Text(
                            _pdfSafe(
                              '${data.estoqueBadgeCurto!} - ${data.formaPagamento} - válido até $validade',
                            ),
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              color: PdfColor.fromHex('#C7D2FE'),
                            ),
                          )
                        else
                          pw.Text(
                            _pdfSafe('Condição: ${data.formaPagamento} - válido até $validade'),
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              color: PdfColor.fromHex('#C7D2FE'),
                            ),
                          ),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 14),
                  pw.Text(
                    _currency.format(data.valorFinal),
                    style: pw.TextStyle(
                      fontSize: 24,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.white,
                    ),
                  ),
                ],
              ),
            ),

            pw.SizedBox(height: 12),

            // 5.5 BLOCO PIX QR CODE / INFINITEPAY (QUANDO CONFIGURADO)
            ...() {
              final brCode = pixChave.isNotEmpty
                  ? PixService.buildBrCode(
                      pixKey: pixChave,
                      merchantName: empresaNome,
                      merchantCity: pixCidade.isNotEmpty ? pixCidade : 'BRASIL',
                      amount: data.valorFinal,
                      txId: data.codigoOrcamento,
                    )
                  : null;
              final infUrl = PixService.buildInfinitePayUrl(infinitePayHandle);
              if (brCode == null && infUrl == null) return <pw.Widget>[];
              return <pw.Widget>[
                pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    borderRadius: pw.BorderRadius.circular(10),
                    border: pw.Border.all(color: emerald, width: 1),
                  ),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      if (brCode != null) ...[
                        pw.Container(
                          padding: const pw.EdgeInsets.all(4),
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(color: border, width: 0.7),
                            borderRadius: pw.BorderRadius.circular(6),
                          ),
                          child: pw.BarcodeWidget(
                            barcode: pw.Barcode.qrCode(),
                            data: brCode,
                            width: 68,
                            height: 68,
                          ),
                        ),
                        pw.SizedBox(width: 12),
                      ],
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'PAGAMENTO VIA PIX / INFINITEPAY',
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: emerald,
                                letterSpacing: 0.5,
                              ),
                            ),
                            pw.SizedBox(height: 3),
                            if (brCode != null)
                              pw.Text(
                                _pdfSafe(
                                  'Escaneie o QR Code no app do banco para pagar ${_currency.format(data.valorFinal)} ou use a chave Pix: $pixChave',
                                ),
                                style: pw.TextStyle(fontSize: 8.5, color: textPrimary),
                              ),
                            if (infUrl != null) ...[
                              pw.SizedBox(height: 3),
                              pw.Text(
                                _pdfSafe('Pagamento no Cartão (InfinitePay): $infUrl'),
                                style: pw.TextStyle(fontSize: 8.2, color: indigo),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 12),
              ];
            }(),

            // 6. CONDIÇÕES COMERCIAIS
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: pw.BoxDecoration(
                color: surfaceAlt,
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Text(
                isCatalogSingle
                    ? 'Condições comerciais: disponibilidade sujeita ao estoque atual. Caso deseje mais unidades ou outra cor, produzimos sob encomenda após confirmação.'
                    : 'Condições comerciais: valores sujeitos à confirmação de disponibilidade de filamento em estoque. Prazo de entrega e detalhes finais são combinados diretamente após a aprovação deste orçamento.',
                style: pw.TextStyle(fontSize: 8.5, color: textMuted, lineSpacing: 2),
              ),
            ),
          ];
        },
      ),
    );

    return doc.save();
  }

  /// Gera e abre/baixa o PDF comercial do orçamento para o cliente,
  /// já acompanhado da **mesma mensagem completa do WhatsApp + link interativo**.
  static Future<void> exportPdf(
    BuildContext context,
    QuoteExportData data, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
    bool includeInteractiveLink = true,
    bool publishInteractiveLink = true,
    bool showLoadingDialog = true,
    String? overrideCompanyName,
    Uint8List? overrideCompanyLogoBytes,
    List<Map<String, String>>? overrideSocials,
    String? overridePixChave,
    String? overridePixCidade,
    String? overrideInfinitePay,
  }) async {
    Future<({
      QuoteExportData data,
      String? link,
      Uint8List pdfBytes,
    })> preparePdfTask() async {
      QuoteExportData effectiveData = data;
      String? link;

      if (includeInteractiveLink) {
        final prepared = await _prepareQuoteAndLink(
          data,
          onPrepareInteractiveLink: onPrepareInteractiveLink,
          publishInteractive: publishInteractiveLink,
        );
        effectiveData = prepared.data;
        link = prepared.link;
      } else if (onPrepareInteractiveLink != null) {
        try {
          effectiveData = await onPrepareInteractiveLink();
        } catch (_) {}
      }

      final pdfBytes = await buildPdfBytes(
        effectiveData,
        overrideCompanyName: overrideCompanyName,
        overrideCompanyLogoBytes: overrideCompanyLogoBytes,
        overrideSocials: overrideSocials,
        overridePixChave: overridePixChave,
        overridePixCidade: overridePixCidade,
        overrideInfinitePay: overrideInfinitePay,
      );

      return (data: effectiveData, link: link, pdfBytes: pdfBytes);
    }

    final result = showLoadingDialog
        ? await _runWithPreparationDialog(
            context,
            'Preparando .PDF e mensagem do orçamento...',
            preparePdfTask,
          )
        : await preparePdfTask();

    final effectiveData = result.data;
    final fileName = 'orcamento_${_safeFileSlug(effectiveData.projeto)}.pdf';
    final completeMessage = buildCompleteWhatsAppMessage(
      effectiveData,
      link: result.link,
    );
    final phoneDigits =
        PublicQuoteService.normalizeWhatsAppDigits(effectiveData.clienteTelefoneWhatsapp);

    unawaited(_copyToClipboardSafe(completeMessage));

    if (!context.mounted) return;
    final codLimpo = (effectiveData.codigoOrcamento ?? '').trim();
    final codPrefix = codLimpo.isNotEmpty ? '$codLimpo • ' : '';
    await PdfShareService.deliverPdf(
      context,
      bytes: result.pdfBytes,
      fileName: fileName,
      title: 'Orçamento — $codPrefix${effectiveData.projeto}',
      shareText: completeMessage,
      whatsAppPhoneDigits: phoneDigits,
    );
  }

  static pw.Widget _pdfBadge(String label, PdfColor fg, PdfColor bg) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Text(
        _pdfSafe(label),
        style: pw.TextStyle(
          color: fg,
          fontSize: 8.5,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  static pw.Widget _pdfSpecCard({
    required String label,
    required String value,
    required PdfColor border,
    required PdfColor textPrimary,
    required PdfColor textMuted,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: border),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              color: textMuted,
              letterSpacing: 0.6,
            ),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  static String _socialSvgIcon(String key) {
    switch (key) {
      case 'instagram':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<rect x="2" y="2" width="20" height="20" rx="5" fill="none" stroke="#E1306C" stroke-width="2.2"/>'
            '<circle cx="12" cy="12" r="4.5" fill="none" stroke="#E1306C" stroke-width="2.2"/>'
            '<circle cx="17.5" cy="6.5" r="1.4" fill="#E1306C"/>'
            '</svg>';
      case 'whatsapp':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<path d="M12 2a10 10 0 0 0-8.6 15.1L2 22l5.1-1.3A10 10 0 1 0 12 2z" fill="#16A34A"/>'
            '<path d="M9.2 7.8c-.3-.6-.6-.6-.9-.6h-.7c-.2 0-.6.1-.9.4-.3.3-1.2 1.1-1.2 2.7s1.2 3.1 1.4 3.3c.2.2 2.4 3.8 5.9 5.2 2.9 1.1 3.5.9 4.1.8.6-.1 2-.8 2.3-1.6.3-.8.3-1.5.2-1.6-.1-.1-.3-.2-.7-.4l-2.1-1c-.3-.1-.5-.2-.7.2-.2.3-.9 1-1.1 1.3-.2.2-.4.3-.7.1-.3-.2-1.4-.5-2.6-1.6-1-.9-1.6-1.9-1.8-2.3-.2-.3 0-.5.1-.7.2-.2.3-.4.5-.6.2-.2.2-.3.3-.5.1-.2 0-.4 0-.6l-.8-1.9z" fill="#FFFFFF"/>'
            '</svg>';
      case 'facebook':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<circle cx="12" cy="12" r="10" fill="#1877F2"/>'
            '<path d="M13.5 21v-7.5h2.5l.4-3h-2.9V8.6c0-.9.3-1.5 1.5-1.5h1.5V4.4c-.3 0-1.2-.1-2.3-.1-2.2 0-3.7 1.3-3.7 3.8v2.4H8v3h2.5V21h3z" fill="#FFFFFF"/>'
            '</svg>';
      case 'discord':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<rect x="2" y="4" width="20" height="16" rx="5" fill="#5865F2"/>'
            '<circle cx="9" cy="12" r="1.8" fill="#FFFFFF"/>'
            '<circle cx="15" cy="12" r="1.8" fill="#FFFFFF"/>'
            '</svg>';
      case 'tiktok':
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<circle cx="12" cy="12" r="10" fill="#111827"/>'
            '<path d="M14 6v7.5a2.8 2.8 0 1 1-2-2.7V8.6a5 5 0 1 0 4.2 4.9V9.7a5 5 0 0 0 2.8.9V8.4A3.2 3.2 0 0 1 16 6h-2z" fill="#FFFFFF"/>'
            '</svg>';
      default:
        return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
            '<circle cx="12" cy="12" r="9.5" fill="none" stroke="#4F46E5" stroke-width="2"/>'
            '<path d="M2.5 12h19M12 2.5c2.8 2.8 2.8 16.2 0 19M12 2.5c-2.8 2.8-2.8 16.2 0 19" fill="none" stroke="#4F46E5" stroke-width="1.6"/>'
            '</svg>';
    }
  }

  /// Exibe o menu inferior de compartilhamento (**ORÇAMENTO COMPLETO**, WhatsApp, .PDF e Link).
  static Future<void> showExportBottomSheet(
    BuildContext context,
    QuoteExportData exportData, {
    Future<QuoteExportData> Function()? onPrepareInteractiveLink,
  }) async {
    bool salvarEmOrcamentos = onPrepareInteractiveLink != null && exportData.vendaId == null;
    final hasPhoto = exportData.thumbnailBytes != null && exportData.thumbnailBytes!.isNotEmpty;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Exportar Orçamento ao Cliente',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  exportData.isSingleCatalogOffer
                      ? 'Envia apenas o produto, estoque disponível e o valor (${_currency.format(exportData.valorFinal)}), sem expor seus custos.'
                      : 'Envia apenas o projeto e o valor final (${_currency.format(exportData.valorFinal)}), sem expor seus custos.',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                if (onPrepareInteractiveLink != null && exportData.vendaId == null) ...[
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    key: const Key('chk_salvar_orcamento_ao_compartilhar'),
                    value: salvarEmOrcamentos,
                    onChanged: (v) => setSheetState(() => salvarEmOrcamentos = v ?? true),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Registrar em Orçamentos (Pendentes)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Permite aprovar, mandar para produção, cancelar ou confirmar pagamento depois.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                // CATEGORIA DESTAQUE: ORÇAMENTO COMPLETO (Mensagem + Link + Foto juntos no WhatsApp)
                ElevatedButton(
                  key: const Key('btn_export_orcamento_completo'),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await shareCompleteBudget(
                      context,
                      exportData,
                      onPrepareInteractiveLink:
                          salvarEmOrcamentos ? onPrepareInteractiveLink : null,
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 2,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.auto_awesome_rounded, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'ORÇAMENTO COMPLETO',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              hasPhoto
                                  ? 'WhatsApp: Mensagem + Link + Foto do produto juntos'
                                  : 'WhatsApp: Mensagem + Link (+ foto do produto) juntos',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.9),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Ou envie por formato individual (.PDF também inclui mensagem + link):',
                  style: TextStyle(
                    fontSize: 11,
                    color: sheetCtx.appTextSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const Key('btn_export_whatsapp'),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          var dataToShare = exportData;
                          if (salvarEmOrcamentos && onPrepareInteractiveLink != null) {
                            try {
                              dataToShare = await onPrepareInteractiveLink();
                            } catch (_) {}
                          }
                          if (!context.mounted) return;
                          await shareViaWhatsApp(context, dataToShare);
                        },
                        icon: const Icon(Icons.chat_rounded, size: 17),
                        label: const Text('WhatsApp', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const Key('btn_export_pdf'),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await exportPdf(
                            context,
                            exportData,
                            onPrepareInteractiveLink:
                                salvarEmOrcamentos ? onPrepareInteractiveLink : null,
                          );
                        },
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                        label: const Text('.PDF', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const Key('btn_export_link'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          shareViaLink(
                            context,
                            exportData,
                            onPrepareInteractiveLink:
                                salvarEmOrcamentos ? onPrepareInteractiveLink : null,
                          );
                        },
                        icon: const Icon(Icons.link_rounded, size: 17),
                        label: const Text('Link', style: TextStyle(fontSize: 12)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
