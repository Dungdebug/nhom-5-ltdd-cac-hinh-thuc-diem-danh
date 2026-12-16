import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/qr_session.dart';
import '../services/mlkit_helper.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final BarcodeScanner _barcodeScanner = BarcodeScanner(
    formats: [BarcodeFormat.qrCode],
  );
  final ImagePicker _picker = ImagePicker();

  CameraController? _cameraController;
  CameraDescription? _cameraDescription;
  bool _isBusy = false;
  bool _hasCompleted = false;
  String? _statusMessage;
  bool _permissionDenied = false;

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
          _statusMessage = 'Cần cấp quyền Camera để quét mã QR.';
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
    if (_isBusy || _hasCompleted || _cameraDescription == null) return;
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
        if (raw == null || raw.isEmpty) continue;

        final session = QrSession.tryParse(raw);
        if (session == null) {
          if (mounted) {
            setState(() {
              _statusMessage = 'Mã QR không thuộc hệ thống điểm danh của app!';
            });
          }
          continue;
        }

        if (session.isExpired) {
          if (mounted) {
            setState(() {
              _statusMessage = 'Mã QR này đã hết hạn!';
            });
          }
          continue;
        }

        _hasCompleted = true;
        await _releaseCamera();
        if (mounted) {
          Navigator.of(context).pop(session);
        }
        return;
      }
    } catch (_) {
      // Ignore transient frame decode errors
    } finally {
      _isBusy = false;
    }
  }

  Future<void> _scanFromGallery() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    final inputImage = InputImage.fromFilePath(picked.path);
    final barcodes = await _barcodeScanner.processImage(inputImage);

    if (!mounted) return;

    for (final barcode in barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final session = QrSession.tryParse(raw);
      if (session != null && !session.isExpired) {
        _hasCompleted = true;
        await _releaseCamera();
        if (!mounted) return;
        Navigator.of(context).pop(session);
        return;
      } else if (session != null && session.isExpired) {
        setState(() => _statusMessage = 'Mã QR trong ảnh đã hết hạn!');
        return;
      }
    }

    setState(() {
      _statusMessage = 'Không tìm thấy mã QR điểm danh hợp lệ trong ảnh.';
    });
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
    final controller = _cameraController;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quét mã QR Điểm danh'),
        actions: [
          IconButton(
            tooltip: 'Chọn ảnh QR từ thư viện',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: _scanFromGallery,
          ),
        ],
      ),
      body: Stack(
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
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.greenAccent, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 32,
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
                        'Đưa mã QR của app vào khung xanh để quét bằng Google ML Kit',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _scanFromGallery,
                        icon: const Icon(
                          Icons.image_search,
                          color: Colors.greenAccent,
                        ),
                        label: const Text(
                          'Hoặc chọn ảnh QR từ thư viện',
                          style: TextStyle(color: Colors.greenAccent),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
