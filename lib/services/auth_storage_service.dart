import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/attendance_record.dart';
import '../models/payroll_models.dart';
import '../models/user_account.dart';

class LoginResult {
  final UserAccount? user;
  final String? errorMessage;

  const LoginResult({this.user, this.errorMessage});
}

class ActionResult {
  final bool success;
  final String message;

  const ActionResult({required this.success, required this.message});
}

class AuthStorageService {
  static const String _keyLoggedInUser = 'logged_in_username';
  static const String _keyUserPrefix = 'user_profile_';
  static const String _keyAccountsList = 'accounts_directory_v1';
  static const String _keyAttendanceList = 'attendance_records';
  static const String _keyLockedPeriods = 'locked_timesheet_periods_v1';
  static const String _keyEditRequests = 'attendance_edit_requests_v1';
  static const String _keyPayrollConfig = 'payroll_config_v1';

  static const List<UserAccount> defaultSeedAccounts = [
    UserAccount(
      username: 'sv001',
      password: '123456',
      fullName: 'Nguyễn Văn An',
      studentCode: 'SV2026001',
      role: 'Công nhân / Sinh viên',
      hourlyRate: 50000,
    ),
    UserAccount(
      username: 'sv002',
      password: '123456',
      fullName: 'Trần Thị Bình',
      studentCode: 'SV2026002',
      role: 'Công nhân / Sinh viên',
      hourlyRate: 55000,
    ),
    UserAccount(
      username: 'ql001',
      password: '123456',
      fullName: 'Phạm Quốc Hùng',
      studentCode: 'QL001',
      role: 'Quản lý',
      hourlyRate: 80000,
    ),
    UserAccount(
      username: 'admin',
      password: '123456',
      fullName: 'Lê Minh Tuấn',
      studentCode: 'AD001',
      role: 'Admin',
      hourlyRate: 100000,
    ),
  ];

  // Giữ alias tương thích cũ
  static List<UserAccount> get demoAccounts => defaultSeedAccounts;

  Future<List<UserAccount>> getAllAccounts({bool includeDeleted = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyAccountsList);

    List<UserAccount> accounts;
    if (raw == null) {
      accounts = List<UserAccount>.from(defaultSeedAccounts);
      await prefs.setString(
        _keyAccountsList,
        jsonEncode(accounts.map((e) => e.toJson()).toList()),
      );
    } else {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        accounts = decoded
            .map((e) => UserAccount.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {
        accounts = List<UserAccount>.from(defaultSeedAccounts);
      }

      // Đảm bảo các tài khoản cốt lõi (như ql001, admin) có mặt nếu dữ liệu cũ thiếu
      var changed = false;
      for (final seed in defaultSeedAccounts) {
        final exists = accounts.any(
          (a) => a.username.toLowerCase() == seed.username.toLowerCase(),
        );
        if (!exists) {
          accounts.add(seed);
          changed = true;
        }
      }
      if (changed) {
        await prefs.setString(
          _keyAccountsList,
          jsonEncode(accounts.map((e) => e.toJson()).toList()),
        );
      }
    }

    if (includeDeleted) return accounts;
    return accounts.where((a) => !a.isDeleted).toList();
  }

  Future<void> _saveAccounts(List<UserAccount> accounts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyAccountsList,
      jsonEncode(accounts.map((e) => e.toJson()).toList()),
    );
  }

  Future<LoginResult> loginWithStatus(String username, String password) async {
    final normalized = username.trim().toLowerCase();
    final all = await getAllAccounts(includeDeleted: true);
    final match = all.where(
      (u) => u.username.toLowerCase() == normalized && u.password == password,
    );
    if (match.isEmpty) {
      return const LoginResult(
        errorMessage: 'Sai tên đăng nhập hoặc mật khẩu!',
      );
    }

    final acc = match.first;
    if (acc.isDeleted) {
      return const LoginResult(
        errorMessage: 'Tài khoản này đã bị Admin xóa khỏi hệ thống.',
      );
    }
    if (acc.isLocked) {
      final reasonText =
          (acc.lockReason != null && acc.lockReason!.trim().isNotEmpty)
              ? ' Lý do: ${acc.lockReason}'
              : '';
      return LoginResult(
        errorMessage: 'Tài khoản đang bị khóa!$reasonText',
      );
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLoggedInUser, acc.username);
    final fullProfile = await getUserProfile(acc.username);
    return LoginResult(user: fullProfile);
  }

  Future<UserAccount?> login(String username, String password) async {
    final res = await loginWithStatus(username, password);
    return res.user;
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLoggedInUser);
  }

  Future<UserAccount?> getCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString(_keyLoggedInUser);
    if (username == null) return null;
    final profile = await getUserProfile(username);
    if (profile == null || profile.isLocked || profile.isDeleted) {
      await prefs.remove(_keyLoggedInUser);
      return null;
    }
    return profile;
  }

  Future<UserAccount?> getUserProfile(String username) async {
    final all = await getAllAccounts(includeDeleted: true);
    final baseMatch = all.where(
      (u) => u.username.toLowerCase() == username.toLowerCase(),
    );
    if (baseMatch.isEmpty) return null;
    final base = baseMatch.first;

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyUserPrefix${base.username}');
    if (raw == null) return base;

    try {
      final saved =
          UserAccount.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      final pathExists = saved.faceImagePath != null &&
          await File(saved.faceImagePath!).exists();
      return base.copyWith(
        faceImagePath: pathExists ? saved.faceImagePath : null,
        faceSignature: pathExists ? saved.faceSignature : null,
      );
    } catch (_) {
      return base;
    }
  }

  // ==================== ADMIN: QUẢN LÝ TÀI KHOẢN ====================

  Future<ActionResult> addAccount(UserAccount newAccount) async {
    final all = await getAllAccounts(includeDeleted: true);
    final uname = newAccount.username.trim().toLowerCase();
    final code = newAccount.studentCode.trim().toLowerCase();

    if (uname.isEmpty || newAccount.password.isEmpty || newAccount.fullName.trim().isEmpty) {
      return const ActionResult(
        success: false,
        message: 'Vui lòng điền đầy đủ tài khoản, mật khẩu và họ tên.',
      );
    }

    if (all.any((a) => !a.isDeleted && a.username.toLowerCase() == uname)) {
      return const ActionResult(
        success: false,
        message: 'Tên đăng nhập đã tồn tại.',
      );
    }
    if (code.isNotEmpty &&
        all.any((a) => !a.isDeleted && a.studentCode.toLowerCase() == code)) {
      return const ActionResult(
        success: false,
        message: 'Mã nhân sự / SV đã tồn tại.',
      );
    }

    all.add(newAccount);
    await _saveAccounts(all);
    return const ActionResult(
      success: true,
      message: 'Đã thêm tài khoản mới thành công.',
    );
  }

  Future<ActionResult> updateAccount(UserAccount updated) async {
    final all = await getAllAccounts(includeDeleted: true);
    final idx = all.indexWhere(
      (a) => a.username.toLowerCase() == updated.username.toLowerCase(),
    );
    if (idx == -1) {
      return const ActionResult(
        success: false,
        message: 'Không tìm thấy tài khoản cần cập nhật.',
      );
    }

    final codeLower = updated.studentCode.trim().toLowerCase();
    final duplicateCode = all.any(
      (a) =>
          !a.isDeleted &&
          a.username.toLowerCase() != updated.username.toLowerCase() &&
          a.studentCode.toLowerCase() == codeLower,
    );
    if (duplicateCode) {
      return const ActionResult(
        success: false,
        message: 'Mã nhân sự / SV bị trùng với tài khoản khác.',
      );
    }

    all[idx] = updated;
    await _saveAccounts(all);
    return const ActionResult(
      success: true,
      message: 'Đã cập nhật thông tin tài khoản.',
    );
  }

  Future<ActionResult> setAccountLock({
    required String targetUsername,
    required String currentAdminUsername,
    required bool lock,
    String? reason,
  }) async {
    if (lock &&
        targetUsername.toLowerCase() == currentAdminUsername.toLowerCase()) {
      return const ActionResult(
        success: false,
        message: 'Không thể tự khóa tài khoản Admin đang đăng nhập.',
      );
    }

    final all = await getAllAccounts(includeDeleted: true);
    final idx = all.indexWhere(
      (a) => a.username.toLowerCase() == targetUsername.toLowerCase(),
    );
    if (idx == -1) {
      return const ActionResult(
        success: false,
        message: 'Không tìm thấy tài khoản.',
      );
    }

    all[idx] = lock
        ? all[idx].copyWith(isLocked: true, lockReason: reason?.trim())
        : all[idx].copyWith(isLocked: false, clearLockReason: true);
    await _saveAccounts(all);

    return ActionResult(
      success: true,
      message: lock
          ? 'Đã khóa tài khoản $targetUsername.'
          : 'Đã mở khóa và xóa trạng thái khóa cho $targetUsername.',
    );
  }

  Future<ActionResult> deleteAccountSafely({
    required String targetUsername,
    required String currentAdminUsername,
  }) async {
    if (targetUsername.toLowerCase() == currentAdminUsername.toLowerCase()) {
      return const ActionResult(
        success: false,
        message: 'Không thể tự xóa tài khoản Admin đang đăng nhập.',
      );
    }

    final all = await getAllAccounts(includeDeleted: true);
    final idx = all.indexWhere(
      (a) => a.username.toLowerCase() == targetUsername.toLowerCase(),
    );
    if (idx == -1) {
      return const ActionResult(
        success: false,
        message: 'Không tìm thấy tài khoản.',
      );
    }

    final target = all[idx];
    if (target.isAdmin) {
      final activeAdmins =
          all.where((a) => a.isAdmin && !a.isDeleted && !a.isLocked).length;
      if (activeAdmins <= 1 && !target.isLocked) {
        return const ActionResult(
          success: false,
          message: 'Phải giữ lại ít nhất 1 tài khoản Admin đang hoạt động.',
        );
      }
    }

    final history = await getAttendanceRecords(username: target.username);
    if (history.isNotEmpty) {
      // Xóa mềm để bảo toàn lịch sử chấm công & bảng lương cũ
      all[idx] = target.copyWith(
        isDeleted: true,
        isLocked: true,
        lockReason: 'Tài khoản đã bị Admin xóa',
      );
      await _saveAccounts(all);
      return ActionResult(
        success: true,
        message:
            'Đã xóa tài khoản ${target.fullName} (giữ lại ${history.length} bản ghi lịch sử để không sai bảng lương).',
      );
    } else {
      all.removeAt(idx);
      await _saveAccounts(all);
      return ActionResult(
        success: true,
        message: 'Đã xóa vĩnh viễn tài khoản ${target.fullName}.',
      );
    }
  }

  /// Định danh nhân viên/sinh viên từ chuỗi quét QR hoặc Barcode.
  Future<UserAccount?> findUserByIdentityCode(String rawCode) async {
    final trimmed = rawCode.trim();
    if (trimmed.isEmpty) return null;

    final candidates = <String>{trimmed.toLowerCase()};

    if (trimmed.toUpperCase().startsWith('EMP:')) {
      final parts = trimmed.split(':');
      if (parts.length >= 2 && parts[1].trim().isNotEmpty) {
        candidates.add(parts[1].trim().toLowerCase());
      }
    }

    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final map = jsonDecode(trimmed) as Map<String, dynamic>;
        for (final key in ['studentCode', 'employeeCode', 'code', 'username']) {
          final val = map[key];
          if (val is String && val.trim().isNotEmpty) {
            candidates.add(val.trim().toLowerCase());
          }
        }
      } catch (_) {}
    }

    final all = await getAllAccounts(includeDeleted: true);
    for (final acc in all) {
      final codeLower = acc.studentCode.toLowerCase();
      final userLower = acc.username.toLowerCase();
      if (candidates.contains(codeLower) || candidates.contains(userLower)) {
        return getUserProfile(acc.username);
      }
    }
    return null;
  }

  // ==================== ẢNH KHUÔN MẶT & CHẤM CÔNG ====================

  Future<UserAccount> saveUserFacePhoto({
    required UserAccount user,
    required File sourceFile,
    List<double>? faceSignature,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final facesDir = Directory('${appDir.path}/faces');
    if (!await facesDir.exists()) {
      await facesDir.create(recursive: true);
    }

    final destPath =
        '${facesDir.path}/${user.username}_face_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await sourceFile.copy(destPath);

    final updated = user.copyWith(
      faceImagePath: destPath,
      faceSignature: faceSignature,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_keyUserPrefix${user.username}',
      jsonEncode(updated.toJson()),
    );
    return updated;
  }

  Future<String> saveCheckInPhoto(String username, File sourceFile) async {
    final appDir = await getApplicationDocumentsDirectory();
    final checkinsDir = Directory('${appDir.path}/checkins');
    if (!await checkinsDir.exists()) {
      await checkinsDir.create(recursive: true);
    }

    final destPath =
        '${checkinsDir.path}/${username}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await sourceFile.copy(destPath);
    return destPath;
  }

  Future<void> addAttendanceRecord(AttendanceRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final list = await getAttendanceRecords();
    list.insert(0, record);
    await prefs.setString(
      _keyAttendanceList,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> updateAttendanceRecord(AttendanceRecord updated) async {
    final prefs = await SharedPreferences.getInstance();
    final list = await getAttendanceRecords();
    final idx = list.indexWhere((r) => r.id == updated.id);
    if (idx != -1) {
      list[idx] = updated;
      await prefs.setString(
        _keyAttendanceList,
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    }
  }

  Future<List<AttendanceRecord>> getAttendanceRecords({String? username}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyAttendanceList);
    if (raw == null) return [];

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final all = decoded
          .map((e) => AttendanceRecord.fromJson(e as Map<String, dynamic>))
          .toList();
      if (username == null) return all;
      return all.where((r) => r.username == username).toList();
    } catch (_) {
      return [];
    }
  }

  Future<AttendanceRecord?> findRecordForSession(
    String username,
    String sessionId,
  ) async {
    final records = await getAttendanceRecords(username: username);
    final match = records.where((r) => r.sessionId == sessionId);
    return match.isEmpty ? null : match.first;
  }

  Future<bool> hasCheckedInSession(String username, String sessionId) async {
    final record = await findRecordForSession(username, sessionId);
    return record != null && record.hasValidCheckOut;
  }

  // ==================== KHÓA KỲ CÔNG, ĐƠN CHỈNH SỬA & CẤU HÌNH LƯƠNG ====================

  Future<Set<String>> getLockedPeriods() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_keyLockedPeriods) ?? [];
    return list.toSet();
  }

  Future<bool> isPeriodLocked(String periodKey) async {
    final locked = await getLockedPeriods();
    if (locked.contains(periodKey)) return true;
    // Nếu khóa theo tháng (yyyy-MM), mọi ngày trong tháng đó cũng bị khóa
    if (periodKey.length >= 7 && locked.contains(periodKey.substring(0, 7))) {
      return true;
    }
    return false;
  }

  Future<void> setPeriodLocked(String periodKey, bool lock) async {
    final prefs = await SharedPreferences.getInstance();
    final locked = await getLockedPeriods();
    if (lock) {
      locked.add(periodKey);
    } else {
      locked.remove(periodKey);
    }
    await prefs.setStringList(_keyLockedPeriods, locked.toList());
  }

  Future<PayrollConfig> getPayrollConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyPayrollConfig);
    if (raw == null) return const PayrollConfig();
    try {
      return PayrollConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const PayrollConfig();
    }
  }

  Future<void> savePayrollConfig(PayrollConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPayrollConfig, jsonEncode(config.toJson()));
  }

  Future<List<AttendanceEditRequest>> getEditRequests() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyEditRequests);
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map(
            (e) => AttendanceEditRequest.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> submitEditRequest(AttendanceEditRequest request) async {
    final prefs = await SharedPreferences.getInstance();
    final list = await getEditRequests();
    list.insert(0, request);
    await prefs.setString(
      _keyEditRequests,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<ActionResult> reviewEditRequest({
    required String requestId,
    required bool approve,
    String? adminNote,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final list = await getEditRequests();
    final idx = list.indexWhere((r) => r.id == requestId);
    if (idx == -1) {
      return const ActionResult(
        success: false,
        message: 'Không tìm thấy đơn chỉnh sửa.',
      );
    }

    final req = list[idx];
    if (req.status != EditRequestStatus.pending) {
      return const ActionResult(
        success: false,
        message: 'Đơn này đã được xử lý trước đó.',
      );
    }

    list[idx] = req.copyWith(
      status: approve ? EditRequestStatus.approved : EditRequestStatus.rejected,
      adminNote: adminNote?.trim(),
      reviewedAt: DateTime.now(),
    );

    if (approve) {
      final records = await getAttendanceRecords();
      final rIdx = records.indexWhere((r) => r.id == req.recordId);
      if (rIdx != -1) {
        records[rIdx] = records[rIdx].copyWith(
          timestamp: req.requestedCheckIn,
          checkOutTime: req.requestedCheckOut,
          isManualEdited: true,
          note: 'Admin duyệt đơn: ${req.reason}',
        );
        await prefs.setString(
          _keyAttendanceList,
          jsonEncode(records.map((e) => e.toJson()).toList()),
        );
      }
    }

    await prefs.setString(
      _keyEditRequests,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );

    return ActionResult(
      success: true,
      message: approve
          ? 'Đã duyệt đơn và cập nhật thời gian chấm công!'
          : 'Đã từ chối đơn chỉnh sửa.',
    );
  }
}
