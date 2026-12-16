import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/user_account.dart';
import '../services/auth_storage_service.dart';
import '../services/face_recognition_service.dart';
import 'face_verify_screen.dart';

class ProfileScreen extends StatefulWidget {
  final UserAccount user;
  final ValueChanged<UserAccount> onUserUpdated;
  final VoidCallback onLogout;

  const ProfileScreen({
    super.key,
    required this.user,
    required this.onUserUpdated,
    required this.onLogout,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _storage = AuthStorageService();
  final _picker = ImagePicker();
  bool _isProcessing = false;

  Future<void> _captureFaceWithCamera() async {
    final result = await Navigator.of(context).push<FaceVerifyResult>(
      MaterialPageRoute(
        builder: (_) => const FaceVerifyScreen(
          isRegistration: true,
          title: 'Đăng ký ảnh khuôn mặt',
        ),
      ),
    );

    if (result == null || !mounted) return;

    setState(() => _isProcessing = true);
    try {
      final updated = await _storage.saveUserFacePhoto(
        user: widget.user,
        sourceFile: File(result.photoPath),
        faceSignature: result.faceSignature,
      );
      if (!mounted) return;
      widget.onUserUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã lưu ảnh khuôn mặt thành công!'),
          backgroundColor: Colors.green,
        ),
      );
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _pickFaceFromGallery() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    setState(() => _isProcessing = true);
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        enableLandmarks: true,
        enableClassification: true,
        performanceMode: FaceDetectorMode.accurate,
      ),
    );

    try {
      final inputImage = InputImage.fromFilePath(picked.path);
      final faces = await detector.processImage(inputImage);

      if (!mounted) return;

      if (faces.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không phát hiện khuôn mặt trong ảnh đã chọn!'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      if (faces.length > 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ảnh có nhiều hơn 1 khuôn mặt, vui lòng chọn ảnh chân dung 1 người.'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final sig = await FaceRecognitionService.instance.extractEmbedding(
        File(picked.path),
        faces.first,
      );
      final updated = await _storage.saveUserFacePhoto(
        user: widget.user,
        sourceFile: File(picked.path),
        faceSignature: sig,
      );

      if (!mounted) return;
      widget.onUserUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã lưu ảnh khuôn mặt từ thư viện!'),
          backgroundColor: Colors.green,
        ),
      );
    } finally {
      await detector.close();
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasFace = widget.user.faceImagePath != null &&
        File(widget.user.faceImagePath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hồ sơ & Ảnh người dùng'),
        actions: [
          IconButton(
            tooltip: 'Đăng xuất',
            icon: const Icon(Icons.logout),
            onPressed: widget.onLogout,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                CircleAvatar(
                  radius: 68,
                  backgroundColor: colorScheme.primaryContainer,
                  backgroundImage: hasFace
                      ? FileImage(File(widget.user.faceImagePath!))
                      : null,
                  child: hasFace
                      ? null
                      : Icon(
                          Icons.person,
                          size: 68,
                          color: colorScheme.onPrimaryContainer,
                        ),
                ),
                CircleAvatar(
                  radius: 20,
                  backgroundColor: hasFace ? Colors.green : Colors.orange,
                  child: Icon(
                    hasFace ? Icons.verified : Icons.camera_alt,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.user.fullName,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            '${widget.user.role} • Mã: ${widget.user.studentCode}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: hasFace
                  ? Colors.green.withValues(alpha: 0.1)
                  : Colors.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hasFace ? Colors.green : Colors.orange,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  hasFace ? Icons.check_circle : Icons.warning_amber_rounded,
                  color: hasFace ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    hasFace
                        ? 'Ảnh khuôn mặt đã được lưu trong máy để đối chiếu khi điểm danh.'
                        : 'Bạn chưa lưu ảnh khuôn mặt. Hãy chụp hoặc chọn ảnh khuôn mặt bên dưới.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _isProcessing ? null : _captureFaceWithCamera,
            icon: _isProcessing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.face_retouching_natural),
            label: Text(
              hasFace
                  ? 'Chụp lại ảnh khuôn mặt (ML Kit)'
                  : 'Chụp ảnh khuôn mặt (ML Kit)',
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _isProcessing ? null : _pickFaceFromGallery,
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Chọn ảnh khuôn mặt từ thư viện'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 24),
          // Mã QR định danh cá nhân (dùng để quét ở Bước 2 khi điểm danh)
          Card(
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text(
                    'Mã QR định danh nhân viên / sinh viên',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Dùng mã QR này (hoặc mã vạch chứa mã nhân sự) để quét định danh ở Bước 2.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  QrImageView(
                    data: 'EMP:${widget.user.studentCode}',
                    version: QrVersions.auto,
                    size: 180,
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    widget.user.studentCode,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('Tài khoản'),
                  subtitle: Text(widget.user.username),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.numbers),
                  title: const Text('Mã nhân sự'),
                  subtitle: Text(widget.user.studentCode),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Nơi lưu ảnh khuôn mặt'),
                  subtitle: Text(
                    hasFace
                        ? widget.user.faceImagePath!
                        : 'Chưa có tệp ảnh được lưu',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TextButton.icon(
            onPressed: widget.onLogout,
            icon: Icon(Icons.logout, color: colorScheme.error),
            label: Text(
              'Đăng xuất tài khoản',
              style: TextStyle(color: colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}
