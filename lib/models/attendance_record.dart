class AttendanceRecord {
  final String id;
  final String username;
  final String fullName;
  final String studentCode;
  final String sessionId;
  final String sessionTitle;
  final DateTime timestamp; // Thời gian vào ca (check-in)
  final DateTime? checkOutTime; // Thời gian ra ca (check-out)
  final String checkInPhotoPath;
  final bool faceMatched;
  final String verificationMethod;
  final String? otpCode;
  final double? distanceMeters;
  final String? networkName;
  final double hourlyRate;
  final bool isManualEdited;
  final String? note;

  const AttendanceRecord({
    required this.id,
    required this.username,
    required this.fullName,
    required this.studentCode,
    required this.sessionId,
    required this.sessionTitle,
    required this.timestamp,
    this.checkOutTime,
    required this.checkInPhotoPath,
    required this.faceMatched,
    this.verificationMethod = 'FACE',
    this.otpCode,
    this.distanceMeters,
    this.networkName,
    this.hourlyRate = 50000,
    this.isManualEdited = false,
    this.note,
  });

  bool get hasValidCheckOut =>
      checkOutTime != null && checkOutTime!.isAfter(timestamp);

  double get workedHours {
    if (!hasValidCheckOut) return 0;
    final minutes = checkOutTime!.difference(timestamp).inMinutes;
    return minutes <= 0 ? 0 : minutes / 60.0;
  }

  AttendanceRecord copyWith({
    DateTime? timestamp,
    DateTime? checkOutTime,
    String? checkInPhotoPath,
    bool? faceMatched,
    String? verificationMethod,
    String? otpCode,
    double? distanceMeters,
    String? networkName,
    double? hourlyRate,
    bool? isManualEdited,
    String? note,
  }) {
    return AttendanceRecord(
      id: id,
      username: username,
      fullName: fullName,
      studentCode: studentCode,
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      timestamp: timestamp ?? this.timestamp,
      checkOutTime: checkOutTime ?? this.checkOutTime,
      checkInPhotoPath: checkInPhotoPath ?? this.checkInPhotoPath,
      faceMatched: faceMatched ?? this.faceMatched,
      verificationMethod: verificationMethod ?? this.verificationMethod,
      otpCode: otpCode ?? this.otpCode,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      networkName: networkName ?? this.networkName,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      isManualEdited: isManualEdited ?? this.isManualEdited,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'fullName': fullName,
        'studentCode': studentCode,
        'sessionId': sessionId,
        'sessionTitle': sessionTitle,
        'timestamp': timestamp.millisecondsSinceEpoch,
        'checkOutTime': checkOutTime?.millisecondsSinceEpoch,
        'checkInPhotoPath': checkInPhotoPath,
        'faceMatched': faceMatched,
        'verificationMethod': verificationMethod,
        'otpCode': otpCode,
        'distanceMeters': distanceMeters,
        'networkName': networkName,
        'hourlyRate': hourlyRate,
        'isManualEdited': isManualEdited,
        'note': note,
      };

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      id: json['id'] as String,
      username: json['username'] as String,
      fullName: json['fullName'] as String,
      studentCode: json['studentCode'] as String,
      sessionId: json['sessionId'] as String,
      sessionTitle: json['sessionTitle'] as String,
      timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp'] as int),
      checkOutTime: json['checkOutTime'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['checkOutTime'] as int)
          : null,
      checkInPhotoPath: json['checkInPhotoPath'] as String,
      faceMatched: json['faceMatched'] as bool? ?? true,
      verificationMethod: json['verificationMethod'] as String? ?? 'FACE',
      otpCode: json['otpCode'] as String?,
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble(),
      networkName: json['networkName'] as String?,
      hourlyRate: (json['hourlyRate'] as num?)?.toDouble() ?? 50000,
      isManualEdited: json['isManualEdited'] as bool? ?? false,
      note: json['note'] as String?,
    );
  }
}
