# 3DS Native Runner cho TrimUI Smart Pro S

Ứng dụng dành riêng cho **TrimUI Smart Pro S (StockOS)** để duyệt và chơi các game Nintendo 3DS đã được biên dịch sang native bằng `pocket_native_jm-kit` (tham khảo từ dự án [nvcuong1312/jm](https://github.com/nvcuong1312/jm/releases)).

## 1. Cài đặt lên thẻ nhớ

1. Chép toàn bộ thư mục `3ds App Runner` vào thẻ nhớ theo đường dẫn:
   `SD:/Apps/3ds App Runner/`
2. Chép các thư mục game 3DS đã biên dịch từ `pocket_native_jm-kit` (chứa `game.3ds`, `title.so`, `game-info.json`, `profile.toml`, `sysdata/`, `texture-aot/`, `vertex/`) vào **một trong các vị trí** sau trên thẻ nhớ:
   - `SD:/Apps/3ds App Runner/native/` (khuyên dùng)
   - `SD:/native/`
   - `SD:/Roms/3DS_NATIVE/`
   - `SD:/Roms/3DS/`
3. Gắn thẻ nhớ vào TrimUI Smart Pro S, vào mục **Apps** và mở **3DS Native**.

> **Lưu ý:** Có thể đặt ảnh bìa tùy chỉnh tên `cover.png` / `cover.jpg` trực tiếp bên trong thư mục game (ví dụ `000400000011C400/cover.png`). Nếu không có, app sẽ tự động trích xuất icon từ header SMDH trong `game.3ds`.

## 2. Điều khiển trong Launcher

- **D-Pad / Analog Trái**: Di chuyển chọn game
- **L1 / R1**: Nhảy nhanh 5 game (Carousel) hoặc chuyển trang (Grid)
- **A**: Khởi chạy game
- **X**: Xem thông tin game và 28 dòng cuối của `data/log.txt`
- **Y**: Mở menu Cài đặt (đổi Graphics API `OpenGL ES` / `Vulkan`, chế độ hiển thị `KMS` / `SDL2`, chế độ hiệu năng CPU/GPU Mali-G57, Fast Vertex Math, Ghi log, kiểu danh sách Carousel/Grid, giao diện màu, đảo nút A/B X/Y, quét lại, xóa game)
- **SELECT**: Đổi nhanh Graphics API (`OpenGL ES` <-> `Vulkan`) cho game đang chọn
- **START**: Quét lại danh sách game
- **B**: Thoát về menu chính StockOS

## 3. Tối ưu cho TrimUI Smart Pro S

- Giao diện thiết kế chuẩn **1280×720 (16:9)** của màn hình TrimUI Smart Pro S.
- Hỗ trợ cả **OpenGL ES** và **Vulkan** cho GPU **Mali-G57 MC1**.
- Hỗ trợ chỉnh governor toàn bộ cụm nhân **Allwinner A523** (`policy*`) và GPU devfreq trong `runtime/power.sh`.
- Sử dụng binary `pocket_native_jm` bản vá `fix_pip` từ `JM 1.1.0`.
