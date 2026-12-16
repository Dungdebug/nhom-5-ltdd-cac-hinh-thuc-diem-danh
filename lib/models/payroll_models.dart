import 'attendance_record.dart';

enum PayrollFilterMode { day, month, year }

enum EditRequestStatus { pending, approved, rejected }

class PayrollConfig {
  final double standardHoursPerDay;
  final double overtimeMultiplier;

  const PayrollConfig({
    this.standardHoursPerDay = 8.0,
    this.overtimeMultiplier = 1.5,
  });

  Map<String, dynamic> toJson() => {
        'standardHoursPerDay': standardHoursPerDay,
        'overtimeMultiplier': overtimeMultiplier,
      };

  factory PayrollConfig.fromJson(Map<String, dynamic> json) {
    return PayrollConfig(
      standardHoursPerDay:
          (json['standardHoursPerDay'] as num?)?.toDouble() ?? 8.0,
      overtimeMultiplier:
          (json['overtimeMultiplier'] as num?)?.toDouble() ?? 1.5,
    );
  }
}

class AttendanceEditRequest {
  final String id;
  final String recordId;
  final String username;
  final String fullName;
  final String studentCode;
  final String periodKey; // yyyy-MM hoặc yyyy-MM-dd
  final String managerUsername;
  final DateTime originalCheckIn;
  final DateTime? originalCheckOut;
  final DateTime requestedCheckIn;
  final DateTime? requestedCheckOut;
  final String reason;
  final EditRequestStatus status;
  final String? adminNote;
  final DateTime createdAt;
  final DateTime? reviewedAt;

  const AttendanceEditRequest({
    required this.id,
    required this.recordId,
    required this.username,
    required this.fullName,
    required this.studentCode,
    required this.periodKey,
    required this.managerUsername,
    required this.originalCheckIn,
    this.originalCheckOut,
    required this.requestedCheckIn,
    this.requestedCheckOut,
    required this.reason,
    this.status = EditRequestStatus.pending,
    this.adminNote,
    required this.createdAt,
    this.reviewedAt,
  });

  AttendanceEditRequest copyWith({
    EditRequestStatus? status,
    String? adminNote,
    DateTime? reviewedAt,
  }) {
    return AttendanceEditRequest(
      id: id,
      recordId: recordId,
      username: username,
      fullName: fullName,
      studentCode: studentCode,
      periodKey: periodKey,
      managerUsername: managerUsername,
      originalCheckIn: originalCheckIn,
      originalCheckOut: originalCheckOut,
      requestedCheckIn: requestedCheckIn,
      requestedCheckOut: requestedCheckOut,
      reason: reason,
      status: status ?? this.status,
      adminNote: adminNote ?? this.adminNote,
      createdAt: createdAt,
      reviewedAt: reviewedAt ?? this.reviewedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'recordId': recordId,
        'username': username,
        'fullName': fullName,
        'studentCode': studentCode,
        'periodKey': periodKey,
        'managerUsername': managerUsername,
        'originalCheckIn': originalCheckIn.millisecondsSinceEpoch,
        'originalCheckOut': originalCheckOut?.millisecondsSinceEpoch,
        'requestedCheckIn': requestedCheckIn.millisecondsSinceEpoch,
        'requestedCheckOut': requestedCheckOut?.millisecondsSinceEpoch,
        'reason': reason,
        'status': status.name,
        'adminNote': adminNote,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'reviewedAt': reviewedAt?.millisecondsSinceEpoch,
      };

  factory AttendanceEditRequest.fromJson(Map<String, dynamic> json) {
    final statusStr = json['status'] as String? ?? 'pending';
    return AttendanceEditRequest(
      id: json['id'] as String,
      recordId: json['recordId'] as String,
      username: json['username'] as String,
      fullName: json['fullName'] as String,
      studentCode: json['studentCode'] as String,
      periodKey: json['periodKey'] as String? ?? '',
      managerUsername: json['managerUsername'] as String? ?? 'ql001',
      originalCheckIn:
          DateTime.fromMillisecondsSinceEpoch(json['originalCheckIn'] as int),
      originalCheckOut: json['originalCheckOut'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              json['originalCheckOut'] as int,
            )
          : null,
      requestedCheckIn:
          DateTime.fromMillisecondsSinceEpoch(json['requestedCheckIn'] as int),
      requestedCheckOut: json['requestedCheckOut'] != null
          ? DateTime.fromMillisecondsSinceEpoch(
              json['requestedCheckOut'] as int,
            )
          : null,
      reason: json['reason'] as String? ?? '',
      status: EditRequestStatus.values.firstWhere(
        (s) => s.name == statusStr,
        orElse: () => EditRequestStatus.pending,
      ),
      adminNote: json['adminNote'] as String?,
      createdAt:
          DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int),
      reviewedAt: json['reviewedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['reviewedAt'] as int)
          : null,
    );
  }
}

class EmployeePayrollSummary {
  final String username;
  final String fullName;
  final String studentCode;
  final String role;
  final double hourlyRate;
  final int validDays;
  final int missingCheckOutCount;
  final int otpUsedCount;
  final int manualEditCount;
  final double regularHours;
  final double overtimeHours;
  final double totalWorkdays;
  final double regularPay;
  final double overtimePay;
  final double totalPay;
  final List<AttendanceRecord> records;

  const EmployeePayrollSummary({
    required this.username,
    required this.fullName,
    required this.studentCode,
    required this.role,
    required this.hourlyRate,
    required this.validDays,
    required this.missingCheckOutCount,
    required this.otpUsedCount,
    required this.manualEditCount,
    required this.regularHours,
    required this.overtimeHours,
    required this.totalWorkdays,
    required this.regularPay,
    required this.overtimePay,
    required this.totalPay,
    required this.records,
  });

  double get totalHours => regularHours + overtimeHours;

  bool get hasWarnings =>
      missingCheckOutCount > 0 || otpUsedCount > 0 || manualEditCount > 0;

  String get warningNote {
    final parts = <String>[];
    if (missingCheckOutCount > 0) {
      parts.add('Thiếu giờ ra: $missingCheckOutCount');
    }
    if (otpUsedCount > 0) {
      parts.add('Mã 4 số: $otpUsedCount');
    }
    if (manualEditCount > 0) {
      parts.add('Sửa tay: $manualEditCount');
    }
    return parts.isEmpty ? 'Hợp lệ' : parts.join(' | ');
  }
}
