package com.example.demo_app_diem_danh;

import android.Manifest;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.net.wifi.WifiInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;

import androidx.annotation.NonNull;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.android.RenderMode;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "com.example.demo_app_diem_danh/device_context";
    private WifiManager.MulticastLock multicastLock;

    @NonNull
    @Override
    public RenderMode getRenderMode() {
        return RenderMode.texture;
    }

    @Override
    protected void onDestroy() {
        releaseMulticastLock();
        super.onDestroy();
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler((call, result) -> {
                    switch (call.method) {
                        case "getNetworkInfo":
                            result.success(getNetworkInfo());
                            break;
                        case "getCurrentLocation":
                            getCurrentLocation(result);
                            break;
                        case "setMulticastLock":
                            Boolean enable = call.argument("enable");
                            setMulticastLock(Boolean.TRUE.equals(enable));
                            result.success(true);
                            break;
                        case "saveExcelFile":
                            byte[] bytes = call.argument("bytes");
                            String fileName = call.argument("fileName");
                            saveExcelFile(bytes, fileName, result);
                            break;
                        case "shareFile":
                            String filePath = call.argument("filePath");
                            String mimeType = call.argument("mimeType");
                            String title = call.argument("title");
                            shareFile(filePath, mimeType, title, result);
                            break;
                        default:
                            result.notImplemented();
                            break;
                    }
                });
    }

    private void setMulticastLock(boolean enable) {
        if (enable) {
            try {
                WifiManager wm = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                if (wm != null) {
                    if (multicastLock == null) {
                        multicastLock = wm.createMulticastLock("diem_danh_lan_discovery");
                        multicastLock.setReferenceCounted(false);
                    }
                    if (!multicastLock.isHeld()) {
                        multicastLock.acquire();
                    }
                }
            } catch (Exception ignored) {
            }
        } else {
            releaseMulticastLock();
        }
    }

    private void releaseMulticastLock() {
        try {
            if (multicastLock != null && multicastLock.isHeld()) {
                multicastLock.release();
            }
        } catch (Exception ignored) {
        }
    }

    private Map<String, Object> getNetworkInfo() {
        Map<String, Object> info = new HashMap<>();
        boolean isWifi = false;
        String ssid = "";
        String bssid = "";
        String ipAddress = "";
        String subnet = "";

        ConnectivityManager cm = (ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE);
        if (cm != null) {
            Network active = cm.getActiveNetwork();
            if (active != null) {
                NetworkCapabilities caps = cm.getNetworkCapabilities(active);
                if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                    isWifi = true;
                }
            }
        }

        WifiManager wifiManager = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
        if (wifiManager != null && isWifi) {
            try {
                WifiInfo wifiInfo = wifiManager.getConnectionInfo();
                if (wifiInfo != null) {
                    String rawSsid = wifiInfo.getSSID();
                    if (rawSsid != null && !rawSsid.equals("<unknown ssid>")) {
                        ssid = rawSsid.replace("\"", "").trim();
                    }
                    String rawBssid = wifiInfo.getBSSID();
                    if (rawBssid != null && !rawBssid.equals("02:00:00:00:00:00")) {
                        bssid = rawBssid.trim().toLowerCase();
                    }
                }
            } catch (Exception ignored) {
            }
        }

        try {
            List<NetworkInterface> interfaces = Collections.list(NetworkInterface.getNetworkInterfaces());
            String fallbackIp = "";
            String fallbackSubnet = "";
            boolean foundHotspotOrWifiInterface = false;
            for (NetworkInterface nif : interfaces) {
                if (!nif.isUp() || nif.isLoopback()) continue;
                String ifaceName = nif.getName() != null ? nif.getName().toLowerCase() : "";
                boolean isWifiOrHotspot = ifaceName.startsWith("wlan")
                        || ifaceName.startsWith("ap")
                        || ifaceName.startsWith("swlan")
                        || ifaceName.startsWith("softap")
                        || ifaceName.startsWith("eth");
                for (InterfaceAddress ifAddr : nif.getInterfaceAddresses()) {
                    InetAddress addr = ifAddr.getAddress();
                    if (addr instanceof Inet4Address && !addr.isLoopbackAddress()) {
                        String hostIp = addr.getHostAddress();
                        if (hostIp == null) continue;
                        String computedSubnet = computeSubnet(hostIp, ifAddr.getNetworkPrefixLength());
                        if (isWifiOrHotspot && isPrivateLanIp(hostIp)) {
                            ipAddress = hostIp;
                            subnet = computedSubnet;
                            foundHotspotOrWifiInterface = true;
                            break;
                        } else if (fallbackIp.isEmpty() && isPrivateLanIp(hostIp)) {
                            fallbackIp = hostIp;
                            fallbackSubnet = computedSubnet;
                        }
                    }
                }
                if (!ipAddress.isEmpty()) break;
            }
            if (ipAddress.isEmpty() && !fallbackIp.isEmpty()) {
                ipAddress = fallbackIp;
                subnet = fallbackSubnet;
            }
            // Nếu máy đang phát Wi-Fi Hotspot (ap0/swlan0 có IP LAN 192.168.x.x), vẫn tính là mạng Wi-Fi LAN hợp lệ
            if (!isWifi && foundHotspotOrWifiInterface && !ipAddress.isEmpty()) {
                isWifi = true;
                if (ssid.isEmpty()) {
                    ssid = "Wi-Fi Hotspot";
                }
            }
        } catch (Exception ignored) {
        }

        info.put("isWifi", isWifi);
        info.put("ssid", ssid);
        info.put("bssid", bssid);
        info.put("ipAddress", ipAddress);
        info.put("subnet", subnet);
        return info;
    }

    private boolean isPrivateLanIp(String ip) {
        return ip.startsWith("192.168.")
                || ip.startsWith("10.")
                || ip.matches("^172\\.(1[6-9]|2[0-9]|3[0-1])\\..*");
    }

    private String computeSubnet(String ipv4, short prefixLength) {
        String[] parts = ipv4.split("\\.");
        if (parts.length != 4) return "";
        try {
            int ipInt = (Integer.parseInt(parts[0]) << 24)
                    | (Integer.parseInt(parts[1]) << 16)
                    | (Integer.parseInt(parts[2]) << 8)
                    | Integer.parseInt(parts[3]);
            int prefix = (prefixLength > 0 && prefixLength <= 32) ? prefixLength : 24;
            int mask = prefix == 0 ? 0 : (0xffffffff << (32 - prefix));
            int net = ipInt & mask;
            return ((net >>> 24) & 0xff) + "."
                    + ((net >>> 16) & 0xff) + "."
                    + ((net >>> 8) & 0xff) + "."
                    + (net & 0xff) + "/" + prefix;
        } catch (Exception e) {
            return parts[0] + "." + parts[1] + "." + parts[2] + ".0/24";
        }
    }

    private void getCurrentLocation(@NonNull MethodChannel.Result result) {
        boolean fineGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION)
                == PackageManager.PERMISSION_GRANTED;
        boolean coarseGranted = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION)
                == PackageManager.PERMISSION_GRANTED;

        if (!fineGranted && !coarseGranted) {
            result.error("PERMISSION_DENIED", "Chưa cấp quyền truy cập vị trí (GPS).", null);
            return;
        }

        LocationManager lm = (LocationManager) getSystemService(Context.LOCATION_SERVICE);
        if (lm == null) {
            result.error("LOCATION_UNAVAILABLE", "Thiết bị không hỗ trợ dịch vụ định vị.", null);
            return;
        }

        boolean gpsEnabled = false;
        boolean networkEnabled = false;
        try {
            gpsEnabled = lm.isProviderEnabled(LocationManager.GPS_PROVIDER);
            networkEnabled = lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER);
        } catch (Exception ignored) {
        }

        if (!gpsEnabled && !networkEnabled) {
            result.error("LOCATION_DISABLED", "Vui lòng bật Vị trí (GPS) trên thiết bị.", null);
            return;
        }

        Location bestLastKnown = getBestLastKnownLocation(lm);
        // Nếu vị trí gần nhất vừa mới lấy (< 15 giây) và độ chính xác tốt (<= 35m), dùng luôn cho nhanh
        if (bestLastKnown != null) {
            long ageMs = System.currentTimeMillis() - bestLastKnown.getTime();
            if (ageMs >= 0 && ageMs < 15_000 && bestLastKnown.getAccuracy() <= 35f) {
                result.success(locationToMap(bestLastKnown));
                return;
            }
        }

        String provider = gpsEnabled ? LocationManager.GPS_PROVIDER : LocationManager.NETWORK_PROVIDER;
        AtomicBoolean replied = new AtomicBoolean(false);
        Handler handler = new Handler(Looper.getMainLooper());

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            CancellationSignal cancellationSignal = new CancellationSignal();
            Runnable timeoutTask = () -> {
                if (replied.compareAndSet(false, true)) {
                    cancellationSignal.cancel();
                    Location fallback = getBestLastKnownLocation(lm);
                    if (fallback != null) {
                        result.success(locationToMap(fallback));
                    } else {
                        result.error("LOCATION_TIMEOUT", "Không lấy được tọa độ GPS kịp thời. Hãy di chuyển ra nơi thoáng hơn và thử lại.", null);
                    }
                }
            };
            handler.postDelayed(timeoutTask, 7000);

            try {
                lm.getCurrentLocation(provider, cancellationSignal, getMainExecutor(), location -> {
                    handler.removeCallbacks(timeoutTask);
                    if (replied.compareAndSet(false, true)) {
                        Location chosen = location != null ? location : getBestLastKnownLocation(lm);
                        if (chosen != null) {
                            result.success(locationToMap(chosen));
                        } else {
                            result.error("LOCATION_TIMEOUT", "Không lấy được vị trí GPS hiện tại.", null);
                        }
                    }
                });
            } catch (SecurityException se) {
                handler.removeCallbacks(timeoutTask);
                if (replied.compareAndSet(false, true)) {
                    result.error("PERMISSION_DENIED", "Thiếu quyền truy cập vị trí.", null);
                }
            }
        } else {
            final LocationListener[] listenerHolder = new LocationListener[1];
            Runnable timeoutTask = () -> {
                if (replied.compareAndSet(false, true)) {
                    if (listenerHolder[0] != null) {
                        try {
                            lm.removeUpdates(listenerHolder[0]);
                        } catch (Exception ignored) {
                        }
                    }
                    Location fallback = getBestLastKnownLocation(lm);
                    if (fallback != null) {
                        result.success(locationToMap(fallback));
                    } else {
                        result.error("LOCATION_TIMEOUT", "Không lấy được tọa độ GPS kịp thời.", null);
                    }
                }
            };
            handler.postDelayed(timeoutTask, 7000);

            listenerHolder[0] = new LocationListener() {
                @Override
                public void onLocationChanged(@NonNull Location location) {
                    handler.removeCallbacks(timeoutTask);
                    try {
                        lm.removeUpdates(this);
                    } catch (Exception ignored) {
                    }
                    if (replied.compareAndSet(false, true)) {
                        result.success(locationToMap(location));
                    }
                }

                @Override
                public void onStatusChanged(String provider, int status, Bundle extras) {}
                @Override
                public void onProviderEnabled(@NonNull String provider) {}
                @Override
                public void onProviderDisabled(@NonNull String provider) {}
            };

            try {
                lm.requestSingleUpdate(provider, listenerHolder[0], Looper.getMainLooper());
            } catch (SecurityException se) {
                handler.removeCallbacks(timeoutTask);
                if (replied.compareAndSet(false, true)) {
                    result.error("PERMISSION_DENIED", "Thiếu quyền truy cập vị trí.", null);
                }
            }
        }
    }

    private Location getBestLastKnownLocation(LocationManager lm) {
        Location best = null;
        String[] providers = new String[]{
                LocationManager.GPS_PROVIDER,
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER
        };
        for (String p : providers) {
            try {
                Location loc = lm.getLastKnownLocation(p);
                if (loc == null) continue;
                if (best == null || loc.getTime() > best.getTime()) {
                    best = loc;
                }
            } catch (SecurityException | IllegalArgumentException ignored) {
            }
        }
        return best;
    }

    private Map<String, Object> locationToMap(@NonNull Location loc) {
        Map<String, Object> map = new HashMap<>();
        map.put("latitude", loc.getLatitude());
        map.put("longitude", loc.getLongitude());
        map.put("accuracy", (double) loc.getAccuracy());
        map.put("provider", loc.getProvider() != null ? loc.getProvider() : "unknown");
        map.put("timestamp", loc.getTime());
        return map;
    }

    private void saveExcelFile(byte[] bytes, String fileName, @NonNull MethodChannel.Result result) {
        if (bytes == null || fileName == null || fileName.isEmpty()) {
            result.error("INVALID_ARGS", "Dữ liệu file Excel không hợp lệ.", null);
            return;
        }

        try {
            File baseDir = getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS);
            if (baseDir == null) {
                baseDir = getCacheDir();
            }
            File exportDir = new File(baseDir, "exports");
            if (!exportDir.exists()) {
                exportDir.mkdirs();
            }
            File shareableFile = new File(exportDir, fileName);
            try (FileOutputStream fos = new FileOutputStream(shareableFile)) {
                fos.write(bytes);
            }

            String displayLocation = shareableFile.getAbsolutePath();

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ContentResolver resolver = getContentResolver();
                ContentValues values = new ContentValues();
                values.put(MediaStore.Downloads.DISPLAY_NAME, fileName);
                values.put(MediaStore.Downloads.MIME_TYPE,
                        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
                values.put(MediaStore.Downloads.RELATIVE_PATH,
                        Environment.DIRECTORY_DOWNLOADS + "/BangLuong");

                Uri uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
                if (uri != null) {
                    try (OutputStream os = resolver.openOutputStream(uri)) {
                        if (os != null) {
                            os.write(bytes);
                            displayLocation = "Downloads/BangLuong/" + fileName;
                        }
                    }
                }
            }

            Map<String, Object> response = new HashMap<>();
            response.put("filePath", shareableFile.getAbsolutePath());
            response.put("displayLocation", displayLocation);
            result.success(response);
        } catch (IOException e) {
            result.error("EXPORT_FAILED", "Không thể lưu file Excel: " + e.getMessage(), null);
        }
    }

    private void shareFile(String filePath, String mimeType, String title, @NonNull MethodChannel.Result result) {
        if (filePath == null || filePath.isEmpty()) {
            result.error("INVALID_PATH", "Đường dẫn file không hợp lệ.", null);
            return;
        }
        try {
            File file = new File(filePath);
            if (!file.exists()) {
                result.error("NOT_FOUND", "Không tìm thấy file để chia sẻ.", null);
                return;
            }
            Uri uri = FileProvider.getUriForFile(this, getPackageName() + ".fileprovider", file);
            Intent sendIntent = new Intent(Intent.ACTION_SEND);
            sendIntent.setType(mimeType != null ? mimeType : "*/*");
            sendIntent.putExtra(Intent.EXTRA_STREAM, uri);
            sendIntent.putExtra(Intent.EXTRA_SUBJECT, title != null ? title : file.getName());
            sendIntent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(Intent.createChooser(sendIntent, title != null ? title : "Chia sẻ file Excel"));
            result.success(true);
        } catch (Exception e) {
            result.error("SHARE_FAILED", "Không thể chia sẻ file: " + e.getMessage(), null);
        }
    }
}
