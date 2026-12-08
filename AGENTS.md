# AGENTS.md — Hướng dẫn cho AI Agent & Lập trình viên

Tài liệu tham chiếu kiến trúc, quy ước kỹ thuật và quy trình kiểm thử/đóng gói cho dự án **ViệtHVQ Music**.

---

## 1. Tổng quan dự án

- **Tên hiển thị:** ViệtHVQ Music (`package: music_app`, Android `applicationId: com.viethvq.music_app`)
- **Mục tiêu:** Trình phát nhạc đa nền tảng (**Windows x64** & **Android**) hỗ trợ phát trực tiếp (stream qua HTTP Range proxy + cache đĩa LRU 1 GB) và tải offline từ:
  1. **NAS qua SMB2/SMB3** (IP LAN hoặc domain public + cổng NAT tuỳ chỉnh, hỗ trợ mã hoá SMB3; không hỗ trợ SMBv1).
  2. **Google Drive công khai mặc định** (chia sẻ công khai + API Key, tự khởi tạo và nạp danh mục `catalog/catalog.json.gz` v2 + tải lười ảnh bìa `catalog/covers/` khi mở app không cần đăng nhập).
  3. **Google Drive người dùng tự thêm** (nhập trực tiếp Link/Folder ID + API Key tuỳ chọn dùng chung key mặc định của app; lớp OAuth 2.0 PKCE vẫn được giữ trong `gdrive_auth.dart` để tương thích ngược).
- **Môi trường yêu cầu:**
  - Flutter `>= 3.47.0` / Dart SDK `^3.10.0` (đã kiểm chứng trên Flutter `3.50.2` / Dart `3.14.2`)
  - Windows: Visual Studio Build Tools (gồm **C++ ATL** `Microsoft.VisualStudio.Component.VC.ATL`), Windows SDK, Inno Setup 6/7
  - Android: JDK 17, Android SDK (`minSdk = 24`)
- **Thư viện cốt lõi:** `media_kit` + `media_kit_libs_audio`, `audio_service`, `dart_smb2`, `sqlite3` + `sqlite3_flutter_libs`, `flutter_secure_storage`, `http`, `url_launcher`.

---

## 2. Bản đồ kiến trúc & thư mục

| Thư mục / File | Vai trò chính |
| --- | --- |
| `lib/main.dart`, `lib/app.dart` | Khởi tạo toàn bộ service (`AppServices` truyền qua `AppScope`), seed các kho Drive mặc định và quét nền lúc khởi động. |
| `lib/core/` | `utils.dart` (chuẩn hoá tìm kiếm tiếng Việt không dấu, định dạng thời lượng, nhận diện đuôi âm thanh), `app_log.dart` (ghi log vào `<supportDir>/viethvq_music.log`). |
| `lib/data/` | `models.dart` (`SourceConfig`, `Track`, `Album`, `Artist`, `Playlist`, `PlayRepeatMode`), `database.dart` (SQLite WAL), `library_repository.dart`. |
| `lib/sources/` | `music_source.dart` (interface `MusicSource`), `smb_source.dart` (`Smb2Pool` qua `dart_smb2`), `gdrive_auth.dart` (OAuth 2.0 PKCE + `BuiltInPublicDrive` + `coversBaseUrl`), `gdrive_source.dart` (Drive API v3 chế độ OAuth & `publicApiKey`, `extractFolderId`, `testPublicFolder`), `source_manager.dart`. |
| `lib/scanner/` | `tag_reader.dart` (partial-read ID3v1/v2, FLAC, Vorbis/Opus, MP4/M4A, WAV, DSF), `library_scanner.dart` (duyệt thư mục song song + quét 2 pha quick-list `mtime: 0` rồi đọc tag nền 8 luồng Drive / 4 luồng SMB). |
| `lib/player/` | `stream_proxy.dart` (local HTTP Range server + disk cache LRU + tự nối tiếp `_openResumable` + `prefetch` bài kế tiếp), `offline_manager.dart`, `audio_handler.dart` (`AuroraAudioHandler`), `player_controller.dart` (`Playlist` native của `media_kit` + 10-band EQ + ReplayGain qua `setVolume` + tự thử lại mạng + `audio_service` + `AudioFocus`). |
| `lib/services/` | `secure_store.dart`, `artwork_cache.dart` (`ChangeNotifier` + tải lười `ensure()` từ `coversBaseUrl`), `settings_service.dart`, `lyrics_service.dart` (`.lrc` cạnh file + LRCLIB API), `catalog_service.dart` (nạp/đồng bộ `catalog.json.gz` v2 theo ETag), `battery_optimization.dart` (cầu nối Android `com.viethvq.music_app/battery`: tắt tối ưu pin, quyền thông báo, `AudioFocus`, chẩn đoán `ApplicationExitInfo`). |
| `tool/`, `.github/workflows/` | `tool/build_catalog.dart` (quét tăng dần xuất `catalog.json.gz` v2 + trích/dọn `catalog/covers/<sha1>.img`), `update_catalog.yml` (GitHub Actions chạy mỗi 6 giờ + `workflow_dispatch`). |
| `catalog/` | `catalog.json.gz` (danh mục v2 có `ck`, nhúng asset) và `catalog/covers/<sha1>.img` (ảnh bìa khử trùng lặp cho tải lười). |
| `lib/ui/` | `theme.dart` (Material 3 + dynamic color), `shell/app_shell.dart`, `player/` (`now_playing_screen`, `equalizer_sheet`, `lyrics_view`), `screens/` (`home`, `library`, `detail`, `search`, `sources`, `settings`, `smb_source_dialog`, `gdrive_source_dialog` chế độ Link/API Key), `widgets/` (`ArtworkWidget` tự tải lười khi cần). |
| `packaging/`, `windows/`, `android/` | `windows/aurora_music.iss` (Inno Setup gắn `SetupIconFile`), `windows/runner/resources/app_icon.ico`, `android/app/src/main/res/mipmap-*/ic_launcher.png`, `android/app/src/main/res/raw/keep.xml` (giữ icon `audio_service_*`), `MainActivity.kt` (kế thừa `AudioServiceActivity`, xin quyền `POST_NOTIFICATIONS`, `AudioFocus`, `ApplicationExitInfo`), `android/key.properties.example`, cùng các file cục bộ `.gitignore`: `gdrive_oauth.json`, `gdrive_public.json`. |
| `test/` | `catalog_service_test.dart`, `source_manager_test.dart`, `tag_reader_test.dart`, `utils_test.dart`. |

---

## 3. Cấu hình Google Drive & Bảo mật (Secrets)

Hai file JSON cục bộ trong `packaging/` đã được thêm vào `.gitignore` — **tuyệt đối không hardcode vào file `.dart`, không commit lên Git và không in secret ra log/console**:

| File | Mục đích | Cơ chế nạp lúc build (`build_release.ps1`) |
| --- | --- | --- |
| `packaging/gdrive_oauth.json` | OAuth Client loại **Desktop app** từ Google Cloud (`installed.client_id`, `installed.client_secret`) để người dùng đăng nhập Drive cá nhân. | Truyền qua `--dart-define=GDRIVE_CLIENT_ID=...` và `--dart-define=GDRIVE_CLIENT_SECRET=...`. |
| `packaging/gdrive_public.json` | Mảng `sources` chứa các thư mục Google Drive chia sẻ công khai mặc định (`id`, `name`, `folder_id`, `api_key`), kèm tuỳ chọn `catalog_url`. | Encode JSON UTF-8 sang Base64 và truyền qua `--dart-define=GDRIVE_PUBLIC_SOURCES_B64=...` (và `--dart-define=GDRIVE_CATALOG_URL=...` nếu có). |

### Quy ước thêm kho nhạc công khai mặc định
- Thêm phần tử vào mảng `sources` trong `packaging/gdrive_public.json` (bật chia sẻ *"Bất kỳ ai có đường liên kết -> Người xem"* trên Drive và bật *Google Drive API* cho API Key), đồng thời **cập nhật lại GitHub Secret `GDRIVE_PUBLIC_JSON`** để workflow đồng bộ đúng danh sách kho.
- `id` bắt buộc dùng tiền tố `builtin_gdrive_public` (vd: `builtin_gdrive_public`, `builtin_gdrive_public_2`, `builtin_gdrive_public_3`).
- `SourceConfig.isBuiltInPublicDrive` dựa vào tiền tố này để ẩn nút **Chỉnh sửa / Xoá** trong `sources_screen.dart` và điều hướng `_create()` sang `GDriveSource.publicApiKey(...)`. Kho người dùng tự thêm qua giao diện dùng cờ `drivePublicApi: true` và lưu API Key tuỳ chọn tại `SecureStore.driveApiKey(id)` (fallback sang `BuiltInPublicDrive.defaultApiKey` nếu để trống).

---

## 4. Quy ước kỹ thuật & Các lỗi dễ gặp (Pitfalls)

- **Tránh self-deadlock trong `Future.whenComplete`:**
  - Không bao giờ viết `_pending[id] ??= _create(id).whenComplete(() => _pending.remove(id))` vì arrow function trả về chính `Future` vừa xoá khỏi map, làm `whenComplete` tự `await` chính nó vô hạn.
  - Luôn dùng block `{ ... }` trả về `void` và kiểm tra `if (identical(_pending[id], future)) _pending.remove(id);` (áp dụng tại cả `lib/sources/source_manager.dart` và `ArtworkCache.ensure()` trong `lib/services/artwork_cache.dart`).
- **Bảo toàn dữ liệu & nâng cấp catalog mượt:**
  - `LibraryRepository.upsertTrack` dùng `COALESCE(excluded.cover_key, tracks.cover_key)` và `COALESCE(excluded.lyrics, tracks.lyrics)` để không mất cache ảnh bìa/lyrics cục bộ khi đồng bộ catalog; `CatalogService.importGzipBytes` kiểm tra thay đổi `coverKey` để tự cập nhật từ v1 lên v2.
  - Repo GitHub chứa `catalog/` (hoặc `GDRIVE_CATALOG_URL`) phải ở chế độ **Public** để `CatalogService.syncFromUrl` và `ArtworkCache.ensure` không nhận `HTTP 404`.
- **Không đổi định danh lưu trữ để tránh mất dữ liệu người dùng:**
  - Giữ nguyên `applicationId = "com.viethvq.music_app"` trong `android/app/build.gradle.kts`.
  - Giữ nguyên `CompanyName` (`VietHVQ`) và `ProductName` (`VietHVQMusic`) trong `windows/runner/Runner.rc` để `path_provider` tiếp tục trỏ đúng `AppData\Roaming\VietHVQ\VietHVQMusic\library.db`.
- **Xử lý Unicode tiếng Việt trên Windows:**
  - Dùng Unicode escape `L"Vi\u1ec7tHVQ Music"` trong `windows/runner/main.cpp` để MSVC không lỗi codepage.
  - Giữ `DefaultDirName={autopf}\VietHVQ Music` (ASCII không dấu) trong `packaging/windows/aurora_music.iss` để tránh lỗi nạp DLL native từ thư mục cài đặt có dấu.
  - Trong PowerShell 5.1, luôn đọc file JSON tiếng Việt bằng `Get-Content -Raw -Encoding UTF8` và truyền dữ liệu UTF-8 vào `flutter build` qua Base64 nếu đi qua `flutter.bat`.
- **Tương thích Flutter 3.50+ & `media_kit`:**
  - Import `package:media_kit/media_kit.dart hide Track;` để tránh đụng class `Track` của `lib/data/models.dart`.
  - Dùng `PlayRepeatMode` (không dùng `RepeatMode` vì trùng với Flutter animation API).
  - Giữ `kotlin.incremental=false` trong `android/gradle.properties` để tránh lỗi khoá file cache Kotlin trên Windows khi build Gradle.
- **Quét nhiều nguồn khi khởi động:** `LibraryScanner` dùng chung cờ `_progress.isRunning`; khi quét nhiều nguồn mặc định phải gọi `await scanner.scanSource(c)` tuần tự trong một async loop, không bắn nhiều `unawaited(scanner.scanSource(...))` song song.
- **Giữ icon `audio_service` khỏi R8 Resource Shrinker khi build APK Release:**
  - `audio_service` nạp icon điều khiển (`audio_service_*`) bằng `Resources.getIdentifier` nên R8 sẽ xoá nếu không có `android/app/src/main/res/raw/keep.xml` (`tools:keep="@drawable/audio_service_*,@mipmap/ic_launcher"`, đồng bộ trong `setup.ps1`), làm khung điều khiển nhạc không hiện và Android/Samsung đóng app nền sau ~20 phút. Luôn lắng nghe `AudioService.asyncError` và ghi vào `AppLog` (`[AUDIO_SVC]`).
- **Phát nhạc nền bền bỉ trên Android 13–16 (Samsung One UI / MIUI):**
  - Giữ `android:name=".MainActivity"` kế thừa `AudioServiceActivity` (đồng bộ trong `AndroidManifest.xml` & `setup.ps1`), tự xin quyền `POST_NOTIFICATIONS` trên Android 13+, xin/nhả `AudioFocus` (`AUDIOFOCUS_GAIN`, `USAGE_MEDIA`) và hỗ trợ tắt tối ưu pin qua `BatteryOptimization`. Không giữ `WakeLock` vô thời hạn thủ công ở `MainActivity` (để `audio_service` quản lý cùng Foreground Service).
  - Cấu hình `AudioServiceConfig` với `androidNotificationOngoing: true` + `androidStopForegroundOnPause: true` và giữ trạng thái `playing` trong `_syncMediaSession()` suốt khi `_playing || _loadingTrack || _retryTimer != null`.
  - Dùng `Playlist` native của `libmpv` để tự chuyển bài không đứt AudioTrack; không gọi `services.dispose()` khi `Activity` bị thu hồi nền trên Android (`lib/app.dart`).
  - **Kiểm soát RAM nền trên Android (tránh `lmkd` / Samsung bắn `SIGKILL status=9`):** đặt `bufferSize` **8 MB** + `demuxer-max-back-bytes = 4MiB` trên Android (**64 MB** trên Windows); flush `IOSink` mỗi **512 KB** trong `StreamProxy` (`prefetch` và `_handle`); giới hạn `imageCache` **24 MB** (80 ảnh) trong `lib/main.dart` và gọi `imageCache.clear()` khi app xuống nền (`paused` / `hidden`) trong `lib/app.dart`.
- **ReplayGain & tránh lỗi `Audio filter initialization failed` trên Android (`media_kit_libs_audio`):**
  - Không dùng `lavfi=[volume=...dB]` cho ReplayGain vì bản `libavfilter` rút gọn trên Android báo lỗi với file có thẻ `REPLAYGAIN_TRACK_GAIN`. Luôn áp trực tiếp qua `_applyEffectiveVolume()` (`setVolume`), để mặc định `replayGain = false` nhằm đồng nhất âm lượng giữa các kho không đồng bộ thẻ ReplayGain, và tự fallback `af = ''` khi `libmpv` báo lỗi `audio filter`.
- **Độ bền stream Google Drive & bảo mật log:**
  - `StreamProxy` dùng `_openResumable` tự nối lại HTTP `Range` (tối đa 3 lần) khi nguồn đóng kết nối giữa chừng cho cả phát trực tiếp và `prefetch`; `prefetch` trả về `bool` để `PlayerController` thử lại nếu lỗi mạng.
  - Mọi lỗi mạng từ `GDriveSource` phải đi qua `GDriveSource.sanitizeError(...)` để ẩn `key=***` trước khi ghi log hoặc hiển thị.

---

## 5. Lệnh kiểm thử & Build phát hành (Windows PowerShell 5.1)

PowerShell 5.1 dùng dấu `;` kết hợp kiểm tra `$LASTEXITCODE` (không dùng `&&`).

- **Kiểm tra tĩnh & Unit test:**
  ```powershell
  flutter analyze; if ($LASTEXITCODE -eq 0) { flutter test }
  ```
- **Cập nhật danh mục nhạc nhanh (`catalog/catalog.json.gz`):**
  ```powershell
  dart run tool/build_catalog.dart
  ```
  *(Trên GitHub Actions `.github/workflows/update_catalog.yml`, cấu hình secret `GDRIVE_PUBLIC_JSON` bằng nội dung `packaging/gdrive_public.json` để tự quét tăng dần mỗi 6 giờ).*
- **Khởi tạo lại thư mục `windows/` & `android/` (khi đổi cấu hình gốc):**
  ```powershell
  .\setup.ps1
  ```
- **Build phát hành (Windows portable + Setup `.exe` + Android `.apk`):**
  ```powershell
  .\build_release.ps1 -Target all
  ```
  - Hỗ trợ `-Target windows`, `-Target android`, hoặc `-SkipTests`.
  - **Lưu ý:** Đóng tiến trình `music_app.exe` đang chạy trong `dist\windows-portable` trước khi chạy build Windows, nếu không bước xoá/copy DLL sẽ báo `Access is denied`.
- **Thành phẩm đầu ra trong `dist/`:**
  - `dist\VietHVQMusic-Setup-1.0.0.exe` (Windows Installer qua Inno Setup)
  - `dist\windows-portable\music_app.exe` (Windows Portable)
  - `dist\VietHVQMusic-1.0.0.apk` (Android APK)

---

## 6. Quy tắc làm việc khi chỉnh sửa mã nguồn

1. Đọc kỹ luồng liên quan trước khi sửa; giữ nguyên kiến trúc và các comment/docstring hiện có không liên quan tới thay đổi.
2. Sau mọi chỉnh sửa Dart, bắt buộc chạy `flutter analyze` (0 issues) và `flutter test` (all pass).
3. Chỉ chạy `build_release.ps1` sau khi kiểm thử đạt chuẩn.
4. Không tự ý `git pull` / `git push` khi chưa có sự đồng ý rõ ràng từ người dùng.
