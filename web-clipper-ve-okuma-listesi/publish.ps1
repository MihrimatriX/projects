#Requires -Version 5.1
<#
.SYNOPSIS
  Kayitli Okuma (Web Clipper) - bagimsiz masaustu surumu (Electron kabugu + Next standalone sunucu).
  Cikti: <repo>\dist\web-clipper-ve-okuma-listesi\KayitliOkuma.exe
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File publish.ps1
  powershell -ExecutionPolicy Bypass -File publish.ps1 -SkipTests   # bu projede publish zaten test calistirmaz; ortak arayuz icin kabul edilir
#>
param([switch]$SkipTests)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location $PSScriptRoot

$Name = Split-Path -Leaf $PSScriptRoot
$Out = Join-Path (Split-Path $PSScriptRoot -Parent) "dist\$Name"
$Desktop = Join-Path $PSScriptRoot 'desktop'
$Stage = Join-Path $Desktop 'stage'

function Write-Step([string]$Message) { Write-Host ">> $Message" -ForegroundColor Cyan }
function Stop-WithError([string]$Message) { Write-Host "HATA: $Message" -ForegroundColor Red; exit 1 }
function Invoke-Checked {
    $exe, $rest = $args
    $rest = @($rest | Where-Object { $null -ne $_ }); & $exe @rest
    if ($LASTEXITCODE -ne 0) { Stop-WithError "'$($args -join ' ')' basarisiz oldu (cikis kodu $LASTEXITCODE)." }
}
function Test-Stale([string]$Source, [string]$Target) {
    -not (Test-Path $Target) -or (Get-Item $Source).LastWriteTime -gt (Get-Item $Target).LastWriteTime
}

if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    Stop-WithError 'Node.js bulunamadi. https://nodejs.org adresinden LTS surumunu kurun.'
}

if (-not (Test-Path '.env')) { Copy-Item '.env.example' '.env' }

if (Test-Stale 'package-lock.json' 'node_modules\.package-lock.json') {
    Write-Step 'Bagimliliklar kuruluyor (npm ci)'
    Invoke-Checked npm.cmd ci --no-audit --no-fund
}

Write-Step 'Next.js derleniyor (standalone)'
$env:NEXT_STANDALONE = '1'
try {
    Invoke-Checked npm.cmd run build
} finally {
    Remove-Item Env:\NEXT_STANDALONE -ErrorAction SilentlyContinue
}

Write-Step 'Sunucu paketi hazirlaniyor'
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
Copy-Item '.next\standalone' $Stage -Recurse
Copy-Item '.next\static' (Join-Path $Stage '.next\static') -Recurse
# Ikonlar ve statik dosyalar
Copy-Item 'public' (Join-Path $Stage 'public') -Recurse
Remove-Item (Join-Path $Stage '.env') -Force -ErrorAction SilentlyContinue
# Gelistirme veritabanlari pakete girmez
Get-ChildItem (Join-Path $Stage 'prisma') -Filter '*.db*' -ErrorAction SilentlyContinue | Remove-Item -Force
if (-not (Test-Path (Join-Path $Stage 'node_modules\@libsql\win32-x64-msvc\index.node'))) {
    Stop-WithError 'libsql yerel modulu standalone paketinde bulunamadi.'
}

Write-Step 'Sablon veritabani olusturuluyor (bos sema)'
Invoke-Checked node scripts\create-db.mjs (Join-Path $Stage 'template.db')

Write-Step 'Electron kabugu paketleniyor'
Push-Location $Desktop
try {
    if (Test-Stale 'package-lock.json' 'node_modules\.package-lock.json') {
        Invoke-Checked npm.cmd ci --no-audit --no-fund
    }
    # npm 12 kurulum betiklerini engelleyebilir; Electron ikili dosyasi yoksa elle indir
    if (-not (Test-Path 'node_modules\electron\dist\electron.exe')) {
        Invoke-Checked node node_modules\electron\install.js
    }
    if (Test-Path 'out') { Remove-Item 'out' -Recurse -Force }
    Invoke-Checked npx.cmd electron-builder --win dir
} finally {
    Pop-Location
}

Write-Step "Cikti kopyalaniyor: $Out"
if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Force $Out | Out-Null
Copy-Item (Join-Path $Desktop 'out\win-unpacked\*') $Out -Recurse
# Sunucu dosyalari (node_modules ve .next dahil) asar disinda durur; kabuk buradan baslatir
Copy-Item $Stage (Join-Path $Out 'resources\server') -Recurse
# libsql yerel modulu Visual C++ calisma zamanini ister; her bilgisayarda bulunmadigi icin modulun yanina konur
$crt = Join-Path $env:SystemRoot 'System32\vcruntime140.dll'
if (-not (Test-Path $crt)) { Stop-WithError 'vcruntime140.dll bulunamadi. Kurun: https://aka.ms/vs/17/release/vc_redist.x64.exe' }
Copy-Item $crt (Join-Path $Out 'resources\server\node_modules\@libsql\win32-x64-msvc')

# Turbopack paketleri .next\node_modules altinda bu klasore mutlak yollu baglantilarla (junction) gosterir;
# pakette gercek klasor olmalilar, yoksa exe baska bilgisayarda acilmaz.
if (Get-ChildItem $Out -Recurse -Force -Attributes ReparsePoint | Where-Object { $_.LinkType }) { Stop-WithError 'Cikti klasorunde baglanti (junction) kaldi; paket tasinamaz.' }

$exes = @(Get-ChildItem $Out -Filter '*.exe' -File)
if ($exes.Count -ne 1) { Stop-WithError "Cikti klasorunde tam olarak bir exe bekleniyordu, $($exes.Count) bulundu." }
$size = (Get-ChildItem $Out -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Host ""
Write-Host ("Hazir: {0} (klasor {1:N0} MB)" -f $exes[0].FullName, $size) -ForegroundColor Green
Write-Host "Veriler: %APPDATA%\Kayitli Okuma\okuma.db  -  Chrome eklentisi: extension klasoru (README)"
