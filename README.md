# ViệtHVQ Music

Ứng dụng nghe nhạc đa nền tảng (**Windows PC x64** & **Android OS**) phát trực tiếp qua HTTP Range proxy cục bộ (kèm cache đĩa giới hạn dung lượng) và tải ngoại tuyến từ **kho Google Drive mặc định**, **Google Drive theo Link/API Key**, và **NAS (SMB2/SMB3)**.

---

## Tính năng chính

- **Kho nhạc Google Drive công khai mặc định:** Nhúng sẵn danh sách kho nhạc khi build; hỗ trợ nhiều kho cùng lúc, tự khởi tạo và mở app lần đầu có sẵn toàn bộ thư viện để nghe ngay không cần đăng nhập.
- **Thêm kho Google Drive trong app (Link/Folder ID + API Key):** Dán trực tiếp Link thư mục chia sẻ hoặc Folder ID; có thể để trống ô API Key để dùng luôn key mặc định của app hoặc nhập key riêng, bấm **Kiểm tra** trước khi lưu.
- **Kết nối NAS SMB2/SMB3 (`dart_smb2` / `libsmb2`):** Hỗ trợ IP/hostname LAN, **domain public** (ví dụ `abc.name.vn`), cổng NAT tuỳ chỉnh, bắt buộc mã hoá SMB3 (`AES-GCM`/`AES-CCM`), tự động kết nối lại; không sử dụng SMBv1.
- **Tải danh mục < 1 giây & ảnh bìa tải lười:** Nhúng sẵn `catalog/catalog.json.gz` v2 (~37 KB cho ~450 bài) kèm đồng bộ ngầm qua `ETag`; ảnh bìa khử trùng lặp SHA-1 trong `catalog/covers/` chỉ tải những album thực sự hiển thị rồi lưu cache đĩa vĩnh viễn. Các kho người dùng tự thêm hỗ trợ duyệt thư mục song song + hiện danh sách bài hát nhanh trước khi đọc tag nền.
- **Phát nhạc chất lượng cao & bền bỉ khi chạy nền (`media_kit` / `libmpv`):** Hỗ trợ `MP3`, `FLAC`, `M4A`, `MP4`, `AAC`, `ALAC`, `OGG`, `OGA`, `Opus`, `WAV`, `AIF`, `AIFF`, `WMA`, `APE`, `WV`, `DSF`, `DFF`, `MKA`, `WebM`; dùng `Playlist` native chuyển bài mượt, proxy HTTP Range cục bộ tự nối tiếp khi rớt mạng giữa chừng, tải trước bài kế tiếp (`prefetch`), tự thử lại khi mất mạng và giữ Foreground Service + `AudioFocus` ổn định trên Android 13–16.
- **Thư viện & Trải nghiệm phát nhạc:** Đọc metadata từng phần (`TagReader` cho ID3v1/v2, FLAC, Vorbis/Opus, MP4/M4A, WAV, DSF); tìm kiếm tiếng Việt không dấu; duyệt theo Album, Nghệ sĩ, Bài hát, Thể loại, Thư mục, Playlist (kéo thả sắp xếp), Yêu thích, Ngoại tuyến; Material 3 + màu nhấn động theo ảnh bìa, Equalizer 10-band + ReplayGain (tuỳ chọn, mặc định tắt để đồng nhất âm lượng giữa các kho) + tốc độ phát, lời bài hát đồng bộ (`.lrc` cạnh file / nhúng / LRCLIB), hẹn giờ tắt nhạc, điều khiển màn hình khoá/thanh thông báo Android (`audio_service`), mục **Cài đặt → Phát nhạc nền** hỗ trợ tắt tối ưu pin & kiểm tra quyền thông báo, biểu tượng nhận diện đồng bộ trên Windows & Android.

---

## 1. Kiến trúc mã nguồn & Cơ chế Stream/Cache

```text
CatalogService (catalog.json.gz v2 + ETag) ──► SQLite (WAL) ◄── LibraryScanner + TagReader
                                                  │
ArtworkCache (tải lười catalog/covers/*.img) ◄────┤
                                                  ▼
StreamProxy (HTTP Range 127.0.0.1 + Disk Cache) / OfflineManager
                                                  │
                                                  ▼
PlayerController (media_kit + 10-band EQ + ReplayGain + audio_service)
```

| Thư mục / File | Vai trò chính |
| --- | --- |
| `lib/main.dart`, `lib/app.dart` | Khởi tạo service (`AppScope`), tự seed kho mặc định, nạp `catalog.json.gz` nhúng sẵn và đồng bộ nền qua `ETag`. |
| `lib/core/` | `utils.dart` (tìm kiếm tiếng Việt không dấu, nhận diện đuôi âm thanh, định dạng), `app_log.dart` (ghi log vào `<supportDir>/viethvq_music.log`). |
| `lib/data/` | `models.dart` (`SourceConfig`, `Track`, `Album`, `Artist`, `Playlist`, `PlayRepeatMode`), `database.dart` (SQLite WAL), `library_repository.dart`. |
| `lib/sources/` | `music_source.dart`, `smb_source.dart` (`Smb2Pool`), `gdrive_auth.dart` (`BuiltInPublicDrive` + lớp OAuth), `gdrive_source.dart` (`publicApiKey`, `extractFolderId`, `testPublicFolder`), `source_manager.dart`. |
| `lib/scanner/` | `tag_reader.dart` (partial-read metadata & ảnh bìa), `library_scanner.dart` (duyệt thư mục song song + hiện nhanh 2 pha + 8 luồng cho Drive). |
| `lib/player/` | `stream_proxy.dart` (proxy HTTP Range, tự nối tiếp khi đứt mạng, `prefetch` bài kế tiếp), `offline_manager.dart`, `audio_handler.dart`, `player_controller.dart` (`Playlist` native, thử lại mạng, EQ/ReplayGain, `AudioFocus`). |
| `lib/services/` | `secure_store.dart`, `artwork_cache.dart` (cache đĩa + tải lười từ `coversBaseUrl`), `settings_service.dart`, `lyrics_service.dart`, `catalog_service.dart`, `battery_optimization.dart` (tắt tối ưu pin, quyền thông báo, `AudioFocus`, chẩn đoán thoát app Android). |
| `lib/ui/` | `theme.dart`, `shell/app_shell.dart`, `player/` (Now Playing, EQ, Lyrics), `screens/` (Home, Library, Detail, Search, Sources, Settings, SMB/GDrive dialogs), `widgets/`. |
| `tool/`, `.github/workflows/`, `catalog/` | `tool/build_catalog.dart` (quét tăng dần xuất `catalog.json.gz` v2 + `catalog/covers/<sha1>.img`), `update_catalog.yml` (GitHub Actions chạy mỗi 6 giờ hoặc chạy tay). |
| `packaging/` | `windows/aurora_music.iss` (Inno Setup + icon app), `android/key.properties.example`, cùng cấu hình cục bộ được `.gitignore` (`gdrive_oauth.json`, `gdrive_public.json`). |
| `test/` | `catalog_service_test.dart`, `source_manager_test.dart`, `tag_reader_test.dart`, `utils_test.dart`. |

### Cơ chế Stream & Dung lượng trên thiết bị

| Thành phần lưu trữ | Cơ chế hoạt động | Giới hạn & Dọn dẹp |
| --- | --- | --- |
| **Tầng phát (`StreamProxy`)** | Phát theo thứ tự ưu tiên: `offline/` -> `streams/<id>.cache` -> stream từng đoạn byte (`Range: bytes=...`) trực tiếp từ Drive/NAS, tự nối lại tối đa 3 lần nếu rớt kết nối giữa bài và tải trước bài kế tiếp ở giây thứ 5. | File tạm `.part` tự xoá ngay nếu chuyển bài giữa chừng; chỉ lưu `.cache` khi nghe trọn vẹn bài (`<= 150 MB`). |
| **Cache nhạc (`streams/`)** | Tránh tốn lại băng thông/quota khi nghe lại bài cũ. | Giới hạn mặc định **1 GB** (chỉnh được trong **Cài đặt**), tự xoá bài **lâu không nghe nhất (LRU)**; có nút **Xoá bộ nhớ đệm**. |
| **Ảnh bìa (`artwork/`)** | Chỉ tải lười những album người dùng mở xem hoặc phát. | Toàn bộ 67 ảnh kho mặc định hiện chỉ **~13 MB** (chỉ tải các ảnh bạn xem). |
| **Danh mục (`library.db`)** | Nạp từ `catalog.json.gz` trong ~60 ms. | Rất nhẹ (**< 1–2 MB**). |

---

## 2. Hướng dẫn thêm album, kho nhạc & thao tác trên GitHub

### 2.1. Thiết lập GitHub 1 lần duy nhất (để ảnh bìa & tự cập nhật hoạt động)

1. **Chuyển repository sang Public:** Vào repo GitHub -> **Settings -> General -> Danger Zone -> Change repository visibility -> Make public**.
   - *(Repo chỉ chứa mã nguồn, `catalog/catalog.json.gz` và ảnh bìa; toàn bộ API key/secret đều nằm trong `.gitignore`, không có trên GitHub).*
   - *(Nếu giữ Private, `raw.githubusercontent.com` trả về `HTTP 404` -> app không tải được ảnh bìa và không tự đồng bộ album mới).*
2. **Thêm Secret `GDRIVE_PUBLIC_JSON`:**
   - Vào **Settings -> Secrets and variables -> Actions -> New repository secret**.
   - **Name:** `GDRIVE_PUBLIC_JSON`
   - **Secret:** Dán toàn bộ nội dung file `packaging/gdrive_public.json` trên máy của bạn -> bấm **Add secret**.
3. **Bật quyền ghi cho GitHub Actions:**
   - Vào **Settings -> Actions -> General -> Workflow permissions** -> chọn **Read and write permissions** -> **Save**.

### 2.2. Thao tác khi upload thêm album / bài hát mới vào kho có sẵn

Khi bạn thêm album hoặc bài hát mới vào thư mục Google Drive của các kho mặc định:

1. **Trên Google Drive:**
   - Upload thư mục album/bài mới vào kho nhạc (ví dụ `Kho nhạc ViệtHVQ 1` hoặc `Kho nhạc ViệtHVQ 2`).
   - *Để hiện ảnh bìa đẹp:* nên nhúng ảnh bìa vào tag file nhạc hoặc đặt kèm file `cover.jpg` / `folder.jpg` (`<= 5 MB`) trong thư mục album.
2. **Trên GitHub (cập nhật `catalog.json.gz` và `catalog/covers/`):**
   - **Tự động:** Không cần làm gì — workflow `.github/workflows/update_catalog.yml` tự chạy **6 giờ/lần**, chỉ đọc tag + trích ảnh bìa cho bài mới, tự dọn ảnh thừa và tự commit vào `catalog/`.
   - **Cập nhật ngay lập tức bằng 1 nút bấm:**
     1. Mở repo trên GitHub -> chọn tab **Actions**.
     2. Ở cột trái chọn **Update Music Catalog**.
     3. Bấm **Run workflow** -> chọn nhánh `main` -> bấm **Run workflow** (chờ ~20–60 giây cho tới khi hiện dấu tích xanh).
   - *(Hoặc chạy từ máy tính cá nhân nếu muốn: `dart run tool/build_catalog.dart`, rồi `git add catalog/` -> `git commit` -> `git push`).*
3. **Phía người dùng:** **Không cần tải hay cài lại app** — chỉ cần mở lại app (tự đồng bộ nền qua `ETag` < 1 giây) hoặc bấm **Quét lại** trong mục **Nguồn NAS / Drive** là album mới và ảnh bìa tự hiện lên.

### 2.3. Thêm kho Google Drive mặc định mới (kho 3, 4...)

| Tình huống cập nhật | Có cần build lại app không? |
| --- | --- |
| Upload thêm album/bài hát vào kho **đã có sẵn** | **Không** — chỉ cần chạy **Update Music Catalog** trên GitHub (hoặc đợi lịch 6 giờ). |
| Thêm **kho Drive mới** (kho 3, 4...), đổi tên kho, đổi `folder_id` hoặc `api_key` | **Có** — làm theo 5 bước dưới đây để nhúng cấu hình kho mới vào app. |

1. **Chia sẻ thư mục Drive mới:** Chuột phải thư mục -> **Chia sẻ -> Bất kỳ ai có đường liên kết -> Người xem**, copy **Folder ID** (đoạn mã sau `/folders/`).
2. **Lấy/dùng API Key:** Trên [Google Cloud Console](https://console.cloud.google.com/), bật **Google Drive API**, tạo/dùng **API Key** (giới hạn *API restrictions -> Google Drive API*). Có thể dùng chung 1 API Key hoặc tạo key riêng cho từng kho.
3. **Cập nhật `packaging/gdrive_public.json`:**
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
   - `id` bắt buộc bắt đầu bằng `builtin_gdrive_public` và không trùng nhau.
   - *(Tuỳ chọn)* Có thể thêm `"catalog_url": "https://raw.githubusercontent.com/<user>/<repo>/main/catalog/catalog.json.gz"` ở cấp gốc JSON nếu tách riêng repo chứa catalog.
4. **Đồng bộ lên GitHub:** Cập nhật lại giá trị Secret **`GDRIVE_PUBLIC_JSON`** trên GitHub bằng nội dung mới của `packaging/gdrive_public.json`, sau đó chạy `dart run tool/build_catalog.dart` (hoặc chạy **Run workflow** trên GitHub) và commit `catalog/`.
5. **Build lại bộ cài:** Chạy `.\build_release.ps1 -Target all` để xuất bản `.exe` và `.apk` mới.

### 2.4. Thêm kho Google Drive trực tiếp trong app (Link/Folder ID + API Key)

Người dùng cuối có thể tự thêm thư mục Drive chia sẻ công khai bất kỳ ngay trong app mà **không cần đăng nhập Google**:

1. Bật chia sẻ thư mục trên Google Drive ở chế độ **"Bất kỳ ai có đường liên kết -> Người xem"**.
2. Trong ViệtHVQ Music -> **Nguồn NAS / Drive -> Thêm Google Drive**:
   - Dán **Link thư mục** (hoặc **Folder ID**).
   - Ở ô **Google API Key**: có thể **để trống để dùng luôn API Key mặc định của app**, hoặc nhập API Key riêng.
   - Bấm **Kiểm tra** -> **Lưu**.

### 2.5. Thêm nguồn NAS (SMB2/SMB3 — LAN & Domain public)

1. **Trên NAS (Synology / QNAP / TrueNAS / Samba / Windows Share):** bật **Minimum SMB = SMB2**, **Maximum SMB = SMB3**, bật **SMB3 Encryption** (nếu truy cập qua Internet) và tạo tài khoản chỉ đọc (Read-only).
2. **Nếu truy cập qua Domain public (ví dụ `abc.name.vn`):** mở Port Forwarding trên Router từ cổng ngoài tuỳ chọn (ví dụ `4450` hoặc `10445`) về IP LAN của NAS cổng `445`, trỏ DDNS về IP WAN.
3. **Trong ViệtHVQ Music -> Nguồn NAS / Drive -> Thêm NAS (SMB2/3):** điền **Domain hoặc IP NAS**, **Cổng**, **Tên thư mục chia sẻ (Share)** (hoặc bấm **Tải Share**), tài khoản/mật khẩu, bật **Bắt buộc mã hoá SMB3** khi đi qua Internet -> **Kiểm tra** -> **Lưu**.

---

## 3. Cài đặt môi trường & Build ứng dụng (Windows & Android)

### Yêu cầu môi trường

| Nền tảng | Thành phần bắt buộc |
| --- | --- |
| **Chung** | **Flutter SDK `>= 3.47.0`** (Dart SDK `^3.10.0`), kết nối Internet trong lần build đầu để `dart_smb2` tải thư viện `libsmb2` nhị phân. |
| **Windows** | **Visual Studio Build Tools** (workload *Desktop development with C++*, bắt buộc có **C++ ATL** `Microsoft.VisualStudio.Component.VC.ATL`), Windows SDK, **Inno Setup 6 hoặc 7**. |
| **Android** | **JDK 17** (`JAVA_HOME`), **Android SDK** (`ANDROID_HOME`, `minSdk = 24`). |

### Các lệnh phát triển & đóng gói (Windows PowerShell 5.1)

> Lưu ý: Windows PowerShell 5.1 dùng dấu `;` và kiểm tra `$LASTEXITCODE` (không dùng `&&`).

1. **Khởi tạo thư mục `windows/` & `android/` lần đầu (hoặc khi đổi cấu hình gốc):**
   ```powershell
   .\setup.ps1
   ```
2. **Chạy thử chế độ phát triển:**
   ```powershell
   flutter run -d windows
   flutter run -d android
   ```
3. **Kiểm tra tĩnh & Unit test:**
   ```powershell
   flutter analyze; if ($LASTEXITCODE -eq 0) { flutter test }
   ```
4. **Cập nhật `catalog/catalog.json.gz` & `catalog/covers/` từ máy tính:**
   ```powershell
   dart run tool/build_catalog.dart
   ```
5. **Build phát hành (tự động nạp `gdrive_oauth.json`, `gdrive_public.json`, nhúng `catalog.json.gz` và chạy test):**
   ```powershell
   .\build_release.ps1 -Target all
   ```
   - Chỉ build Windows: `.\build_release.ps1 -Target windows`
   - Chỉ build Android: `.\build_release.ps1 -Target android`
   - Bỏ qua chạy test khi đã kiểm thử trước: thêm `-SkipTests`
   - Ký APK Release bằng keystore riêng: sao chép `packaging/android/key.properties.example` thành `android/key.properties` và điền thông tin keystore trước khi build.

### Thành phẩm đầu ra trong `dist/`

| File / Thư mục | Nền tảng | Mô tả |
| --- | --- | --- |
| `dist\VietHVQMusic-Setup-1.0.0.exe` | Windows | Bộ cài đặt Windows (Inno Setup, gắn logo ứng dụng). |
| `dist\windows-portable\music_app.exe` | Windows | Bản chạy trực tiếp không cần cài đặt (Portable). |
| `dist\VietHVQMusic-1.0.0.apk` | Android | File cài đặt Android (`com.viethvq.music_app`, `minSdk 24`). |

---

## 4. Khắc phục sự cố thường gặp

| Triệu chứng | Nguyên nhân & Cách xử lý |
| --- | --- |
| Không hiện ảnh bìa / log ghi `[CAT] syncFromUrl HTTP 404` | Repo GitHub chứa `catalog/` đang để **Private**. Vào GitHub repo -> **Settings -> General -> Danger Zone -> Change visibility -> Make public** rồi mở lại app. |
| 1 bài hát báo lỗi `403 downloadQuotaExceeded` | Quá nhiều lượt nghe cùng 1 file nặng trong 24h nên chạm giới hạn băng thông tạm thời của Google Drive cho riêng file đó (các bài khác vẫn phát bình thường; giảm tải bằng AAC/MP3 hoặc chia kho). |
| `Access to the path ... is denied` khi build Windows | Tiến trình `music_app.exe` trong `dist\windows-portable` đang chạy và khoá DLL. Đóng hoàn toàn ứng dụng rồi chạy lại `.\build_release.ps1`. |
| Nhạc nền bị tắt sau ~20 phút hoặc không hiện khung điều khiển trên Android (Samsung One UI / MIUI) | Vào **Cài đặt -> Phát nhạc nền**: đảm bảo đã bật **Thông báo điều khiển nhạc nền** và **Tắt tối ưu pin**. Trên Samsung: **Pin -> Không hạn chế** và thêm app vào **Ứng dụng không bao giờ ngủ**. |
| Âm lượng giữa các kho nhạc to nhỏ không đều | Một số kho có thẻ ReplayGain còn kho khác không có. Tắt **Cài đặt -> ReplayGain** (mặc định đã tắt) để phát đồng nhất ở mức âm lượng gốc 100%. |
| Cần kiểm tra chi tiết lỗi kết nối / quét / đồng bộ | Mở app -> **Nguồn NAS / Drive -> Xem log** (hoặc xem file `AppData\Roaming\VietHVQ\VietHVQMusic\viethvq_music.log` trên Windows). |

---

## 5. Bảo mật cấu hình

Các file nhạy cảm và bản build nhị phân đã được khai báo trong `.gitignore` để tránh lộ khi đẩy lên GitHub Public:
- `packaging/gdrive_oauth*.json` (OAuth Client ID & Client Secret)
- `packaging/gdrive_public*.json` (API Key & Folder ID kho mặc định)
- `android/key.properties`, `*.jks` (Khoá ký APK Android)
- `build/`, `dist/` (File biên dịch & bộ cài nhị phân)
