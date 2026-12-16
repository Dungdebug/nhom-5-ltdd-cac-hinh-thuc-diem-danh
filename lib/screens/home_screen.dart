import 'package:material_ui/material_ui.dart';

import '../models/user_account.dart';
import 'admin_accounts_screen.dart';
import 'attendance_history_screen.dart';
import 'checkin_tab.dart';
import 'manager_otp_screen.dart';
import 'manager_payroll_screen.dart';
import 'profile_screen.dart';
import 'qr_generator_screen.dart';

class HomeScreen extends StatefulWidget {
  final UserAccount user;
  final ValueChanged<UserAccount> onUserUpdated;
  final VoidCallback onLogout;

  const HomeScreen({
    super.key,
    required this.user,
    required this.onUserUpdated,
    required this.onLogout,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final isAdmin = widget.user.isAdmin;
    final isManager = widget.user.isManager;

    final List<Widget> pages;
    final List<NavigationDestination> destinations;

    if (isAdmin) {
      // ADMIN: Quản trị tài khoản/đơn, Thống kê lương/Excel, Mã 4 số, Lịch sử, Hồ sơ
      pages = [
        AdminAccountsScreen(currentAdmin: widget.user),
        ManagerPayrollScreen(currentUser: widget.user),
        ManagerOtpScreen(manager: widget.user),
        AttendanceHistoryScreen(currentUser: widget.user),
        ProfileScreen(
          user: widget.user,
          onUserUpdated: widget.onUserUpdated,
          onLogout: widget.onLogout,
        ),
      ];
      destinations = const [
        NavigationDestination(
          icon: Icon(Icons.admin_panel_settings_outlined),
          selectedIcon: Icon(Icons.admin_panel_settings),
          label: 'Quản trị',
        ),
        NavigationDestination(
          icon: Icon(Icons.payments_outlined),
          selectedIcon: Icon(Icons.payments),
          label: 'Lương/Excel',
        ),
        NavigationDestination(
          icon: Icon(Icons.pin_outlined),
          selectedIcon: Icon(Icons.pin),
          label: 'Mã 4 số',
        ),
        NavigationDestination(
          icon: Icon(Icons.history_outlined),
          selectedIcon: Icon(Icons.history),
          label: 'Lịch sử',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Hồ sơ',
        ),
      ];
    } else if (isManager) {
      // QUẢN LÝ: Điểm danh, Tạo QR, Mã 4 số, Thống kê lương & Xuất Excel, Hồ sơ
      pages = [
        CheckinTab(
          user: widget.user,
          onGoToProfile: () => setState(() => _selectedIndex = 4),
          onGoToQrGenerator: () => setState(() => _selectedIndex = 1),
        ),
        QrGeneratorScreen(currentUser: widget.user),
        ManagerOtpScreen(manager: widget.user),
        ManagerPayrollScreen(currentUser: widget.user),
        ProfileScreen(
          user: widget.user,
          onUserUpdated: widget.onUserUpdated,
          onLogout: widget.onLogout,
        ),
      ];
      destinations = const [
        NavigationDestination(
          icon: Icon(Icons.qr_code_scanner_outlined),
          selectedIcon: Icon(Icons.qr_code_scanner),
          label: 'Điểm danh',
        ),
        NavigationDestination(
          icon: Icon(Icons.qr_code_2_outlined),
          selectedIcon: Icon(Icons.qr_code_2),
          label: 'Tạo QR',
        ),
        NavigationDestination(
          icon: Icon(Icons.pin_outlined),
          selectedIcon: Icon(Icons.pin),
          label: 'Mã 4 số',
        ),
        NavigationDestination(
          icon: Icon(Icons.payments_outlined),
          selectedIcon: Icon(Icons.payments),
          label: 'Lương/Excel',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Hồ sơ',
        ),
      ];
    } else {
      // CÔNG NHÂN / SINH VIÊN: Điểm danh, Lịch sử cá nhân, Hồ sơ (có mã QR định danh)
      pages = [
        CheckinTab(
          user: widget.user,
          onGoToProfile: () => setState(() => _selectedIndex = 2),
        ),
        AttendanceHistoryScreen(currentUser: widget.user),
        ProfileScreen(
          user: widget.user,
          onUserUpdated: widget.onUserUpdated,
          onLogout: widget.onLogout,
        ),
      ];
      destinations = const [
        NavigationDestination(
          icon: Icon(Icons.qr_code_scanner_outlined),
          selectedIcon: Icon(Icons.qr_code_scanner),
          label: 'Điểm danh',
        ),
        NavigationDestination(
          icon: Icon(Icons.history_outlined),
          selectedIcon: Icon(Icons.history),
          label: 'Lịch sử',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Hồ sơ',
        ),
      ];
    }

    final safeIndex = _selectedIndex >= pages.length ? 0 : _selectedIndex;

    return Scaffold(
      body: pages[safeIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: destinations,
      ),
    );
  }
}
