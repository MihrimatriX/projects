#Requires -Version 5.1
<#
.SYNOPSIS
  ffmpeg.exe ve ffprobe.exe'yi EkranKaydi\ altına indirir (SHA-256 doğrulamalı); derleme bunları pakete ekler.
  Dosyalar GitHub'ın 100 MB sınırını aştığı için depoda tutulmaz.
#>
$ErrorActionPreference = 'Stop'

$target = Join-Path (Split-Path $PSScriptRoot -Parent) 'EkranKaydi'

# Güncellerken sürümle birlikte SHA-256'yı da değiştirin: https://www.gyan.dev/ffmpeg/builds/
$version = '9.1'
$sha256 = 'b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd'
$url = "https://github.com/GyanD/codexffmpeg/releases/download/$version/ffmpeg-$version-essentials_build.zip"
$zipPath = Join-Path $target 'ffmpeg.zip'

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Write-Host ">>> ffmpeg $version indiriliyor..." -ForegroundColor Cyan
(New-Object Net.WebClient).DownloadFile($url, $zipPath)
# .NET ile hash: Get-FileHash, pwsh 7 içinden çağrılan powershell.exe'de yüklenemeyebiliyor.
$stream = [IO.File]::OpenRead($zipPath)
try { $hash = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($stream)) -replace '-', '').ToLower() }
finally { $stream.Dispose() }
if ($hash -ne $sha256) {
    Remove-Item $zipPath -Force
    throw "ffmpeg arşivinin SHA-256 değeri uyuşmuyor; kurulum durduruldu."
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    foreach ($pair in @('bin/ffmpeg.exe', 'ffmpeg.exe'), @('bin/ffprobe.exe', 'ffprobe.exe'), @('LICENSE', 'ffmpeg-LICENSE.txt')) {
        $entry = $zip.Entries | Where-Object { $_.FullName -like "*/$($pair[0])" } | Select-Object -First 1
        if (-not $entry) { throw "Arşivde bulunamadı: $($pair[0])" }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $target $pair[1]), $true)
    }
} finally {
    $zip.Dispose()
    Remove-Item $zipPath -Force
}
Write-Host "ffmpeg $version kuruldu: EkranKaydi\" -ForegroundColor Green
