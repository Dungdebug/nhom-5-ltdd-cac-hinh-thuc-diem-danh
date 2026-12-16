import 'package:demo_app_diem_danh/main.dart';
import 'package:demo_app_diem_danh/models/qr_session.dart';
import 'package:demo_app_diem_danh/services/mlkit_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('QrSession encodes and parses valid app QR payload', () {
    final now = DateTime.now();
    final session = QrSession(
      sessionId: 'SES-12345',
      title: 'Lớp Flutter Sáng',
      createdBy: 'admin',
      createdAt: now,
      expiresAt: now.add(const Duration(minutes: 30)),
    );

    final payload = session.toQrPayload();
    final parsed = QrSession.tryParse(payload);

    expect(parsed, isNotNull);
    expect(parsed!.sessionId, 'SES-12345');
    expect(parsed.title, 'Lớp Flutter Sáng');
    expect(parsed.isExpired, isFalse);
    expect(QrSession.tryParse('https://example.com'), isNull);
  });

  test('MlKitHelper face signature matching works within tolerance', () {
    final a = [0.6, 0.7, 0.7, 0.5, 0.9, 0.9];
    final close = [0.62, 0.72, 0.69, 0.51, 0.92, 0.89];
    final far = [1.2, 1.5, 0.3, 1.1, 1.8, 0.4];

    expect(MlKitHelper.isFaceSignatureMatch(a, close), isTrue);
    expect(MlKitHelper.isFaceSignatureMatch(a, far), isFalse);
  });

  testWidgets('App shows login screen with demo accounts', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DiemDanhApp());
    await tester.pumpAndSettle();

    expect(find.text('Điểm Danh QR & Face'), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.text('sv001 / 123456'), findsOneWidget);
  });
}
