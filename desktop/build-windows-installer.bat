@echo off
chcp 65001 >nul
title Modern Technology ERP - Build Setup.exe
cd /d "%~dp0.."
echo ============================================
echo  Modern Technology ERP - Windows Installer Builder
echo  1) flutter build windows --release
echo  2) Inno Setup -> ModernTechERP-Setup.exe
echo ============================================
flutter pub get || goto :err
flutter build windows --release || goto :err
set "ISCC=%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe"
if not exist "%ISCC%" set "ISCC=%ProgramFiles%\Inno Setup 6\ISCC.exe"
if not exist "%ISCC%" (
  echo [ERROR] Inno Setup 6 not found. Install from https://jrsoftware.org/isdl.php
  goto :err
)
"%ISCC%" desktop\windows\setup.iss || goto :err
echo.
echo [OK] Installer: desktop\windows\Output\ModernTechERP-Setup.exe
pause
exit /b 0
:err
echo [FAILED] See messages above.
pause
exit /b 1
