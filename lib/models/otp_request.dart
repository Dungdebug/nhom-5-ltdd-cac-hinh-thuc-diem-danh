class DeviceNetworkInfo {
  final bool isWifi;
  final String ssid;
  final String bssid;
  final String ipAddress;
  final String subnet;

  const DeviceNetworkInfo({
    required this.isWifi,
    required this.ssid,
    required this.bssid,
    required this.ipAddress,
    required this.subnet,
  });

  String get displayName {
    if (!isWifi) return 'Không kết nối Wi-Fi';
    if (ssid.isNotEmpty) {
      return subnet.isNotEmpty ? '$ssid ($subnet)' : ssid;
    }
    if (subnet.isNotEmpty) return 'Wi-Fi ($subnet)';
    if (ipAddress.isNotEmpty) return 'Wi-Fi ($ipAddress)';
    return 'Wi-Fi';
  }

  Map<String, dynamic> toJson() => {
        'isWifi': isWifi,
        'ssid': ssid,
        'bssid': bssid,
        'ipAddress': ipAddress,
        'subnet': subnet,
      };

  factory DeviceNetworkInfo.fromJson(Map<String, dynamic> json) {
    return DeviceNetworkInfo(
      isWifi: json['isWifi'] as bool? ?? false,
      ssid: (json['ssid'] as String? ?? '').trim(),
      bssid: (json['bssid'] as String? ?? '').trim().toLowerCase(),
      ipAddress: (json['ipAddress'] as String? ?? '').trim(),
      subnet: (json['subnet'] as String? ?? '').trim(),
    );
  }
}

class DeviceLocationInfo {
  final double latitude;
  final double longitude;
  final double accuracy;
  final String provider;
  final int timestamp;

  const DeviceLocationInfo({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.provider,
    required this.timestamp,
  });

  String get displayCoordinates =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'provider': provider,
        'timestamp': timestamp,
      };

  factory DeviceLocationInfo.fromJson(Map<String, dynamic> json) {
    return DeviceLocationInfo(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracy: (json['accuracy'] as num?)?.toDouble() ?? 0,
      provider: json['provider'] as String? ?? 'unknown',
      timestamp: (json['timestamp'] as num?)?.toInt() ?? 0,
    );
  }
}

class ManagerDeviceContext {
  final String managerUsername;
  final String managerName;
  final DeviceNetworkInfo network;
  final DeviceLocationInfo location;
  final int port;
  final DateTime updatedAt;
  final bool isRemoteLan;

  const ManagerDeviceContext({
    required this.managerUsername,
    required this.managerName,
    required this.network,
    required this.location,
    required this.port,
    required this.updatedAt,
    this.isRemoteLan = false,
  });

  Map<String, dynamic> toJson() => {
        'managerUsername': managerUsername,
        'managerName': managerName,
        'network': network.toJson(),
        'location': location.toJson(),
        'port': port,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory ManagerDeviceContext.fromJson(
    Map<String, dynamic> json, {
    bool isRemoteLan = false,
  }) {
    return ManagerDeviceContext(
      managerUsername: json['managerUsername'] as String? ?? 'ql001',
      managerName: json['managerName'] as String? ?? 'Quản lý',
      network: DeviceNetworkInfo.fromJson(
        Map<String, dynamic>.from(json['network'] as Map),
      ),
      location: DeviceLocationInfo.fromJson(
        Map<String, dynamic>.from(json['location'] as Map),
      ),
      port: (json['port'] as num?)?.toInt() ?? 45889,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      isRemoteLan: isRemoteLan,
    );
  }
}

enum OtpRequestStatus { pending, verified, expired }

class OtpRequest {
  final String id;
  final String username;
  final String fullName;
  final String studentCode;
  final String sessionId;
  final String sessionTitle;
  final String code;
  final DateTime createdAt;
  final DateTime expiresAt;
  final OtpRequestStatus status;
  final int failedAttempts;
  final double? distanceMeters;
  final String? requesterNetwork;
  final DateTime? verifiedAt;

  const OtpRequest({
    required this.id,
    required this.username,
    required this.fullName,
    required this.studentCode,
    required this.sessionId,
    required this.sessionTitle,
    required this.code,
    required this.createdAt,
    required this.expiresAt,
    required this.status,
    this.failedAttempts = 0,
    this.distanceMeters,
    this.requesterNetwork,
    this.verifiedAt,
  });

  bool get isExpiredNow =>
      status == OtpRequestStatus.expired || DateTime.now().isAfter(expiresAt);

  OtpRequestStatus get effectiveStatus {
    if (status == OtpRequestStatus.verified) return OtpRequestStatus.verified;
    if (DateTime.now().isAfter(expiresAt)) return OtpRequestStatus.expired;
    return status;
  }

  OtpRequest copyWith({
    OtpRequestStatus? status,
    int? failedAttempts,
    double? distanceMeters,
    String? requesterNetwork,
    DateTime? verifiedAt,
  }) {
    return OtpRequest(
      id: id,
      username: username,
      fullName: fullName,
      studentCode: studentCode,
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      code: code,
      createdAt: createdAt,
      expiresAt: expiresAt,
      status: status ?? this.status,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      requesterNetwork: requesterNetwork ?? this.requesterNetwork,
      verifiedAt: verifiedAt ?? this.verifiedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'fullName': fullName,
        'studentCode': studentCode,
        'sessionId': sessionId,
        'sessionTitle': sessionTitle,
        'code': code,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'expiresAt': expiresAt.millisecondsSinceEpoch,
        'status': status.name,
        'failedAttempts': failedAttempts,
        'distanceMeters': distanceMeters,
        'requesterNetwork': requesterNetwork,
        'verifiedAt': verifiedAt?.millisecondsSinceEpoch,
      };

  factory OtpRequest.fromJson(Map<String, dynamic> json) {
    final statusName = json['status'] as String? ?? 'pending';
    final parsedStatus = OtpRequestStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => OtpRequestStatus.pending,
    );
    return OtpRequest(
      id: json['id'] as String,
      username: json['username'] as String,
      fullName: json['fullName'] as String,
      studentCode: json['studentCode'] as String,
      sessionId: json['sessionId'] as String,
      sessionTitle: json['sessionTitle'] as String,
      code: json['code'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int),
      status: parsedStatus,
      failedAttempts: (json['failedAttempts'] as num?)?.toInt() ?? 0,
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble(),
      requesterNetwork: json['requesterNetwork'] as String?,
      verifiedAt: json['verifiedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['verifiedAt'] as int)
          : null,
    );
  }
}
