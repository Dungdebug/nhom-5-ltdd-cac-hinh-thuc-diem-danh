import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
  final _searchController = TextEditingController();

  List<UserAccount> _accounts = [];
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
    // Cập nhật đồng hồ đếm ngược và tự xoay mã mới khi hết chu kỳ 3 phút
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    final all = await _storage.getAllAccounts();
    if (!mounted) return;
    setState(() {
      // Ưu tiên hiển thị Công nhân / Sinh viên lên đầu danh sách
      _accounts = all.where((a) => !a.isLocked && !a.isDeleted).toList()
        ..sort((a, b) {
          final aRank = (!a.isAdmin && !a.isManager) ? 0 : 1;
          final bRank = (!b.isAdmin && !b.isManager) ? 0 : 1;
          if (aRank != bRank) return aRank.compareTo(bRank);
          return a.studentCode.compareTo(b.studentCode);
        });
    });
  }

  String _formatRemaining(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final remaining = _otpService.currentSlotRemaining();
    final progress = (remaining.inSeconds / 180.0).clamp(0.0, 1.0);

    final query = _searchController.text.trim().toLowerCase();
    final filtered = _accounts.where((acc) {
      if (query.isEmpty) return true;
      return acc.fullName.toLowerCase().contains(query) ||
          acc.username.toLowerCase().contains(query) ||
          acc.studentCode.toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mã 4 số điểm danh (Quản lý)'),
        actions: [
          IconButton(
            tooltip: 'Tải lại danh sách tài khoản',
            icon: const Icon(Icons.refresh),
            onPressed: _loadAccounts,
          ),
        ],
      ),
      body: Column(
        children: [
          // Banner đồng hồ đếm ngược Smart OTP đồng bộ trên mọi điện thoại
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Card(
              elevation: 0,
              color: colorScheme.primaryContainer.withValues(alpha: 0.5),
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
                        Icon(Icons.sync_lock, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Smart OTP 4 số riêng từng tài khoản',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            _formatRemaining(remaining),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Mỗi công nhân/sinh viên có mã 4 số riêng, tự động đồng bộ trên mọi điện thoại (kể cả khác mạng 4G/Wi-Fi) và đổi mới sau mỗi 3 phút.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Ô tìm kiếm nhanh nhân viên / sinh viên đứng trước mặt Quản lý
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Tìm nhanh theo tên, mã NV/SV hoặc tài khoản (VD: sv001)...',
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

          // Danh sách mã 4 số hiện tại của từng tài khoản định danh
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'Không tìm thấy tài khoản nào.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final acc = filtered[index];
                      final smart = _otpService.getCurrentSmartOtp(acc);

                      return Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: colorScheme.outlineVariant),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      acc.fullName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${acc.studentCode} • @${acc.username}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      acc.role,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.primaryContainer
                                      .withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  smart.code.split('').join(' '),
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2,
                                    color: colorScheme.primary,
                                  ),
                                ),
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
}
