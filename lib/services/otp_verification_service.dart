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

class SmartOtpSnapshot {
  final String code;
  final int timeSlot;
  final DateTime expiresAt;
  final Duration remaining;

  const SmartOtpSnapshot({
    required this.code,
    required this.timeSlot,
    required this.expiresAt,
    required this.remaining,
  });
}

/// Dịch vụ xác thực mã 4 số theo cơ chế Smart OTP (TOTP - chuẩn đồng bộ theo thời gian UTC):
/// - Mỗi tài khoản định danh (username + studentCode) có một mã 4 số RIÊNG BIỆT, tự đổi mỗi 3 phút.
/// - Hai điện thoại khác nhau (khác mạng 4G/Wi-Fi, thậm chí offline) luôn khớp chính xác cùng 1 mã
///   mà không cần server trung gian, không cần cùng Wi-Fi hay GPS.
class OtpVerificationService {
  OtpVerificationService._();

  static final OtpVerificationService instance = OtpVerificationService._();

  static const Duration otpLifetime = Duration(minutes: 3);
  static const int _slotDurationSeconds = 180; // 3 phút
  static const int maxVerifyAttempts = 5;
  static const String anyUserWildcard = '*';

  // Khóa bí mật nội bộ dùng chung giữa các bản cài app của hệ thống
  static const String _smartOtpSecret = 'DIEMDANH_NHOM5_SMART_OTP_V1_2026';

  static const String _keyOtpRequests = 'otp_4digit_requests_v1';
  static const String _keyUsedSmartSlots = 'otp_used_smart_slots_v1';

  final _random = Random.secure();
  final StreamController<void> _changesController =
      StreamController<void>.broadcast();

  Stream<void> get onDataChanged => _changesController.stream;

  // ===================== SMART OTP (TOTP ĐỒNG BỘ 2 MÁY) =====================

  int currentTimeSlot([DateTime? now]) {
    final utcMs = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    return utcMs ~/ (_slotDurationSeconds * 1000);
  }

  DateTime slotExpiresAt(int slot) {
    final nextSlotUtcMs = (slot + 1) * _slotDurationSeconds * 1000;
    return DateTime.fromMillisecondsSinceEpoch(nextSlotUtcMs, isUtc: true)
        .toLocal();
  }

  Duration currentSlotRemaining([DateTime? now]) {
    final reference = now ?? DateTime.now();
    final expires = slotExpiresAt(currentTimeSlot(reference));
    final diff = expires.difference(reference);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Sinh mã Smart OTP 4 số RIÊNG cho từng tài khoản định danh tại 1 khung thời gian 3 phút.
  String generateSmartOtpForUser({
    required String username,
    required String studentCode,
    int? timeSlot,
  }) {
    final slot = timeSlot ?? currentTimeSlot();
    final normalizedUser = username.trim().toLowerCase();
    final normalizedCode = studentCode.trim().toUpperCase();
    final message = '$normalizedUser|$normalizedCode|$slot';
    final digest = _hmacSha256(
      utf8.encode(_smartOtpSecret),
      utf8.encode(message),
    );
    // Dynamic truncation theo chuẩn RFC 4226
    final offset = digest[digest.length - 1] & 0x0f;
    final binary = ((digest[offset] & 0x7f) << 24) |
        ((digest[offset + 1] & 0xff) << 16) |
        ((digest[offset + 2] & 0xff) << 8) |
        (digest[offset + 3] & 0xff);
    return (binary % 10000).toString().padLeft(4, '0');
  }

  SmartOtpSnapshot getCurrentSmartOtp(UserAccount user) {
    final now = DateTime.now();
    final slot = currentTimeSlot(now);
    final expires = slotExpiresAt(slot);
    final rem = expires.difference(now);
    return SmartOtpSnapshot(
      code: generateSmartOtpForUser(
        username: user.username,
        studentCode: user.studentCode,
        timeSlot: slot,
      ),
      timeSlot: slot,
      expiresAt: expires,
      remaining: rem.isNegative ? Duration.zero : rem,
    );
  }

  // ===================== YÊU CẦU & XÁC THỰC MÃ 4 SỐ =====================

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

  /// Tự động kích hoạt phiên mã 4 số cho tài khoản định danh khi vừa mở màn hình Cách 2
  Future<OtpRequestDispatchResult> requestFourDigitCode({
    required UserAccount student,
    required QrSession session,
  }) async {
    final smart = getCurrentSmartOtp(student);

    // Đồng thời ghi nhận lịch sử yêu cầu cục bộ (hữu ích khi test chuyển tài khoản trên 1 máy)
    final created = await _createAndStoreOtp(
      username: student.username,
      fullName: student.fullName,
      studentCode: student.studentCode,
      sessionId: session.sessionId,
      sessionTitle: session.title,
      forcedCode: smart.code,
      forcedExpiresAt: smart.expiresAt,
    );

    return OtpRequestDispatchResult(
      success: true,
      requestId: created.id,
      expiresAt: smart.expiresAt,
      message:
          'Mã 4 số của riêng ${student.fullName} (${student.studentCode}) đang hiển thị trên tab "Mã 4 số" của tài khoản Quản lý. '
          'Hãy đến gặp Quản lý để lấy mã và nhập vào bên dưới!',
    );
  }

  /// Quản lý chủ động tạo nhanh mã 4 số thủ công (nếu dùng trên cùng máy)
  Future<OtpRequest> createCodeByManager({
    UserAccount? targetUser,
    String sessionTitle = 'Mã xác thực do Quản lý cấp',
  }) async {
    if (targetUser != null) {
      final smart = getCurrentSmartOtp(targetUser);
      return _createAndStoreOtp(
        username: targetUser.username,
        fullName: targetUser.fullName,
        studentCode: targetUser.studentCode,
        sessionId: 'MGR-${DateTime.now().millisecondsSinceEpoch}',
        sessionTitle: sessionTitle,
        forcedCode: smart.code,
        forcedExpiresAt: smart.expiresAt,
      );
    }
    return _createAndStoreOtp(
      username: anyUserWildcard,
      fullName: 'Tất cả nhân viên / sinh viên',
      studentCode: 'CHUNG',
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
    String? forcedCode,
    DateTime? forcedExpiresAt,
  }) async {
    final list = await getAllOtpRequests();
    final now = DateTime.now();

    final updated = list.map((item) {
      if (item.username.toLowerCase() == username.toLowerCase() &&
          item.status == OtpRequestStatus.pending) {
        return item.copyWith(status: OtpRequestStatus.expired);
      }
      return item;
    }).toList();

    final code = forcedCode ?? _random.nextInt(10000).toString().padLeft(4, '0');
    final request = OtpRequest(
      id: 'OTP-${now.millisecondsSinceEpoch}-${_random.nextInt(999)}',
      username: username,
      fullName: fullName,
      studentCode: studentCode,
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      code: code,
      createdAt: now,
      expiresAt: forcedExpiresAt ?? now.add(otpLifetime),
      status: OtpRequestStatus.pending,
    );

    updated.insert(0, request);
    if (updated.length > 50) {
      updated.removeRange(50, updated.length);
    }
    await _saveOtpRequests(updated);
    return request;
  }

  /// Xác thực mã 4 số:
  /// 1. Kiểm tra khớp Smart OTP của riêng tài khoản định danh (hỗ trợ sai lệch đồng hồ ±1 khung) -> hoạt động 100% trên 2 máy khác mạng!
  /// 2. Hoặc khớp mã thủ công/mã chung do Quản lý tạo trên cùng máy.
  Future<OtpVerifyResult> verifyFourDigitCode({
    required UserAccount user,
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

    final now = DateTime.now();
    final curSlot = currentTimeSlot(now);
    final remaining = currentSlotRemaining(now);

    // Cho phép khung hiện tại, khung vừa kết thúc (tránh gõ sát giây 00:00),
    // và khung kế tiếp nếu còn < 30 giây (bù lệch đồng hồ nhẹ giữa 2 điện thoại).
    final candidateSlots = <int>[
      curSlot,
      curSlot - 1,
      if (remaining.inSeconds <= 30) curSlot + 1,
    ];

    for (final slot in candidateSlots) {
      final expected = generateSmartOtpForUser(
        username: user.username,
        studentCode: user.studentCode,
        timeSlot: slot,
      );
      if (expected == cleanedCode) {
        final alreadyUsed = await _isSmartSlotUsed(user.username, slot, cleanedCode);
        if (alreadyUsed) {
          return const OtpVerifyResult(
            success: false,
            message:
                'Mã 4 số này đã được sử dụng cho lượt trước. Vui lòng đợi mã mới khi đồng hồ hết vòng!',
          );
        }

        await _markSmartSlotUsed(user.username, slot, cleanedCode);
        await _markLocalRequestVerified(user.username, cleanedCode, requestId);
        return OtpVerifyResult(
          success: true,
          verifiedCode: cleanedCode,
          message: 'Xác thực mã 4 số thành công!',
        );
      }
    }

    // Dự phòng: kiểm tra mã chung/mã thủ công trên cùng máy
    final list = await getAllOtpRequests();
    final userLower = user.username.toLowerCase();
    final matchIdx = list.indexWhere((r) {
      if (r.status != OtpRequestStatus.pending || r.isExpiredNow) return false;
      final belongs = r.username.toLowerCase() == userLower ||
          r.username == anyUserWildcard;
      return belongs && r.code == cleanedCode;
    });

    if (matchIdx != -1) {
      final matched = list[matchIdx];
      list[matchIdx] = matched.copyWith(
        status: OtpRequestStatus.verified,
        verifiedAt: now,
      );
      await _saveOtpRequests(list);
      return OtpVerifyResult(
        success: true,
        verifiedCode: matched.code,
        message: 'Xác thực mã 4 số thành công!',
      );
    }

    return OtpVerifyResult(
      success: false,
      message:
          'Mã 4 số không đúng với tài khoản ${user.fullName} (${user.studentCode}) hoặc đã hết hạn 3 phút. '
          'Vui lòng kiểm tra lại đúng dòng tên bạn trên máy Quản lý!',
    );
  }

  Future<void> _markLocalRequestVerified(
    String username,
    String code,
    String? requestId,
  ) async {
    final list = await getAllOtpRequests();
    final idx = list.indexWhere(
      (r) =>
          (requestId != null && r.id == requestId) ||
          (r.username.toLowerCase() == username.toLowerCase() &&
              r.code == code &&
              r.status == OtpRequestStatus.pending),
    );
    if (idx != -1) {
      list[idx] = list[idx].copyWith(
        status: OtpRequestStatus.verified,
        verifiedAt: DateTime.now(),
      );
      await _saveOtpRequests(list);
    }
  }

  Future<bool> _isSmartSlotUsed(String username, int slot, String code) async {
    final prefs = await SharedPreferences.getInstance();
    final used = prefs.getStringList(_keyUsedSmartSlots) ?? [];
    final key = '${username.toLowerCase()}|$slot|$code';
    return used.contains(key);
  }

  Future<void> _markSmartSlotUsed(String username, int slot, String code) async {
    final prefs = await SharedPreferences.getInstance();
    final used = List<String>.from(prefs.getStringList(_keyUsedSmartSlots) ?? []);
    final key = '${username.toLowerCase()}|$slot|$code';
    if (!used.contains(key)) {
      used.insert(0, key);
      if (used.length > 60) {
        used.removeRange(60, used.length);
      }
      await prefs.setStringList(_keyUsedSmartSlots, used);
    }
  }

  // ===================== PURE-DART HMAC-SHA256 (KHÔNG CẦN PACKAGE NGOÀI) =====================

  List<int> _hmacSha256(List<int> key, List<int> message) {
    const blockSize = 64;
    var k = key.length > blockSize ? _sha256(key) : List<int>.from(key);
    if (k.length < blockSize) {
      k = [...k, ...List<int>.filled(blockSize - k.length, 0)];
    }

    final oKeyPad = List<int>.generate(blockSize, (i) => k[i] ^ 0x5c);
    final iKeyPad = List<int>.generate(blockSize, (i) => k[i] ^ 0x36);

    final inner = _sha256([...iKeyPad, ...message]);
    return _sha256([...oKeyPad, ...inner]);
  }

  List<int> _sha256(List<int> data) {
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
      0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
      0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
      0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
      0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
      0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
      0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
      0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
      0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final bitLen = data.length * 8;
    final padded = List<int>.from(data)..add(0x80);
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (var i = 7; i >= 0; i--) {
      padded.add((bitLen >> (i * 8)) & 0xff);
    }

    int rotr(int x, int n) => ((x & 0xffffffff) >> n) | ((x << (32 - n)) & 0xffffffff);

    final w = List<int>.filled(64, 0);
    for (var chunk = 0; chunk < padded.length; chunk += 64) {
      for (var i = 0; i < 16; i++) {
        final idx = chunk + i * 4;
        w[i] = ((padded[idx] & 0xff) << 24) |
            ((padded[idx + 1] & 0xff) << 16) |
            ((padded[idx + 2] & 0xff) << 8) |
            (padded[idx + 3] & 0xff);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ ((w[i - 15] & 0xffffffff) >> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ ((w[i - 2] & 0xffffffff) >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final result = <int>[];
    for (final h in [h0, h1, h2, h3, h4, h5, h6, h7]) {
      result.add((h >> 24) & 0xff);
      result.add((h >> 16) & 0xff);
      result.add((h >> 8) & 0xff);
      result.add(h & 0xff);
    }
    return result;
  }
}
