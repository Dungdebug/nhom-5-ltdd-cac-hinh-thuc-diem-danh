import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/attendance_record.dart';
import '../models/qr_session.dart';
import '../models/user_account.dart';
import '../services/auth_storage_service.dart';
import '../services/otp_verification_service.dart';
import 'attendance_failed_screen.dart';
import 'attendance_success_screen.dart';
import 'employee_code_scanner_screen.dart';
import 'face_verify_screen.dart';
import 'otp_verify_screen.dart';
import 'qr_scanner_screen.dart';

class CheckinTab extends StatefulWidget {
  final UserAccount user;
  final VoidCallback onGoToProfile;
  final VoidCallback? onGoToQrGenerator;

  const CheckinTab({
    super.key,
    required this.user,
    required this.onGoToProfile,
    this.onGoToQrGenerator,
  });

  @override
  State<CheckinTab> createState() => _CheckinTabState();
}

class _CheckinTabState extends State<CheckinTab> {
  final _storage = AuthStorageService();
  bool _isBusy = false;

  Future<void> _startAttendanceFlow() async {
    setState(() => _isBusy = true);
    try {
      // Bước 1: Quét mã QR điểm danh (mã phiên) bằng Google ML Kit
      final session = await Navigator.of(context).push<QrSession>(
        MaterialPageRoute(builder: (_) => const QrScannerScreen()),
      );
      if (session == null || !mounted) return;

      // Chờ camera giải phóng hoàn toàn trước khi mở camera quét QR/Barcode nhân viên
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;

      // Bước 2: Quét mã QR hoặc Barcode của nhân viên để định danh thông tin
      final identifiedUser = await Navigator.of(context).push<UserAccount>(
        MaterialPageRoute(
          builder: (_) => EmployeeCodeScannerScreen(session: session),
        ),
      );
      if (identifiedUser == null || !mounted) return;

      // Kiểm tra trạng thái Vào ca / Ra ca của nhân viên trong phiên này
      final existingRecord = await _storage.findRecordForSession(
        identifiedUser.username,
        session.sessionId,
      );
      if (!mounted) return;
      if (existingRecord != null && existingRecord.hasValidCheckOut) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${identifiedUser.fullName} (${identifiedUser.studentCode}) đã hoàn tất cả Vào ca & Ra ca cho phiên "${session.title}"!',
            ),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      // Bước 3: Chọn cách xác thực (Cách 1: Khuôn mặt | Cách 2: Nhập mã 4 số từ Quản lý)
      final hasFace = identifiedUser.faceImagePath != null &&
          File(identifiedUser.faceImagePath!).existsSync();

      final chosenMethod = await _showVerificationMethodSheet(
        identifiedUser: identifiedUser,
        session: session,
        hasRegisteredFace: hasFace,
      );
      if (chosenMethod == null || !mounted) return;

      if (chosenMethod == 'FACE') {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;

        // Cách 1: Xác thực khuôn mặt bằng Google ML Kit Face Detection
        final faceResult = await Navigator.of(context).push<FaceVerifyResult>(
          MaterialPageRoute(
            builder: (_) => FaceVerifyScreen(
              isRegistration: false,
              title: 'Bước 3 (Cách 1): Xác thực khuôn mặt',
              expectedSignature: identifiedUser.faceSignature,
            ),
          ),
        );
        if (faceResult == null || !mounted) return;

        // Nếu khuôn mặt khớp -> hoàn tất điểm danh luôn bằng Cách 1
        if (faceResult.matched) {
          final savedPhotoPath = await _storage.saveCheckInPhoto(
            identifiedUser.username,
            File(faceResult.photoPath),
          );

          final savedRecord = await _saveCheckInOrCheckOut(
            existingRecord: existingRecord,
            identifiedUser: identifiedUser,
            session: session,
            savedPhotoPath: savedPhotoPath,
            faceMatched: true,
            verificationMethod: 'FACE',
          );
          if (!mounted) return;

          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AttendanceSuccessScreen(
                user: identifiedUser,
                record: savedRecord,
              ),
            ),
          );
          return;
        }

        // Nếu người dùng bấm chuyển trực tiếp sang mã 4 số trên màn hình camera -> chạy Cách 2
        // Nếu khuôn mặt không khớp -> hiện màn hình thất bại có nút chuyển sang Cách 2
        if (!faceResult.switchToOtp) {
          final useOtpFallback = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => AttendanceFailedScreen(
                user: identifiedUser,
                session: session,
                reason: faceResult.failureReason ??
                    'Khuôn mặt không khớp với ảnh hồ sơ đã đăng ký.',
                capturedPhotoPath: faceResult.photoPath,
              ),
            ),
          );
          if (useOtpFallback != true || !mounted) return;
        }

        await _runOtpVerificationStep(
          existingRecord: existingRecord,
          identifiedUser: identifiedUser,
          session: session,
          fallbackPhotoPath: faceResult.photoPath,
        );
      } else {
        // Chọn trực tiếp Cách 2: Nhập mã 4 số từ Quản lý
        await _runOtpVerificationStep(
          existingRecord: existingRecord,
          identifiedUser: identifiedUser,
          session: session,
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<String?> _showVerificationMethodSheet({
    required UserAccount identifiedUser,
    required QrSession session,
    required bool hasRegisteredFace,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Bước 3: Chọn cách xác thực điểm danh',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  '${identifiedUser.fullName} (${identifiedUser.studentCode}) • ${session.title}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 18),
                Card(
                  elevation: 0,
                  color: hasRegisteredFace
                      ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                      : colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.5,
                        ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: hasRegisteredFace
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                    ),
                  ),
                  child: ListTile(
                    enabled: hasRegisteredFace,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: hasRegisteredFace
                          ? colorScheme.primary
                          : Colors.grey,
                      child: const Icon(
                        Icons.face_retouching_natural,
                        color: Colors.white,
                      ),
                    ),
                    title: const Text(
                      'Cách 1: Xác thực bằng Khuôn mặt',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      hasRegisteredFace
                          ? 'Quét khuôn mặt đối chiếu ảnh hồ sơ (nếu không được có thể chuyển sang mã 4 số)'
                          : 'Nhân viên này chưa đăng ký ảnh khuôn mặt trong Hồ sơ',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(ctx, 'FACE'),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  elevation: 0,
                  color: colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: Colors.deepOrange,
                      child: const Icon(
                        Icons.pin_outlined,
                        color: Colors.white,
                      ),
                    ),
                    title: const Text(
                      'Cách 2: Nhập mã 4 số từ Quản lý',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Gửi mã 4 số về tài khoản Quản lý (cùng mạng Wi-Fi & trong bán kính ≤ 100m)',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(ctx, 'OTP'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<AttendanceRecord> _saveCheckInOrCheckOut({
    required AttendanceRecord? existingRecord,
    required UserAccount identifiedUser,
    required QrSession session,
    required String savedPhotoPath,
    required bool faceMatched,
    required String verificationMethod,
    String? otpCode,
    double? distanceMeters,
    String? networkName,
  }) async {
    final now = DateTime.now();
    if (existingRecord != null) {
      // Lần quét 2 cùng phiên -> ghi nhận Ra ca (check-out) để tính giờ làm & lương
      final checkOut = now.isAfter(existingRecord.timestamp)
          ? now
          : existingRecord.timestamp.add(const Duration(minutes: 1));
      final updated = existingRecord.copyWith(
        checkOutTime: checkOut,
        checkInPhotoPath: savedPhotoPath.isNotEmpty
            ? savedPhotoPath
            : existingRecord.checkInPhotoPath,
        verificationMethod: verificationMethod,
        otpCode: otpCode ?? existingRecord.otpCode,
        distanceMeters: distanceMeters ?? existingRecord.distanceMeters,
        networkName: networkName ?? existingRecord.networkName,
        hourlyRate: identifiedUser.hourlyRate,
      );
      await _storage.updateAttendanceRecord(updated);
      return updated;
    }

    final record = AttendanceRecord(
      id: 'ATT-${now.millisecondsSinceEpoch}',
      username: identifiedUser.username,
      fullName: identifiedUser.fullName,
      studentCode: identifiedUser.studentCode,
      sessionId: session.sessionId,
      sessionTitle: session.title,
      timestamp: now,
      checkInPhotoPath: savedPhotoPath,
      faceMatched: faceMatched,
      verificationMethod: verificationMethod,
      otpCode: otpCode,
      distanceMeters: distanceMeters,
      networkName: networkName,
      hourlyRate: identifiedUser.hourlyRate,
    );
    await _storage.addAttendanceRecord(record);
    return record;
  }

  Future<void> _runOtpVerificationStep({
    required AttendanceRecord? existingRecord,
    required UserAccount identifiedUser,
    required QrSession session,
    String? fallbackPhotoPath,
  }) async {
    final otpResult = await Navigator.of(context).push<OtpVerifyResult>(
      MaterialPageRoute(
        builder: (_) => OtpVerifyScreen(
          user: identifiedUser,
          session: session,
          faceMatched: false,
        ),
      ),
    );
    if (otpResult == null || !otpResult.success || !mounted) return;

    String savedPhotoPath = '';
    if (fallbackPhotoPath != null &&
        fallbackPhotoPath.isNotEmpty &&
        File(fallbackPhotoPath).existsSync()) {
      savedPhotoPath = await _storage.saveCheckInPhoto(
        identifiedUser.username,
        File(fallbackPhotoPath),
      );
    }

    final record = await _saveCheckInOrCheckOut(
      existingRecord: existingRecord,
      identifiedUser: identifiedUser,
      session: session,
      savedPhotoPath: savedPhotoPath,
      faceMatched: false,
      verificationMethod: 'OTP_4_DIGIT',
      otpCode: otpResult.verifiedCode,
      distanceMeters: otpResult.distanceMeters,
      networkName: otpResult.networkName,
    );
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AttendanceSuccessScreen(
          user: identifiedUser,
          record: record,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasFace = widget.user.faceImagePath != null &&
        File(widget.user.faceImagePath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Điểm danh QR & Face'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            elevation: 0,
            color: colorScheme.primaryContainer.withValues(alpha: 0.45),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: colorScheme.primary,
                    backgroundImage: hasFace
                        ? FileImage(File(widget.user.faceImagePath!))
                        : null,
                    child: hasFace
                        ? null
                        : const Icon(Icons.person, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Xin chào, ${widget.user.fullName}',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.user.role} • ${widget.user.studentCode} (@${widget.user.username})',
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(
                              hasFace
                                  ? Icons.verified_user
                                  : Icons.warning_amber_rounded,
                              size: 16,
                              color: hasFace ? Colors.green : Colors.orange,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              hasFace
                                  ? 'Đã lưu ảnh khuôn mặt'
                                  : 'Chưa lưu ảnh khuôn mặt',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: hasFace ? Colors.green : Colors.orange,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 72,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Quy trình điểm danh 3 bước',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _stepTile(
                    '1',
                    'Quét mã QR điểm danh (mã phiên chấm công)',
                  ),
                  const SizedBox(height: 8),
                  _stepTile(
                    '2',
                    'Quét mã QR hoặc Barcode nhân viên để định danh thông tin',
                  ),
                  const SizedBox(height: 8),
                  _stepTile(
                    '3',
                    'Xác thực: Cách 1 bằng Khuôn mặt, nếu không được chọn Cách 2 nhập mã 4 số từ Quản lý (cùng Wi-Fi & ≤ 100m)',
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _isBusy ? null : _startAttendanceFlow,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Bắt đầu Điểm danh ngay'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!hasFace)
            OutlinedButton.icon(
              onPressed: widget.onGoToProfile,
              icon: const Icon(Icons.face_retouching_natural),
              label: const Text('Đăng ký ảnh khuôn mặt ngay'),
            ),
          if (widget.onGoToQrGenerator != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: widget.onGoToQrGenerator,
              icon: const Icon(Icons.qr_code),
              label: const Text('Mở trang Tự tạo mã QR để test'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepTile(String num, String text) {
    return Row(
      children: [
        CircleAvatar(
          radius: 13,
          child: Text(num, style: const TextStyle(fontSize: 12)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    );
  }
}
