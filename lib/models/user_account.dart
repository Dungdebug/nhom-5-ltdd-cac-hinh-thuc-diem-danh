class UserAccount {
  final String username;
  final String password;
  final String fullName;
  final String studentCode;
  final String role;
  final double hourlyRate;
  final bool isLocked;
  final String? lockReason;
  final bool isDeleted;
  final String? faceImagePath;
  final List<double>? faceSignature;

  const UserAccount({
    required this.username,
    required this.password,
    required this.fullName,
    required this.studentCode,
    required this.role,
    this.hourlyRate = 50000,
    this.isLocked = false,
    this.lockReason,
    this.isDeleted = false,
    this.faceImagePath,
    this.faceSignature,
  });

  bool get isAdmin =>
      role == 'Admin' || username.toLowerCase() == 'admin';

  bool get isManager => role == 'Quản lý' || role == 'Giảng viên';

  UserAccount copyWith({
    String? password,
    String? fullName,
    String? studentCode,
    String? role,
    double? hourlyRate,
    bool? isLocked,
    String? lockReason,
    bool clearLockReason = false,
    bool? isDeleted,
    String? faceImagePath,
    List<double>? faceSignature,
  }) {
    return UserAccount(
      username: username,
      password: password ?? this.password,
      fullName: fullName ?? this.fullName,
      studentCode: studentCode ?? this.studentCode,
      role: role ?? this.role,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      isLocked: isLocked ?? this.isLocked,
      lockReason: clearLockReason ? null : (lockReason ?? this.lockReason),
      isDeleted: isDeleted ?? this.isDeleted,
      faceImagePath: faceImagePath ?? this.faceImagePath,
      faceSignature: faceSignature ?? this.faceSignature,
    );
  }

  Map<String, dynamic> toJson() => {
        'username': username,
        'password': password,
        'fullName': fullName,
        'studentCode': studentCode,
        'role': role,
        'hourlyRate': hourlyRate,
        'isLocked': isLocked,
        'lockReason': lockReason,
        'isDeleted': isDeleted,
        'faceImagePath': faceImagePath,
        'faceSignature': faceSignature,
      };

  factory UserAccount.fromJson(Map<String, dynamic> json) {
    return UserAccount(
      username: json['username'] as String,
      password: json['password'] as String,
      fullName: json['fullName'] as String,
      studentCode: json['studentCode'] as String,
      role: json['role'] as String,
      hourlyRate: (json['hourlyRate'] as num?)?.toDouble() ?? 50000,
      isLocked: json['isLocked'] as bool? ?? false,
      lockReason: json['lockReason'] as String?,
      isDeleted: json['isDeleted'] as bool? ?? false,
      faceImagePath: json['faceImagePath'] as String?,
      faceSignature: (json['faceSignature'] as List<dynamic>?)
          ?.map((e) => (e as num).toDouble())
          .toList(),
    );
  }
}
