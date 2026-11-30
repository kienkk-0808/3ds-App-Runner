# Tóm tắt dự án & Hướng dẫn chuyển máy phát triển tiếp — `3ds App Runner`

Tài liệu này tổng hợp toàn bộ ngữ cảnh, phát hiện kỹ thuật, kiến trúc mã nguồn, các quyết định thiết kế và cách dựng lại / phát triển tiếp ứng dụng **3DS Native Runner** cho **TrimUI Smart Pro S** trên một máy tính khác.

---

## 1. Mục tiêu dự án

Xây dựng một ứng dụng độc lập đặt trong `SD:/Apps/` của **TrimUI Smart Pro S (StockOS)** để duyệt, cấu hình và chơi các game Nintendo 3DS đã được biên dịch sang native bằng `pocket_native_jm-kit` (như thư mục mẫu `native/000400000011C400/`), tham khảo từ dự án [nvcuong1312/jm/releases](https://github.com/nvcuong1312/jm/releases).

---

## 2. Thông số đích & Phát hiện kỹ thuật đã kiểm chứng

### 2.1. Phần cứng & OS đích: TrimUI Smart Pro S (TG5050)
- **CPU**: Allwinner A523 Octa-core (8× ARM Cortex-A55 @ 2.0 GHz, kiến trúc `aarch64` / ELF `0xB7`).
- **GPU**: ARM Mali-G57 MC1 (~744 MHz), hỗ trợ **OpenGL ES** và **Vulkan**.
  - *Lưu ý khác biệt với TrimUI Smart Pro đời cũ*: Bản cũ dùng GPU PowerVR GE8300 (nên game xuất ra có thể kèm `powervr.ini`). Bản **S** dùng Mali-G57 nên `powervr.ini` không áp dụng cho driver Mali; giữ lại trong thư mục game cũng không gây hại, nhưng `XDG_CACHE_HOME` cần trỏ về thẻ nhớ (`data/cache`) để không làm đầy bộ nhớ trong của StockOS.
- **RAM**: 1 GB LPDDR4 / LPDDR4X.
- **Màn hình**: 4.96 inch IPS, **1280×720** (tỉ lệ 16:9).
- **Cấu trúc StockOS App**: Đặt trong `SD:/Apps/<TênApp>/`, tối thiểu gồm `config.json`, `icon.png`, `launch.sh` (bắt buộc **Unix LF `\n`**, không dùng CRLF `\r\n`).

### 2.2. Tham chiếu từ `nvcuong1312/jm` (bản `1.0.9` và `1.1.0`)
Qua phân tích gói `JM_1.0.9_TrimUI_StockOS_Apps.zip` (có sẵn trong workspace) và `JM_1.1.0_Portmaster.zip` + `pocket_native_jm_patch_fix_pip.zip` (từ GitHub Releases `1.1.0`):

1. **Cấu trúc game 3DS native** (xuất bởi `pocket_native_jm-kit.exe` + Docker + `aes_keys.txt`):
   ```
   native/
   ├── 000400000011C400.sh          # Wrapper script (# JM_3DS_TITLE_ID=...)
   └── 000400000011C400/            # Thư mục Title ID (16 ký tự hex)
       ├── game.3ds                 # ROM 3DS đã giải mã (chứa header NCSD/NCCH/ExeFS/SMDH)
       ├── title.so                 # Mã game đã AOT recompile (ELF AArch64)
       ├── game-info.json           # Metadata đa ngôn ngữ (schema_version, title_id, name, publisher...)
       ├── profile.toml             # Tùy chọn tối ưu riêng cho game (vd: Outlines, Battle shading...)
       ├── powervr.ini              # Workaround tùy chọn cho GE8300
       ├── sysdata/                 # shared_font.bin, CFL_Res.placeholder.dat
       ├── texture-aot/             # Texture AOT (.bin, .rgba)
       └── vertex/                  # Shader/vertex list (vertex.txt...)
   ```

2. **Binary `pocket_native_jm` (lấy từ `pocket_native_jm_patch_fix_pip.zip` trong release `1.1.0`)**:
   - Dung lượng: `10,710,536` bytes (SHA256: `A587D977D595EAE2824512D8F464C529FA04A789725EFF12F7E84ECF415B8FB8`).
   - ELF `aarch64`, chỉ link cứng (`DT_NEEDED`): `libdl.so.2`, `libgcc_s.so.1`, `libpthread.so.0`, `libm.so.6`, `libc.so.6`.
   - Tự `dlopen` khi chạy: `libdrm.so.2`, `libgbm.so.1`, `libEGL.so.1`, `libGLESv2.so.2`, `libSDL2-2.0.so.0`, `libvulkan.so.1`, `libasound.so.2`.
   - Biến môi trường chính:
     - `ZAKURO_DATA`, `ZAKURO_RECOMPILED`, `ZAKURO_SHADER_MANIFEST`, `ZAKURO_VERTEX_LIST`
     - `ZAKURO_FAST=1`, `ZAKURO_KMS=1` (dùng DRM/KMS hoặc bỏ biến này để fallback SDL2)
     - `ZAKURO_AUTO_PROFILE=1`, `ZAKURO_GAME_TITLE`, `ZAKURO_DROP_DRAWS`
     - `POCKET_NATIVE_TITLES` (trỏ đến thư mục cha chứa `<TITLE_ID>/profile.toml`)
     - `POCKET_NATIVE_POWER` (trỏ đến script chỉnh xung nhịp CPU/GPU), `POCKET_NATIVE_CONFIG`
     - `XDG_CACHE_HOME` (nên đặt vào `data/cache` trên thẻ nhớ)
   - Lưu ý: Phiên bản `patch_fix_pip` hỗ trợ `--probe` và `--vulkan-compile-shardinternal`, **không** có cờ `--logging-enabled` như script `3ds-runtime.sh` cũ dò thử. Vì vậy app mới quản lý bật/tắt log qua file cấu hình `runtime/config/runner.cfg`.
   - Khi người dùng đổi setting trong menu nội bộ của `pocket_native_jm` mà cần khởi động lại, binary trả về **exit code `3`** -> `run-3ds.sh` lặp `while true` nếu `[ "$status" -eq 3 ]`.
   - Graphics API mỗi game được lưu ở `<game_dir>/data/settings.toml` tại root key `graphics_api = "gles"` hoặc `"vulkan"`.

3. **LÖVE2D (`love` 11.5) & Điều khiển trên TrimUI StockOS**:
   - `love` (`10,168` bytes) và `liblove-11.5.so` từ `JM_1.0.9_TrimUI_StockOS_Apps` giống hệt byte-for-byte với bản `JM_1.1.0_Portmaster`.
   - `gptokeyb2` trong gói JM đòi hỏi `libinterpose.aarch64.so` (không có sẵn trong `libs.aarch64`). Để tránh lỗi khi chạy trên StockOS thuần, `launch.sh` chỉ chạy `gptokeyb2` nếu tìm thấy `libinterpose.aarch64.so`, đồng thời `launcher/main.lua` xử lý trực tiếp cả 3 nguồn input: `love.gamepadpressed`, `love.joystickpressed`/`joystickhat`/`joystickaxis` (chỉ khi `not joystick:isGamepad()`), và `love.keypressed`.
   - `Font.ttf` (`2,044,548` bytes) đã kiểm tra bảng `cmap` TrueType: hỗ trợ đầy đủ tiếng Việt (`đ`, `Đ`, `ệ`, `ă`, `ơ`, `ư`, `ộ`, `ả`, `ỹ`, `é`).

---

## 3. Cấu trúc mã nguồn đã hoàn thiện trong `3ds App Runner/`

```
3ds App Runner/
├── config.json                  # Khai báo app cho TrimUI StockOS ("3DS Native")
├── icon.png                     # Icon app 256x256
├── launch.sh                    # Entrypoint StockOS: quét game -> vòng lặp Launcher <-> Run Game
├── demo.jpg                     # Ảnh mockup 1280x720 minh họa giao diện khi chạy
├── README.md                    # Hướng dẫn cài đặt & sử dụng cho người dùng cuối
├── DEV_HANDOFF.md               # Tài liệu chuyển giao phát triển (file này)
├── native/                      # Thư mục mặc định để chép các game 3DS native vào
│   └── .metadata/
├── runtime/
│   ├── pocket_native_jm         # Binary ARM64 từ JM 1.1.0 (patch_fix_pip)
│   ├── scan-3ds.sh              # Quét game ở nhiều vị trí trên SD -> /tmp/3ds_runner_list
│   ├── run-3ds.sh               # Chạy game với biến môi trường, log, bridge TitleID, loop exit=3
│   ├── power.sh                 # Chỉnh governor toàn bộ cpufreq/policy* (A523) & devfreq *gpu*/*mali*
│   ├── config/                  # Chứa runner.cfg, launcher.cfg khi chạy thực tế
│   ├── CREDITS.md
│   ├── LICENSE
│   ├── OFL.txt
│   └── THIRD_PARTY_LICENSES.txt
└── launcher/
    ├── conf.lua                 # Cấu hình LÖVE2D 11.5 (1280x720, tắt physics/video)
    ├── main.lua                 # UI 1280x720: Carousel/Grid, Settings modal, Info/Log modal, Delete modal
    ├── ThreeDSManager.lua       # Đọc game-info.json, profile.toml, SMDH header/icon, settings.toml, runner.cfg
    ├── Covers.lua               # Cache LRU cover + fallback SMDH 48x48 RGB565 Morton + default_cover.png
    ├── Preferences.lua          # Lưu/đọc theme, layout (Carousel/Grid), đảo nút A/B X/Y
    ├── Assets/
    │   ├── Font/Font.ttf
    │   └── default_cover.png
    └── libs/
        ├── love
        ├── gptokeyb2
        └── libs.aarch64/        # liblove-11.5.so, libluajit-5.1.so.2, libmodplug.so.1, libssl.so.1.1
```

### Điểm nổi bật đã thiết kế riêng cho TrimUI Smart Pro S
- **Quét game linh hoạt (`runtime/scan-3ds.sh`)**: Tự động quét `Apps/3ds App Runner/native/`, `Apps/3ds App Runner/games/`, `/mnt/SDCARD/native/`, `/mnt/SDCARD/Roms/3DS_NATIVE/`, `/mnt/SDCARD/Roms/3DS/`. Chỉ cần thư mục con chứa `game.3ds` và `title.so` là nhận diện được (không phụ thuộc file `.sh` đi kèm).
- **Tự nối `POCKET_NATIVE_TITLES` (`runtime/run-3ds.sh`)**: Nếu người dùng đổi tên thư mục game (ví dụ từ `000400000011C400` thành `Pokemon Omega Ruby`), script tự đọc `title_id` từ `game-info.json` hoặc `.sh`, tạo symlink tạm `/tmp/3ds_runner_titles/<TITLE_ID>` để `pocket_native_jm` vẫn đọc đúng `profile.toml`.
- **Trình xem Log trực tiếp (`X`)**: Cho phép xem 28 dòng cuối của `data/log.txt` ngay trên máy mà không cần rút thẻ nhớ.
- **Đổi nhanh `OpenGL ES` / `Vulkan` (`SELECT` hoặc `Y`)**: Ghi trực tiếp vào `<game_dir>/data/settings.toml` mà vẫn giữ nguyên các bảng cấu hình khác bên trong file.

---

## 4. Cách dựng lại từ đầu / Chuyển sang máy khác để phát triển tiếp

### 4.1. Chép toàn bộ môi trường sang máy mới
Chỉ cần chép nguyên thư mục `3ds App Runner/` sang máy mới. Toàn bộ binary ARM64, thư viện `.so`, font, script và mã nguồn Lua đều nằm gọn bên trong thư mục này (không phụ thuộc file ngoài, ngoại trừ các thư mục game nặng như `native/000400000011C400/`).

Nếu cần tải lại binary gốc từ đầu trên máy mới:
1. Tải `JM_1.0.9_TrimUI_StockOS_Apps.zip` (hoặc `JM_1.1.0_Portmaster.zip`) từ [nvcuong1312/jm/releases](https://github.com/nvcuong1312/jm/releases) để lấy `love`, `gptokeyb2`, `libs.aarch64/*`, `Font.ttf`.
2. Tải `pocket_native_jm_patch_fix_pip.zip` từ release `1.1.0` để lấy `pocket_native_jm` và các file license.
3. Dùng `pocket_native_jm-kit.exe` + Docker Desktop + `aes_keys.txt` để biên dịch thêm ROM 3DS (`.3ds`/`.cci`) thành thư mục native.

### 4.2. Quy tắc bắt buộc khi chỉnh sửa trên Windows
- **Mọi file `.sh`, `.lua`, `.json`, `.cfg` PHẢI lưu ở mã hóa UTF-8 (no BOM) và xuống dòng Unix `LF` (`\n`)**.
- Có thể chạy nhanh lệnh PowerShell sau để chuẩn hóa toàn bộ trước khi chép vào thẻ nhớ:
  ```powershell
  $app = "<ĐƯỜNG_DẪN>\3ds App Runner"
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  Get-ChildItem -Recurse $app -File -Include *.sh,*.lua,*.json,*.md | ForEach-Object {
    $raw = [System.IO.File]::ReadAllText($_.FullName)
    $lf = $raw -replace "`r`n", "`n" -replace "`r", "`n"
    [System.IO.File]::WriteAllText($_.FullName, $lf, $utf8NoBom)
  }
  ```

### 4.3. Cách test giao diện Lua nhanh trên PC (không cần chép thẻ nhớ mỗi lần sửa UI)
1. Cài **LÖVE 11.5** trên Windows/Linux.
2. Tạo file giả lập `/tmp/3ds_runner_dir` và `/tmp/3ds_runner_list` (trên Linux/WSL hoặc sửa tạm fallback trong `ThreeDSManager.lua` khi chạy trên Windows) trỏ vào thư mục `native/`.
3. Chạy `love "./launcher"` để xem và chỉnh sửa trực tiếp giao diện `main.lua` ở 1280×720.

---

## 5. Trạng thái kiểm tra & Việc cần làm tiếp trên máy thật

### Đã kiểm tra trên máy phát triển (Windows)
- Kiểm tra kiến trúc ELF (`aarch64` / `0xB7`) và danh sách thư viện phụ thuộc của `pocket_native_jm`, `title.so`, `love`, `liblove-11.5.so`, `gptokeyb2`.
- Kiểm tra `Font.ttf` có đủ ký tự tiếng Việt.
- Kiểm tra hợp lệ JSON của `config.json` và chuẩn hóa `LF` (`0` lỗi CR) cho toàn bộ 12 file văn bản.
- Xuất ảnh kiểm thử giao diện `demo.jpg` (1280×720) dùng `Font.ttf` và icon SMDH thật trích xuất từ `000400000011C400/game.3ds`.

### Cần kiểm tra trên phần cứng TrimUI Smart Pro S thực tế
1. **Chạy thử `launch.sh` từ menu Apps của StockOS**: Kiểm tra xem `love` khởi chạy mượt với thư viện SDL2 hệ thống của StockOS hay cần bổ sung `.so` nào vào `launcher/libs/libs.aarch64/`.
2. **Kiểm tra nút bấm (`TRIMUI Player1`)**: Xác nhận D-Pad, Analog, A/B/X/Y, L1/R1, SELECT, START trong `launcher/main.lua` (và thử tính năng đảo nút A/B X/Y trong menu `Y`).
3. **Kiểm tra `ZAKURO_KMS=1` vs `SDL2` và `OpenGL ES` vs `Vulkan` trên Mali-G57 MC1**:
   - Thử chạy *Pokémon Omega Ruby* (`000400000011C400`) với cả chế độ `KMS` và `SDL2` (đổi trong `Y -> Hiển thị`), cũng như so sánh tốc độ/độ ổn định giữa `OpenGL ES` và `Vulkan` (nhấn `SELECT`).
   - Nếu gặp màn hình đen khi dùng `KMS`, kiểm tra `/dev/dri/card0` hoặc xem `data/log.txt` (nhấn `X` trong launcher) để tinh chỉnh biến môi trường trong `runtime/run-3ds.sh`.
4. **Kiểm tra `runtime/power.sh`**: Xác nhận đường dẫn `/sys/class/devfreq/*mali*` hoặc `*gpu*` và `cpufreq/policy*` trên kernel StockOS của TrimUI Smart Pro S có quyền ghi hay cần `sudo -n`.
5. **(Mở rộng gợi ý cho phiên bản sau)**:
   - Thêm giao diện sửa trực tiếp các tùy chọn trong `profile.toml` (ví dụ *Outlines*, *Battle shading*...) hoặc các cờ trong `data/settings.toml` (`skip_bottom`, `frame_skip`, `half_precision`...) ngay từ launcher trước khi vào game.
   - Hỗ trợ tìm kiếm nhanh hoặc lọc theo chữ cái nếu danh sách game 3DS lớn.
