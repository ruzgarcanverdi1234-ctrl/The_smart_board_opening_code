@echo off
REM EmkoTech tahta USB hazirlayici - yonetici olarak calistirin
REM (script kendini yukseltmeyi dener)

net session >nul 2>&1
if %errorlevel% neq 0 (
  echo Yonetici yetkisi gerekiyor, izin penceresi aciliyor...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0usb-hazirla-windows.ps1" %*
echo.
pause
