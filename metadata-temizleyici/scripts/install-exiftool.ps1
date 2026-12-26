$ErrorActionPreference = "Stop"

$root = Split-Path $PSScriptRoot -Parent
Set-Location $root

$sidecar = Join-Path $root "sidecar"
New-Item -ItemType Directory -Force -Path $sidecar | Out-Null

# Güncellerken sürümle birlikte SHA-256'yı da değiştirin: https://exiftool.org/checksums.txt
# (exiftool.org eski sürümleri siler; SourceForge hepsini saklar.)
$version = '13.71'
$sha256 = '5f3fbd6803f8e5850aa7c998e3d482b7c3cd6bd2729d642cfa3d7fd85953bd09'
$url = "https://downloads.sourceforge.net/project/exiftool/exiftool-${version}_64.zip"
$zipPath = Join-Path $sidecar "exiftool.zip"

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Write-Host ">>> exiftool $version indiriliyor..." -ForegroundColor Cyan
(New-Object Net.WebClient).DownloadFile($url, $zipPath)
# .NET ile hash: Get-FileHash, pwsh 7 içinden çağrılan powershell.exe'de yüklenemeyebiliyor.
$stream = [IO.File]::OpenRead($zipPath)
try { $hash = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($stream)) -replace '-', '').ToLower() }
finally { $stream.Dispose() }
if ($hash -ne $sha256) {
    Remove-Item $zipPath -Force
    throw "exiftool arşivinin SHA-256 değeri uyuşmuyor; kurulum durduruldu."
}

Expand-Archive -Path $zipPath -DestinationPath $sidecar -Force

# Yeni Windows paketleri "exiftool(-k).exe" + yanında zorunlu "exiftool_files" klasörü içerir
$nested = Get-ChildItem -Path $sidecar -Recurse -Filter "exiftool*.exe" |
    Where-Object { $_.DirectoryName -ne $sidecar } | Select-Object -First 1
if (-not $nested) {
    Write-Error "exiftool.exe arşivde bulunamadı"
}

$dest = Join-Path $sidecar "exiftool.exe"
Copy-Item $nested.FullName $dest -Force
$filesDir = Join-Path $nested.DirectoryName "exiftool_files"
if (Test-Path $filesDir) {
    $destFiles = Join-Path $sidecar "exiftool_files"
    if (Test-Path $destFiles) { Remove-Item $destFiles -Recurse -Force }
    Copy-Item $filesDir $destFiles -Recurse -Force
}
Remove-Item $zipPath -Force

Get-ChildItem -Path $sidecar -Directory | Where-Object { $_.Name -like "exiftool-*" } | Remove-Item -Recurse -Force


Write-Host "exiftool kuruldu: sidecar\exiftool.exe" -ForegroundColor Green
