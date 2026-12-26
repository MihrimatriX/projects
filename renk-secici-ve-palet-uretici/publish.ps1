#Requires -Version 5.1
<#
.SYNOPSIS
  Bagimsiz Windows surumu uretir: flutter build windows --release ciktisini
  <repo>\dist\<klasor-adi>\ altina kopyalar (ust duzeyde tek .exe).
.NOTES
  Visual Studio "Desktop development with C++" ve "C++ CMake tools" bilesenleri
  gerekir; bazi eklentiler ATL de ister. Eksikse betik kurulum komutunu yazar.
  Gelistirici Modu gerekmez.
#>
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$name = Split-Path $PSScriptRoot -Leaf
$repo = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $repo "dist\$name"

function Fail([string]$msg) {
    Write-Host "HATA: $msg" -ForegroundColor Red
    exit 1
}

# --- Flutter bul (run.ps1 ile ayni sira) -----------------------------------
$env:Path = (($env:Path -split ';') | Where-Object { $_ -and $_ -notmatch 'WinGet\\Packages\\Google\.DartSDK' }) -join ';'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    foreach ($dir in @("$env:LOCALAPPDATA\flutter\bin", 'C:\flutter\bin', "$env:USERPROFILE\flutter\bin")) {
        if (Test-Path (Join-Path $dir 'flutter.bat')) { $env:Path = "$dir;$env:Path"; break }
    }
}
$flutterCmd = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutterCmd) { Fail 'Flutter bulunamadi. PATH''e ekleyin ya da C:\flutter altina kurun.' }
$env:Path = "$(Split-Path $flutterCmd.Source -Parent);$env:Path"

# --- On kosullar ------------------------------------------------------------
# Gelistirici Modu kapaliyken ilk pub get symlink hatasi verebilir ama eklenti
# listesini yazar; ikinci deneme temiz gecer.
Write-Host '>> flutter pub get' -ForegroundColor Yellow
& flutter pub get
if ($LASTEXITCODE -ne 0) { & flutter pub get }
if ($LASTEXITCODE -ne 0) { Fail "flutter pub get basarisiz (kod $LASTEXITCODE)" }

$needed = @(
    'Microsoft.VisualStudio.Workload.NativeDesktop'
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
    'Microsoft.VisualStudio.Component.VC.CMake.Project'
)
$deps = '.flutter-plugins-dependencies'
if ((Test-Path $deps) -and @((Get-Content $deps -Raw | ConvertFrom-Json).plugins.windows.name) -match '^(flutter_local_notifications_windows|screen_capturer_windows)$') {
    $needed += 'Microsoft.VisualStudio.Component.VC.ATL'
}
$installer = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
$vswhere = Join-Path $installer 'vswhere.exe'
$vsPath = if (Test-Path $vswhere) { & $vswhere -latest -products * -property installationPath }
if (-not $vsPath) {
    Fail 'Visual Studio bulunamadi. "Desktop development with C++" is yuku ile kurun: https://visualstudio.microsoft.com/downloads/'
}
$missing = @($needed | Where-Object { -not (& $vswhere -latest -products * -requires $_ -property installationPath) })
if ($missing.Count -gt 0) {
    Write-Host ''
    Write-Host 'HATA: Visual Studio''da eksik bilesen var:' -ForegroundColor Red
    $missing | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
    Write-Host '  Visual Studio''yu kapatin, su komutu yonetici PowerShell''inde calistirin,' -ForegroundColor Yellow
    Write-Host '  bitince bu betigi yeniden baslatin:' -ForegroundColor Yellow
    Write-Host ''
    Write-Host ("      & '$installer\setup.exe' modify --installPath '$vsPath' " + (($missing | ForEach-Object { "--add $_" }) -join ' ') + ' --passive --norestart') -ForegroundColor Cyan
    Write-Host ''
    exit 1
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

# --- Derleme ----------------------------------------------------------------
Add-PluginJunctions
Write-Host '>> flutter build windows --release' -ForegroundColor Yellow
& flutter build windows --release --no-pub
if ($LASTEXITCODE -ne 0) { Fail "flutter build windows basarisiz (kod $LASTEXITCODE)" }

$release = Join-Path $PSScriptRoot 'build\windows\x64\runner\Release'
if (-not (Test-Path $release)) { Fail "Derleme ciktisi bulunamadi: $release" }

# --- dist\<klasor> -----------------------------------------------------------
if (Test-Path $dist) { Remove-Item -Recurse -Force $dist }
New-Item -ItemType Directory -Force $dist | Out-Null
Copy-Item -Path (Join-Path $release '*') -Destination $dist -Recurse -Force

# Visual C++ calisma zamani her bilgisayarda bulunmaz; Flutter belgelerindeki gibi exe'nin yanina konur
$crt = Get-ChildItem "$vsPath\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory | Sort-Object { [version]$_.Parent.Parent.Name } | Select-Object -Last 1
if (-not $crt) { Fail 'Visual C++ yeniden dagitilabilir dosyalari bulunamadi (VC\Redist\MSVC).' }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') { Copy-Item (Join-Path $crt.FullName $dll) $dist }

$exes = @(Get-ChildItem -Path $dist -Filter '*.exe' -File)
if ($exes.Count -ne 1) { Fail "dist ust duzeyinde tam olarak bir .exe bekleniyordu, bulunan: $($exes.Count)" }

$sizeMb = [math]::Round(((Get-ChildItem $dist -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 1)
Write-Host ''
Write-Host "Tamam: $($exes[0].FullName) (klasor $sizeMb MB)" -ForegroundColor Green
