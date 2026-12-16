import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/otp_request.dart';
import '../models/qr_session.dart';
import '../models/user_account.dart';
import 'device_context_service.dart';

class OtpRequestDispatchResult {
  final bool success;
  final String? requestId;
  final DateTime? expiresAt;
  final ManagerDeviceContext? managerContext;
  final double? distanceMeters;
  final String? networkName;
  final String? message;

  const OtpRequestDispatchResult({
    required this.success,
    this.requestId,
    this.expiresAt,
    this.managerContext,
    this.distanceMeters,
    this.networkName,
    this.message,
  });
}

class OtpVerifyResult {
  final bool success;
  final String? verifiedCode;
  final double? distanceMeters;
  final String? networkName;
  final String message;

  const OtpVerifyResult({
    required this.success,
    this.verifiedCode,
    this.distanceMeters,
    this.networkName,
    required this.message,
  });
}

/// Quản lý toàn bộ luồng mã 4 số:
/// - Chế độ 2 thiết bị cùng mạng Wi-Fi: máy Quản lý mở HttpServer (cổng 45889) + UDP discovery (cổng 45888)
/// - Chế độ 1 thiết bị (đổi tài khoản để test): lưu trong SharedPreferences cùng mốc Wi-Fi & GPS của Quản lý
class OtpVerificationService {
  OtpVerificationService._();

  static final OtpVerificationService instance = OtpVerificationService._();

  static const int discoveryPort = 45888;
  static const int serverPort = 45889;
  static const Duration otpLifetime = Duration(minutes: 3);
  static const int maxVerifyAttempts = 5;

  static const String _keyOtpRequests = 'otp_4digit_requests_v1';
  static const String _keyManagerContext = 'otp_manager_context_v1';
  static const String _discoveryMagic = 'DIEMDANH_FIND_MANAGER_V1';

  final _deviceContext = DeviceContextService.instance;
  final _random = Random.secure();

  final StreamController<void> _changesController =
      StreamController<void>.broadcast();

  Stream<void> get onDataChanged => _changesController.stream;

  HttpServer? _httpServer;
  RawDatagramSocket? _udpSocket;
  ManagerDeviceContext? _activeManagerContext;

  bool get isManagerStationRunning => _httpServer != null;
  ManagerDeviceContext? get activeManagerContext => _activeManagerContext;

  // ===================== PHÍA QUẢN LÝ =====================

  /// Bật hoặc cập nhật Trạm nhận mã 4 số trên thiết bị Quản lý (lấy Wi-Fi + GPS mới nhất)
  Future<ManagerDeviceContext> startOrRefreshManagerStation(
    UserAccount manager,
  ) async {
    final location = await _deviceContext.getCurrentLocation();
    final network = await _deviceContext.getNetworkInfo();

    final ctx = ManagerDeviceContext(
      managerUsername: manager.username,
      managerName: manager.fullName,
      network: network,
      location: location,
      port: serverPort,
      updatedAt: DateTime.now(),
      isRemoteLan: false,
    );

    _activeManagerContext = ctx;
    await _saveLocalManagerContext(ctx);
    await _ensureLanServerRunning();
    _notifyChanged();
    return ctx;
  }

  Future<void> stopManagerStation() async {
    try {
      await _httpServer?.close(force: true);
    } catch (_) {}
    try {
      _udpSocket?.close();
    } catch (_) {}
    _httpServer = null;
    _udpSocket = null;
    _notifyChanged();
  }

  Future<void> _ensureLanServerRunning() async {
    if (_httpServer == null) {
      try {
        _httpServer = await HttpServer.bind(
          InternetAddress.anyIPv4,
          serverPort,
          shared: true,
        );
        _httpServer!.listen(_handleIncomingHttpRequest);
      } catch (_) {
        // Nếu cổng bận hoặc OS hạn chế, vẫn hoạt động được ở chế độ local
      }
    }

    if (_udpSocket == null) {
      try {
        _udpSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
        _udpSocket!.broadcastEnabled = true;
        _udpSocket!.listen((event) {
          if (event != RawSocketEvent.read) return;
          final datagram = _udpSocket?.receive();
          if (datagram == null || _activeManagerContext == null) return;
          final msg = utf8.decode(datagram.data, allowMalformed: true).trim();
          if (msg == _discoveryMagic) {
            final reply = jsonEncode(_activeManagerContext!.toJson());
            _udpSocket?.send(
              utf8.encode(reply),
              datagram.address,
              datagram.port,
            );
          }
        });
      } catch (_) {
        // Bỏ qua nếu thiết bị chặn UDP multicast/broadcast
      }
    }
  }

  Future<void> _handleIncomingHttpRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (request.method == 'GET' && path == '/api/manager/info') {
        if (_activeManagerContext == null) {
          await _writeJson(request.response, HttpStatus.serviceUnavailable, {
            'error': 'Trạm Quản lý chưa sẵn sàng.',
          });
          return;
        }
        await _writeJson(
          request.response,
          HttpStatus.ok,
          _activeManagerContext!.toJson(),
        );
        return;
      }

      if (request.method == 'POST' && path == '/api/otp/request') {
        final bodyStr = await utf8.decoder.bind(request).join();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final studentNet = DeviceNetworkInfo.fromJson(
          Map<String, dynamic>.from(data['network'] as Map),
        );
        final studentLoc = DeviceLocationInfo.fromJson(
          Map<String, dynamic>.from(data['location'] as Map),
        );

        final managerCtx = _activeManagerContext ?? await getLocalManagerContext();
        if (managerCtx == null) {
          await _writeJson(request.response, HttpStatus.serviceUnavailable, {
            'success': false,
            'message': 'Quản lý chưa cập nhật vị trí và mạng Wi-Fi.',
          });
          return;
        }

        final check = _deviceContext.validateProximityAndNetwork(
          studentNetwork: studentNet,
          studentLocation: studentLoc,
          managerContext: managerCtx,
        );
        if (!check.isValid) {
          await _writeJson(request.response, HttpStatus.forbidden, {
            'success': false,
            'distanceMeters': check.distanceMeters,
            'message': check.errorMessage,
          });
          return;
        }

        final created = await _createAndStoreOtp(
          username: data['username'] as String,
          fullName: data['fullName'] as String,
          studentCode: data['studentCode'] as String,
          sessionId: data['sessionId'] as String,
          sessionTitle: data['sessionTitle'] as String,
          distanceMeters: check.distanceMeters,
          requesterNetwork: studentNet.displayName,
        );

        // Không trả mã 4 số về thiết bị công nhân/sinh viên — chỉ hiện trên máy Quản lý!
        await _writeJson(request.response, HttpStatus.ok, {
          'success': true,
          'requestId': created.id,
          'expiresAt': created.expiresAt.millisecondsSinceEpoch,
          'distanceMeters': check.distanceMeters,
          'networkName': studentNet.displayName,
          'message':
              'Đã gửi mã 4 số tới Quản lý ${managerCtx.managerName}. Hãy đến gặp Quản lý để lấy mã!',
        });
        return;
      }

      if (request.method == 'POST' && path == '/api/otp/verify') {
        final bodyStr = await utf8.decoder.bind(request).join();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final studentNet = DeviceNetworkInfo.fromJson(
          Map<String, dynamic>.from(data['network'] as Map),
        );
        final studentLoc = DeviceLocationInfo.fromJson(
          Map<String, dynamic>.from(data['location'] as Map),
        );
        final managerCtx = _activeManagerContext ?? await getLocalManagerContext();
        if (managerCtx == null) {
          await _writeJson(request.response, HttpStatus.serviceUnavailable, {
            'success': false,
            'message': 'Trạm Quản lý không còn hoạt động.',
          });
          return;
        }

        final verifyResult = await _verifyLocalOtpInternal(
          requestId: data['requestId'] as String,
          inputCode: data['code'] as String,
          studentNetwork: studentNet,
          studentLocation: studentLoc,
          managerContext: managerCtx,
        );

        await _writeJson(
          request.response,
          verifyResult.success ? HttpStatus.ok : HttpStatus.badRequest,
          {
            'success': verifyResult.success,
            'verifiedCode': verifyResult.verifiedCode,
            'distanceMeters': verifyResult.distanceMeters,
            'networkName': verifyResult.networkName,
            'message': verifyResult.message,
          },
        );
        return;
      }

      await _writeJson(request.response, HttpStatus.notFound, {
        'error': 'Not found',
      });
    } catch (e) {
      try {
        await _writeJson(request.response, HttpStatus.internalServerError, {
          'success': false,
          'message': 'Lỗi xử lý trạm Quản lý: $e',
        });
      } catch (_) {}
    }
  }

  Future<void> _writeJson(
    HttpResponse response,
    int statusCode,
    Map<String, dynamic> body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<List<OtpRequest>> getAllOtpRequests() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyOtpRequests);
    if (raw == null) return [];
    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => OtpRequest.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveOtpRequests(List<OtpRequest> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyOtpRequests,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    _notifyChanged();
  }

  Future<OtpRequest> _createAndStoreOtp({
    required String username,
    required String fullName,
    required String studentCode,
    required String sessionId,
    required String sessionTitle,
    required double distanceMeters,
    required String requesterNetwork,
  }) async {
    final list = await getAllOtpRequests();
    final now = DateTime.now();

    // Đánh dấu hết hạn các mã pending cũ của cùng tài khoản
    final updated = list.map((item) {
      if (item.username == username &&
          item.status == OtpRequestStatus.pending) {
        return item.copyWith(status: OtpRequestStatus.expired);
      }
      return item;
    }).toList();

    final code = _random.nextInt(10000).toString().padLeft(4, '0');
    final request = OtpRequest(
      id: 'OTP-${now.millisecondsSinceEpoch}-${_random.nextInt(999)}',
      username: username,
      fullName: fullName,
      studentCode: studentCode,
      sessionId: sessionId,
      sessionTitle: sessionTitle,
      code: code,
      createdAt: now,
      expiresAt: now.add(otpLifetime),
      status: OtpRequestStatus.pending,
      distanceMeters: distanceMeters,
      requesterNetwork: requesterNetwork,
    );

    updated.insert(0, request);
    if (updated.length > 50) {
      updated.removeRange(50, updated.length);
    }
    await _saveOtpRequests(updated);
    return request;
  }

  Future<ManagerDeviceContext?> getLocalManagerContext() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyManagerContext);
    if (raw == null) return null;
    try {
      return ManagerDeviceContext.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
        isRemoteLan: false,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveLocalManagerContext(ManagerDeviceContext ctx) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyManagerContext, jsonEncode(ctx.toJson()));
  }

  // ===================== PHÍA CÔNG NHÂN / SINH VIÊN =====================

  /// Tìm thiết bị Quản lý trên cùng mạng Wi-Fi (ưu tiên UDP discovery -> IP thủ công -> mốc local trên cùng máy)
  Future<ManagerDeviceContext?> discoverManager({String? manualIp}) async {
    if (manualIp != null && manualIp.trim().isNotEmpty) {
      final fetched = await _fetchManagerInfoByIp(manualIp.trim());
      if (fetched != null) return fetched;
    }

    final lanManager = await _discoverManagerOverUdp();
    if (lanManager != null) return lanManager;

    return getLocalManagerContext();
  }

  Future<ManagerDeviceContext?> _discoverManagerOverUdp() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final completer = Completer<ManagerDeviceContext?>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read || completer.isCompleted) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        try {
          final jsonMap = jsonDecode(
            utf8.decode(datagram.data, allowMalformed: true),
          ) as Map<String, dynamic>;
          final ctx = ManagerDeviceContext.fromJson(jsonMap, isRemoteLan: true);
          // Ưu tiên IP thực tế từ gói tin trả về nếu network.ipAddress rỗng
          final ip = ctx.network.ipAddress.isNotEmpty
              ? ctx.network.ipAddress
              : datagram.address.address;
          final resolved = ManagerDeviceContext(
            managerUsername: ctx.managerUsername,
            managerName: ctx.managerName,
            network: DeviceNetworkInfo(
              isWifi: ctx.network.isWifi,
              ssid: ctx.network.ssid,
              bssid: ctx.network.bssid,
              ipAddress: ip,
              subnet: ctx.network.subnet,
            ),
            location: ctx.location,
            port: ctx.port,
            updatedAt: ctx.updatedAt,
            isRemoteLan: true,
          );
          completer.complete(resolved);
        } catch (_) {}
      });

      final payload = utf8.encode(_discoveryMagic);
      socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);

      // Gửi thêm broadcast theo subnet Wi-Fi hiện tại (ví dụ 192.168.1.255)
      final myNet = await _deviceContext.getNetworkInfo();
      final parts = myNet.ipAddress.split('.');
      if (parts.length == 4) {
        final subnetBroadcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
        try {
          socket.send(payload, InternetAddress(subnetBroadcast), discoveryPort);
        } catch (_) {}
      }

      final result = await completer.future.timeout(
        const Duration(milliseconds: 1600),
        onTimeout: () => null,
      );
      await sub.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  Future<ManagerDeviceContext?> _fetchManagerInfoByIp(String ip) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final uri = Uri.http('$ip:$serverPort', '/api/manager/info');
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 3));
      if (resp.statusCode != HttpStatus.ok) return null;
      final body = await utf8.decoder.bind(resp).join();
      final ctx = ManagerDeviceContext.fromJson(
        jsonDecode(body) as Map<String, dynamic>,
        isRemoteLan: true,
      );
      return ManagerDeviceContext(
        managerUsername: ctx.managerUsername,
        managerName: ctx.managerName,
        network: DeviceNetworkInfo(
          isWifi: ctx.network.isWifi,
          ssid: ctx.network.ssid,
          bssid: ctx.network.bssid,
          ipAddress: ip,
          subnet: ctx.network.subnet,
        ),
        location: ctx.location,
        port: ctx.port,
        updatedAt: ctx.updatedAt,
        isRemoteLan: true,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Công nhân/Sinh viên bấm gửi yêu cầu mã 4 số -> mã hiện lên tài khoản Quản lý
  Future<OtpRequestDispatchResult> requestFourDigitCode({
    required UserAccount student,
    required QrSession session,
    String? manualManagerIp,
  }) async {
    late DeviceLocationInfo studentLoc;
    try {
      studentLoc = await _deviceContext.getCurrentLocation();
    } on DeviceContextException catch (e) {
      return OtpRequestDispatchResult(success: false, message: e.message);
    }

    final studentNet = await _deviceContext.getNetworkInfo();
    final managerCtx = await discoverManager(manualIp: manualManagerIp);

    if (managerCtx == null) {
      return const OtpRequestDispatchResult(
        success: false,
        message:
            'Chưa tìm thấy thiết bị Quản lý!\n'
            '• Nếu dùng 2 máy: Quản lý cần mở tab "Mã 4 số" và kết nối cùng mạng Wi-Fi (hoặc nhập IP Quản lý).\n'
            '• Nếu test trên 1 máy: Hãy đăng nhập tài khoản Quản lý (ql001), mở tab "Mã 4 số" để lưu vị trí & mạng trước.',
      );
    }

    // Kiểm tra ngay điều kiện cùng mạng Wi-Fi + trong bán kính 100m
    final check = _deviceContext.validateProximityAndNetwork(
      studentNetwork: studentNet,
      studentLocation: studentLoc,
      managerContext: managerCtx,
    );
    if (!check.isValid) {
      return OtpRequestDispatchResult(
        success: false,
        managerContext: managerCtx,
        distanceMeters: check.distanceMeters,
        networkName: studentNet.displayName,
        message: check.errorMessage,
      );
    }

    // Nếu phát hiện máy Quản lý qua LAN -> gửi HTTP trực tiếp sang máy Quản lý
    if (managerCtx.isRemoteLan && managerCtx.network.ipAddress.isNotEmpty) {
      final remoteResult = await _postJson(
        ip: managerCtx.network.ipAddress,
        port: managerCtx.port,
        path: '/api/otp/request',
        payload: {
          'username': student.username,
          'fullName': student.fullName,
          'studentCode': student.studentCode,
          'sessionId': session.sessionId,
          'sessionTitle': session.title,
          'network': studentNet.toJson(),
          'location': studentLoc.toJson(),
        },
      );
      if (remoteResult == null) {
        return const OtpRequestDispatchResult(
          success: false,
          message:
              'Không kết nối được tới máy Quản lý qua Wi-Fi. Kiểm tra cả 2 máy đang dùng chung mạng Wi-Fi.',
        );
      }

      final ok = remoteResult['success'] as bool? ?? false;
      return OtpRequestDispatchResult(
        success: ok,
        requestId: remoteResult['requestId'] as String?,
        expiresAt: remoteResult['expiresAt'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                remoteResult['expiresAt'] as int,
              )
            : null,
        managerContext: managerCtx,
        distanceMeters: (remoteResult['distanceMeters'] as num?)?.toDouble() ??
            check.distanceMeters,
        networkName: studentNet.displayName,
        message: remoteResult['message'] as String?,
      );
    }

    // Chế độ 1 thiết bị: lưu mã 4 số vào storage để Quản lý xem trong tab "Mã 4 số"
    final created = await _createAndStoreOtp(
      username: student.username,
      fullName: student.fullName,
      studentCode: student.studentCode,
      sessionId: session.sessionId,
      sessionTitle: session.title,
      distanceMeters: check.distanceMeters,
      requesterNetwork: studentNet.displayName,
    );

    return OtpRequestDispatchResult(
      success: true,
      requestId: created.id,
      expiresAt: created.expiresAt,
      managerContext: managerCtx,
      distanceMeters: check.distanceMeters,
      networkName: studentNet.displayName,
      message:
          'Mã 4 số đã được hiển thị trên tài khoản Quản lý (${managerCtx.managerName}). '
          'Vui lòng đến gặp Quản lý để lấy mã và nhập vào bên dưới!',
    );
  }

  /// Xác thực mã 4 số công nhân/sinh viên nhập (kiểm tra lại cùng mạng Wi-Fi + khoảng cách <= 100m tại thời điểm nhập!)
  Future<OtpVerifyResult> verifyFourDigitCode({
    required String requestId,
    required String inputCode,
    required ManagerDeviceContext managerContext,
  }) async {
    final cleanedCode = inputCode.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(cleanedCode)) {
      return const OtpVerifyResult(
        success: false,
        message: 'Vui lòng nhập đủ 4 chữ số.',
      );
    }

    late DeviceLocationInfo studentLoc;
    try {
      studentLoc = await _deviceContext.getCurrentLocation();
    } on DeviceContextException catch (e) {
      return OtpVerifyResult(success: false, message: e.message);
    }

    final studentNet = await _deviceContext.getNetworkInfo();

    // Nếu kết nối tới máy Quản lý qua LAN -> gửi xác thực trực tiếp lên máy Quản lý
    if (managerContext.isRemoteLan &&
        managerContext.network.ipAddress.isNotEmpty) {
      final remote = await _postJson(
        ip: managerContext.network.ipAddress,
        port: managerContext.port,
        path: '/api/otp/verify',
        payload: {
          'requestId': requestId,
          'code': cleanedCode,
          'network': studentNet.toJson(),
          'location': studentLoc.toJson(),
        },
      );
      if (remote == null) {
        return const OtpVerifyResult(
          success: false,
          message:
              'Mất kết nối mạng với thiết bị Quản lý! Phải dùng cùng mạng Wi-Fi với Quản lý để nhập mã.',
        );
      }

      return OtpVerifyResult(
        success: remote['success'] as bool? ?? false,
        verifiedCode: remote['verifiedCode'] as String?,
        distanceMeters: (remote['distanceMeters'] as num?)?.toDouble(),
        networkName: remote['networkName'] as String? ?? studentNet.displayName,
        message: remote['message'] as String? ?? 'Không thể xác thực mã.',
      );
    }

    // Chế độ local (1 thiết bị): lấy mốc Quản lý mới nhất và kiểm tra
    final latestManager = await getLocalManagerContext() ?? managerContext;
    return _verifyLocalOtpInternal(
      requestId: requestId,
      inputCode: cleanedCode,
      studentNetwork: studentNet,
      studentLocation: studentLoc,
      managerContext: latestManager,
    );
  }

  Future<OtpVerifyResult> _verifyLocalOtpInternal({
    required String requestId,
    required String inputCode,
    required DeviceNetworkInfo studentNetwork,
    required DeviceLocationInfo studentLocation,
    required ManagerDeviceContext managerContext,
  }) async {
    // 1. Kiểm tra lại cùng mạng Wi-Fi + khoảng cách <= 100m tại thời điểm nhập mã
    final check = _deviceContext.validateProximityAndNetwork(
      studentNetwork: studentNetwork,
      studentLocation: studentLocation,
      managerContext: managerContext,
    );
    if (!check.isValid) {
      return OtpVerifyResult(
        success: false,
        distanceMeters: check.distanceMeters,
        networkName: studentNetwork.displayName,
        message: check.errorMessage ?? 'Không đạt điều kiện mạng hoặc vị trí 100m.',
      );
    }

    // 2. Kiểm tra mã 4 số
    final list = await getAllOtpRequests();
    final idx = list.indexWhere((e) => e.id == requestId);
    if (idx == -1) {
      return const OtpVerifyResult(
        success: false,
        message: 'Không tìm thấy yêu cầu mã 4 số. Vui lòng gửi yêu cầu mới.',
      );
    }

    final req = list[idx];
    if (req.status == OtpRequestStatus.verified) {
      return const OtpVerifyResult(
        success: false,
        message: 'Mã 4 số này đã được sử dụng.',
      );
    }

    if (req.isExpiredNow) {
      list[idx] = req.copyWith(status: OtpRequestStatus.expired);
      await _saveOtpRequests(list);
      return const OtpVerifyResult(
        success: false,
        message: 'Mã 4 số đã hết hạn (3 phút). Vui lòng yêu cầu mã mới.',
      );
    }

    if (req.failedAttempts >= maxVerifyAttempts) {
      list[idx] = req.copyWith(status: OtpRequestStatus.expired);
      await _saveOtpRequests(list);
      return const OtpVerifyResult(
        success: false,
        message: 'Nhập sai quá 5 lần. Mã đã bị hủy, vui lòng gửi yêu cầu mới.',
      );
    }

    if (req.code != inputCode.trim()) {
      final attempts = req.failedAttempts + 1;
      list[idx] = req.copyWith(
        failedAttempts: attempts,
        status: attempts >= maxVerifyAttempts
            ? OtpRequestStatus.expired
            : OtpRequestStatus.pending,
      );
      await _saveOtpRequests(list);
      final remain = maxVerifyAttempts - attempts;
      return OtpVerifyResult(
        success: false,
        distanceMeters: check.distanceMeters,
        networkName: studentNetwork.displayName,
        message: remain > 0
            ? 'Mã 4 số không chính xác! Còn $remain lần thử.'
            : 'Nhập sai quá số lần quy định. Mã đã bị hủy.',
      );
    }

    // Thành công!
    list[idx] = req.copyWith(
      status: OtpRequestStatus.verified,
      distanceMeters: check.distanceMeters,
      requesterNetwork: studentNetwork.displayName,
      verifiedAt: DateTime.now(),
    );
    await _saveOtpRequests(list);

    return OtpVerifyResult(
      success: true,
      verifiedCode: req.code,
      distanceMeters: check.distanceMeters,
      networkName: studentNetwork.displayName,
      message: 'Xác thực mã 4 số thành công!',
    );
  }

  Future<Map<String, dynamic>?> _postJson({
    required String ip,
    required int port,
    required String path,
    required Map<String, dynamic> payload,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.http('$ip:$port', path);
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));
      final resp = await req.close().timeout(const Duration(seconds: 5));
      final body = await utf8.decoder.bind(resp).join();
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _notifyChanged() {
    if (!_changesController.isClosed) {
      _changesController.add(null);
    }
  }
}
