import 'dart:convert';

class QrSession {
  static const String appPrefix = 'DIEMDANH_MLKIT_V1';

  final String sessionId;
  final String title;
  final String createdBy;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? managerIp;
  final int? managerPort;

  const QrSession({
    required this.sessionId,
    required this.title,
    required this.createdBy,
    required this.createdAt,
    required this.expiresAt,
    this.managerIp,
    this.managerPort,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  String toQrPayload() {
    final map = <String, dynamic>{
      'app': appPrefix,
      'sid': sessionId,
      'title': title,
      'by': createdBy,
      'iat': createdAt.millisecondsSinceEpoch,
      'exp': expiresAt.millisecondsSinceEpoch,
      if (managerIp != null && managerIp!.isNotEmpty) 'mip': managerIp,
      if (managerPort != null) 'mp': managerPort,
    };
    return '$appPrefix:${base64UrlEncode(utf8.encode(jsonEncode(map)))}';
  }

  static QrSession? tryParse(String raw) {
    try {
      final trimmed = raw.trim();
      if (!trimmed.startsWith('$appPrefix:')) return null;
      final encoded = trimmed.substring(appPrefix.length + 1);
      final decoded = utf8.decode(base64Url.decode(encoded));
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      if (map['app'] != appPrefix) return null;
      return QrSession(
        sessionId: map['sid'] as String,
        title: map['title'] as String,
        createdBy: map['by'] as String? ?? 'system',
        createdAt: DateTime.fromMillisecondsSinceEpoch(map['iat'] as int),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(map['exp'] as int),
        managerIp: map['mip'] as String?,
        managerPort: (map['mp'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }
}
