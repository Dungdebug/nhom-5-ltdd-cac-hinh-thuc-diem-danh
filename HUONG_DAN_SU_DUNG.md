# Hướng Dẫn Cài Đặt & Sử Dụng App Điểm Danh QR & Face

## 1. Giới thiệu chung

**Điểm Danh QR & Face** (`demo_app_diem_danh`) là ứng dụng di động phát triển bằng **Flutter (Android)** phục vụ điểm danh, chấm công, quản lý tài khoản và tính lương hoạt động cục bộ (không cần cài đặt server backend):

Cách 1:
- **Quét mã QR & Barcode** bằng **Google ML Kit** (`google_mlkit_barcode_scanning`).
- **Nhận diện khuôn mặt** cục bộ bằng **Google ML Kit Face Detection** kết hợp mô hình **MobileFaceNet (TensorFlow Lite)** với ngưỡng đối chiếu tương đồng mặc định **72%**.
Cách 2:
- **Xác thực dự phòng bằng Smart OTP 4 số (TOTP)**: Đồng bộ tự động giữa các thiết bị theo chu kỳ **3 phút**, hoạt động ngay cả khi khác mạng Wi-Fi/4G hoặc offline.
- **Tính công, tính lương & Xuất file Excel (`.xlsx`)**: Tự động xuất báo cáo gồm 2 sheet (`Thong_ke_luong` và `Chi_tiet_cham_cong`) và hỗ trợ chia sẻ trực tiếp.

> **Video Demo ứng dụng (YouTube):** Bạn có thể xem trực tiếp video hướng dẫn và demo đầy đủ các chức năng của ứng dụng tại đây: [Xem Video Demo trên YouTube](https://youtu.be/awnRtlvBGBs) (`https://youtu.be/awnRtlvBGBs`)

---

## 2. Yêu cầu môi trường trước khi cài đặt

Để build và chạy dự án, máy tính cần cài đặt sẵn:

1. **Git**: [https://git-scm.com/](https://git-scm.com/)
2. **Flutter SDK** hỗ trợ **Dart SDK `^3.14.2`** (theo khai báo trong `pubspec.yaml`).
3. **Android Studio** kèm:
   - **JDK 17** (cấu hình trong `android/app/build.gradle.kts`).
   - **Android SDK** đã cài **SDK Platform 37** (`compileSdk = 37`).
4. **Thiết bị chạy thử**:
   - **Khuyến nghị**: Điện thoại Android thật (Android 5.0 / API 21 trở lên), bật **Gỡ lỗi USB (USB Debugging)** để trải nghiệm camera quét QR và nhận diện khuôn mặt ổn định nhất.
   - Hoặc **Android Emulator** (API >= 21).

---

## 3. Cách tải mã nguồn từ Git và cài đặt

### Bước 1: Clone dự án từ GitHub

Mở Terminal / PowerShell và chạy lệnh:

```bash
git clone https://github.com/Dungdebug/nhom-5-ltdd-cac-hinh-thuc-diem-danh.git
cd nhom-5-ltdd-cac-hinh-thuc-diem-danh
```

### Bước 2: Kiểm tra môi trường Flutter

```bash
flutter doctor
```

Đảm bảo các mục **Flutter**, **Android toolchain**, và **Connected device** không có lỗi.

### Bước 3: Cài đặt các thư viện phụ thuộc

```bash
flutter pub get
```

---

## 4. Cách chạy ứng dụng

### Cách A: Chạy trực tiếp từ máy tính lên điện thoại / máy ảo

1. Kết nối điện thoại Android với máy tính (hoặc khởi động Android Emulator).
2. Kiểm tra danh sách thiết bị đã nhận diện:
   ```bash
   flutter devices
   ```
3. Chạy ứng dụng:
   - Chế độ Debug (phát triển):
     ```bash
     flutter run
     ```
   - Chế độ Release (mượt hơn khi quét camera và chạy AI nhận diện khuôn mặt):
     ```bash
     flutter run --release
     ```

### Cách B: Build file APK để cài sang nhiều điện thoại test

Để cài đặt lên 2 điện thoại (ví dụ: 1 máy Quản lý và 1 máy Công nhân/Sinh viên):

```bash
flutter build apk --release
```

File cài đặt APK được tạo tại:

```text
build/app/outputs/flutter-apk/app-release.apk
```

Chép file này sang điện thoại Android và mở để cài đặt.

---

## 5. Tài khoản dùng thử mặc định

Ứng dụng có sẵn 4 tài khoản mẫu. Trên màn hình đăng nhập, bạn có thể nhấn trực tiếp vào các thẻ **Tài khoản dùng thử** để điền nhanh:

| Tên đăng nhập | Mật khẩu | Họ và tên | Mã NV / SV | Vai trò | Mức lương mặc định |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `sv001` | `123456` | Nguyễn Văn An | `SV2026001` | Công nhân / Sinh viên | 50.000 đ/giờ |
| `sv002` | `123456` | Trần Thị Bình | `SV2026002` | Công nhân / Sinh viên | 55.000 đ/giờ |
| `ql001` | `123456` | Phạm Quốc Hùng | `QL001` | Quản lý | 80.000 đ/giờ |
| `admin` | `123456` | Lê Minh Tuấn | `AD001` | Admin | 100.000 đ/giờ |

---

## 6. Hướng dẫn sử dụng theo từng vai trò

### A. Chuẩn bị trước khi chấm công (Đăng ký khuôn mặt & Mã định danh)

Trước khi chấm công bằng khuôn mặt lần đầu:

1. Đăng nhập tài khoản (ví dụ: `sv001`) và chuyển sang tab **Hồ sơ**.
2. Chọn 1 trong 2 cách lưu ảnh khuôn mặt gốc:
   - **Chụp ảnh khuôn mặt (ML Kit)**: Đưa khuôn mặt vào khung oval, nhìn thẳng và giữ yên 5 nhịp để ứng dụng tự động chụp và trích xuất đặc trưng khuôn mặt.
   - **Chọn ảnh khuôn mặt từ thư viện**: Chọn ảnh chân dung rõ mặt (chỉ chứa 1 khuôn mặt trong ảnh).
3. Ngay trong tab **Hồ sơ** có sẵn **Mã QR định danh nhân viên / sinh viên** (`EMP:<Mã nhân sự>`, ví dụ: `EMP:SV2026001`) dùng để quét định danh ở Bước 2 của quy trình chấm công.

---

### B. Vai trò Công nhân / Sinh viên (`sv001`, `sv002`)

Thanh điều hướng gồm 3 tab: **Điểm danh**, **Lịch sử**, **Hồ sơ**.

#### 1. Quy trình điểm danh 3 bước (Tab *Điểm danh*)

Nhấn **Bắt đầu Điểm danh ngay** và thực hiện lần lượt:

- **Bước 1 — Quét mã QR điểm danh (mã phiên):**
  - Hướng camera sau vào mã QR do Quản lý tạo (hoặc nhấn biểu tượng thư viện ảnh ở góc phải để **chọn ảnh QR từ thư viện**).
  - Ứng dụng tự kiểm tra mã QR có thuộc hệ thống và còn hiệu lực hay không.
- **Bước 2 — Quét mã QR hoặc Barcode nhân viên:**
  - Quét mã QR định danh (trong tab *Hồ sơ*) hoặc mã vạch (Barcode 1D) chứa mã nhân sự / tên đăng nhập (hỗ trợ cả chọn ảnh từ thư viện).
  - Kiểm tra thông tin nhân viên hiển thị trên màn hình và nhấn **Xác nhận & Sang bước xác thực**.
- **Bước 3 — Chọn cách xác thực:**
  - **Cách 1: Xác thực bằng Khuôn mặt** *(yêu cầu đã đăng ký ảnh trong Hồ sơ)*:
    - Camera trước mở lên, đưa khuôn mặt vào khung oval và giữ thẳng mặt ổn định đủ 5 khung hình.
    - Ứng dụng tự chụp và đối chiếu bằng MobileFaceNet (độ tương đồng >= 72% sẽ thành công).
    - Nếu không quét được mặt hoặc gặp điều kiện ánh sáng kém, nhấn **Không quét được mặt? Chọn Cách 2: Mã 4 số** trên màn hình camera hoặc trên màn hình thông báo thất bại.
  - **Cách 2: Nhập mã 4 số từ Quản lý (Smart OTP)**:
    - Gặp Quản lý mở tab **Mã 4 số** để xem mã 4 số hiện tại của riêng tài khoản mình.
    - Nhập đủ 4 chữ số và nhấn **Xác nhận mã 4 số & Hoàn tất điểm danh**.

#### 2. Ghi nhận Vào ca & Ra ca

- **Lần quét thứ 1** trong cùng 1 phiên QR: Ứng dụng ghi nhận **Vào ca (Check-in)**.
- **Lần quét thứ 2** trong cùng 1 phiên QR: Ứng dụng ghi nhận **Ra ca (Check-out)** và tự động tính tổng số giờ làm việc.
- Nếu đã hoàn tất cả Vào ca và Ra ca cho phiên đó, ứng dụng sẽ thông báo đã hoàn thành phiên.

#### 3. Xem lịch sử cá nhân (Tab *Lịch sử*)

- Hiển thị toàn bộ các lượt chấm công của cá nhân: tên phiên, thời gian vào – ra, tổng số giờ làm, ảnh check-in và phương thức xác thực (Khuôn mặt hoặc Mã 4 số).

---

### C. Vai trò Quản lý (`ql001`)

Thanh điều hướng gồm 5 tab: **Điểm danh**, **Tạo QR**, **Mã 4 số**, **Lương/Excel**, **Hồ sơ**.

1. **Tạo mã QR điểm danh (Tab *Tạo QR*):**
   - Nhập tên buổi / ca làm việc (ví dụ: *Ca sáng 18/12*).
   - Chọn thời hạn hiệu lực: `15 phút`, `60 phút`, hoặc `24 giờ`.
   - Nhấn **Tạo mã QR mới** rồi đưa màn hình cho nhân viên quét (hoặc chụp màn hình nếu test trên 1 thiết bị).
2. **Điểm danh (Tab *Điểm danh*):**
   - Quản lý có thể trực tiếp dùng thiết bị của mình để quét và chấm công hộ cho từng nhân viên theo quy trình 3 bước.
3. **Cấp mã 4 số dự phòng (Tab *Mã 4 số*):**
   - Hiển thị danh sách Smart OTP 4 số riêng biệt của từng tài khoản (tự động xoay mã sau mỗi 3 phút kèm đồng hồ đếm ngược).
   - Có ô tìm kiếm nhanh theo tên, mã nhân sự hoặc tên đăng nhập.
4. **Thống kê lương, chỉnh sửa công & Xuất Excel (Tab *Lương/Excel*):**
   - Lọc bảng công theo **Ngày**, **Tháng**, hoặc **Năm**.
   - Xem tổng hợp số ngày công hợp lệ, giờ chuẩn, giờ tăng ca (OT), số ca thiếu giờ ra và tổng tiền lương.
   - **Chỉnh sửa giờ Vào/Ra**:
     - Nếu kỳ công **đang mở**: Quản lý được sửa trực tiếp giờ vào/ra và ghi chú.
     - Nếu kỳ công **đã bị Admin khóa**: Thao tác sửa sẽ tự động tạo **Đơn chỉnh sửa** gửi lên Admin phê duyệt.
   - **Xuất Excel**: Tạo file `.xlsx` gồm 2 sheet (`Thong_ke_luong` và `Chi_tiet_cham_cong`), sau đó có thể nhấn **Chia sẻ file** để gửi qua Zalo, Gmail, Google Drive,...

---

### D. Vai trò Admin (`admin`)

Thanh điều hướng gồm 5 tab: **Quản trị**, **Lương/Excel**, **Mã 4 số**, **Lịch sử**, **Hồ sơ**.

1. **Quản trị hệ thống (Tab *Quản trị*)** gồm 2 mục con:
   - **Tài khoản**:
     - Nhấn **Thêm tài khoản** để tạo mới nhân viên, Quản lý hoặc Admin (nhập tên đăng nhập, mật khẩu, họ tên, mã NV/SV, vai trò và mức lương VNĐ/giờ).
     - **Sửa** thông tin cá nhân và mức lương theo giờ của từng tài khoản.
     - **Khóa / Mở khóa** tài khoản (nhập lý do khóa; tài khoản bị khóa sẽ không thể đăng nhập hoặc chấm công).
     - **Xóa** tài khoản (nếu tài khoản đã có lịch sử chấm công, hệ thống tự động xóa mềm để bảo toàn số liệu bảng lương cũ).
   - **Duyệt đơn & Kỳ công**:
     - **Quy tắc tính công & lương**: Nhấn **Cấu hình** để thay đổi số giờ chuẩn = 1 công (mặc định `8 giờ/ngày`) và hệ số lương tăng ca OT (mặc định `1.5x`).
     - **Khóa / Mở khóa kỳ công theo tháng**: Chọn tháng và nhấn **Khóa kỳ công** để chốt bảng công (khi khóa, Quản lý không được sửa trực tiếp mà phải gửi đơn).
     - **Duyệt đơn chỉnh sửa từ Quản lý**: Xem danh sách đơn và chọn **Duyệt** (tự động cập nhật giờ vào/ra trong lịch sử) hoặc **Từ chối**.
2. **Lương/Excel, Mã 4 số, Lịch sử (Tất cả)**:
   - Admin có quyền xem toàn bộ lịch sử chấm công của mọi tài khoản, xuất báo cáo Excel và chỉnh sửa trực tiếp giờ công kể cả khi kỳ công đã khóa.

---

## 7. Mẹo test nhanh & Xử lý lỗi thường gặp

### Test đầy đủ quy trình chỉ với 1 điện thoại
1. Đăng nhập `ql001` -> vào tab **Tạo QR** -> chụp ảnh màn hình mã QR phiên.
2. Đăng xuất -> đăng nhập `sv001` -> vào tab **Hồ sơ** đăng ký khuôn mặt -> chụp ảnh màn hình **Mã QR định danh cá nhân**.
3. Vào tab **Điểm danh** -> nhấn **Bắt đầu Điểm danh ngay** -> dùng nút **chọn ảnh từ thư viện** ở Bước 1 (chọn ảnh QR phiên) và Bước 2 (chọn ảnh QR định danh), sau đó quét khuôn mặt thật ở Bước 3.

### Xử lý sự cố thường gặp
- **Mã 4 số (Smart OTP) giữa 2 máy không khớp:** Đảm bảo cả 2 điện thoại đều bật chế độ **Tự động cập nhật ngày & giờ theo mạng** để đồng hồ khớp nhau theo chuẩn UTC.
- **Lỗi build Gradle (`compileSdk 37` hoặc phiên bản Java):**
  - Mở **Android Studio -> SDK Manager** và cài đặt **Android SDK Platform 37**.
  - Đảm bảo Flutter sử dụng **JDK 17** (`flutter config --jdk-dir="<đường-dẫn-JDK-17>"`).
- **Camera không mở được / báo thiếu quyền:** Chấp nhận quyền **Camera** khi app hỏi, hoặc nhấn nút **Mở cài đặt quyền** trên màn hình để cấp quyền thủ công.
- **Khuôn mặt báo không khớp (`< 72%`):** Tránh chụp ngược sáng, bỏ khẩu trang/kính râm và cập nhật lại ảnh khuôn mặt rõ nét trong tab **Hồ sơ**.
