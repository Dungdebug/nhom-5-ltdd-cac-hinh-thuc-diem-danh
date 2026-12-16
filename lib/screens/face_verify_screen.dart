import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/face_recognition_service.dart';
import '../services/mlkit_helper.dart';

class FaceVerifyResult {
  final String photoPath;
  final List<double>? faceSignature;
  final bool matched;
  final String? failureReason;
  final bool switchToOtp;

  const FaceVerifyResult({
    required this.photoPath,
    this.faceSignature,
    this.matched = true,
    this.failureReason,
    this.switchToOtp = false,
  });
}

class FaceVerifyScreen extends StatefulWidget {
  final bool isRegistration;
  final String title;
  final List<double>? expectedSignature;

  const FaceVerifyScreen({
    super.key,
    required this.isRegistration,
    required this.title,
    this.expectedSignature,
  });

  @override
  State<FaceVerifyScreen> createState() => _FaceVerifyScreenState();
}

class _FaceVerifyScreenState extends State<FaceVerifyScreen> {
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableLandmarks: true,
      enableClassification: true,
      enableTracking: false,
      performanceMode: FaceDetectorMode.accurate,
    ),
  );

  static const int _requiredStableFrames = 5;

  CameraController? _cameraController;
  CameraDescription? _cameraDescription;
  bool _isBusy = false;
  bool _isCapturing = false;
  bool _permissionDenied = false;
  bool _faceReady = false;
  int _stableFrames = 0;
  DateTime _lastProcessedAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _guideMessage = 'Đang khởi động camera...';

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
          _guideMessage = 'Cần cấp quyền Camera để nhận diện khuôn mặt.';
        });
      }
      return;
    }

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      if (mounted) {
        setState(() {
          _guideMessage = 'Không tìm thấy camera trên thiết bị.';
        });
      }
      return;
    }

    final frontCamera = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    Object? lastError;
    for (int attempt = 0; attempt < 3; attempt++) {
      if (!mounted) return;
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }

      final controller = CameraController(
        frontCamera,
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
        _cameraDescription = frontCamera;
        _guideMessage = 'Đưa khuôn mặt vào khung oval';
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
        _guideMessage = 'Lỗi khởi tạo camera: $lastError';
      });
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isBusy || _isCapturing || _cameraDescription == null) return;
    final now = DateTime.now();
    if (now.difference(_lastProcessedAt).inMilliseconds < 250) return;

    _isBusy = true;
    _lastProcessedAt = now;

    try {
      final inputImage = MlKitHelper.inputImageFromCameraImage(
        image: image,
        camera: _cameraDescription!,
      );
      if (inputImage == null) return;

      final faces = await _faceDetector.processImage(inputImage);
      if (!mounted || _isCapturing) return;

      if (faces.isEmpty) {
        setState(() {
          _faceReady = false;
          _stableFrames = 0;
          _guideMessage = 'Không thấy khuôn mặt. Đưa mặt vào giữa khung.';
        });
      } else if (faces.length > 1) {
        setState(() {
          _faceReady = false;
          _stableFrames = 0;
          _guideMessage = 'Phát hiện nhiều khuôn mặt. Chỉ 1 người trong khung.';
        });
      } else {
        final face = faces.first;
        final imageSize = Size(image.width.toDouble(), image.height.toDouble());
        final framingIssue = MlKitHelper.validateFaceFraming(face, imageSize);
        final poseIssue = MlKitHelper.validateFacePose(face);
        final issue = framingIssue ?? poseIssue;

        if (issue != null) {
          setState(() {
            _faceReady = false;
            _stableFrames = 0;
            _guideMessage = issue;
          });
        } else {
          final nextStable = _stableFrames + 1;
          if (nextStable >= _requiredStableFrames) {
            setState(() {
              _faceReady = true;
              _stableFrames = _requiredStableFrames;
              _guideMessage = widget.isRegistration
                  ? 'Đang tự động chụp & lưu khuôn mặt...'
                  : 'Đang tự động xác thực khuôn mặt...';
            });
            await _captureAndVerify();
          } else {
            setState(() {
              _faceReady = true;
              _stableFrames = nextStable;
              _guideMessage =
                  'Giữ yên khuôn mặt... ($nextStable/$_requiredStableFrames)';
            });
          }
        }
      }
    } catch (_) {
      // Ignore transient frame decode errors
    } finally {
      _isBusy = false;
    }
  }

  Future<void> _captureAndVerify() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized || _isCapturing) {
      return;
    }

    setState(() {
      _isCapturing = true;
      _guideMessage = 'Đang xử lý ảnh khuôn mặt bằng Google ML Kit...';
    });

    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      if (!mounted) return;
      final xFile = await controller.takePicture();

      final inputImage = InputImage.fromFilePath(xFile.path);
      final faces = await _faceDetector.processImage(inputImage);

      if (!mounted) return;

      if (faces.isEmpty) {
        await _restartStreamSafely(controller);
        setState(() {
          _isCapturing = false;
          _faceReady = false;
          _stableFrames = 0;
          _guideMessage = 'Không nhận diện được khuôn mặt trong ảnh chụp. Thử lại!';
        });
        return;
      }

      if (faces.length > 1) {
        await _restartStreamSafely(controller);
        setState(() {
          _isCapturing = false;
          _faceReady = false;
          _stableFrames = 0;
          _guideMessage = 'Có nhiều hơn 1 khuôn mặt. Vui lòng chụp 1 mình!';
        });
        return;
      }

      final embedding = await FaceRecognitionService.instance.extractEmbedding(
        File(xFile.path),
        faces.first,
      );

      if (!widget.isRegistration) {
        if (widget.expectedSignature == null ||
            widget.expectedSignature!.length != FaceRecognitionService.embeddingSize) {
          await _releaseCamera();
          if (mounted) {
            Navigator.of(context).pop(
              FaceVerifyResult(
                photoPath: xFile.path,
                faceSignature: embedding,
                matched: false,
                failureReason:
                    'Hồ sơ chưa có dữ liệu MobileFaceNet hợp lệ. Vui lòng chụp lại ảnh khuôn mặt trong Hồ sơ.',
              ),
            );
          }
          return;
        }

        final similarity = FaceRecognitionService.instance.cosineSimilarity(
          widget.expectedSignature!,
          embedding,
        );
        final matched = similarity >= FaceRecognitionService.defaultThreshold;
        if (!matched) {
          await _releaseCamera();
          if (mounted) {
            Navigator.of(context).pop(
              FaceVerifyResult(
                photoPath: xFile.path,
                faceSignature: embedding,
                matched: false,
                failureReason:
                    'Khuôn mặt không khớp với ảnh hồ sơ (độ tương đồng ${(similarity * 100).toStringAsFixed(1)}% < yêu cầu ${(FaceRecognitionService.defaultThreshold * 100).toStringAsFixed(0)}%).',
              ),
            );
          }
          return;
        }
      }

      await _releaseCamera();
      if (mounted) {
        Navigator.of(context).pop(
          FaceVerifyResult(
            photoPath: xFile.path,
            faceSignature: embedding,
          ),
        );
      }
    } catch (e) {
      await _restartStreamSafely(controller);
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _faceReady = false;
          _stableFrames = 0;
          _guideMessage = 'Sự cố camera tạm thời, đang thử lại... ($e)';
        });
      }
    }
  }

  Future<void> _restartStreamSafely(CameraController controller) async {
    try {
      if (mounted &&
          _cameraController == controller &&
          controller.value.isInitialized &&
          !controller.value.isStreamingImages) {
        await controller.startImageStream(_processCameraImage);
      }
    } catch (_) {}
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
    _faceDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _cameraController;

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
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
                    Text(_guideMessage),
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
              height: 310,
              decoration: BoxDecoration(
                border: Border.all(
                  color: _faceReady ? Colors.greenAccent : Colors.orangeAccent,
                  width: 3.5,
                ),
                borderRadius: BorderRadius.circular(150),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 28,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _guideMessage,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _faceReady ? Colors.greenAccent : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (_stableFrames > 0 && !_isCapturing) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: _stableFrames / _requiredStableFrames,
                            minHeight: 6,
                            backgroundColor: Colors.white24,
                            color: Colors.greenAccent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (_faceReady && !_isCapturing)
                        ? _captureAndVerify
                        : null,
                    icon: _isCapturing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.camera_alt),
                    label: Text(
                      widget.isRegistration
                          ? 'Chụp & Lưu ảnh khuôn mặt'
                          : 'Xác thực khuôn mặt & Điểm danh',
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ),
                if (!widget.isRegistration) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isCapturing
                          ? null
                          : () async {
                              await _releaseCamera();
                              if (!context.mounted) return;
                              Navigator.of(context).pop(
                                const FaceVerifyResult(
                                  photoPath: '',
                                  matched: false,
                                  switchToOtp: true,
                                ),
                              );
                            },
                      icon: const Icon(Icons.pin_outlined, color: Colors.white),
                      label: const Text(
                        'Không quét được mặt? Chọn Cách 2: Mã 4 số',
                        style: TextStyle(color: Colors.white),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: 0.55),
                        side: const BorderSide(color: Colors.white70),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
