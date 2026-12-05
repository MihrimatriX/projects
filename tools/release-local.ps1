#Requires -Version 5.1
<#
.SYNOPSIS
    GitHub Actions olmadan sürüm yayınlar: Release iş akışının yaptığını bu bilgisayarda yapar.

.DESCRIPTION
    1. Seçilen projeleri kendi publish.ps1'i ile derler (launcher.ps1 -Publish ile aynı yol).
    2. Her dist\<proje>\ klasörünü zip'ler, sha256 hesaplar (tools\catalog.mjs package).
    3. Launcher'ı Velopack ile paketler (DevProjectsLauncher-win-Setup.exe).
    4. Önceki catalog.json ile birleştirir, hepsini tek GitHub Release'e yükler.
    Derlemesi başarısız olan proje atlanır ve önceki sürümdeki paketini korur.

    Gerekenler: .NET 10 SDK, Node 22, proje yığınlarının araçları (launcher.ps1 -Doctor),
    ve "contents: write" yetkili bir GitHub token'ı ($env:GH_TOKEN; ya da gh auth token).

.EXAMPLE
    $env:GH_TOKEN = gh auth token
    .\tools\release-local.ps1                       # tüm projeler
    .\tools\release-local.ps1 -Projects regex-test-ve-ogrenme-araci,ekran-renk-secici
    .\tools\release-local.ps1 -SkipApps            # yalnızca launcher + katalog
#>
param(
    [string[]]$Projects = @('all'),
    [switch]$SkipApps,
    [switch]$Prerelease,
    [string]$Repo = 'MihrimatriX/projects'
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent
Set-Location $Root

function Step($m) { Write-Host "`n>> $m" -ForegroundColor Cyan }
function Need($cmd, $hint) { if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "$cmd bulunamadı: $hint" } }

Need dotnet 'winget install Microsoft.DotNet.SDK.10'
Need node 'winget install OpenJS.NodeJS.LTS'
if (-not $env:GH_TOKEN) {
    if (Get-Command gh -ErrorAction SilentlyContinue) { $env:GH_TOKEN = (& gh auth token).Trim() }
    if (-not $env:GH_TOKEN) { throw 'GH_TOKEN ayarlayın (contents: write yetkili token) ya da gh auth login yapın.' }
}
$headers = @{ Authorization = "Bearer $env:GH_TOKEN"; 'User-Agent' = 'DevProjects-Release'; Accept = 'application/vnd.github+json' }

$release = Join-Path $Root 'dist\_release'
if (Test-Path $release) { Remove-Item $release -Recurse -Force }
New-Item -ItemType Directory -Force $release | Out-Null

# --- 1-2. Uygulamalar ----------------------------------------------------------
$results = @()
if (-not $SkipApps) {
    $matrix = (node tools/catalog.mjs matrix --only ($Projects -join ',')) | ConvertFrom-Json
    foreach ($p in $matrix.include) {
        Step "$($p.id) ($($p.stack))"
        $sw = [Diagnostics.Stopwatch]::StartNew()
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root "$($p.id)\publish.ps1") | Out-Host
        $ok = ($LASTEXITCODE -eq 0)
        if ($ok) {
            node tools/catalog.mjs package $p.id --out $release
            $ok = ($LASTEXITCODE -eq 0)
        }
        $results += [pscustomobject]@{ Proje = $p.id; Sonuc = $(if ($ok) { 'OK' } else { 'HATA' }); Sure = '{0:n0} sn' -f $sw.Elapsed.TotalSeconds }
    }
    $results | Format-Table -AutoSize | Out-Host
}

# --- 3. Launcher (Velopack) ----------------------------------------------------
$mm = (node -p "require('./proje-launcher/assets/manifest.json').version.split('.').slice(0,2).join('.')").Trim()
$version = "$mm.$([long][math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() / 60))"
$tag = "v$version"
Step "Launcher $version"
$pub = Join-Path $Root 'dist\_launcher'
if (Test-Path $pub) { Remove-Item $pub -Recurse -Force }
dotnet publish proje-launcher/ProjeLauncher/ProjeLauncher.csproj -c Release -r win-x64 --self-contained true `
    "-p:Version=$version" -p:DebugType=none -o $pub
if ($LASTEXITCODE) { throw 'Launcher derlenemedi.' }

if (-not (Get-Command vpk -ErrorAction SilentlyContinue)) {
    dotnet tool install -g vpk --version 1.2.161
    $env:Path += ";$env:USERPROFILE\.dotnet\tools"
}
$vpkOut = Join-Path $Root 'dist\_velopack'
New-Item -ItemType Directory -Force $vpkOut | Out-Null
& vpk download github --repoUrl "https://github.com/$Repo" --token $env:GH_TOKEN -o $vpkOut 2>$null
& vpk pack --packId DevProjectsLauncher --packVersion $version --packDir $pub --mainExe DevProjects.exe `
    --packTitle 'DEV Projects' --packAuthors 'MihrimatriX' -o $vpkOut
if ($LASTEXITCODE) { throw 'vpk pack başarısız.' }

# --- 4. Katalog + yükleme -------------------------------------------------------
Step 'catalog.json'
$prev = Join-Path $Root 'dist\prev-catalog.json'
Remove-Item $prev -ErrorAction SilentlyContinue
try { Invoke-WebRequest "https://github.com/$Repo/releases/latest/download/catalog.json" -OutFile $prev -UseBasicParsing }
catch { Write-Host 'Önceki katalog yok.' -ForegroundColor DarkGray }
$sha = (git rev-parse HEAD).Trim()
node tools/catalog.mjs merge --entries $release --previous $prev --tag $tag --sha $sha --out (Join-Path $Root 'dist\catalog.json')
if ($LASTEXITCODE) { throw 'Katalog birleştirilemedi.' }

Step "GitHub Release $tag"
$pre = @(); if ($Prerelease) { $pre = @('--pre') }
& vpk upload github --repoUrl "https://github.com/$Repo" --token $env:GH_TOKEN -o $vpkOut --publish @pre `
    --releaseName "DEV Projects $version" --tag $tag --targetCommitish $sha
if ($LASTEXITCODE) { throw 'vpk upload başarısız.' }

$rel = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/tags/$tag" -Headers $headers
$uploadBase = $rel.upload_url -replace '\{.*\}$', ''
$files = @(Get-Item (Join-Path $Root 'dist\catalog.json')) + @(Get-ChildItem $release -Filter *.zip)
foreach ($f in $files) {
    Write-Host "  yükleniyor: $($f.Name)"
    Invoke-RestMethod -Method Post -Uri "$uploadBase`?name=$([uri]::EscapeDataString($f.Name))" -Headers $headers `
        -ContentType 'application/octet-stream' -InFile $f.FullName | Out-Null
}

Write-Host "`nYayınlandı: https://github.com/$Repo/releases/tag/$tag" -ForegroundColor Green
Write-Host "İndirme:    https://github.com/$Repo/releases/latest/download/DevProjectsLauncher-win-Setup.exe" -ForegroundColor Green
if (@($results | Where-Object Sonuc -ne 'OK').Count) {
    Write-Host "Derlenemeyenler: $((@($results | Where-Object Sonuc -ne 'OK').Proje) -join ', ')" -ForegroundColor Yellow
    exit 1
}
