import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/otp_request.dart';
import '../models/qr_session.dart';
import '../models/user_account.dart';

class OtpRequestDispatchResult {
  final bool success;
  final String? requestId;
  final DateTime? expiresAt;
  final String? message;

  const OtpRequestDispatchResult({
    required this.success,
    this.requestId,
    this.expiresAt,
    this.message,
  });
}

class OtpVerifyResult {
  final bool success;
  final String? verifiedCode;
  final String message;

  const OtpVerifyResult({
    required this.success,
    this.verifiedCode,
    required this.message,
  });
}

/// Dịch vụ tạo và xác thực mã 4 số đơn giản, không yêu cầu cùng mạng Wi-Fi hay GPS.
class OtpVerificationService {
  OtpVerificationService._();

  static final OtpVerificationService instance = OtpVerificationService._();

  static const Duration otpLifetime = Duration(minutes: 3);
  static const int maxVerifyAttempts = 5;
  static const String anyUserWildcard = '*';

  static const String _keyOtpRequests = 'otp_4digit_requests_v1';

  final _random = Random.secure();
  final StreamController<void> _changesController =
      StreamController<void>.broadcast();

  Stream<void> get onDataChanged => _changesController.stream;

  Future<List<OtpRequest>> getAllOtpRequests() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyOtpRequests);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => OtpRequest.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveOtpRequests(List<OtpRequest> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyOtpRequests,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    if (!_changesController.isClosed) {
      _changesController.add(null);
    }
  }

  /// Công nhân/Sinh viên bấm gửi yêu cầu mã 4 số -> mã hiện ngay trong tài khoản Quản lý
  Future<OtpRequestDispatchResult> requestFourDigitCode({
    required UserAccount student,
    required QrSession session,
  }) async {
    final created = await _createAndStoreOtp(
      username: student.username,
      fullName: student.fullName,
      studentCode: student.studentCode,
      sessionId: session.sessionId,
      sessionTitle: session.title,
    );

    return OtpRequestDispatchResult(
      success: true,
      requestId: created.id,
      expiresAt: created.expiresAt,
      message:
          'Mã 4 số đã được tạo và hiển thị trên tài khoản Quản lý. '
          'Vui lòng gặp Quản lý để lấy mã 4 số và nhập vào bên dưới!',
    );
  }

  /// Quản lý chủ động tạo nhanh mã 4 số (cho 1 nhân viên cụ thể hoặc mã chung cho mọi nhân viên)
  Future<OtpRequest> createCodeByManager({
    UserAccount? targetUser,
    String sessionTitle = 'Mã xác thực do Quản lý cấp',
  }) async {
    return _createAndStoreOtp(
      username: targetUser?.username ?? anyUserWildcard,
      fullName: targetUser?.fullName ?? 'Tất cả nhân viên / sinh viên',
      studentCode: targetUser?.studentCode ?? 'CHUNG',
      sessionId: 'MGR-${DateTime.now().millisecondsSinceEpoch}',
      sessionTitle: sessionTitle,
    );
  }

  Future<OtpRequest> _createAndStoreOtp({
    required String username,
    required String fullName,
    required String studentCode,
    required String sessionId,
    required String sessionTitle,
  }) async {
    final list = await getAllOtpRequests();
    final now = DateTime.now();

    // Hủy các mã pending cũ của cùng đối tượng để chỉ giữ mã mới nhất
    final updated = list.map((item) {
      if (item.username.toLowerCase() == username.toLowerCase() &&
          item.status == OtpRequestStatus.pending) {
        return item.copyWith(status: OtpRequestStatus.expired);
      }
      return item;
    }).toList();

    final code = _random.nextInt(10000).toString().padLeft(4, '0');
    final request = OtpRequest(
      id: 'OTP-${now.millisecondsSinceEpoch}-${_random.nextInt(999)}',
      username: username,
      fullName: fullName,
      studentCode: studentCode,
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      code: code,
      createdAt: now,
      expiresAt: now.add(otpLifetime),
      status: OtpRequestStatus.pending,
    );

    updated.insert(0, request);
    if (updated.length > 50) {
      updated.removeRange(50, updated.length);
    }
    await _saveOtpRequests(updated);
    return request;
  }

  /// Xác thực mã 4 số (chỉ kiểm tra đúng mã, còn hạn 3 phút và chưa sử dụng — không kiểm tra Wi-Fi/GPS)
  Future<OtpVerifyResult> verifyFourDigitCode({
    required String username,
    required String inputCode,
    String? requestId,
  }) async {
    final cleanedCode = inputCode.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(cleanedCode)) {
      return const OtpVerifyResult(
        success: false,
        message: 'Vui lòng nhập đủ 4 chữ số.',
      );
    }

    final list = await getAllOtpRequests();
    final userLower = username.toLowerCase();

    // 1. Tìm đúng mã còn hiệu lực khớp cho tài khoản này (hoặc mã chung Quản lý tạo)
    var matchIdx = list.indexWhere((r) {
      if (r.status != OtpRequestStatus.pending) return false;
      if (r.isExpiredNow) return false;
      final belongsToUser = r.username.toLowerCase() == userLower ||
          r.username == anyUserWildcard;
      return belongsToUser && r.code == cleanedCode;
    });

    if (matchIdx != -1) {
      final matched = list[matchIdx];
      list[matchIdx] = matched.copyWith(
        status: OtpRequestStatus.verified,
        verifiedAt: DateTime.now(),
      );
      await _saveOtpRequests(list);
      return OtpVerifyResult(
        success: true,
        verifiedCode: matched.code,
        message: 'Xác thực mã 4 số thành công!',
      );
    }

    // 2. Nếu không khớp -> kiểm tra xem có yêu cầu đang chờ nào để báo lỗi cụ thể
    final activeIdx = requestId != null
        ? list.indexWhere((r) => r.id == requestId)
        : list.indexWhere(
            (r) =>
                (r.username.toLowerCase() == userLower ||
                    r.username == anyUserWildcard) &&
                r.status == OtpRequestStatus.pending,
          );

    if (activeIdx == -1) {
      return const OtpVerifyResult(
        success: false,
        message:
            'Mã 4 số không đúng hoặc chưa được tạo. Vui lòng gửi yêu cầu mã mới hoặc lấy mã từ Quản lý.',
      );
    }

    final active = list[activeIdx];
    if (active.status == OtpRequestStatus.verified) {
      return const OtpVerifyResult(
        success: false,
        message: 'Mã 4 số này đã được sử dụng.',
      );
    }

    if (active.isExpiredNow) {
      list[activeIdx] = active.copyWith(status: OtpRequestStatus.expired);
      await _saveOtpRequests(list);
      return const OtpVerifyResult(
        success: false,
        message: 'Mã 4 số đã hết hạn (3 phút). Vui lòng tạo mã mới.',
      );
    }

    final attempts = active.failedAttempts + 1;
    list[activeIdx] = active.copyWith(
      failedAttempts: attempts,
      status: attempts >= maxVerifyAttempts
          ? OtpRequestStatus.expired
          : OtpRequestStatus.pending,
    );
    await _saveOtpRequests(list);

    final remain = maxVerifyAttempts - attempts;
    return OtpVerifyResult(
      success: false,
      message: remain > 0
          ? 'Mã 4 số không chính xác! Còn $remain lần thử.'
          : 'Nhập sai quá 5 lần. Mã đã bị hủy, vui lòng yêu cầu mã mới.',
    );
  }
}
