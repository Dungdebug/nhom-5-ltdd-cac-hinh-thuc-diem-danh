import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/attendance_record.dart';
import '../models/payroll_models.dart';
import '../models/user_account.dart';
import '../services/auth_storage_service.dart';
import '../services/payroll_excel_service.dart';

class ManagerPayrollScreen extends StatefulWidget {
  final UserAccount currentUser;

  const ManagerPayrollScreen({super.key, required this.currentUser});

  @override
  State<ManagerPayrollScreen> createState() => _ManagerPayrollScreenState();
}

class _ManagerPayrollScreenState extends State<ManagerPayrollScreen> {
  final _storage = AuthStorageService();
  final _payrollService = PayrollExcelService.instance;
  final _currencyFmt = NumberFormat('#,###', 'vi_VN');

  PayrollFilterMode _filterMode = PayrollFilterMode.month;
  DateTime _selectedDate = DateTime.now();

  List<EmployeePayrollSummary> _summaries = [];
  PayrollConfig _config = const PayrollConfig();
  bool _isPeriodLocked = false;
  bool _isLoading = true;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final allRecords = await _storage.getAttendanceRecords();
    final allAccounts = await _storage.getAllAccounts(includeDeleted: true);
    final config = await _storage.getPayrollConfig();
    final periodKey = _payrollService.formatPeriodKey(_filterMode, _selectedDate);
    final locked = await _storage.isPeriodLocked(periodKey);

    final summaries = _payrollService.calculatePayroll(
      allRecords: allRecords,
      allAccounts: allAccounts,
      mode: _filterMode,
      selectedDate: _selectedDate,
      config: config,
    );

    if (!mounted) return;
    setState(() {
      _summaries = summaries;
      _config = config;
      _isPeriodLocked = locked;
      _isLoading = false;
    });
  }

  void _shiftPeriod(int delta) {
    setState(() {
      switch (_filterMode) {
        case PayrollFilterMode.day:
          _selectedDate = _selectedDate.add(Duration(days: delta));
          break;
        case PayrollFilterMode.month:
          _selectedDate = DateTime(
            _selectedDate.year,
            _selectedDate.month + delta,
            1,
          );
          break;
        case PayrollFilterMode.year:
          _selectedDate = DateTime(_selectedDate.year + delta, 1, 1);
          break;
      }
    });
    _loadData();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
      await _loadData();
    }
  }

  Future<void> _exportExcel() async {
    if (_summaries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không có dữ liệu chấm công trong kỳ này để xuất Excel.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isExporting = true);
    try {
      final result = await _payrollService.exportPayrollToExcel(
        summaries: _summaries,
        config: _config,
        mode: _filterMode,
        selectedDate: _selectedDate,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green),
              SizedBox(width: 8),
              Expanded(child: Text('Xuất Excel thành công')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tên file: ${result.fileName}'),
              const SizedBox(height: 6),
              Text(
                'Đã lưu tại: ${result.displayLocation}',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 10),
              const Text(
                'File gồm 2 sheet: "Thong_ke_luong" (tổng hợp giờ làm & tổng tiền) và "Chi_tiet_cham_cong".',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await _payrollService.shareExcelFile(result);
              },
              icon: const Icon(Icons.share),
              label: const Text('Chia sẻ file'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Xuất Excel thất bại: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _editOrRequestRecord(AttendanceRecord record) async {
    final recordMonthKey = DateFormat('yyyy-MM').format(record.timestamp);
    final recordDayKey = DateFormat('yyyy-MM-dd').format(record.timestamp);
    final locked = await _storage.isPeriodLocked(recordDayKey) ||
        await _storage.isPeriodLocked(recordMonthKey);
    if (!mounted) return;

    var checkInTime = TimeOfDay.fromDateTime(record.timestamp);
    var checkOutTime = record.checkOutTime != null
        ? TimeOfDay.fromDateTime(record.checkOutTime!)
        : TimeOfDay.fromDateTime(record.timestamp.add(const Duration(hours: 8)));
    final noteCtrl = TextEditingController(text: record.note ?? '');

    final canDirectEdit = !locked || widget.currentUser.isAdmin;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          String fmtTod(TimeOfDay t) =>
              '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

          return AlertDialog(
            title: Text(
              canDirectEdit
                  ? 'Chỉnh sửa giờ vào / ra'
                  : 'Gửi Đơn chỉnh sửa lên Admin',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${record.fullName} (${record.studentCode}) • ${DateFormat('dd/MM/yyyy').format(record.timestamp)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (!canDirectEdit) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Bảng công kỳ này đã bị Admin khóa. Thay đổi sẽ được gửi dưới dạng Đơn chờ Admin duyệt.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.orange.shade800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.login, color: Colors.green),
                    title: const Text('Giờ bắt đầu làm (Vào ca)'),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: checkInTime,
                        );
                        if (picked != null) {
                          setDialogState(() => checkInTime = picked);
                        }
                      },
                      child: Text(fmtTod(checkInTime)),
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.logout, color: Colors.deepOrange),
                    title: const Text('Giờ kết thúc làm (Ra ca)'),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: checkOutTime,
                        );
                        if (picked != null) {
                          setDialogState(() => checkOutTime = picked);
                        }
                      },
                      child: Text(fmtTod(checkOutTime)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(
                      labelText: canDirectEdit
                          ? 'Ghi chú chỉnh sửa'
                          : 'Lý do gửi đơn chỉnh sửa *',
                      border: const OutlineInputBorder(),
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
                  final newIn = DateTime(
                    record.timestamp.year,
                    record.timestamp.month,
                    record.timestamp.day,
                    checkInTime.hour,
                    checkInTime.minute,
                  );
                  final newOut = DateTime(
                    record.timestamp.year,
                    record.timestamp.month,
                    record.timestamp.day,
                    checkOutTime.hour,
                    checkOutTime.minute,
                  );

                  if (!newOut.isAfter(newIn)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Giờ kết thúc phải lớn hơn giờ bắt đầu!'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  if (canDirectEdit) {
                    await _storage.updateAttendanceRecord(
                      record.copyWith(
                        timestamp: newIn,
                        checkOutTime: newOut,
                        isManualEdited: true,
                        note: noteCtrl.text.trim().isEmpty
                            ? 'Sửa thủ công bởi ${widget.currentUser.username}'
                            : noteCtrl.text.trim(),
                      ),
                    );
                  } else {
                    if (noteCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Vui lòng nhập lý do chỉnh sửa gửi Admin!'),
                          backgroundColor: Colors.orange,
                        ),
                      );
                      return;
                    }
                    await _storage.submitEditRequest(
                      AttendanceEditRequest(
                        id: 'REQ-${DateTime.now().millisecondsSinceEpoch}',
                        recordId: record.id,
                        username: record.username,
                        fullName: record.fullName,
                        studentCode: record.studentCode,
                        periodKey: recordMonthKey,
                        managerUsername: widget.currentUser.username,
                        originalCheckIn: record.timestamp,
                        originalCheckOut: record.checkOutTime,
                        requestedCheckIn: newIn,
                        requestedCheckOut: newOut,
                        reason: noteCtrl.text.trim(),
                        createdAt: DateTime.now(),
                      ),
                    );
                  }
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, true);
                },
                child: Text(canDirectEdit ? 'Lưu giờ công' : 'Gửi đơn Admin'),
              ),
            ],
          );
        },
      ),
    );

    if (submitted == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            canDirectEdit
                ? 'Đã cập nhật thời gian làm việc và tính lại lương!'
                : 'Đã gửi Đơn chỉnh sửa thời gian lên Admin chờ duyệt!',
          ),
          backgroundColor: Colors.green.shade700,
        ),
      );
      await _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final periodDisplay =
        _payrollService.formatPeriodDisplay(_filterMode, _selectedDate);

    final totalHoursAll = _summaries.fold<double>(0, (s, e) => s + e.totalHours);
    final totalPayAll = _summaries.fold<double>(0, (s, e) => s + e.totalPay);
    final timeFmt = DateFormat('HH:mm');
    final dateFmt = DateFormat('dd/MM/yyyy');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Thống kê lương & Xuất Excel'),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Bộ lọc Ngày / Tháng / Năm
                SegmentedButton<PayrollFilterMode>(
                  segments: const [
                    ButtonSegment(
                      value: PayrollFilterMode.day,
                      label: Text('Theo Ngày'),
                      icon: Icon(Icons.today),
                    ),
                    ButtonSegment(
                      value: PayrollFilterMode.month,
                      label: Text('Theo Tháng'),
                      icon: Icon(Icons.calendar_month),
                    ),
                    ButtonSegment(
                      value: PayrollFilterMode.year,
                      label: Text('Theo Năm'),
                      icon: Icon(Icons.date_range),
                    ),
                  ],
                  selected: {_filterMode},
                  onSelectionChanged: (set) {
                    setState(() => _filterMode = set.first);
                    _loadData();
                  },
                ),
                const SizedBox(height: 10),
                Card(
                  elevation: 0,
                  color: colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () => _shiftPeriod(-1),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: _pickDate,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.calendar_today, size: 16),
                                const SizedBox(width: 8),
                                Text(
                                  periodDisplay,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => _shiftPeriod(1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Thẻ tổng quỹ lương & nút Xuất Excel (.xlsx)
                Card(
                  elevation: 0,
                  color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Tổng tiền lương kỳ này',
                              style: TextStyle(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _isPeriodLocked
                                    ? Colors.orange.withValues(alpha: 0.2)
                                    : Colors.green.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _isPeriodLocked ? 'Kỳ đã khóa' : 'Kỳ đang mở',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _isPeriodLocked
                                      ? Colors.orange.shade900
                                      : Colors.green.shade800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${_currencyFmt.format(totalPayAll.round())} đ',
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: colorScheme.primary,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 16,
                          runSpacing: 4,
                          children: [
                            Text('Nhân sự: ${_summaries.length}'),
                            Text(
                              'Tổng giờ làm: ${totalHoursAll.toStringAsFixed(2)} giờ',
                            ),
                            Text(
                              'Chuẩn: ${_config.standardHoursPerDay}h/công (OT ${_config.overtimeMultiplier}x)',
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _isExporting ? null : _exportExcel,
                          icon: _isExporting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.file_download_outlined),
                          label: const Text('Xuất bảng lương Excel (.xlsx)'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  'Danh sách thống kê lương nhân viên ($periodDisplay)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),

                if (_summaries.isEmpty)
                  Card(
                    elevation: 0,
                    color: colorScheme.surfaceContainerLow,
                    child: const Padding(
                      padding: EdgeInsets.all(28),
                      child: Column(
                        children: [
                          Icon(Icons.payments_outlined,
                              size: 48, color: Colors.grey),
                          SizedBox(height: 8),
                          Text(
                            'Chưa có lượt chấm công nào trong kỳ này.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ..._summaries.map((s) {
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: s.missingCheckOutCount > 0
                              ? Colors.orange.shade300
                              : colorScheme.outlineVariant,
                        ),
                      ),
                      child: ExpansionTile(
                        shape: const Border(),
                        tilePadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${s.fullName} (${s.studentCode})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              '${_currencyFmt.format(s.totalPay.round())} đ',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: Colors.green.shade700,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              'Tổng giờ: ${s.totalHours.toStringAsFixed(2)}h '
                              '(Chuẩn ${s.regularHours}h • OT ${s.overtimeHours}h) • '
                              '${s.totalWorkdays} công',
                              style: const TextStyle(fontSize: 12),
                            ),
                            Text(
                              'Đơn giá: ${_currencyFmt.format(s.hourlyRate.round())} đ/giờ',
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (s.hasWarnings) ...[
                              const SizedBox(height: 4),
                              Text(
                                '⚠ ${s.warningNote}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.orange.shade800,
                                ),
                              ),
                            ],
                          ],
                        ),
                        children: [
                          const Divider(),
                          ...s.records.map((r) {
                            final missingOut = !r.hasValidCheckOut;
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                missingOut
                                    ? Icons.warning_amber_rounded
                                    : Icons.check_circle_outline,
                                color: missingOut ? Colors.orange : Colors.green,
                              ),
                              title: Text(
                                '${dateFmt.format(r.timestamp)} • '
                                '${timeFmt.format(r.timestamp)} -> '
                                '${r.checkOutTime != null ? timeFmt.format(r.checkOutTime!) : "Chưa chấm ra"}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                '${r.workedHours.toStringAsFixed(2)} giờ • ${r.sessionTitle}'
                                '${r.isManualEdited ? " • Sửa tay" : ""}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: TextButton(
                                onPressed: () => _editOrRequestRecord(r),
                                child: Text(
                                  missingOut
                                      ? 'Bổ sung ra'
                                      : (_isPeriodLocked &&
                                              !widget.currentUser.isAdmin
                                          ? 'Gửi đơn'
                                          : 'Sửa giờ'),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
