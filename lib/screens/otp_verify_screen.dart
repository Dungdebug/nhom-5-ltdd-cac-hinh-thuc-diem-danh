import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/otp_request.dart';
import '../models/qr_session.dart';
import '../models/user_account.dart';
import '../services/device_context_service.dart';
import '../services/otp_verification_service.dart';

class OtpVerifyScreen extends StatefulWidget {
  final UserAccount user;
  final QrSession session;
  final bool faceMatched;

  const OtpVerifyScreen({
    super.key,
    required this.user,
    required this.session,
    required this.faceMatched,
  });

  @override
  State<OtpVerifyScreen> createState() => _OtpVerifyScreenState();
}

class _OtpVerifyScreenState extends State<OtpVerifyScreen> {
  final _otpService = OtpVerificationService.instance;
  final _deviceService = DeviceContextService.instance;

  final _codeController = TextEditingController();
  final _manualIpController = TextEditingController();

  bool _isCheckingEnv = false;
  bool _isRequesting = false;
  bool _isVerifying = false;
  bool _showManualIp = false;

  DeviceNetworkInfo? _studentNetwork;
  DeviceLocationInfo? _studentLocation;
  ManagerDeviceContext? _managerContext;
  ProximityCheckResult? _proximityCheck;

  String? _activeRequestId;
  DateTime? _expiresAt;
  String? _statusMessage;
  String? _errorMessage;

  Timer? _countdownTimer;
  Duration _remaining = Duration.zero;

  @override
  void initState() {
    super.initState();
    _checkEnvironment();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _codeController.dispose();
    _manualIpController.dispose();
    super.dispose();
  }

  Future<void> _checkEnvironment() async {
    setState(() {
      _isCheckingEnv = true;
      _errorMessage = null;
    });

    try {
      final loc = await _deviceService.getCurrentLocation();
      final net = await _deviceService.getNetworkInfo();
      final manager = await _otpService.discoverManager(
        manualIp: _manualIpController.text.trim(),
      );

      ProximityCheckResult? check;
      if (manager != null) {
        check = _deviceService.validateProximityAndNetwork(
          studentNetwork: net,
          studentLocation: loc,
          managerContext: manager,
        );
      }

      if (!mounted) return;
      setState(() {
        _studentLocation = loc;
        _studentNetwork = net;
        _managerContext = manager;
        _proximityCheck = check;
        if (manager == null) {
          _errorMessage =
              'Chưa tìm thấy thiết bị Quản lý. Hãy đảm bảo Quản lý đã mở tab "Mã 4 số" và kết nối cùng Wi-Fi.';
        } else if (check != null && !check.isValid) {
          _errorMessage = check.errorMessage;
        }
      });
    } on DeviceContextException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Lỗi kiểm tra mạng/vị trí: $e');
    } finally {
      if (mounted) setState(() => _isCheckingEnv = false);
    }
  }

  Future<void> _requestCode() async {
    setState(() {
      _isRequesting = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    final result = await _otpService.requestFourDigitCode(
      student: widget.user,
      session: widget.session,
      manualManagerIp: _manualIpController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isRequesting = false);

    if (!result.success) {
      setState(() {
        _managerContext = result.managerContext ?? _managerContext;
        _errorMessage = result.message ?? 'Không thể gửi yêu cầu mã 4 số.';
      });
      return;
    }

    setState(() {
      _activeRequestId = result.requestId;
      _expiresAt = result.expiresAt;
      _managerContext = result.managerContext ?? _managerContext;
      _statusMessage = result.message;
      _codeController.clear();
    });
    _startCountdown();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    if (_expiresAt == null) return;

    void tick() {
      final diff = _expiresAt!.difference(DateTime.now());
      if (!mounted) return;
      if (diff.isNegative || diff.inSeconds <= 0) {
        _countdownTimer?.cancel();
        setState(() {
          _remaining = Duration.zero;
          _errorMessage = 'Mã 4 số đã hết hạn. Vui lòng bấm gửi yêu cầu mã mới.';
        });
      } else {
        setState(() => _remaining = diff);
      }
    }

    tick();
    _countdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => tick(),
    );
  }

  Future<void> _verifyCode() async {
    if (_activeRequestId == null || _managerContext == null) {
      setState(() {
        _errorMessage =
            'Hãy bấm "Yêu cầu mã 4 số gửi Quản lý" trước khi nhập mã.';
      });
      return;
    }

    final code = _codeController.text.trim();
    if (code.length != 4) {
      setState(() => _errorMessage = 'Vui lòng nhập đủ 4 chữ số.');
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorMessage = null;
    });

    final result = await _otpService.verifyFourDigitCode(
      requestId: _activeRequestId!,
      inputCode: code,
      managerContext: _managerContext!,
    );

    if (!mounted) return;
    setState(() => _isVerifying = false);

    if (!result.success) {
      setState(() => _errorMessage = result.message);
      return;
    }

    Navigator.of(context).pop(result);
  }

  String _formatCountdown(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasActiveRequest =
        _activeRequestId != null && _remaining.inSeconds > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bước 3: Xác thực mã 4 số'),
        actions: [
          IconButton(
            tooltip: 'Kiểm tra lại Wi-Fi & GPS',
            icon: const Icon(Icons.my_location),
            onPressed: _isCheckingEnv ? null : _checkEnvironment,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Thông tin phiên & kết quả quét mặt
          Card(
            elevation: 0,
            color: colorScheme.primaryContainer.withValues(alpha: 0.4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.faceMatched
                            ? Icons.verified_user
                            : Icons.pin_outlined,
                        color: widget.faceMatched
                            ? Colors.green
                            : colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.faceMatched
                              ? 'Đã quét khuôn mặt xong — Xác thực thêm mã 4 số'
                              : 'Xác thực bằng mã 4 số từ Quản lý',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${widget.user.fullName} (${widget.user.studentCode}) • ${widget.session.title}',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Thẻ kiểm tra điều kiện: Cùng mạng Wi-Fi & Bán kính <= 100m
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Điều kiện xác thực (Cùng Wi-Fi & ≤ 100m)',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (_isCheckingEnv)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _conditionRow(
                    icon: Icons.wifi,
                    label: 'Mạng Wi-Fi của bạn',
                    value: _studentNetwork?.displayName ?? 'Đang kiểm tra...',
                    ok: _proximityCheck?.sameNetwork,
                  ),
                  const SizedBox(height: 6),
                  _conditionRow(
                    icon: Icons.router_outlined,
                    label: 'Thiết bị Quản lý',
                    value: _managerContext == null
                        ? 'Chưa tìm thấy'
                        : '${_managerContext!.managerName} • ${_managerContext!.network.displayName}',
                    ok: _managerContext != null,
                  ),
                  const SizedBox(height: 6),
                  _conditionRow(
                    icon: Icons.social_distance,
                    label: 'Khoảng cách tới Quản lý',
                    value: _proximityCheck == null
                        ? (_studentLocation == null
                            ? 'Đang định vị GPS...'
                            : 'Chưa xác định')
                        : '${_proximityCheck!.distanceMeters.toStringAsFixed(1)} m / 100 m',
                    ok: _proximityCheck == null
                        ? null
                        : _proximityCheck!.distanceMeters <=
                            DeviceContextService.maxAllowedDistanceMeters,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: _isCheckingEnv ? null : _checkEnvironment,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Quét lại'),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          setState(() => _showManualIp = !_showManualIp);
                        },
                        icon: const Icon(Icons.lan_outlined, size: 18),
                        label: Text(
                          _showManualIp ? 'Ẩn IP Quản lý' : 'Nhập IP Quản lý',
                        ),
                      ),
                    ],
                  ),
                  if (_showManualIp) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _manualIpController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'IP máy Quản lý (nếu Wi-Fi chặn tự tìm)',
                              hintText: 'VD: 192.168.1.15',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: _isCheckingEnv ? null : _checkEnvironment,
                          child: const Text('Kết nối'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Bước A: Bấm gửi yêu cầu mã 4 số về tài khoản Quản lý
          FilledButton.tonalIcon(
            onPressed: _isRequesting ? null : _requestCode,
            icon: _isRequesting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_to_mobile),
            label: Text(
              hasActiveRequest
                  ? 'Gửi lại yêu cầu mã 4 số mới'
                  : 'Bấm nhận mã 4 số (hiện trên máy Quản lý)',
            ),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 15),
            ),
          ),

          if (_statusMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.green.shade400),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.mark_email_read, color: Colors.green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(
                            color: Colors.green.shade900,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (hasActiveRequest) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Mã hết hạn sau: ${_formatCountdown(_remaining)}',
                      style: TextStyle(
                        color: Colors.green.shade800,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (_errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.shade300),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        color: Colors.red.shade900,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 20),

          // Bước B: Nhập 4 số lấy từ Quản lý
          Text(
            'Nhập mã 4 số lấy từ Quản lý:',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _codeController,
            enabled: hasActiveRequest && !_isVerifying,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 4,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              letterSpacing: 16,
            ),
            decoration: InputDecoration(
              hintText: '• • • •',
              counterText: '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              filled: true,
              fillColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.4,
              ),
            ),
            onSubmitted: (_) => _verifyCode(),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: (hasActiveRequest && !_isVerifying) ? _verifyCode : null,
            icon: _isVerifying
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.verified_outlined),
            label: const Text('Xác nhận mã 4 số & Hoàn tất điểm danh'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _conditionRow({
    required IconData icon,
    required String label,
    required String value,
    bool? ok,
  }) {
    final color = ok == null
        ? Colors.grey
        : (ok ? Colors.green.shade700 : Colors.red.shade700);
    final statusIcon = ok == null
        ? Icons.help_outline
        : (ok ? Icons.check_circle : Icons.cancel);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: Theme.of(context).textTheme.bodySmall,
              children: [
                TextSpan(
                  text: '$label: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Icon(statusIcon, size: 18, color: color),
      ],
    );
  }
}
