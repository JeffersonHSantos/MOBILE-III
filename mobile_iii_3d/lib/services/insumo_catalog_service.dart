import 'dart:typed_data';

import 'image_paste_service.dart';

/// Regras de negócio para exibição e precificação avulsa de Insumos (categoria ACESSORIO) no Catálogo.
///
/// - Apenas insumos com `categoria == 'ACESSORIO'` entram no Catálogo (embalagens permanecem apenas no Estoque).
/// - O preço de venda avulso nunca pode ficar abaixo do custo unitário do insumo.
class InsumoCatalogService {
  static const String catalogProductIdPrefix = 'insumo_';

  /// Retorna `true` somente para insumos da categoria ACESSORIO.
  static bool isCatalogAccessory(Map<String, dynamic> insumo) {
    return (insumo['categoria'] ?? '').toString().trim().toUpperCase() == 'ACESSORIO';
  }

  /// Calcula o custo unitário do insumo com base no pacote comprado.
  static double unitCost(Map<String, dynamic> insumo) {
    final precoPacote = ((insumo['precoPacotePago'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
    final qtdComp = ((insumo['quantidadeComprada'] as num?)?.toInt() ?? 1).clamp(1, 999999);
    return double.parse((precoPacote / qtdComp).toStringAsFixed(4));
  }

  /// Custo mínimo arredondado em centavos para validação de preço de venda (piso contra prejuízo).
  static double minimumSellingPrice(Map<String, dynamic> insumo) {
    final cost = unitCost(insumo);
    return double.parse(cost.toStringAsFixed(2));
  }

  /// Retorna o preço de venda avulso explicitamente salvo, ou `null` se não configurado.
  static double? savedSellingPrice(Map<String, dynamic> insumo) {
    final raw = (insumo['precoVendaAvulso'] as num?)?.toDouble();
    if (raw == null || raw <= 0) return null;
    return raw;
  }

  /// Indica se o usuário já definiu um preço de venda avulso acima ou igual ao custo.
  static bool hasCustomSellingPrice(Map<String, dynamic> insumo) {
    final saved = savedSellingPrice(insumo);
    if (saved == null) return false;
    return saved + 0.0001 >= minimumSellingPrice(insumo);
  }

  /// Preço efetivo exibido no Catálogo — nunca inferior ao custo unitário.
  static double effectiveSellingPrice(Map<String, dynamic> insumo) {
    final minPrice = minimumSellingPrice(insumo);
    final saved = savedSellingPrice(insumo);
    if (saved == null || saved < minPrice) {
      return minPrice;
    }
    return double.parse(saved.toStringAsFixed(2));
  }

  /// Verifica se um preço informado está abaixo do custo mínimo permitido.
  static bool isPriceBelowCost(double price, Map<String, dynamic> insumo) {
    final minPrice = minimumSellingPrice(insumo);
    return price + 0.0001 < minPrice;
  }

  /// Garante que o preço salvo respeite o piso de custo unitário.
  static double clampSellingPrice(double price, Map<String, dynamic> insumo) {
    final minPrice = minimumSellingPrice(insumo);
    final safe = price < minPrice ? minPrice : price;
    return double.parse(safe.toStringAsFixed(2));
  }

  /// Calcula margem de lucro percentual sobre o custo unitário.
  static double profitMarginPercent(Map<String, dynamic> insumo, {double? sellingPriceOverride}) {
    final cost = unitCost(insumo);
    if (cost <= 0) return 0.0;
    final price = sellingPriceOverride ?? effectiveSellingPrice(insumo);
    final profit = (price - cost).clamp(0.0, double.infinity);
    return (profit / cost) * 100.0;
  }

  /// Decodifica a miniatura/foto salva no insumo (se houver).
  static Uint8List? decodeThumbnail(Map<String, dynamic> insumo) {
    return ImagePasteService.decodeBase64Safe(insumo['thumbnailBase64']);
  }

  /// ID sintético usado em `vendas.produtoId` para vincular orçamentos de acessórios do Catálogo ao insumo real.
  static String catalogProductIdForInsumo(String insumoId) {
    return '$catalogProductIdPrefix$insumoId';
  }

  /// Extrai o `insumoId` real quando `vendas.produtoId` referencia um acessório do Catálogo.
  static String? extractInsumoIdFromProductId(dynamic rawProductId) {
    final id = (rawProductId ?? '').toString().trim();
    if (!id.startsWith(catalogProductIdPrefix)) return null;
    final insId = id.substring(catalogProductIdPrefix.length).trim();
    return insId.isEmpty ? null : insId;
  }
}
