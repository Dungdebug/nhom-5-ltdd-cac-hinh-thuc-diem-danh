import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models/attendance_record.dart';
import '../models/user_account.dart';

class AttendanceSuccessScreen extends StatelessWidget {
  final UserAccount user;
  final AttendanceRecord record;

  const AttendanceSuccessScreen({
    super.key,
    required this.user,
    required this.record,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final timeStr = DateFormat('HH:mm:ss - dd/MM/yyyy').format(record.timestamp);
    final hasRegisteredPhoto = user.faceImagePath != null &&
        File(user.faceImagePath!).existsSync();
    final hasCheckInPhoto = record.checkInPhotoPath.isNotEmpty &&
        File(record.checkInPhotoPath).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kết quả điểm danh'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 88,
            color: Colors.green,
          ),
          const SizedBox(height: 14),
          Text(
            'ĐIỂM DANH THÀNH CÔNG!',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.green.shade700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tài khoản ${user.fullName} (${user.username}) đã được ghi nhận điểm danh.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _infoRow('Họ và tên', record.fullName),
                  const Divider(),
                  _infoRow('Tài khoản', record.username),
                  const Divider(),
                  _infoRow('Mã SV / NV', record.studentCode),
                  const Divider(),
                  _infoRow('Buổi điểm danh', record.sessionTitle),
                  const Divider(),
                  _infoRow('Mã phiên QR', record.sessionId),
                  const Divider(),
                  _infoRow(
                    'Phương thức',
                    record.verificationMethod == 'FACE_AND_OTP_4_DIGIT'
                        ? 'Khuôn mặt + Mã 4 số'
                        : (record.verificationMethod == 'OTP_4_DIGIT'
                            ? 'Mã 4 số (Quản lý)'
                            : 'Khuôn mặt'),
                  ),
                  if (record.distanceMeters != null) ...[
                    const Divider(),
                    _infoRow(
                      'Khoảng cách tới Quản lý',
                      '${record.distanceMeters!.toStringAsFixed(1)} m (≤ 100 m)',
                    ),
                  ],
                  if (record.networkName != null &&
                      record.networkName!.isNotEmpty) ...[
                    const Divider(),
                    _infoRow('Mạng Wi-Fi', record.networkName!),
                  ],
                  const Divider(),
                  _infoRow('Giờ vào ca', timeStr),
                  if (record.checkOutTime != null) ...[
                    const Divider(),
                    _infoRow(
                      'Giờ ra ca',
                      DateFormat('HH:mm:ss - dd/MM/yyyy')
                          .format(record.checkOutTime!),
                    ),
                    const Divider(),
                    _infoRow(
                      'Tổng giờ làm',
                      '${record.workedHours.toStringAsFixed(2)} giờ',
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              if (hasRegisteredPhoto)
                Expanded(
                  child: _photoBox(
                    context,
                    'Ảnh hồ sơ đã lưu',
                    user.faceImagePath!,
                  ),
                ),
              if (hasRegisteredPhoto && hasCheckInPhoto)
                const SizedBox(width: 12),
              if (hasCheckInPhoto)
                Expanded(
                  child: _photoBox(
                    context,
                    'Ảnh lúc điểm danh',
                    record.checkInPhotoPath,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.home),
            label: const Text('Quay về màn hình chính'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoBox(BuildContext context, String label, String path) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.file(
            File(path),
            height: 150,
            width: double.infinity,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
