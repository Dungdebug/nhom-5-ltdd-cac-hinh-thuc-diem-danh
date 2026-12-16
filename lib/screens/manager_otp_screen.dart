import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/otp_request.dart';
import '../models/user_account.dart';
import '../services/device_context_service.dart';
import '../services/otp_verification_service.dart';

class ManagerOtpScreen extends StatefulWidget {
  final UserAccount manager;

  const ManagerOtpScreen({super.key, required this.manager});

  @override
  State<ManagerOtpScreen> createState() => _ManagerOtpScreenState();
}

class _ManagerOtpScreenState extends State<ManagerOtpScreen> {
  final _otpService = OtpVerificationService.instance;

  ManagerDeviceContext? _managerContext;
  List<OtpRequest> _requests = [];
  bool _isRefreshingStation = false;
  String? _stationError;

  StreamSubscription<void>? _dataSub;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _loadRequests();
    _startOrRefreshStation();
    _dataSub = _otpService.onDataChanged.listen((_) => _loadRequests());
    // Cập nhật đồng hồ đếm ngược mỗi giây
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _dataSub?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadRequests() async {
    final list = await _otpService.getAllOtpRequests();
    final savedCtx =
        _otpService.activeManagerContext ??
        await _otpService.getLocalManagerContext();
    if (!mounted) return;
    setState(() {
      _requests = list;
      _managerContext = savedCtx;
    });
  }

  Future<void> _startOrRefreshStation() async {
    setState(() {
      _isRefreshingStation = true;
      _stationError = null;
    });

    try {
      final ctx = await _otpService.startOrRefreshManagerStation(widget.manager);
      if (!mounted) return;
      setState(() {
        _managerContext = ctx;
      });
    } on DeviceContextException catch (e) {
      if (!mounted) return;
      setState(() => _stationError = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _stationError = 'Không thể cập nhật vị trí/Wi-Fi: $e');
    } finally {
      if (mounted) setState(() => _isRefreshingStation = false);
    }
  }

  String _formatRemaining(DateTime expiresAt) {
    final diff = expiresAt.difference(DateTime.now());
    if (diff.isNegative || diff.inSeconds <= 0) return '00:00';
    final m = diff.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = diff.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final timeFormat = DateFormat('HH:mm:ss dd/MM');
    final stationOn = _otpService.isManagerStationRunning;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mã 4 số xác thực (Quản lý)'),
        actions: [
          IconButton(
            tooltip: 'Làm mới danh sách & GPS/Wi-Fi',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _loadRequests();
              _startOrRefreshStation();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Thẻ trạng thái Trạm Quản lý (Wi-Fi + GPS + IP LAN)
          Card(
            elevation: 0,
            color: colorScheme.primaryContainer.withValues(alpha: 0.45),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: colorScheme.primary.withValues(alpha: 0.25),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        stationOn
                            ? Icons.podcasts_rounded
                            : Icons.portable_wifi_off_rounded,
                        color: stationOn ? Colors.green : Colors.orange,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          stationOn
                              ? 'Trạm nhận mã 4 số ĐANG HOẠT ĐỘNG'
                              : 'Trạm nhận mã chưa bật',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (_isRefreshingStation)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_managerContext != null) ...[
                    _metaLine(
                      Icons.wifi,
                      'Mạng Wi-Fi: ${_managerContext!.network.displayName}',
                    ),
                    const SizedBox(height: 4),
                    _metaLine(
                      Icons.lan_outlined,
                      'Địa chỉ IP LAN: ${_managerContext!.network.ipAddress.isEmpty ? "Chưa có IP" : "${_managerContext!.network.ipAddress}:${_managerContext!.port}"}',
                    ),
                    const SizedBox(height: 4),
                    _metaLine(
                      Icons.location_on_outlined,
                      'GPS Quản lý: ${_managerContext!.location.displayCoordinates} (Phạm vi ≤ 100m)',
                    ),
                    const SizedBox(height: 4),
                    _metaLine(
                      Icons.schedule,
                      'Cập nhật lúc: ${timeFormat.format(_managerContext!.updatedAt)}',
                    ),
                  ] else
                    const Text(
                      'Chưa có thông tin Wi-Fi & GPS của Quản lý. Bấm nút bên dưới để kích hoạt.',
                    ),
                  if (_stationError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _stationError!,
                      style: TextStyle(
                        color: colorScheme.error,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _isRefreshingStation
                              ? null
                              : _startOrRefreshStation,
                          icon: const Icon(Icons.my_location, size: 18),
                          label: const Text('Cập nhật vị trí & Wi-Fi'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          Text(
            'Danh sách mã 4 số công nhân / sinh viên yêu cầu',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'Khi công nhân/sinh viên đến gặp bạn trong phạm vi 100m và cùng mạng Wi-Fi, hãy đọc mã 4 số dưới đây để họ nhập vào máy điểm danh.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),

          if (_requests.isEmpty)
            Card(
              elevation: 0,
              color: colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                child: Column(
                  children: [
                    Icon(Icons.pin_outlined, size: 52, color: Colors.grey),
                    SizedBox(height: 10),
                    Text(
                      'Chưa có yêu cầu mã 4 số nào.',
                      style: TextStyle(
                        fontSize: 15,
                        color: Colors.grey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ..._requests.map((req) => _buildOtpCard(context, req, timeFormat)),
        ],
      ),
    );
  }

  Widget _buildOtpCard(
    BuildContext context,
    OtpRequest req,
    DateFormat timeFormat,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = req.effectiveStatus;

    final Color badgeBg;
    final Color badgeFg;
    final String badgeText;

    switch (status) {
      case OtpRequestStatus.pending:
        badgeBg = Colors.orange.withValues(alpha: 0.15);
        badgeFg = Colors.orange.shade800;
        badgeText = 'Đang chờ • ${_formatRemaining(req.expiresAt)}';
        break;
      case OtpRequestStatus.verified:
        badgeBg = Colors.green.withValues(alpha: 0.15);
        badgeFg = Colors.green.shade800;
        badgeText = 'Đã điểm danh';
        break;
      case OtpRequestStatus.expired:
        badgeBg = Colors.grey.withValues(alpha: 0.2);
        badgeFg = Colors.grey.shade700;
        badgeText = 'Hết hạn';
        break;
    }

    final isPending = status == OtpRequestStatus.pending;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: isPending ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isPending ? colorScheme.primary : colorScheme.outlineVariant,
          width: isPending ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${req.fullName} (${req.studentCode})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Tài khoản: @${req.username} • ${req.sessionTitle}',
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      color: badgeFg,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: isPending
                    ? colorScheme.primaryContainer.withValues(alpha: 0.55)
                    : colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.45,
                      ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                req.code.split('').join('  '),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  color: isPending
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  'Yêu cầu: ${timeFormat.format(req.createdAt)}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                if (req.distanceMeters != null)
                  Text(
                    'Khoảng cách: ${req.distanceMeters!.toStringAsFixed(1)} m',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                if (req.requesterNetwork != null)
                  Text(
                    'Mạng: ${req.requesterNetwork}',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metaLine(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 16, color: Colors.black54),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ],
    );
  }
}
