import 'package:material_ui/material_ui.dart';

import 'models/user_account.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_storage_service.dart';
import 'services/otp_verification_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DiemDanhApp());
}

class DiemDanhApp extends StatefulWidget {
  const DiemDanhApp({super.key});

  @override
  State<DiemDanhApp> createState() => _DiemDanhAppState();
}

class _DiemDanhAppState extends State<DiemDanhApp> {
  final _storage = AuthStorageService();
  UserAccount? _currentUser;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final user = await _storage.getCurrentUser();
    if (!mounted) return;
    setState(() {
      _currentUser = user;
      _isLoading = false;
    });
  }

  Future<void> _handleLogout() async {
    await OtpVerificationService.instance.stopManagerStation();
    await _storage.logout();
    if (!mounted) return;
    setState(() {
      _currentUser = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Điểm Danh QR & Face',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: _isLoading
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : _currentUser == null
              ? LoginScreen(
                  onLoginSuccess: (user) {
                    setState(() => _currentUser = user);
                  },
                )
              : HomeScreen(
                  user: _currentUser!,
                  onUserUpdated: (updated) {
                    setState(() => _currentUser = updated);
                  },
                  onLogout: _handleLogout,
                ),
    );
  }
}
