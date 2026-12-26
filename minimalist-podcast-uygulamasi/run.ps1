#Requires -Version 5.1
<#
.SYNOPSIS
  Minimalist Podcast - tek tikla baslatici.
.PARAMETER Device
  Hedef cihaz kimligi (windows, chrome, edge veya "flutter devices" ciktisindaki id).
  Bos birakilirsa sirayla denenir: chrome > edge > windows.
.PARAMETER Check
  Sadece "flutter analyze" + "flutter test" calistirir ve cikar.
.EXAMPLE
  .\run.ps1
.EXAMPLE
  .\run.ps1 chrome
.EXAMPLE
  .\run.ps1 -Check
#>
param(
    [Parameter(Position = 0)][string]$Device,
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host ''
Write-Host '  Minimalist Podcast' -ForegroundColor Cyan
Write-Host ''

# --- Flutter bul: PATH, sonra bilinen kurulum yerleri -----------------------
# WinGet'in ayri Dart SDK'si Flutter'in dart'i ile cakisir; PATH'ten cikar.
$env:Path = (($env:Path -split ';') | Where-Object { $_ -and $_ -notmatch 'WinGet\\Packages\\Google\.DartSDK' }) -join ';'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    foreach ($dir in @("$env:LOCALAPPDATA\flutter\bin", 'C:\flutter\bin', "$env:USERPROFILE\flutter\bin")) {
        if (Test-Path (Join-Path $dir 'flutter.bat')) { $env:Path = "$dir;$env:Path"; break }
    }
}
$flutterCmd = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutterCmd) {
    Write-Host 'HATA: Flutter bulunamadi. PATH''e ekleyin ya da C:\flutter veya %LOCALAPPDATA%\flutter altina kurun.' -ForegroundColor Red
    Write-Host '      https://docs.flutter.dev/get-started/install/windows' -ForegroundColor Yellow
    exit 1
}
# dart da ayni SDK'dan gelsin
$env:Path = "$(Split-Path $flutterCmd.Source -Parent);$env:Path"

function Invoke-Flutter {
    & flutter @args
    if ($LASTEXITCODE -ne 0) { throw "flutter $($args -join ' ') basarisiz (kod $LASTEXITCODE)" }
}

# Visual Studio C++ ana surumu (orn. 17, 18) ya da $null
function Get-VsCppVersion {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) { return $null }
    $ver = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 Microsoft.VisualStudio.Component.VC.CMake.Project -property installationVersion
    if ($ver) { return [int](("$ver").Split('.')[0]) }
    return $null
}

# Flutter eklentileri .plugin_symlinks altinda birer baglanti ister. Gelistirici Modu
# kapaliyken symlink acilamaz; ayni isi goren junction izin istemez ve Flutter dogru
# hedefi gosteren hazir baglantiyi oldugu gibi kullanir.
function Add-PluginJunctions {
    $deps = '.flutter-plugins-dependencies'
    if (-not (Test-Path $deps)) { return }
    $links = 'windows\flutter\ephemeral\.plugin_symlinks'
    New-Item -ItemType Directory -Force $links | Out-Null
    foreach ($p in (Get-Content $deps -Raw | ConvertFrom-Json).plugins.windows) {
        $link = Join-Path $links $p.name
        $target = $p.path.TrimEnd('\')
        $item = Get-Item $link -Force -ErrorAction SilentlyContinue
        if ($item) {
            if ("$($item.Target)".TrimEnd('\') -eq $target) { continue }
            # Yalnizca baglantiyi kaldirir, hedefe dokunmaz
            [IO.Directory]::Delete($item.FullName)
        }
        New-Item -ItemType Junction -Path $link -Value $target | Out-Null
    }
}

function Test-WindowsReady {
    if (Get-VsCppVersion) { return $true }
    Write-Host 'Not: Visual Studio C++ araclari ya da "C++ CMake tools" bileseni yok; Windows hedefi atlandi. Kurulum komutu icin: .\publish.ps1' -ForegroundColor DarkYellow
    return $false
}

function Select-Device([string[]]$Order) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $json = (& flutter devices --machine 2>$null) -join "`n"
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    if ($code -ne 0) { throw "flutter devices basarisiz (kod $code)" }
    $ids = @(($json | ConvertFrom-Json).id)
    foreach ($id in $Order) {
        if ($ids -notcontains $id) { continue }
        if ($id -eq 'windows' -and -not (Test-WindowsReady)) { continue }
        return $id
    }
    throw "Uygun cihaz bulunamadi ($($Order -join ', ')). 'flutter doctor' ciktisini kontrol edin."
}

# --- Bagimliliklar: sadece pubspec degistiyse ------------------------------
$pkgConfig = '.dart_tool\package_config.json'
$stale = -not (Test-Path $pkgConfig)
if (-not $stale) {
    $stamp = (Get-Item $pkgConfig).LastWriteTime
    $stale = [bool](@('pubspec.yaml', 'pubspec.lock') | Where-Object { (Test-Path $_) -and (Get-Item $_).LastWriteTime -gt $stamp })
}
if ($stale) {
    Write-Host '>> Bagimliliklar (flutter pub get)' -ForegroundColor Yellow
    & flutter pub get
    # Gelistirici Modu kapaliyken ilk pub get symlink hatasi verir ama eklenti
    # listesini yazar; ikinci deneme web hedefleri icin temiz gecer.
    if ($LASTEXITCODE -ne 0) { Invoke-Flutter pub get }
    (Get-Item $pkgConfig).LastWriteTime = Get-Date
}

if ($Check) {
    Write-Host '>> Analiz + test' -ForegroundColor Yellow
    Invoke-Flutter analyze --no-fatal-infos
    Invoke-Flutter test
    Write-Host 'Kontroller basarili.' -ForegroundColor Green
    exit 0
}

if (-not $Device) { $Device = Select-Device @('chrome', 'edge', 'windows') }

if ($Device -eq 'windows') {
    Add-PluginJunctions
    # Baska bir Visual Studio surumuyle olusmus CMake onbellegi derlemeyi kirar.
    $cache = 'build\windows\x64\CMakeCache.txt'
    $vs = Get-VsCppVersion
    if ($vs -and (Test-Path $cache) -and -not (Select-String -Path $cache -Pattern "CMAKE_GENERATOR:INTERNAL=Visual Studio $vs " -Quiet)) {
        Write-Host '>> Eski CMake onbellegi temizleniyor' -ForegroundColor DarkGray
        Remove-Item -Recurse -Force 'build\windows\x64'
    }
}

if ($Device -ne 'windows') {
    # Web: Drift WASM dosyalari + RSS icin yerel CORS proxy (masaustunde gerekmez).
    Write-Host '>> Web WASM (Drift SQLite)' -ForegroundColor Yellow
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\setup-web.ps1"
    if ($LASTEXITCODE -ne 0) { throw "setup-web.ps1 basarisiz (kod $LASTEXITCODE)" }

    if (-not (Get-NetTCPConnection -LocalPort 8766 -State Listen -ErrorAction SilentlyContinue)) {
        Write-Host '>> Yerel CORS proxy (8766)' -ForegroundColor Yellow
        Start-Process powershell -WindowStyle Hidden -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$PSScriptRoot\scripts\cors-proxy.ps1", '-Quiet'
        ) | Out-Null
        for ($i = 0; $i -lt 15; $i++) {
            if (Get-NetTCPConnection -LocalPort 8766 -State Listen -ErrorAction SilentlyContinue) { break }
            Start-Sleep -Milliseconds 300
        }
    }
}
Write-Host ">> Baslatiliyor ($Device)" -ForegroundColor Green
& flutter run -d $Device
exit $LASTEXITCODE
