import 'dart:io';

import 'package:camera/camera.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/qr_session.dart';
import '../models/user_account.dart';
import '../services/auth_storage_service.dart';
import '../services/mlkit_helper.dart';

/// Bước 2: Quét mã QR hoặc Barcode trên thẻ nhân viên/sinh viên để định danh thông tin
class EmployeeCodeScannerScreen extends StatefulWidget {
  final QrSession session;

  const EmployeeCodeScannerScreen({super.key, required this.session});

  @override
  State<EmployeeCodeScannerScreen> createState() =>
      _EmployeeCodeScannerScreenState();
}

class _EmployeeCodeScannerScreenState extends State<EmployeeCodeScannerScreen> {
  final BarcodeScanner _barcodeScanner = BarcodeScanner(
    formats: [BarcodeFormat.all],
  );
  final ImagePicker _picker = ImagePicker();
  final AuthStorageService _storage = AuthStorageService();

  CameraController? _cameraController;
  CameraDescription? _cameraDescription;

  bool _isBusy = false;
  bool _permissionDenied = false;
  String? _statusMessage;

  UserAccount? _identifiedUser;
  String? _scannedCodeType;
  String? _scannedRawValue;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) {
        setState(() {
          _permissionDenied = true;
          _statusMessage = 'Cần cấp quyền Camera để quét mã QR / Barcode nhân viên.';
        });
      }
      return;
    }

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Không tìm thấy camera trên thiết bị.';
        });
      }
      return;
    }

    final backCamera = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    Object? lastError;
    for (int attempt = 0; attempt < 3; attempt++) {
      if (!mounted) return;
      await Future<void>.delayed(
        Duration(milliseconds: attempt == 0 ? 150 : 400),
      );

      final controller = CameraController(
        backCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );

      try {
        await controller.initialize();
        if (!mounted) {
          await controller.dispose();
          return;
        }
        _cameraController = controller;
        _cameraDescription = backCamera;
        await controller.startImageStream(_processCameraImage);
        if (mounted) setState(() {});
        return;
      } catch (e) {
        lastError = e;
        try {
          await controller.dispose();
        } catch (_) {}
      }
    }

    if (mounted) {
      setState(() {
        _statusMessage = 'Lỗi khởi tạo camera: $lastError';
      });
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isBusy || _identifiedUser != null || _cameraDescription == null) return;
    _isBusy = true;

    try {
      final inputImage = MlKitHelper.inputImageFromCameraImage(
        image: image,
        camera: _cameraDescription!,
      );
      if (inputImage == null) return;

      final barcodes = await _barcodeScanner.processImage(inputImage);
      for (final barcode in barcodes) {
        final raw = barcode.rawValue;
        if (raw == null || raw.trim().isEmpty) continue;

        final handled = await _handleScannedBarcode(raw, barcode.format);
        if (handled) return;
      }
    } catch (_) {
      // Bỏ qua lỗi frame tạm thời
    } finally {
      _isBusy = false;
    }
  }

  Future<bool> _handleScannedBarcode(String raw, BarcodeFormat format) async {
    final trimmed = raw.trim();

    if (trimmed.startsWith('${QrSession.appPrefix}:')) {
      if (mounted) {
        setState(() {
          _statusMessage =
              'Đây là mã QR phiên điểm danh. Vui lòng quét mã QR hoặc Barcode của nhân viên!';
        });
      }
      return false;
    }

    final user = await _storage.findUserByIdentityCode(trimmed);
    if (!mounted) return false;

    if (user == null) {
      setState(() {
        _statusMessage =
            'Không tìm thấy nhân viên/sinh viên khớp mã "$trimmed".';
      });
      return false;
    }

    if (user.isDeleted || user.isLocked) {
      setState(() {
        _statusMessage =
            'Tài khoản ${user.fullName} (${user.studentCode}) đang bị khóa hoặc đã bị xóa, không thể điểm danh!';
      });
      return false;
    }

    await _releaseCamera();
    if (!mounted) return true;
    setState(() {
      _identifiedUser = user;
      _scannedRawValue = trimmed;
      _scannedCodeType = _formatLabel(format);
      _statusMessage = null;
    });
    return true;
  }

  String _formatLabel(BarcodeFormat format) {
    if (format == BarcodeFormat.qrCode) return 'Mã QR';
    return 'Barcode (${format.name.toUpperCase()})';
  }

  Future<void> _scanFromGallery() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    final inputImage = InputImage.fromFilePath(picked.path);
    final barcodes = await _barcodeScanner.processImage(inputImage);
    if (!mounted) return;

    for (final barcode in barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final ok = await _handleScannedBarcode(raw, barcode.format);
      if (ok) return;
    }

    setState(() {
      _statusMessage =
          'Không tìm thấy mã QR hoặc Barcode nhân viên hợp lệ trong ảnh.';
    });
  }

  Future<void> _rescan() async {
    setState(() {
      _identifiedUser = null;
      _scannedCodeType = null;
      _scannedRawValue = null;
      _statusMessage = null;
    });
    await _initCamera();
  }

  Future<void> _releaseCamera() async {
    final controller = _cameraController;
    _cameraController = null;
    if (controller == null) return;
    if (mounted) setState(() {});
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
    try {
      await controller.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    final controller = _cameraController;
    _cameraController = null;
    controller?.dispose();
    _barcodeScanner.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final identified = _identifiedUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bước 2: Quét QR / Barcode nhân viên'),
        actions: [
          if (identified == null)
            IconButton(
              tooltip: 'Chọn ảnh mã QR/Barcode từ thư viện',
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: _scanFromGallery,
            ),
        ],
      ),
      body: identified != null
          ? _buildConfirmationView(context, identified)
          : _buildScannerView(context),
    );
  }

  Widget _buildConfirmationView(BuildContext context, UserAccount user) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasFace =
        user.faceImagePath != null && File(user.faceImagePath!).existsSync();

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(
          Icons.badge_rounded,
          size: 72,
          color: Colors.green,
        ),
        const SizedBox(height: 12),
        Text(
          'ĐÃ ĐỊNH DANH THÔNG TIN',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.green.shade700,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          'Kiểm tra thông tin nhân viên trước khi sang bước xác thực',
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        Card(
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 42,
                  backgroundColor: colorScheme.primaryContainer,
                  backgroundImage:
                      hasFace ? FileImage(File(user.faceImagePath!)) : null,
                  child: hasFace
                      ? null
                      : Icon(
                          Icons.person,
                          size: 42,
                          color: colorScheme.onPrimaryContainer,
                        ),
                ),
                const SizedBox(height: 12),
                Text(
                  user.fullName,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${user.role} • @${user.username}',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                const Divider(),
                _infoRow('Mã nhân sự / SV', user.studentCode),
                const Divider(),
                _infoRow('Loại mã đã quét', _scannedCodeType ?? 'QR / Barcode'),
                const Divider(),
                _infoRow('Dữ liệu mã', _scannedRawValue ?? '--'),
                const Divider(),
                _infoRow(
                  'Ảnh khuôn mặt hồ sơ',
                  hasFace ? 'Đã đăng ký' : 'Chưa đăng ký (dùng mã 4 số)',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(user),
          icon: const Icon(Icons.arrow_forward),
          label: const Text('Xác nhận & Sang bước xác thực'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _rescan,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Quét lại mã nhân viên khác'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ],
    );
  }

  Widget _buildScannerView(BuildContext context) {
    final controller = _cameraController;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_permissionDenied)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.no_photography, size: 64),
                  const SizedBox(height: 12),
                  Text(_statusMessage ?? 'Chưa có quyền camera'),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: openAppSettings,
                    child: const Text('Mở cài đặt quyền'),
                  ),
                ],
              ),
            ),
          )
        else if (controller != null && controller.value.isInitialized)
          CameraPreview(controller)
        else
          const Center(child: CircularProgressIndicator()),
        // Khung chữ nhật rộng phù hợp cho cả mã QR lẫn Barcode 1D
        Center(
          child: Container(
            width: 280,
            height: 200,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.lightBlueAccent, width: 3),
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        Positioned(
          top: 16,
          left: 16,
          right: 16,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Phiên điểm danh: ${widget.session.title}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          bottom: 28,
          child: Column(
            children: [
              if (_statusMessage != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.shade700.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _statusMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Text(
                      'Đưa mã QR hoặc mã vạch (Barcode) thẻ nhân viên vào khung xanh để định danh',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _scanFromGallery,
                      icon: const Icon(
                        Icons.image_search,
                        color: Colors.lightBlueAccent,
                      ),
                      label: const Text(
                        'Hoặc chọn ảnh QR / Barcode từ thư viện',
                        style: TextStyle(color: Colors.lightBlueAccent),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.black54)),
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
}
