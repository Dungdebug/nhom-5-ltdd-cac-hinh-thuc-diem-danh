import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/otp_request.dart';
import '../models/user_account.dart';
import '../services/auth_storage_service.dart';
import '../services/otp_verification_service.dart';

class ManagerOtpScreen extends StatefulWidget {
  final UserAccount manager;

  const ManagerOtpScreen({super.key, required this.manager});

  @override
  State<ManagerOtpScreen> createState() => _ManagerOtpScreenState();
}

class _ManagerOtpScreenState extends State<ManagerOtpScreen> {
  final _otpService = OtpVerificationService.instance;
  final _storage = AuthStorageService();

  List<OtpRequest> _requests = [];
  StreamSubscription<void>? _dataSub;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _loadRequests();
    _dataSub = _otpService.onDataChanged.listen((_) => _loadRequests());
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
    if (!mounted) return;
    setState(() => _requests = list);
  }

  Future<void> _openCreateCodeDialog() async {
    final accounts = await _storage.getAllAccounts();
    if (!mounted) return;

    UserAccount? selectedUser; // null = tạo mã chung cho mọi nhân viên/sinh viên

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Tạo mã 4 số điểm danh'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Chọn nhân viên/sinh viên cần cấp mã (hoặc để mặc định tạo mã chung):',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<UserAccount?>(
                initialValue: selectedUser,
                decoration: const InputDecoration(
                  labelText: 'Đối tượng áp dụng',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<UserAccount?>(
                    value: null,
                    child: Text('Tất cả nhân viên / sinh viên (Mã chung)'),
                  ),
                  ...accounts.map(
                    (a) => DropdownMenuItem<UserAccount?>(
                      value: a,
                      child: Text('${a.fullName} (${a.studentCode})'),
                    ),
                  ),
                ],
                onChanged: (val) => setDialogState(() => selectedUser = val),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await _otpService.createCodeByManager(
                  targetUser: selectedUser,
                  sessionTitle: 'Mã 4 số do ${widget.manager.fullName} cấp',
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx, true);
              },
              icon: const Icon(Icons.pin),
              label: const Text('Tạo mã 4 số'),
            ),
          ],
        ),
      ),
    );

    if (created == true) {
      await _loadRequests();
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mã 4 số điểm danh'),
        actions: [
          IconButton(
            tooltip: 'Làm mới danh sách',
            icon: const Icon(Icons.refresh),
            onPressed: _loadRequests,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: colorScheme.primaryContainer.withValues(alpha: 0.45),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Cấp mã 4 số xác thực điểm danh',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Quản lý có thể tạo nhanh mã 4 số tại đây hoặc xem các mã 4 số mà công nhân/sinh viên vừa yêu cầu (hiệu lực 3 phút).',
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _openCreateCodeDialog,
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('Tạo mã 4 số mới'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Danh sách mã 4 số (${_requests.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 10),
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
                      'Chưa có mã 4 số nào. Bấm "Tạo mã 4 số mới" để cấp mã.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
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
        badgeText = 'Còn hạn • ${_formatRemaining(req.expiresAt)}';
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
                        req.sessionTitle,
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
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  color: isPending
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Tạo lúc: ${timeFormat.format(req.createdAt)}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}
