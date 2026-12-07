# ViệtHVQ Music

Ứng dụng nghe nhạc đa nền tảng (**Windows PC x64** & **Android OS**) hỗ trợ stream trực tiếp qua HTTP Range proxy cục bộ (kèm cache đĩa) và tải ngoại tuyến từ **kho Google Drive mặc định**, **Google Drive cá nhân**, và **NAS (SMB2/SMB3)**.

---

## Tính năng chính

- **Kho nhạc Google Drive công khai mặc định:** Nhúng sẵn danh sách kho nhạc khi build; hỗ trợ nhiều kho cùng lúc, tự khởi tạo và tự quét tuần tự khi mở ứng dụng lần đầu để nghe ngay không cần đăng nhập.
- **Google Drive công khai theo Link/API Key:** Cho phép người dùng tự thêm kho Drive chia sẻ bất kỳ chỉ với Link/Folder ID và API Key (hoặc dùng luôn API Key mặc định của app), không cần đăng nhập Google.
- **Kết nối NAS SMB2/SMB3 (`dart_smb2` / `libsmb2`):** Hỗ trợ IP/hostname LAN, **domain public** (ví dụ `abc.name.vn`), cổng NAT tuỳ chỉnh, bắt buộc mã hoá SMB3 (`AES-GCM`/`AES-CCM`), tự động kết nối lại; không sử dụng SMBv1.
- **Phát nhạc chất lượng cao (`media_kit` / `libmpv`):** Hỗ trợ `MP3`, `FLAC`, `M4A`, `MP4`, `AAC`, `ALAC`, `OGG`, `OGA`, `Opus`, `WAV`, `AIF`, `AIFF`, `WMA`, `APE`, `WV`, `DSF`, `DFF`, `MKA`, `WebM`; tua bài mượt qua proxy HTTP Range cục bộ và lưu cache tự động.
- **Thư viện thông minh:** Đọc metadata từng phần (`TagReader` cho ID3v1/v2, FLAC, Vorbis/Opus, MP4/M4A, WAV, DSF — không tải cả file); tìm kiếm tiếng Việt không dấu; duyệt theo Album, Nghệ sĩ, Bài hát, Thể loại, Thư mục, Playlist (kéo thả sắp xếp), Yêu thích, Ngoại tuyến.
- **Tải thư viện < 1 giây & tự động cập nhật:** Nhúng sẵn `catalog/catalog.json.gz` (chỉ ~35 KB cho ~450 bài) kèm đồng bộ ngầm qua `ETag`; người dùng mới mở app là có ngay toàn bộ thư viện mà không phải chờ quét Drive. Các kho người dùng tự thêm hỗ trợ duyệt thư mục song song + hiện bài hát nhanh trước khi đọc tag nền.
- **Trải nghiệm phát nhạc:** Giao diện Material 3 thích ứng Desktop & Mobile, màu nhấn động theo ảnh bìa album, Equalizer 10-band + ReplayGain + tốc độ phát, lời bài hát đồng bộ (`.lrc` cạnh file / nhúng / LRCLIB), hẹn giờ tắt nhạc, điều khiển trên màn hình khoá & thông báo Android (`audio_service`).

---

## 1. Kiến trúc mã nguồn

```text
MusicSource (SmbSource / GDriveSource [OAuth hoặc Public API Key])
   │
   ▼
LibraryScanner + TagReader ──► SQLite (WAL) + ArtworkCache
   │
   ▼
StreamProxy (HTTP Range + Disk Cache) / OfflineManager
   │
   ▼
PlayerController (media_kit + 10-band EQ + ReplayGain + audio_service)
```

| Thư mục / File | Vai trò chính |
| --- | --- |
| `lib/main.dart`, `lib/app.dart` | Khởi tạo toàn bộ service, tự tạo/cập nhật các kho Drive công khai mặc định và quét nền lúc khởi động. |
| `lib/core/` | `utils.dart` (tìm kiếm tiếng Việt không dấu, nhận diện đuôi âm thanh, định dạng), `app_log.dart` (ghi log vào `<supportDir>/viethvq_music.log`). |
| `lib/data/` | `models.dart` (`SourceConfig`, `Track`, `Album`, `Artist`, `Playlist`, `PlayRepeatMode`), `database.dart` (SQLite WAL), `library_repository.dart`. |
| `lib/sources/` | `music_source.dart`, `smb_source.dart` (`Smb2Pool`), `gdrive_auth.dart` (OAuth 2.0 PKCE + `BuiltInPublicDrive`), `gdrive_source.dart`, `source_manager.dart`. |
| `lib/scanner/` | `tag_reader.dart` (partial-read metadata & ảnh bìa), `library_scanner.dart`. |
| `lib/player/` | `stream_proxy.dart`, `offline_manager.dart`, `audio_handler.dart`, `player_controller.dart`. |
| `lib/services/` | `secure_store.dart`, `artwork_cache.dart`, `settings_service.dart`, `lyrics_service.dart`, `catalog_service.dart`. |
| `tool/`, `catalog/` | `tool/build_catalog.dart`, `.github/workflows/update_catalog.yml`, `catalog/catalog.json.gz` (danh mục dựng sẵn + GitHub Actions cập nhật tự động). |
| `lib/ui/` | `theme.dart`, `shell/app_shell.dart`, `player/` (Now Playing, EQ, Lyrics), `screens/` (Home, Library, Detail, Search, Sources, Settings, SMB/GDrive dialogs), `widgets/`. |
| `packaging/` | `windows/aurora_music.iss` (Inno Setup), `android/key.properties.example`, cùng cấu hình cục bộ được `.gitignore` (`gdrive_oauth.json`, `gdrive_public.json`). |
| `test/` | `source_manager_test.dart`, `tag_reader_test.dart`, `utils_test.dart`. |

---

## 2. Hướng dẫn thêm kho nhạc

### 2.1. Thêm kho Google Drive công khai mặc định (nghe ngay không cần đăng nhập)

Phù hợp khi chia sẻ app cho người khác dùng chung các thư mục nhạc bạn quản lý:

1. **Chia sẻ thư mục nhạc trên Google Drive:**
   - Chuột phải thư mục chứa nhạc -> **Chia sẻ** -> **Bất kỳ ai có đường liên kết** với quyền **Người xem**.
   - Lấy **Folder ID** từ URL (phần mã sau `/folders/`).
2. **Tạo API Key trên Google Cloud Console:**
   - Vào **APIs & Services -> Library** -> bật **Google Drive API**.
   - Vào **APIs & Services -> Credentials -> + Create Credentials -> API key**.
   - Nên bấm **Edit API key -> API restrictions -> Restrict key** -> chỉ chọn **Google Drive API** -> **Save**.
3. **Khai báo vào `packaging/gdrive_public.json`:**
   - Thêm các kho vào mảng `sources` (có thể dùng chung 1 `api_key` cho nhiều thư mục hoặc dùng key riêng):

   ```json
   {
     "sources": [
       {
         "id": "builtin_gdrive_public",
         "name": "Kho nhạc ViệtHVQ 1",
         "folder_id": "<FOLDER_ID_KHO_1>",
         "api_key": "<GOOGLE_API_KEY>"
       },
       {
         "id": "builtin_gdrive_public_2",
         "name": "Kho nhạc ViệtHVQ 2",
         "folder_id": "<FOLDER_ID_KHO_2>",
         "api_key": "<GOOGLE_API_KEY>"
       },
       {
         "id": "builtin_gdrive_public_3",
         "name": "Kho nhạc ViệtHVQ 3",
         "folder_id": "<FOLDER_ID_KHO_3>",
         "api_key": "<GOOGLE_API_KEY>"
       }
     ]
   }
   ```

   - **Quy ước `id`:** bắt buộc bắt đầu bằng `builtin_gdrive_public` (ví dụ `builtin_gdrive_public`, `builtin_gdrive_public_2`, `builtin_gdrive_public_3`...) và không trùng nhau.

| Tình huống cập nhật | Có cần build lại app không? |
| --- | --- |
| Upload thêm bài hát / album vào kho **đã có sẵn** trong app | **Không** — GitHub Actions tự cập nhật `catalog/catalog.json.gz` mỗi 6 giờ (hoặc bấm chạy tay trên GitHub), app người dùng tự đồng bộ khi mở app hoặc bấm **Quét lại**. |
| Thêm **kho Drive mới**, đổi tên kho, đổi `folder_id` hoặc `api_key` | **Có** — cập nhật `packaging/gdrive_public.json` (và secret `GDRIVE_PUBLIC_JSON` trên GitHub) rồi chạy lại `.\build_release.ps1`. |

### 2.1.1. Bật tự động cập nhật danh mục trên GitHub Actions (khuyên dùng)

1. Trên GitHub repo -> **Settings -> Secrets and variables -> Actions -> New repository secret**.
2. Tạo secret tên **`GDRIVE_PUBLIC_JSON`** với giá trị là toàn bộ nội dung file `packaging/gdrive_public.json` trên máy của bạn.
3. Workflow `.github/workflows/update_catalog.yml` sẽ tự chạy định kỳ **6 giờ/lần** (hoặc vào tab **Actions -> Update Music Catalog -> Run workflow** để chạy ngay lập tức), chỉ quét metadata các bài mới thêm và tự cập nhật `catalog/catalog.json.gz`.

*(Nếu muốn chạy thủ công tại máy tính: `dart run tool/build_catalog.dart`).*

### 2.2. Thêm kho Google Drive trực tiếp trong ứng dụng (Link/Folder ID + API Key)

Người dùng cuối có thể tự thêm thư mục Google Drive chia sẻ công khai ngay trong ứng dụng mà **không cần đăng nhập Google**:

1. Bật chia sẻ thư mục trên Google Drive ở chế độ **"Bất kỳ ai có đường liên kết -> Người xem"**.
2. Trong ViệtHVQ Music -> **Nguồn NAS / Drive -> Thêm Google Drive**:
   - Dán **Link thư mục** (hoặc **Folder ID**).
   - Ở ô **Google API Key**: có thể **để trống để dùng luôn API Key mặc định của app**, hoặc nhập API Key riêng đã bật Google Drive API.
   - Bấm **Kiểm tra** -> **Lưu**.

### 2.3. Thêm nguồn NAS (SMB2/SMB3 — LAN & Domain public)

1. **Trên NAS (Synology / QNAP / TrueNAS / Samba / Windows Share):**
   - Bật **Minimum SMB protocol = SMB2** và **Maximum SMB protocol = SMB3**.
   - Bật **SMB3 Encryption** (bắt buộc hoặc tự động) nếu truy cập qua Internet.
   - Tạo tài khoản chỉ đọc (Read-only) riêng cho thư mục nhạc.
2. **Nếu truy cập qua Domain public (ví dụ `abc.name.vn`):**
   - Trên Router/Modem, mở Port Forwarding từ cổng ngoài tuỳ chọn (ví dụ `4450` hoặc `10445`) về IP LAN của NAS cổng `445` (nhiều nhà mạng chặn cổng `445`).
   - Trỏ DDNS / tên miền về IP WAN.
3. **Trong ViệtHVQ Music -> Nguồn NAS / Drive -> Thêm NAS (SMB2/3):**
   - Nhập **Domain hoặc IP NAS**, **Cổng** (`445` trong LAN hoặc cổng ngoài đã NAT), **Tên thư mục chia sẻ (Share)** (có thể bấm **Tải Share** để chọn nhanh), tài khoản/mật khẩu và bật **Bắt buộc mã hoá SMB3** khi đi qua Internet.
   - Bấm **Kiểm tra** -> **Lưu**.

---

## 3. Cài đặt môi trường & Build ứng dụng (Windows & Android)

### Yêu cầu môi trường

| Nền tảng | Thành phần bắt buộc |
| --- | --- |
| **Chung** | **Flutter SDK `>= 3.47.0`** (Dart SDK `^3.10.0`), kết nối Internet trong lần build đầu để `dart_smb2` tải thư viện `libsmb2` nhị phân. |
| **Windows** | **Visual Studio Build Tools** (workload *Desktop development with C++*, bắt buộc có thành phần **C++ ATL** `Microsoft.VisualStudio.Component.VC.ATL`), Windows SDK, **Inno Setup 6 hoặc 7** (nếu đóng gói `Setup.exe`). |
| **Android** | **JDK 17** (`JAVA_HOME`), **Android SDK** (`ANDROID_HOME`, `minSdk = 24`). |

### Các lệnh phát triển & đóng gói (Windows PowerShell 5.1)

> Lưu ý: Windows PowerShell 5.1 dùng dấu `;` và kiểm tra `$LASTEXITCODE` (không dùng `&&`).

1. **Khởi tạo thư mục `windows/` & `android/` lần đầu (hoặc khi đổi cấu hình nền tảng):**
   ```powershell
   .\setup.ps1
   ```
   Script sẽ tạo khung nền tảng, cấu hình quyền phát nền + `minSdk = 24` cho Android, tắt `kotlin.incremental` trên Windows, đặt tiêu đề cửa sổ Windows và chạy `flutter pub get`.

2. **Chạy thử chế độ phát triển:**
   ```powershell
   flutter run -d windows
   flutter run -d android
   ```

3. **Kiểm tra tĩnh & Unit test:**
   ```powershell
   flutter analyze; if ($LASTEXITCODE -eq 0) { flutter test }
   ```

4. **Build phát hành (tự động nạp `gdrive_oauth.json`, `gdrive_public.json` và chạy test):**
   ```powershell
   .\build_release.ps1 -Target all
   ```
   - Chỉ build Windows: `.\build_release.ps1 -Target windows`
   - Chỉ build Android: `.\build_release.ps1 -Target android`
   - Bỏ qua chạy test khi đã kiểm thử trước: thêm `-SkipTests`
   - Ký bản Android Release bằng keystore riêng: sao chép `packaging/android/key.properties.example` thành `android/key.properties` và điền thông tin keystore trước khi build.

### Thành phẩm đầu ra trong `dist/`

| File / Thư mục | Nền tảng | Mô tả |
| --- | --- | --- |
| `dist\VietHVQMusic-Setup-1.0.0.exe` | Windows | Bộ cài đặt Windows (đóng gói bằng Inno Setup). |
| `dist\windows-portable\music_app.exe` | Windows | Bản chạy trực tiếp không cần cài đặt (Portable). |
| `dist\VietHVQMusic-1.0.0.apk` | Android | File cài đặt Android (`minSdk 24`). |

---

## 4. Khắc phục sự cố thường gặp

| Triệu chứng | Nguyên nhân & Cách xử lý |
| --- | --- |
| `Lỗi 403: access_denied` khi đăng nhập Google | App trên Google Cloud đang ở *Testing* và Gmail chưa nằm trong *Test users*. Vào **Google Auth Platform -> Audience** bấm **Publish app** hoặc thêm Gmail vào **Test users**. |
| Cảnh báo *"Google chưa xác minh ứng dụng này"* | Bình thường với app cá nhân bật Production chưa kiểm định CASA. Bấm **Nâng cao** -> **Đi tới ... (không an toàn)** rồi **tích chọn ô cấp quyền đọc Google Drive**. |
| `Lỗi Drive (403)` khi tải thư mục | Kiểm tra đã bật **Google Drive API** trong Google Cloud Project chưa, và nhớ tích ô cấp quyền đọc Drive khi đăng nhập. |
| `Access to the path ... is denied` khi build Windows | Tiến trình `music_app.exe` trong `dist\windows-portable` đang chạy và khoá DLL. Đóng hoàn toàn ứng dụng rồi chạy lại `.\build_release.ps1`. |
| Cần kiểm tra chi tiết lỗi SMB / quét thư viện | Mở app -> **Nguồn NAS / Drive -> Xem log** (hoặc mở file `viethvq_music.log` trong `AppData\Roaming\VietHVQ\VietHVQMusic` trên Windows). |

---

## 5. Bảo mật cấu hình

Các file chứa thông tin nhạy cảm đã được khai báo trong `.gitignore` để tránh lộ khi đẩy lên Git:
- `packaging/gdrive_oauth*.json` (OAuth Client ID & Client Secret)
- `packaging/gdrive_public*.json` (API Key & Folder ID kho mặc định)
- `android/key.properties`, `*.jks` (Khoá ký APK Android)
