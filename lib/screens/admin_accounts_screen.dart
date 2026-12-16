import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/payroll_models.dart';
import '../models/user_account.dart';
import '../services/auth_storage_service.dart';

class AdminAccountsScreen extends StatefulWidget {
  final UserAccount currentAdmin;

  const AdminAccountsScreen({super.key, required this.currentAdmin});

  @override
  State<AdminAccountsScreen> createState() => _AdminAccountsScreenState();
}

class _AdminAccountsScreenState extends State<AdminAccountsScreen> {
  final _storage = AuthStorageService();
  final _currencyFmt = NumberFormat('#,###', 'vi_VN');
  final _searchController = TextEditingController();

  List<UserAccount> _accounts = [];
  List<AttendanceEditRequest> _editRequests = [];
  Set<String> _lockedPeriods = {};
  PayrollConfig _config = const PayrollConfig();
  DateTime _selectedLockMonth = DateTime.now();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _reloadAll();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reloadAll() async {
    setState(() => _isLoading = true);
    final accounts = await _storage.getAllAccounts();
    final requests = await _storage.getEditRequests();
    final locked = await _storage.getLockedPeriods();
    final config = await _storage.getPayrollConfig();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _editRequests = requests;
      _lockedPeriods = locked;
      _config = config;
      _isLoading = false;
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _openAccountDialog({UserAccount? existing}) async {
    final isEdit = existing != null;
    final usernameCtrl = TextEditingController(text: existing?.username ?? '');
    final passwordCtrl = TextEditingController(
      text: existing?.password ?? '123456',
    );
    final fullNameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final codeCtrl = TextEditingController(text: existing?.studentCode ?? '');
    final rateCtrl = TextEditingController(
      text: (existing?.hourlyRate ?? 50000).round().toString(),
    );
    const roles = ['Công nhân / Sinh viên', 'Quản lý', 'Admin'];
    var selectedRole = roles.contains(existing?.role)
        ? existing!.role
        : (existing?.isAdmin == true
            ? 'Admin'
            : (existing?.isManager == true ? 'Quản lý' : roles.first));

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Sửa thông tin tài khoản' : 'Thêm tài khoản mới'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: usernameCtrl,
                  enabled: !isEdit,
                  decoration: const InputDecoration(
                    labelText: 'Tên đăng nhập *',
                    hintText: 'VD: cn003',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passwordCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fullNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Họ và tên *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Mã nhân sự / SV *',
                    hintText: 'VD: CN2026003',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(
                    labelText: 'Vai trò',
                    border: OutlineInputBorder(),
                  ),
                  items: roles
                      .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setDialogState(() => selectedRole = val);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rateCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Mức lương (VNĐ / giờ)',
                    suffixText: 'đ/h',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () async {
                final rate = double.tryParse(rateCtrl.text.trim()) ?? 50000;
                final account = isEdit
                    ? existing.copyWith(
                        password: passwordCtrl.text.trim(),
                        fullName: fullNameCtrl.text.trim(),
                        studentCode: codeCtrl.text.trim(),
                        role: selectedRole,
                        hourlyRate: rate > 0 ? rate : 50000,
                      )
                    : UserAccount(
                        username: usernameCtrl.text.trim(),
                        password: passwordCtrl.text.trim(),
                        fullName: fullNameCtrl.text.trim(),
                        studentCode: codeCtrl.text.trim().isEmpty
                            ? usernameCtrl.text.trim().toUpperCase()
                            : codeCtrl.text.trim(),
                        role: selectedRole,
                        hourlyRate: rate > 0 ? rate : 50000,
                      );

                final res = isEdit
                    ? await _storage.updateAccount(account)
                    : await _storage.addAccount(account);
                if (!ctx.mounted) return;
                if (!res.success) {
                  _showSnack(res.message, isError: true);
                  return;
                }
                _showSnack(res.message);
                Navigator.pop(ctx, true);
              },
              child: Text(isEdit ? 'Lưu thay đổi' : 'Tạo tài khoản'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _reloadAll();
    }
  }

  Future<void> _toggleLockAccount(UserAccount user) async {
    if (user.isLocked) {
      final res = await _storage.setAccountLock(
        targetUsername: user.username,
        currentAdminUsername: widget.currentAdmin.username,
        lock: false,
      );
      if (!mounted) return;
      _showSnack(res.message, isError: !res.success);
      await _reloadAll();
      return;
    }

    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Khóa tài khoản @${user.username}'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Lý do khóa tài khoản',
            hintText: 'VD: Nghỉ việc / Tạm khóa kiểm tra',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận khóa'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final res = await _storage.setAccountLock(
        targetUsername: user.username,
        currentAdminUsername: widget.currentAdmin.username,
        lock: true,
        reason: reasonCtrl.text.trim().isEmpty
            ? 'Bị khóa bởi Admin'
            : reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      _showSnack(res.message, isError: !res.success);
      await _reloadAll();
    }
  }

  Future<void> _confirmDeleteAccount(UserAccount user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa tài khoản'),
        content: Text(
          'Bạn có chắc muốn xóa tài khoản ${user.fullName} (@${user.username})?\n\n'
          '• Tài khoản sẽ bị chặn đăng nhập và chấm công.\n'
          '• Nếu đã có lịch sử chấm công, hệ thống sẽ giữ lại dữ liệu công & lương cũ để không sai lệch thống kê.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa tài khoản'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final res = await _storage.deleteAccountSafely(
        targetUsername: user.username,
        currentAdminUsername: widget.currentAdmin.username,
      );
      if (!mounted) return;
      _showSnack(res.message, isError: !res.success);
      await _reloadAll();
    }
  }

  Future<void> _openPayrollConfigDialog() async {
    final stdCtrl = TextEditingController(
      text: _config.standardHoursPerDay.toString(),
    );
    final otCtrl = TextEditingController(
      text: _config.overtimeMultiplier.toString(),
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cấu hình quy tắc tính công & lương'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: stdCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Số giờ chuẩn = 1 công',
                suffixText: 'giờ/ngày',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: otCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Hệ số lương tăng ca (OT)',
                suffixText: 'x',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () async {
              final std = double.tryParse(stdCtrl.text.trim()) ?? 8.0;
              final ot = double.tryParse(otCtrl.text.trim()) ?? 1.5;
              if (std <= 0 || ot <= 0) {
                _showSnack('Giá trị phải lớn hơn 0.', isError: true);
                return;
              }
              await _storage.savePayrollConfig(
                PayrollConfig(
                  standardHoursPerDay: std,
                  overtimeMultiplier: ot,
                ),
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Lưu cấu hình'),
          ),
        ],
      ),
    );

    if (ok == true) {
      _showSnack('Đã lưu quy tắc tính công & tăng ca.');
      await _reloadAll();
    }
  }

  Future<void> _reviewRequest(AttendanceEditRequest req, bool approve) async {
    final res = await _storage.reviewEditRequest(
      requestId: req.id,
      approve: approve,
      adminNote: approve ? 'Đã duyệt bởi ${widget.currentAdmin.username}' : 'Từ chối',
    );
    if (!mounted) return;
    _showSnack(res.message, isError: !res.success);
    await _reloadAll();
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _editRequests
        .where((r) => r.status == EditRequestStatus.pending)
        .length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Quản trị hệ thống (Admin)'),
          actions: [
            IconButton(
              tooltip: 'Làm mới',
              icon: const Icon(Icons.refresh),
              onPressed: _reloadAll,
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(
                icon: const Icon(Icons.manage_accounts_outlined),
                text: 'Tài khoản (${_accounts.length})',
              ),
              Tab(
                icon: const Icon(Icons.fact_check_outlined),
                text: pendingCount > 0
                    ? 'Duyệt đơn ($pendingCount) & Kỳ công'
                    : 'Duyệt đơn & Kỳ công',
              ),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _buildAccountsTab(context),
                  _buildApprovalsAndConfigTab(context),
                ],
              ),
      ),
    );
  }

  Widget _buildAccountsTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final query = _searchController.text.trim().toLowerCase();
    final filtered = _accounts.where((a) {
      if (query.isEmpty) return true;
      return a.fullName.toLowerCase().contains(query) ||
          a.username.toLowerCase().contains(query) ||
          a.studentCode.toLowerCase().contains(query) ||
          a.role.toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAccountDialog(),
        icon: const Icon(Icons.person_add),
        label: const Text('Thêm tài khoản'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Tìm theo tên, mã NV, tài khoản, vai trò...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final acc = filtered[index];
                final isSelf = acc.username.toLowerCase() ==
                    widget.currentAdmin.username.toLowerCase();

                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: acc.isLocked
                          ? Colors.red.shade300
                          : colorScheme.outlineVariant,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: acc.isLocked
                                  ? Colors.red.shade100
                                  : colorScheme.primaryContainer,
                              child: Icon(
                                acc.isLocked
                                    ? Icons.lock
                                    : (acc.isAdmin
                                        ? Icons.admin_panel_settings
                                        : (acc.isManager
                                            ? Icons.supervisor_account
                                            : Icons.person)),
                                color: acc.isLocked
                                    ? Colors.red.shade700
                                    : colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${acc.fullName}${isSelf ? " (Bạn)" : ""}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '@${acc.username} • ${acc.studentCode} • ${acc.role}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Lương: ${_currencyFmt.format(acc.hourlyRate.round())} đ/giờ',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: acc.isLocked
                                    ? Colors.red.withValues(alpha: 0.12)
                                    : Colors.green.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                acc.isLocked ? 'Đã khóa' : 'Hoạt động',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: acc.isLocked
                                      ? Colors.red.shade700
                                      : Colors.green.shade700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (acc.isLocked &&
                            acc.lockReason != null &&
                            acc.lockReason!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Lý do khóa: ${acc.lockReason}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.red.shade700,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _openAccountDialog(existing: acc),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Sửa'),
                            ),
                            OutlinedButton.icon(
                              onPressed: isSelf
                                  ? null
                                  : () => _toggleLockAccount(acc),
                              icon: Icon(
                                acc.isLocked
                                    ? Icons.lock_open_outlined
                                    : Icons.lock_outline,
                                size: 16,
                              ),
                              label: Text(acc.isLocked ? 'Mở khóa' : 'Khóa'),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red.shade700,
                              ),
                              onPressed: isSelf
                                  ? null
                                  : () => _confirmDeleteAccount(acc),
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: const Text('Xóa'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApprovalsAndConfigTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final monthKey = DateFormat('yyyy-MM').format(_selectedLockMonth);
    final monthLabel = DateFormat('MM/yyyy').format(_selectedLockMonth);
    final isMonthLocked = _lockedPeriods.contains(monthKey);
    final timeFmt = DateFormat('HH:mm dd/MM/yyyy');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Cấu hình quy tắc tính công & tăng ca
        Card(
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          child: ListTile(
            leading: const Icon(Icons.tune),
            title: const Text(
              'Quy tắc tính công & lương',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${_config.standardHoursPerDay} giờ = 1 công • Hệ số tăng ca ${_config.overtimeMultiplier}x',
            ),
            trailing: FilledButton.tonal(
              onPressed: _openPayrollConfigDialog,
              child: const Text('Cấu hình'),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Khóa / Mở danh sách chấm công theo tháng
        Card(
          elevation: 0,
          color: isMonthLocked
              ? Colors.orange.withValues(alpha: 0.12)
              : colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isMonthLocked ? Colors.orange : colorScheme.outlineVariant,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isMonthLocked ? Icons.lock : Icons.lock_open,
                      color: isMonthLocked ? Colors.orange.shade800 : Colors.green,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Kỳ công Tháng $monthLabel: ${isMonthLocked ? "ĐÃ KHÓA" : "ĐANG MỞ"}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () {
                        setState(() {
                          _selectedLockMonth = DateTime(
                            _selectedLockMonth.year,
                            _selectedLockMonth.month - 1,
                          );
                        });
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () {
                        setState(() {
                          _selectedLockMonth = DateTime(
                            _selectedLockMonth.year,
                            _selectedLockMonth.month + 1,
                          );
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isMonthLocked
                      ? 'Quản lý không thể sửa trực tiếp giờ công tháng này, phải gửi Đơn chỉnh sửa lên Admin duyệt.'
                      : 'Quản lý có thể bổ sung/chỉnh sửa trực tiếp giờ vào-ra trong tháng này.',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await _storage.setPeriodLocked(monthKey, !isMonthLocked);
                    _showSnack(
                      !isMonthLocked
                          ? 'Đã khóa bảng chấm công tháng $monthLabel.'
                          : 'Đã mở khóa bảng chấm công tháng $monthLabel.',
                    );
                    await _reloadAll();
                  },
                  icon: Icon(isMonthLocked ? Icons.lock_open : Icons.lock),
                  label: Text(
                    isMonthLocked
                        ? 'Mở khóa kỳ công tháng $monthLabel'
                        : 'Khóa kỳ công tháng $monthLabel',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        Text(
          'Đơn chỉnh sửa thời gian từ Quản lý (${_editRequests.length})',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 10),

        if (_editRequests.isEmpty)
          const Card(
            elevation: 0,
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Chưa có đơn chỉnh sửa thời gian nào từ Quản lý.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          ..._editRequests.map((req) {
            final isPending = req.status == EditRequestStatus.pending;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isPending
                      ? colorScheme.primary
                      : colorScheme.outlineVariant,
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
                          child: Text(
                            '${req.fullName} (${req.studentCode})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Chip(
                          label: Text(
                            req.status == EditRequestStatus.pending
                                ? 'Chờ duyệt'
                                : (req.status == EditRequestStatus.approved
                                    ? 'Đã duyệt'
                                    : 'Từ chối'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Người gửi: @${req.managerUsername} • Lý do: ${req.reason}',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Giờ cũ: ${timeFmt.format(req.originalCheckIn)} -> ${req.originalCheckOut != null ? timeFmt.format(req.originalCheckOut!) : "Chưa ra"}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    Text(
                      'Đề xuất: ${timeFmt.format(req.requestedCheckIn)} -> ${req.requestedCheckOut != null ? timeFmt.format(req.requestedCheckOut!) : "Chưa ra"}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                    if (isPending) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _reviewRequest(req, true),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('Duyệt & Cập nhật'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red.shade700,
                              ),
                              onPressed: () => _reviewRequest(req, false),
                              icon: const Icon(Icons.close, size: 18),
                              label: const Text('Từ chối'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
