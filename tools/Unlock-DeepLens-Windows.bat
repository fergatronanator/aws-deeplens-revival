@echo off
setlocal EnableExtensions EnableDelayedExpansion
title AWS DeepLens Beginner Unlocker (Windows)

set "SCRIPT_DIR=%~dp0"
set "BIN_DIR=%SCRIPT_DIR%bin"
set "WORKDIR=%SCRIPT_DIR%..\my_deeplens_backup"
set "FLASHROM_EXE=%BIN_DIR%\flashrom.exe"
set "ZADIG_EXE=%BIN_DIR%\zadig-2.9.exe"
set "PY_CMD="

if not exist "%BIN_DIR%" mkdir "%BIN_DIR%"

call :detect_python
call :detect_flashrom

:menu
cls
echo ========================================================================
echo           AWS DeepLens Beginner Secure Boot Unlocker (Windows)
echo ========================================================================
echo.
echo   WARNING: You MUST use a 1.8V adapter with your CH341A programmer!
echo            Unplug wall power from your DeepLens before clipping on.
echo.
if defined PY_CMD (
    echo   [OK] Python   : %PY_CMD%
) else (
    echo   [!!] Python   : NOT FOUND  (choose option 1 to install automatically)
)
if exist "%FLASHROM_EXE%" (
    echo   [OK] flashrom : %FLASHROM_EXE%
) else (
    echo   [!!] flashrom : NOT FOUND  (choose option 1 to download automatically)
)
echo   [..] Backups  : %WORKDIR%
echo.
echo   1. First-Time Setup (Install Python + Download flashrom & Zadig)
echo   2. Open Zadig (Install WinUSB / libusbK driver for CH341A 1A86:5512)
echo   3. Test CH341A Clip Connection (Safe read-only chip probe)
echo   4. Run Stage 1 (Double-Backup + 4-Byte Patch + Flash)
echo   5. Run Stage 2 (Restore Normal Boot, Keep Secure Boot Disabled)
echo   6. Exit
echo.
set /p "CHOICE=Enter a number (1-6): "

if "%CHOICE%"=="1" goto do_setup
if "%CHOICE%"=="2" goto do_zadig
if "%CHOICE%"=="3" goto do_probe
if "%CHOICE%"=="4" goto do_stage1
if "%CHOICE%"=="5" goto do_stage2
if "%CHOICE%"=="6" exit /b 0
goto menu

:detect_python
set "PY_CMD="
where py >nul 2>&1
if %errorlevel%==0 (
    py -3 --version >nul 2>&1
    if !errorlevel!==0 (
        set "PY_CMD=py -3"
        exit /b 0
    )
)
for /f "delims=" %%P in ('where python 2^>nul') do (
    echo "%%P" | findstr /I "WindowsApps" >nul
    if errorlevel 1 (
        "%%P" --version >nul 2>&1
        if !errorlevel!==0 (
            set "PY_CMD=%%P"
            exit /b 0
        )
    )
)
exit /b 0

:detect_flashrom
if exist "%FLASHROM_EXE%" exit /b 0
for /f "delims=" %%F in ('where flashrom.exe 2^>nul') do (
    set "FLASHROM_EXE=%%F"
    exit /b 0
)
exit /b 0

:do_setup
cls
echo ========================================================================
echo   Step 1: Checking and Installing Required Tools
echo ========================================================================
echo.
call :detect_python
if not defined PY_CMD (
    echo Python 3 was not found. Attempting automatic install via winget...
    where winget >nul 2>&1
    if errorlevel 1 (
        echo [!] winget is not available on this PC.
        echo     Please install Python 3 from https://www.python.org/downloads/
        echo     (Check "Add Python to PATH" during install), then re-run this file.
        pause
        goto menu
    )
    winget install --id Python.Python.3.12 -e --source winget --accept-package-agreements --accept-source-agreements
    echo.
    echo Refreshing Python detection...
    call :detect_python
    if not defined PY_CMD (
        echo [i] Python installed! Close and re-open this script so Windows refreshes PATH.
    )
) else (
    echo [OK] Python is already installed: %PY_CMD%
)

echo.
if not exist "%FLASHROM_EXE%" (
    echo Downloading Windows x64 flashrom build into tools\bin\ ...
    powershell -NoProfile -ExecutionPolicy Bypass -Command ^
        "$ErrorActionPreference='Stop';" ^
        "$zip = Join-Path '%BIN_DIR%' 'flashrom_win.zip';" ^
        "$ext = Join-Path '%BIN_DIR%' 'flashrom_extract';" ^
        "$rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/therealdreg/flashrom_build_windows_x64/releases/latest';" ^
        "$asset = $rel.assets | Where-Object { $_.name -match '\.zip$' } | Select-Object -First 1;" ^
        "if (-not $asset) { throw 'Could not find Windows zip asset in flashrom_build_windows_x64 releases.' };" ^
        "Write-Host ('Downloading ' + $asset.name + '...');" ^
        "Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip;" ^
        "if (Test-Path $ext) { Remove-Item $ext -Recurse -Force };" ^
        "Expand-Archive -Path $zip -DestinationPath $ext -Force;" ^
        "$exe = Get-ChildItem $ext -Recurse -Filter 'flashrom.exe' | Select-Object -First 1;" ^
        "if (-not $exe) { throw 'flashrom.exe not found inside archive.' };" ^
        "Copy-Item $exe.FullName '%FLASHROM_EXE%' -Force;" ^
        "Remove-Item $zip -Force; Remove-Item $ext -Recurse -Force;" ^
        "Write-Host '[OK] flashrom.exe ready.'"
    if errorlevel 1 (
        echo [!] Automatic flashrom download failed.
        echo     Download flashrom manually from:
        echo     https://github.com/therealdreg/flashrom_build_windows_x64/releases
        echo     and drop flashrom.exe into: %BIN_DIR%
    )
) else (
    echo [OK] flashrom.exe is already ready.
)

echo.
if not exist "%ZADIG_EXE%" (
    echo Downloading Zadig 2.9 (USB driver tool for CH341A)...
    powershell -NoProfile -ExecutionPolicy Bypass -Command ^
        "$ErrorActionPreference='Stop';" ^
        "Invoke-WebRequest -Uri 'https://github.com/pbatard/libwdi/releases/download/v1.5.1/zadig-2.9.exe' -OutFile '%ZADIG_EXE%';" ^
        "Write-Host '[OK] zadig-2.9.exe ready.'"
    if errorlevel 1 (
        echo [!] Could not download Zadig automatically. Get it at https://zadig.akeo.ie/
    )
) else (
    echo [OK] zadig-2.9.exe is already ready.
)

echo.
echo Setup check finished. Next, run Option 2 (Zadig) if this is your first time
echo using the CH341A on this PC, then run Option 3 to test your clip.
pause
goto menu

:do_zadig
cls
if not exist "%ZADIG_EXE%" (
    echo [!] zadig-2.9.exe not found yet. Run Option 1 first.
    pause
    goto menu
)
echo ========================================================================
echo   Zadig Driver Setup for CH341A (1A86:5512)
echo ========================================================================
echo   1. Plug your CH341A into a direct motherboard USB port.
echo   2. In Zadig, click Options -> List All Devices.
echo   3. Select "USB UART-LPT" or "USB-EPP/I2C... CH341A" (USB ID: 1A86 5512).
echo   4. Pick WinUSB (or libusbK if you get USB stall/timeout errors on AMD PCs).
echo   5. Click "Install Driver" or "Replace Driver", then close Zadig.
echo ========================================================================
start "" "%ZADIG_EXE%"
pause
goto menu

:do_probe
cls
call :detect_flashrom
if not exist "%FLASHROM_EXE%" (
    echo [!] flashrom.exe not found. Run Option 1 first.
    pause
    goto menu
)
echo ========================================================================
echo   Safe Read-Only Probe for Macronix MX25U6473F (8192 kB)
echo ========================================================================
echo   Checklist:
echo     - DeepLens wall power UNPLUGGED
echo     - 1.8V adapter seated in the 25XX half of the CH341A ZIF socket
echo     - SOIC-8 red wire on Pin 1 (by the thick white L silkscreen)
echo.
"%FLASHROM_EXE%" -p ch341a_spi -c "MX25U6435E/F"
echo.
echo   Look for: Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI)
echo   If you see LIBUSB_TRANSFER_STALL: reseat the 1.8V adapter/clip or
echo   try a direct motherboard USB port (or switch WinUSB -> libusbK in Zadig).
echo.
pause
goto menu

:do_stage1
cls
call :detect_python
call :detect_flashrom
if not defined PY_CMD (
    echo [!] Python 3 is required. Run Option 1 first.
    pause
    goto menu
)
if not exist "%FLASHROM_EXE%" (
    echo [!] flashrom.exe is required. Run Option 1 first.
    pause
    goto menu
)
echo ========================================================================
echo   STAGE 1: Double-Backup + 4-Byte OBB Patch + Flash + Verify
echo ========================================================================
echo   Keep the SOIC-8 clip completely still (~3 minutes total).
echo   Your untouched stock backup will be saved to:
echo     %WORKDIR%\stock_backup.bin
echo ========================================================================
echo.
%PY_CMD% "%SCRIPT_DIR%deeplens_unlock.py" --stage 1 --workdir "%WORKDIR%" --flashrom "%FLASHROM_EXE%"
echo.
pause
goto menu

:do_stage2
cls
call :detect_python
call :detect_flashrom
if not defined PY_CMD (
    echo [!] Python 3 is required. Run Option 1 first.
    pause
    goto menu
)
if not exist "%FLASHROM_EXE%" (
    echo [!] flashrom.exe is required. Run Option 1 first.
    pause
    goto menu
)
echo ========================================================================
echo   STAGE 2: Restore Normal Boot (Keep Secure Boot Disabled Forever)
echo ========================================================================
echo   Make sure you ALREADY booted your DeepLens, set Enforce Secure Boot
echo   to ^<Disabled^>, pressed F10, and confirmed Secure Boot Status: Disabled!
echo.
echo   Now unplug DeepLens power, clip back on, and press any key to continue.
echo ========================================================================
pause
%PY_CMD% "%SCRIPT_DIR%deeplens_unlock.py" --stage 2 --workdir "%WORKDIR%" --flashrom "%FLASHROM_EXE%"
echo.
pause
goto menu