# Workflow chuẩn dự án - GMTPC recorder (Flutter Multi-Platform: Windows & Android)

Quy chuẩn kỹ thuật, kiến trúc và luồng phát triển cho ứng dụng **GMTPC recorder** đa nền tảng (**Windows Desktop** & **Android**) sử dụng **Flutter** (`Dart`) kết hợp **Native Platform Bridges** (`Win32 FFI` + `FFmpeg` cho Windows, `Kotlin MediaProjection` + `MediaCodec` cho Android).

---

## 1. NGUYÊN TẮC CỐT LÕI (CORE PRINCIPLES)
- **Ngôn ngữ phản hồi**: Luôn luôn trả lời bằng Tiếng Việt.
- **Tuân thủ First-Principles & Teamwork Preview Protocol**:
  - Không bloatware, không abstraction suy đoán (YAGNI & KISS).
  - Tối ưu hiệu năng CPU/GPU, bộ nhớ RAM và độ trễ âm thanh.
  - Code sạch sẽ, tuân thủ `flutter analyze` **0 error, 0 warning, 0 info**.
- **Giao diện đa nền tảng (Flutter UI)**:
  - Chia sẻ 100% tầng UI (`lib/views/`), ViewModel (`lib/viewmodels/`), DSP (`lib/services/vocal_dsp_processor.dart`, `soundboard_synthesizer.dart`) trên cả Windows và Android.
  - Phong cách thiết kế: **Cyberpunk / Modern Dark GMTPC** (nền `#070B14`, card `#0D1322`, viền `#1E2E4A`, Cyan Neon `#00F0FF`, Amber `#FFB800`, Emerald `#00E676`, Crimson `#FF1744`, font monospace kỹ thuật số, VU meter thời gian thực).
  - Responsive: 2 cột trên Windows/Desktop, tự động co 1 cột cuộn trên điện thoại Android.
  - Hỗ trợ song ngữ: Tiếng Việt (`VI`) và Tiếng Anh (`EN`) chuyển đổi tức thì.
- **Tiêu chuẩn Build & Release (BẮT BUỘC)**:
  - Chạy `flutter analyze` và `flutter test` sạch sẽ (**0 error, 0 warning**).
  - Luôn luôn build cả **Android APK** và **Windows Standalone EXE** vào thư mục `publish\` bằng script `build.bat`:
    - `publish\GMTPC.recorder.exe` (Standalone Single-File Self-Contained) — **Bắt buộc** dùng `--clean-first` khi build SFX (`cmake --build tools\sfx_launcher\build --config Release --clean-first`) để ép CMake nhúng lại `payload.zip` mới nhất vào resource `.rc`.
    - `publish\GMTPC.recorder.apk` (Android Release APK)
  - **Bắt buộc kiểm tra Date Modified (`LastWriteTime`)**: Sau khi build xong `publish\GMTPC.recorder.exe` và `publish\GMTPC.recorder.apk`, luôn chạy lệnh kiểm tra `LastWriteTime` của cả 2 file để xác nhận file đã được cập nhật mới nhất, sát nhất với thời điểm hoàn thành code.
  - **Upload Beta Flutter (BẮT BUỘC)**: Sau mỗi lần build thành công `publish\GMTPC.recorder.exe` và `publish\GMTPC.recorder.apk`, **luôn luôn tự động chạy** `upload beta.bat` (ở root hoặc `GMTPC recorder Flutter\upload beta.bat`) để upload cả 2 file lên GitHub Release tag `beta-flutter` ("beta flutter") mà không cần chờ người dùng nhắc.
  - Tự động commit local sau khi hoàn thiện và đưa mã hash commit cho người dùng.
  - Tuyệt đối KHÔNG commit hoặc push lên GitHub nếu người dùng chưa yêu cầu rõ ràng.
- **Định dạng báo cáo trạng thái bắt buộc cuối câu trả lời**:
  ```text
  commit local: <mã hash>
  commit github: "không"
  path publish: <đường dẫn thư mục publish>
  ```

---

## 2. BẢN ĐỒ TÍNH NĂNG & KIẾN TRÚC ĐA NỀN TẢNG

### A. Tầng dùng chung 100% (Dart / Flutter)
- **Models**: `lib/models/enums.dart`, `lib/models/recording_config.dart` (MP4/MKV, H.264/HEVC, AAC/MP3, CRF/CQP/CBR/VBR, OBS Base/Output Resolution, 4 Quality Profiles).
- **Vocal Studio & Soundboard DSP**:
  - `lib/services/soundboard_synthesizer.dart`: Tổng hợp 6 hiệu ứng âm thanh thuần toán học 48kHz Stereo WAV.
  - `lib/services/vocal_dsp_processor.dart`: Chuỗi DSP (High-Pass 80Hz, Anti-Feedback Notch, Noise Gate, 15-Band ISO EQ, Compressor, Echo, Schroeder Reverb, Soft Limiter) + xung đo độ trễ 1kHz.
- **Auto Update**: `lib/services/auto_update_service.dart` kiểm tra & tải bản mới từ GitHub Release.

### B. Tầng Native theo nền tảng
- **Windows (`lib/services/windows_native_bridge.dart` + `FFmpegPipelineService`)**:
  - Quay màn hình: `ddagrab` (DXGI Desktop Duplication) tự động fallback sang `gdigrab`, webcam `dshow` PiP, hardware encoder `NVENC`/`QSV`/`AMF`/`MF`/`libx264`, muxing 3-track audio matrix.
  - Win32 FFI (`user32.dll`, `kernel32.dll`, `winmm.dll`): `EnumWindows`, `SetWindowDisplayAffinity` (Stealth Mode), `GetAsyncKeyState` (Global Hotkeys), `PlaySoundW` (Soundboard), `Beep`.
- **Android (`android/app/src/main/kotlin/com/gmtpc/gmtpc_recorder/`)**:
  - `MainActivity.kt` & `ScreenRecordService.kt`: Foreground Service (`mediaProjection|microphone`), `MediaProjection` + `VirtualDisplay` + `MediaRecorder` (`H.264`/`HEVC` + `AAC`), `AudioTrack` phát Soundboard WAV.

---

## 3. CẤU TRÚC THƯ MỤC DỰ ÁN

```text
GMTPC recorder Flutter/
├── lib/
│   ├── core/               # Theme Cyberpunk & Localization VI/EN
│   ├── models/             # Enums, RecordingConfig, QualityProfile
│   ├── services/           # RecordingEngine, FFmpegPipeline, DSP, Bridges, AutoUpdate
│   ├── viewmodels/         # MainViewModel
│   └── views/              # MainScreen, VocalStudioDialog, MiniBar, RegionSelector, AutoUpdate
├── android/                # Kotlin Foreground Service & AndroidManifest
├── windows/                # Flutter Windows Runner
├── tools/sfx_launcher/     # Trình đóng gói Windows Standalone Single-File EXE
├── publish/                # Thư mục ĐÍCH chứa GMTPC.recorder.exe & GMTPC.recorder.apk
├── build.bat               # Script tự động build APK + Standalone EXE vào publish\
└── workflow.md             # Tài liệu quy chuẩn dự án
```
