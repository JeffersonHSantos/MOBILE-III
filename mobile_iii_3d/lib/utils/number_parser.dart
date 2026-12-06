/// Utilitários para conversão de números digitados em formato brasileiro ou padrão.
class NumberParser {
  /// Converte strings numéricas decimais como:
  /// - "120,50" -> 120.5
  /// - "120.50" -> 120.5
  /// - "3.500,00" -> 3500.0
  /// - "3,500.00" -> 3500.0
  /// - "R$ 1.250,90" -> 1250.9
  static double? tryParseDouble(String raw) {
    var cleaned = raw.trim().replaceAll(RegExp(r'[R\$\s]'), '');
    if (cleaned.isEmpty) return null;

    final hasComma = cleaned.contains(',');
    final hasDot = cleaned.contains('.');

    if (hasComma && hasDot) {
      if (cleaned.lastIndexOf(',') > cleaned.lastIndexOf('.')) {
        // Formato brasileiro: 3.500,00
        cleaned = cleaned.replaceAll('.', '').replaceAll(',', '.');
      } else {
        // Formato americano: 3,500.00
        cleaned = cleaned.replaceAll(',', '');
      }
    } else if (hasComma) {
      final commaCount = ','.allMatches(cleaned).length;
      if (commaCount > 1) {
        cleaned = cleaned.replaceAll(',', '');
      } else {
        cleaned = cleaned.replaceAll(',', '.');
      }
    } else if (hasDot) {
      final dotCount = '.'.allMatches(cleaned).length;
      if (dotCount > 1) {
        cleaned = cleaned.replaceAll('.', '');
      }
    }

    return double.tryParse(cleaned);
  }

  static double parseDouble(String raw, double fallback) {
    return tryParseDouble(raw) ?? fallback;
  }

  /// Converte strings numéricas inteiras como:
  /// - "1000" -> 1000
  /// - "4.000" -> 4000
  /// - " 160 " -> 160
  static int? tryParseInt(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return null;

    final direct = int.tryParse(cleaned);
    if (direct != null) return direct;

    // Ex: 1.000, 4.000, 1,000, 1.000.000
    if (RegExp(r'^\d{1,3}([.,]\d{3})+$').hasMatch(cleaned)) {
      final digitsOnly = cleaned.replaceAll(RegExp(r'[.,]'), '');
      return int.tryParse(digitsOnly);
    }

    return tryParseDouble(cleaned)?.round();
  }

  static int parseInt(String raw, int fallback) {
    return tryParseInt(raw) ?? fallback;
  }
}
