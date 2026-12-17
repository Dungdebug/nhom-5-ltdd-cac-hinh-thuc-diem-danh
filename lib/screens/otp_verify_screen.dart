import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/qr_session.dart';
import '../models/user_account.dart';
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
  final _codeController = TextEditingController();

  bool _isRequesting = false;
  bool _isVerifying = false;

  String? _activeRequestId;
  DateTime? _expiresAt;
  String? _statusMessage;
  String? _errorMessage;

  Timer? _countdownTimer;
  Duration _remaining = Duration.zero;

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _codeController.dispose();
    super.dispose();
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
    );

    if (!mounted) return;
    setState(() => _isRequesting = false);

    if (!result.success) {
      setState(() {
        _errorMessage = result.message ?? 'Không thể tạo mã 4 số.';
      });
      return;
    }

    setState(() {
      _activeRequestId = result.requestId;
      _expiresAt = result.expiresAt;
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
          _errorMessage = 'Mã 4 số đã hết hạn. Vui lòng bấm tạo mã mới.';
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
      username: widget.user.username,
      inputCode: code,
      requestId: _activeRequestId,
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
    final hasActiveCountdown =
        _activeRequestId != null && _remaining.inSeconds > 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Xác thực mã 4 số'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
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
                      Icon(Icons.pin_outlined, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Điểm danh bằng mã 4 số từ Quản lý',
                          style: TextStyle(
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
          const SizedBox(height: 16),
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
              hasActiveCountdown
                  ? 'Gửi lại yêu cầu mã 4 số mới'
                  : 'Gửi yêu cầu mã 4 số tới Quản lý',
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
                  if (hasActiveCountdown) ...[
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
          const SizedBox(height: 22),
          Text(
            'Nhập mã 4 số lấy từ Quản lý:',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _codeController,
            enabled: !_isVerifying,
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
            onPressed: _isVerifying ? null : _verifyCode,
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
}
