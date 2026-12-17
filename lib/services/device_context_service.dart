import 'dart:math';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/otp_request.dart';

class ProximityCheckResult {
  final bool isValid;
  final bool sameNetwork;
  final double distanceMeters;
  final String? errorMessage;

  const ProximityCheckResult({
    required this.isValid,
    required this.sameNetwork,
    required this.distanceMeters,
    this.errorMessage,
  });
}

class DeviceContextService {
  DeviceContextService._();

  static final DeviceContextService instance = DeviceContextService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.demo_app_diem_danh/device_context',
  );

  static const double maxAllowedDistanceMeters = 100.0;

  Future<void> setMulticastLock(bool enable) async {
    try {
      await _channel.invokeMethod('setMulticastLock', {'enable': enable});
    } catch (_) {}
  }

  Future<bool> ensureLocationPermission() async {
    var status = await Permission.locationWhenInUse.status;
    if (!status.isGranted) {
      status = await Permission.locationWhenInUse.request();
    }
    return status.isGranted;
  }

  Future<DeviceNetworkInfo> getNetworkInfo() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getNetworkInfo',
      );
      if (raw == null) {
        return const DeviceNetworkInfo(
          isWifi: false,
          ssid: '',
          bssid: '',
          ipAddress: '',
          subnet: '',
        );
      }
      return DeviceNetworkInfo.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return const DeviceNetworkInfo(
        isWifi: false,
        ssid: '',
        bssid: '',
        ipAddress: '',
        subnet: '',
      );
    }
  }

  Future<DeviceLocationInfo> getCurrentLocation() async {
    final granted = await ensureLocationPermission();
    if (!granted) {
      throw const DeviceContextException(
        'Vui lòng cấp quyền Vị trí (GPS) để xác thực khoảng cách 100m và mạng Wi-Fi.',
      );
    }

    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getCurrentLocation',
      );
      if (raw == null) {
        throw const DeviceContextException(
          'Không lấy được tọa độ GPS từ thiết bị.',
        );
      }
      return DeviceLocationInfo.fromJson(Map<String, dynamic>.from(raw));
    } on PlatformException catch (e) {
      throw DeviceContextException(
        e.message ?? 'Không thể lấy vị trí GPS (${e.code}).',
      );
    }
  }

  /// Tính khoảng cách theo công thức Haversine (đơn vị: mét)
  double calculateDistanceMeters(
    DeviceLocationInfo a,
    DeviceLocationInfo b,
  ) {
    const earthRadiusMeters = 6371000.0;
    final dLat = _degToRad(b.latitude - a.latitude);
    final dLon = _degToRad(b.longitude - a.longitude);
    final lat1 = _degToRad(a.latitude);
    final lat2 = _degToRad(b.latitude);

    final h = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2);
    final c = 2 * atan2(sqrt(h), sqrt(1 - h));
    return earthRadiusMeters * c;
  }

  double _degToRad(double deg) => deg * pi / 180.0;

  /// Kiểm tra 2 thiết bị có đang dùng cùng mạng Wi-Fi hay không
  bool isSameWifiNetwork(
    DeviceNetworkInfo studentNet,
    DeviceNetworkInfo managerNet,
  ) {
    if (!studentNet.isWifi || !managerNet.isWifi) {
      return false;
    }

    // Nếu cả 2 đều đọc được subnet LAN (ví dụ 192.168.1.0/24) thì phải trùng khớp
    if (studentNet.subnet.isNotEmpty &&
        managerNet.subnet.isNotEmpty &&
        studentNet.subnet != managerNet.subnet) {
      return false;
    }

    // Nếu cả 2 đều đọc được tên Wi-Fi (SSID) thật (không phải Hotspot placeholder) thì phải trùng khớp
    final studentHasRealSsid =
        studentNet.ssid.isNotEmpty && studentNet.ssid != 'Wi-Fi Hotspot';
    final managerHasRealSsid =
        managerNet.ssid.isNotEmpty && managerNet.ssid != 'Wi-Fi Hotspot';
    if (studentHasRealSsid &&
        managerHasRealSsid &&
        studentNet.ssid.toLowerCase() != managerNet.ssid.toLowerCase()) {
      return false;
    }

    // Ít nhất phải khớp được SSID, BSSID hoặc subnet LAN
    final matchedSsid = studentHasRealSsid &&
        managerHasRealSsid &&
        studentNet.ssid.toLowerCase() == managerNet.ssid.toLowerCase();
    final matchedBssid = studentNet.bssid.isNotEmpty &&
        studentNet.bssid == managerNet.bssid;
    final matchedSubnet = studentNet.subnet.isNotEmpty &&
        studentNet.subnet == managerNet.subnet;

    return matchedSsid || matchedBssid || matchedSubnet;
  }

  ProximityCheckResult validateProximityAndNetwork({
    required DeviceNetworkInfo studentNetwork,
    required DeviceLocationInfo studentLocation,
    required ManagerDeviceContext managerContext,
  }) {
    final distance = calculateDistanceMeters(
      studentLocation,
      managerContext.location,
    );

    if (!studentNetwork.isWifi) {
      return ProximityCheckResult(
        isValid: false,
        sameNetwork: false,
        distanceMeters: distance,
        errorMessage:
            'Thiết bị của bạn chưa kết nối Wi-Fi. Vui lòng kết nối cùng mạng Wi-Fi với Quản lý (${managerContext.network.displayName}).',
      );
    }

    if (!managerContext.network.isWifi) {
      return ProximityCheckResult(
        isValid: false,
        sameNetwork: false,
        distanceMeters: distance,
        errorMessage:
            'Thiết bị Quản lý hiện chưa kết nối Wi-Fi. Quản lý cần kết nối Wi-Fi và cập nhật trạm nhận mã.',
      );
    }

    final sameNet = isSameWifiNetwork(studentNetwork, managerContext.network);
    if (!sameNet) {
      return ProximityCheckResult(
        isValid: false,
        sameNetwork: false,
        distanceMeters: distance,
        errorMessage:
            'Khác mạng Wi-Fi với thiết bị Quản lý!\n'
            '• Máy bạn: ${studentNetwork.displayName}\n'
            '• Quản lý: ${managerContext.network.displayName}',
      );
    }

    if (distance > maxAllowedDistanceMeters) {
      return ProximityCheckResult(
        isValid: false,
        sameNetwork: true,
        distanceMeters: distance,
        errorMessage:
            'Vị trí quá xa thiết bị Quản lý (${distance.toStringAsFixed(1)} m > ${maxAllowedDistanceMeters.toInt()} m). '
            'Vui lòng di chuyển lại gần Quản lý trong phạm vi 100m để nhập mã.',
      );
    }

    return ProximityCheckResult(
      isValid: true,
      sameNetwork: true,
      distanceMeters: distance,
    );
  }
}

class DeviceContextException implements Exception {
  final String message;

  const DeviceContextException(this.message);

  @override
  String toString() => message;
}
