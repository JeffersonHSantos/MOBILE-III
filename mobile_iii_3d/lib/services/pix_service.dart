import 'dart:convert';

/// Gera códigos Pix oficiais no padrão BR Code (EMVCo / Banco Central do Brasil)
/// com checksum CRC16-CCITT, compatíveis com todos os bancos brasileiros — incluindo
/// a chave Pix da conta InfinitePay (taxa 0%) — além de montar links seguros da
/// InfiniteTag (`https://pay.infinitepay.io/<tag>`) para pagamentos no cartão.
class PixService {
  /// Gera o payload "Pix Copia e Cola" (BR Code) pronto para QR Code e pagamento.
  /// Retorna `null` se a chave Pix estiver vazia ou o valor for negativo/inválido.
  static String? buildBrCode({
    required String pixKey,
    required String merchantName,
    String merchantCity = 'BRASIL',
    double? amount,
    String? txId,
    String? description,
  }) {
    final normalizedKey = normalizePixKey(pixKey);
    if (normalizedKey.isEmpty || normalizedKey.length > 77) return null;
    if (amount != null && (!amount.isFinite || amount < 0)) return null;

    final cleanName = _sanitizeAscii(merchantName, maxLength: 25, fallback: 'ESTUDIO 3D');
    final cleanCity = _sanitizeAscii(merchantCity, maxLength: 15, fallback: 'BRASIL');
    final cleanTxId = sanitizeTxId(txId);

    // Campo 26: Merchant Account Information (GUI do BACEN + Chave Pix [+ descrição opcional])
    final maiBuffer = StringBuffer()
      ..write(_tlv('00', 'br.gov.bcb.pix'))
      ..write(_tlv('01', normalizedKey));

    if (description != null && description.trim().isNotEmpty) {
      final remaining = 99 - maiBuffer.length - 4;
      if (remaining >= 4) {
        final cleanDesc = _sanitizeAscii(description, maxLength: remaining, fallback: '');
        if (cleanDesc.isNotEmpty) {
          maiBuffer.write(_tlv('02', cleanDesc));
        }
      }
    }

    final payload = StringBuffer()
      ..write(_tlv('00', '01')) // Payload Format Indicator
      ..write(_tlv('26', maiBuffer.toString())) // Pix GUI + Key
      ..write(_tlv('52', '0000')) // Merchant Category Code
      ..write(_tlv('53', '986')); // Moeda: BRL (986)

    if (amount != null && amount > 0) {
      payload.write(_tlv('54', amount.toStringAsFixed(2)));
    }

    payload
      ..write(_tlv('58', 'BR'))
      ..write(_tlv('59', cleanName))
      ..write(_tlv('60', cleanCity))
      ..write(_tlv('62', _tlv('05', cleanTxId)))
      ..write('6304'); // Prefixo do CRC16

    final crc = computeCrc16Ccitt(payload.toString());
    payload.write(crc);
    return payload.toString();
  }

  /// Normaliza chaves Pix comuns (remove espaços nas pontas; formata CPF/CNPJ/telefone se aplicável).
  static String normalizePixKey(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    // E-mail
    if (trimmed.contains('@')) {
      return trimmed.toLowerCase();
    }

    // Chave aleatória EVP (UUID 36 caracteres)
    final uuidRegex = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (uuidRegex.hasMatch(trimmed)) {
      return trimmed.toLowerCase();
    }

    // Telefone já com +55 ou DDI
    if (trimmed.startsWith('+')) {
      final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
      return digits.isNotEmpty ? '+$digits' : '';
    }

    // Telefone formatado como (54) 99999-9999 → +5554999999999
    if (trimmed.contains('(') || trimmed.contains(')')) {
      final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length == 10 || digits.length == 11) {
        return '+55$digits';
      }
      if ((digits.length == 12 || digits.length == 13) && digits.startsWith('55')) {
        return '+$digits';
      }
    }

    // CPF (000.000.000-00) ou CNPJ (00.000.000/0001-00)
    final onlyDigits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if ((trimmed.contains('.') || trimmed.contains('/') || trimmed.contains('-')) &&
        (onlyDigits.length == 11 || onlyDigits.length == 14)) {
      return onlyDigits;
    }

    return trimmed;
  }

  /// Sanitiza o identificador da transação (`txid`): somente alfanumérico, máx. 25 chars.
  static String sanitizeTxId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '***';
    final cleaned = _removeAccents(raw.trim()).replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    if (cleaned.isEmpty) return '***';
    return cleaned.length > 25 ? cleaned.substring(0, 25) : cleaned;
  }

  /// Monta o link seguro de cobrança da InfinitePay a partir da InfiniteTag (`$sua_tag`)
  /// ou de um link oficial `https://...infinitepay.io/...` colado pelo usuário.
  static String? buildInfinitePayUrl(String? rawHandleOrUrl) {
    final trimmed = (rawHandleOrUrl ?? '').trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('://') || trimmed.contains(':')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null || uri.scheme != 'https') return null;
      final host = uri.host.toLowerCase();
      if (host == 'infinitepay.io' || host.endsWith('.infinitepay.io')) {
        return uri.toString();
      }
      return null;
    }

    // InfiniteTag: remove `$` ou `@` inicial e espaços
    final handle = trimmed
        .replaceFirst(RegExp(r'^[\$@]+'), '')
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '');
    if (handle.isEmpty) return null;
    return 'https://pay.infinitepay.io/$handle';
  }

  /// CRC16-CCITT (polinômio 0x1021, inicial 0xFFFF, padrão EMVCo / BACEN).
  static String computeCrc16Ccitt(String input) {
    final bytes = utf8.encode(input);
    var crc = 0xFFFF;
    for (final b in bytes) {
      crc ^= (b << 8);
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  static String _tlv(String id, String value) {
    final len = value.length.toString().padLeft(2, '0');
    return '$id$len$value';
  }

  static String _sanitizeAscii(
    String raw, {
    required int maxLength,
    required String fallback,
  }) {
    final noAccents = _removeAccents(raw)
        .replaceAll(RegExp(r'[^a-zA-Z0-9 .\-/]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toUpperCase();
    if (noAccents.isEmpty) return fallback;
    return noAccents.length > maxLength ? noAccents.substring(0, maxLength).trim() : noAccents;
  }

  static String _removeAccents(String input) {
    const from = 'ÁÀÂÃÄáàâãäÉÈÊËéèêëÍÌÎÏíìîïÓÒÔÕÖóòôõöÚÙÛÜúùûüÇçÑñ';
    const to = 'AAAAAaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn';
    final buffer = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      final idx = from.indexOf(ch);
      buffer.write(idx >= 0 ? to[idx] : ch);
    }
    return buffer.toString();
  }
}
