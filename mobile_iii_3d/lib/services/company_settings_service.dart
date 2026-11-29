import 'dart:convert';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';

class CompanySettings {
  final String empresaNome;
  final Uint8List? logoBytes;

  const CompanySettings({
    required this.empresaNome,
    this.logoBytes,
  });
}

class CompanySettingsService {
  static const _nameKey = 'mobile_iii_3d_company_name';
  static const _logoKey = 'mobile_iii_3d_company_logo_b64';
  static const String defaultCompanyName = '3D Calc & Management ERP';

  static Future<CompanySettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_nameKey);
      final b64 = prefs.getString(_logoKey);
      Uint8List? bytes;
      if (b64 != null && b64.isNotEmpty) {
        bytes = base64Decode(b64);
      }
      return CompanySettings(
        empresaNome: (name == null || name.trim().isEmpty) ? defaultCompanyName : name.trim(),
        logoBytes: bytes,
      );
    } catch (_) {
      return const CompanySettings(empresaNome: defaultCompanyName);
    }
  }

  static Future<void> save({
    required String empresaNome,
    Uint8List? logoBytes,
    bool clearLogo = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _nameKey,
      empresaNome.trim().isEmpty ? defaultCompanyName : empresaNome.trim(),
    );
    if (clearLogo) {
      await prefs.remove(_logoKey);
    } else if (logoBytes != null) {
      await prefs.setString(_logoKey, base64Encode(logoBytes));
    }
  }
}
