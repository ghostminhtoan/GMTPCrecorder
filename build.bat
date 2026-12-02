@echo off
chcp 65001 > nul
setlocal enabledelayedexpansion

title GMTPC recorder - Build APK ^& Standalone EXE

echo ==========================================================
echo    GMTPC RECORDER - FLUTTER MULTI-PLATFORM BUILD SYSTEM
echo    Target: Windows Standalone EXE + Android APK -^> publish\
echo ==========================================================
echo.

set "ROOT=%~dp0"
set "PUBLISH_DIR=%ROOT%publish"
set "WIN_RELEASE=%ROOT%build\windows\x64\runner\Release"
set "APK_OUT=%ROOT%build\app\outputs\flutter-apk\app-release.apk"
set "SFX_DIR=%ROOT%tools\sfx_launcher"

if not exist "%PUBLISH_DIR%" mkdir "%PUBLISH_DIR%"

echo [1/4] Kiem tra ma nguon (flutter analyze ^& test)...
call flutter analyze
if errorlevel 1 (
    echo [LOI] flutter analyze that bai!
    exit /b 1
)
call flutter test
if errorlevel 1 (
    echo [LOI] flutter test that bai!
    exit /b 1
)

echo.
echo [2/4] Dang build Android Release APK...
call flutter build apk --release
if errorlevel 1 (
    echo [LOI] Build Android APK that bai!
    exit /b 1
)
if exist "%APK_OUT%" (
    copy /y "%APK_OUT%" "%PUBLISH_DIR%\GMTPC.recorder.apk" > nul
    echo [OK] Da xuat APK: %PUBLISH_DIR%\GMTPC.recorder.apk
) else (
    echo [LOI] Khong tim thay file APK sau khi build!
    exit /b 1
)

echo.
echo [3/4] Dang build Windows Release...
call flutter build windows --release
if errorlevel 1 (
    echo [LOI] Build Windows that bai!
    exit /b 1
)

echo.
echo [4/4] Dang dong goi Windows Standalone Single-File EXE...
if exist "%SFX_DIR%\payload.zip" del /f /q "%SFX_DIR%\payload.zip"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path '%WIN_RELEASE%\*' -DestinationPath '%SFX_DIR%\payload.zip' -CompressionLevel Optimal -Force"
if errorlevel 1 (
    echo [LOI] Nen payload.zip that bai!
    exit /b 1
)

dotnet publish "%SFX_DIR%\SfxLauncher.csproj" -c Release -o "%SFX_DIR%\out" --nologo -v q
if errorlevel 1 (
    echo [LOI] Dong goi Standalone EXE that bai!
    exit /b 1
)

if exist "%SFX_DIR%\out\GMTPC.recorder.exe" (
    copy /y "%SFX_DIR%\out\GMTPC.recorder.exe" "%PUBLISH_DIR%\GMTPC.recorder.exe" > nul
    echo [OK] Da xuat Standalone EXE: %PUBLISH_DIR%\GMTPC.recorder.exe
) else (
    echo [LOI] Khong tim thay GMTPC.recorder.exe!
    exit /b 1
)

if exist "%SFX_DIR%\payload.zip" del /f /q "%SFX_DIR%\payload.zip"
if exist "%SFX_DIR%\out" rmdir /s /q "%SFX_DIR%\out"

echo.
echo ==========================================================
echo    HOAN TAT! TOAN BO FILE DA NAM TRONG THU MUC PUBLISH:
echo    - %PUBLISH_DIR%\GMTPC.recorder.exe (Standalone)
echo    - %PUBLISH_DIR%\GMTPC.recorder.apk (Android)
echo ==========================================================
