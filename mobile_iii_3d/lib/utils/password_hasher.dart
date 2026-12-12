import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Utilitário criptográfico para derivação e verificação segura de senhas locais.
///
/// Usa sal aleatório criptográfico (`Random.secure()`) + estiramento iterativo
/// com HMAC-SHA256 (PBKDF2-like) e comparação em tempo constante.
class PasswordHasher {
  static const String _prefix = 'v1';
  static const int _saltBytes = 16;
  static const int _iterations = 10000;

  static String hash(String password) {
    final rng = Random.secure();
    final salt = List<int>.generate(_saltBytes, (_) => rng.nextInt(256));
    final derived = _stretch(password, salt, _iterations);
    return '$_prefix\$${base64UrlEncode(salt)}\$${base64UrlEncode(derived)}';
  }

  static bool verify(String password, String? storedHash) {
    if (password.isEmpty || storedHash == null || storedHash.isEmpty) {
      return false;
    }
    final parts = storedHash.split(r'$');
    if (parts.length != 3 || parts[0] != _prefix) {
      return false;
    }
    try {
      final salt = base64Url.decode(parts[1]);
      final expected = base64Url.decode(parts[2]);
      if (salt.isEmpty || expected.isEmpty) return false;
      final actual = _stretch(password, salt, _iterations);
      return _constantTimeEquals(actual, expected);
    } catch (_) {
      return false;
    }
  }

  static bool isHashed(String? value) {
    if (value == null || value.isEmpty) return false;
    final parts = value.split(r'$');
    return parts.length == 3 && parts[0] == _prefix;
  }

  static List<int> _stretch(String password, List<int> salt, int iterations) {
    final hmac = Hmac(sha256, utf8.encode(password));
    var block = hmac.convert(<int>[...salt, 0, 0, 0, 1]).bytes;
    final result = List<int>.from(block);
    for (int i = 1; i < iterations; i++) {
      block = hmac.convert(block).bytes;
      for (int j = 0; j < result.length; j++) {
        result[j] ^= block[j];
      }
    }
    return result;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
