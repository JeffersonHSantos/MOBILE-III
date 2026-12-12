import 'dart:convert';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';

class SocialNetworkEntry {
  final String key;
  final String label;
  final String placeholder;
  final String handle;
  final bool enabled;

  const SocialNetworkEntry({
    required this.key,
    required this.label,
    required this.placeholder,
    this.handle = '',
    this.enabled = false,
  });

  SocialNetworkEntry copyWith({String? handle, bool? enabled}) {
    return SocialNetworkEntry(
      key: key,
      label: label,
      placeholder: placeholder,
      handle: handle ?? this.handle,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'handle': handle,
        'enabled': enabled,
      };
}

class CompanySettings {
  final String empresaNome;
  final Uint8List? logoBytes;
  final Map<String, SocialNetworkEntry> socials;
  final String pixChave;
  final String pixCidade;
  final String infinitePayHandle;

  const CompanySettings({
    required this.empresaNome,
    this.logoBytes,
    this.socials = const {},
    this.pixChave = '',
    this.pixCidade = '',
    this.infinitePayHandle = '',
  });

  List<SocialNetworkEntry> get activeSocials => socials.values
      .where((s) => s.enabled && s.handle.trim().isNotEmpty)
      .toList();

  bool get hasPixConfig => pixChave.trim().isNotEmpty;
  bool get hasInfinitePay => infinitePayHandle.trim().isNotEmpty;
}

class CompanySettingsService {
  static const _baseNameKey = 'mobile_iii_3d_company_name';
  static const _baseLogoKey = 'mobile_iii_3d_company_logo_b64';
  static const _baseSocialsKey = 'mobile_iii_3d_company_socials_v1';
  static const _basePixKey = 'mobile_iii_3d_company_pix_key';
  static const _basePixCityKey = 'mobile_iii_3d_company_pix_city';
  static const _baseInfinitePayKey = 'mobile_iii_3d_company_infinitepay';
  static const String defaultCompanyName = '3D Calc & Management ERP';

  static String? _activeUserScope;
  static bool suppressSyncHook = false;
  static void Function(Map<String, dynamic> exported)? onSaved;

  static void setActiveUserScope(String? scope) {
    final cleaned = scope?.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    _activeUserScope = (cleaned != null && cleaned.isNotEmpty) ? cleaned : null;
  }

  static String get _nameKey =>
      _activeUserScope == null ? _baseNameKey : '${_baseNameKey}_$_activeUserScope';
  static String get _logoKey =>
      _activeUserScope == null ? _baseLogoKey : '${_baseLogoKey}_$_activeUserScope';
  static String get _socialsKey =>
      _activeUserScope == null ? _baseSocialsKey : '${_baseSocialsKey}_$_activeUserScope';
  static String get _pixKey =>
      _activeUserScope == null ? _basePixKey : '${_basePixKey}_$_activeUserScope';
  static String get _pixCityKey =>
      _activeUserScope == null ? _basePixCityKey : '${_basePixCityKey}_$_activeUserScope';
  static String get _infinitePayKey =>
      _activeUserScope == null ? _baseInfinitePayKey : '${_baseInfinitePayKey}_$_activeUserScope';

  static Map<String, SocialNetworkEntry> defaultSocials() => {
        'instagram': const SocialNetworkEntry(
          key: 'instagram',
          label: 'Instagram',
          placeholder: '@suaempresa3d',
        ),
        'whatsapp': const SocialNetworkEntry(
          key: 'whatsapp',
          label: 'WhatsApp',
          placeholder: '(54) 99999-9999',
        ),
        'facebook': const SocialNetworkEntry(
          key: 'facebook',
          label: 'Facebook',
          placeholder: '/suaempresa3d',
        ),
        'discord': const SocialNetworkEntry(
          key: 'discord',
          label: 'Discord',
          placeholder: 'discord.gg/seuservidor',
        ),
        'tiktok': const SocialNetworkEntry(
          key: 'tiktok',
          label: 'TikTok',
          placeholder: '@suaempresa3d',
        ),
        'website': const SocialNetworkEntry(
          key: 'website',
          label: 'Site / Loja',
          placeholder: 'www.suaempresa3d.com.br',
        ),
      };

  static Future<CompanySettings> load() async {
    final socials = defaultSocials();
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_nameKey);
      final b64 = prefs.getString(_logoKey);
      final socialsJson = prefs.getString(_socialsKey);
      final pixChave = (prefs.getString(_pixKey) ?? '').trim();
      final pixCidade = (prefs.getString(_pixCityKey) ?? '').trim();
      final infinitePayHandle = (prefs.getString(_infinitePayKey) ?? '').trim();

      Uint8List? bytes;
      if (b64 != null && b64.isNotEmpty) {
        bytes = base64Decode(b64);
      }

      if (socialsJson != null && socialsJson.isNotEmpty) {
        final decoded = jsonDecode(socialsJson) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (socials.containsKey(entry.key) && entry.value is Map) {
            final map = Map<String, dynamic>.from(entry.value as Map);
            socials[entry.key] = socials[entry.key]!.copyWith(
              handle: (map['handle'] ?? '').toString(),
              enabled: map['enabled'] == true,
            );
          }
        }
      }

      return CompanySettings(
        empresaNome: (name == null || name.trim().isEmpty) ? defaultCompanyName : name.trim(),
        logoBytes: bytes,
        socials: socials,
        pixChave: pixChave,
        pixCidade: pixCidade,
        infinitePayHandle: infinitePayHandle,
      );
    } catch (_) {
      return CompanySettings(
        empresaNome: defaultCompanyName,
        socials: socials,
      );
    }
  }

  static Future<void> save({
    required String empresaNome,
    Uint8List? logoBytes,
    bool clearLogo = false,
    Map<String, SocialNetworkEntry>? socials,
    bool clearSocials = false,
    String? pixChave,
    String? pixCidade,
    String? infinitePayHandle,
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

    if (clearSocials) {
      await prefs.remove(_socialsKey);
    } else if (socials != null) {
      final serialized = <String, dynamic>{};
      for (final entry in socials.entries) {
        serialized[entry.key] = entry.value.toJson();
      }
      await prefs.setString(_socialsKey, jsonEncode(serialized));
    }

    if (pixChave != null) {
      await prefs.setString(_pixKey, pixChave.trim());
    }
    if (pixCidade != null) {
      await prefs.setString(_pixCityKey, pixCidade.trim());
    }
    if (infinitePayHandle != null) {
      await prefs.setString(_infinitePayKey, infinitePayHandle.trim());
    }

    if (!suppressSyncHook && onSaved != null) {
      try {
        final map = await exportMap();
        onSaved!(map);
      } catch (_) {}
    }
  }

  static Future<Map<String, dynamic>> exportMap() async {
    final settings = await load();
    final serializedSocials = <String, dynamic>{};
    for (final entry in settings.socials.entries) {
      serializedSocials[entry.key] = entry.value.toJson();
    }
    return {
      'empresaNome': settings.empresaNome,
      'logoBase64': settings.logoBytes != null ? base64Encode(settings.logoBytes!) : null,
      'socials': serializedSocials,
      'pixChave': settings.pixChave,
      'pixCidade': settings.pixCidade,
      'infinitePayHandle': settings.infinitePayHandle,
    };
  }

  static Future<void> importMap(Map<String, dynamic> map) async {
    final nome = (map['empresaNome'] ?? defaultCompanyName).toString();
    final logoB64 = map['logoBase64']?.toString();
    Uint8List? logoBytes;
    if (logoB64 != null && logoB64.isNotEmpty) {
      try {
        logoBytes = base64Decode(logoB64);
      } catch (_) {}
    }

    final socials = defaultSocials();
    if (map['socials'] is Map) {
      final rawSocials = Map<String, dynamic>.from(map['socials'] as Map);
      for (final entry in rawSocials.entries) {
        if (socials.containsKey(entry.key) && entry.value is Map) {
          final sMap = Map<String, dynamic>.from(entry.value as Map);
          socials[entry.key] = socials[entry.key]!.copyWith(
            handle: (sMap['handle'] ?? '').toString(),
            enabled: sMap['enabled'] == true,
          );
        }
      }
    }

    await save(
      empresaNome: nome,
      logoBytes: logoBytes,
      clearLogo: logoBytes == null,
      socials: socials,
      pixChave: (map['pixChave'] ?? '').toString(),
      pixCidade: (map['pixCidade'] ?? '').toString(),
      infinitePayHandle: (map['infinitePayHandle'] ?? '').toString(),
    );
  }
}
