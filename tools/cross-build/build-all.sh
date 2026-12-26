#!/bin/bash
# Windows olmadan (Linux) tüm projelerin Windows paketlerini dist\<proje>\ altına üretir,
# ardından zip + catalog.json ve launcher kurulumu (Velopack) hazırlar.
# Gerekenler: .NET 10 SDK, Node 22, python3 + pip, zip, mono (WinUI denemesi için değil; kullanılmıyor).
# Flutter (10) ve WinUI 3 (2) projeleri Windows dışında derlenemez; katalogda "Yakında" görünürler.
#   tools/cross-build/build-all.sh [surum]     -> dist/_release/*.zip, dist/_velopack/, dist/catalog.json
set -u
H=$(cd "$(dirname "$0")" && pwd); R=$(cd "$H/../.." && pwd); cd $R
V=${1:-2.1.1}
mkdir -p dist/_logs

dotnet_app() { # dotnet_app <proje> (publish.ps1'deki $project, tek dosya)
  local d=$1 proj
  proj=$(grep -oP "^\\\$project = '\K[^']+" $d/publish.ps1 | tr '\\' '/')
  rm -rf dist/$d
  (cd $d && dotnet publish "$proj" -c Release -r win-x64 --self-contained true -p:EnableWindowsTargeting=true \
     -p:DebugType=none -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true \
     -p:EnableCompressionInSingleFile=true -o ../dist/$d) > dist/_logs/$d.log 2>&1
  echo "$d rc=$?"
}

# install-ffmpeg.ps1'in Linux karşılığı: sürüm ve SHA-256 oradan okunur
FF=hizli-ekran-kaydi-ve-gif-olusturucu
if [ ! -f $FF/EkranKaydi/ffmpeg.exe ]; then
  ffv=$(grep -oP "^\\\$version = '\K[^']+" $FF/scripts/install-ffmpeg.ps1); ffs=$(grep -oP "^\\\$sha256 = '\K[^']+" $FF/scripts/install-ffmpeg.ps1)
  curl -sfL -o dist/ffmpeg.zip "https://github.com/GyanD/codexffmpeg/releases/download/$ffv/ffmpeg-$ffv-essentials_build.zip" &&
    echo "$ffs  dist/ffmpeg.zip" | sha256sum -c && unzip -qojd $FF/EkranKaydi dist/ffmpeg.zip '*/bin/ffmpeg.exe' '*/bin/ffprobe.exe'
  rm -f dist/ffmpeg.zip
fi

for d in ekran-renk-secici clipboard-gecmisi-yoneticisi dosya-sifreleme-ve-dijital-kasa evrensel-uygulama-ve-dosya-baslatici \
         gelismis-ekran-goruntusu-ve-not-alma-araci hizli-dosya-arama-ve-acma-araci hizli-ekran-kaydi-ve-gif-olusturucu \
         otomasyon-ve-makro-araci sistem-yoneticisi-paketi; do dotnet_app $d; done

$H/electron.sh regex-test-ve-ogrenme-araci build:static
$H/electron.sh json-formatlayici-ve-dogrulayici build:static
for d in dosya-ve-klasor-karsilastirici kod-parcasi-snippet-yoneticisi yerel-webhook-test-araci e-posta-istemcisi-ve-takip-araci; do
  $H/electron.sh $d build; done

for d in egitim-ve-ogrenme-platformu gorsel-not-ve-beyin-haritasi-araci web-clipper-ve-okuma-listesi; do $H/next-electron.sh $d; done
PRE='NODE_PATH=$(npm root -g) node scripts/generate-assets.mjs' $H/next-electron.sh kisisellestirilebilir-haber-ve-icerik-akis-paneli
EXTRA='EXT="--external:next --external:@prisma/client --external:.prisma/client --external:bufferutil --external:utf-8-validate --external:@socket.io/redis-adapter --external:redis --external:@libsql/client --external:libsql"; npx esbuild server.ts --bundle --platform=node --format=cjs --target=node22 --outfile=$S/server.cjs --log-level=warning $EXT; npx esbuild prisma/seed.ts --bundle --platform=node --format=cjs --target=node22 --outfile=$S/seed.cjs --log-level=warning $EXT; DATABASE_URL="file:$PWD/$S/template.db" npx prisma db push' \
  $H/next-electron.sh takim-iletisim-ve-sohbet-araci

$H/python.sh akilli-dosya-arama-motoru AkilliDosyaArama "" "--show"
$H/python.sh disk-alan-gorsellestirici DiskAlanGorsellestirici assets/icon.ico
$H/python.sh dosya-yeniden-adlandirici DosyaYenidenAdlandirici assets/icon.ico
$H/python.sh gorsel-arama-ve-toplu-donusturucu GorselDonusturucu assets/icon.ico
$H/python.sh kodsuz-web-kaziyici-scraper KodsuzWebKaziyici assets/app.ico
$H/python.sh metadata-temizleyici MetadataTemizleyici assets/app.ico
$H/python.sh tekrarlanan-dosya-bulucu TekrarlananDosyaBulucu
$H/python.sh yerel-sesli-metin-dokumu-araci SesliMetinDokumu assets/icon.ico

# Paketler + katalog
rm -rf dist/_release
for d in $(node tools/catalog.mjs matrix | node -e "JSON.parse(require('fs').readFileSync(0)).include.forEach(x=>console.log(x.id))"); do
  [ -d dist/$d ] && node tools/catalog.mjs package $d --out dist/_release
done
node tools/catalog.mjs merge --entries dist/_release --tag v$V --sha "$(git rev-parse HEAD)" --out dist/catalog.json

# Launcher (Velopack, Linux'tan Windows paketi)
rm -rf dist/_launcher dist/_velopack
dotnet publish proje-launcher/ProjeLauncher/ProjeLauncher.csproj -c Release -r win-x64 --self-contained true \
  -p:EnableWindowsTargeting=true -p:Version=$V -p:DebugType=none -o dist/_launcher > dist/_logs/launcher.log 2>&1
command -v vpk >/dev/null || { dotnet tool install -g vpk --version 1.2.161; export PATH="$PATH:$HOME/.dotnet/tools"; }
vpk "[win]" pack --packId DevProjectsLauncher --packVersion $V --packDir dist/_launcher --mainExe DevProjects.exe \
  --packTitle "DEV Projects" --packAuthors MihrimatriX -o dist/_velopack
echo "Yüklenecekler: dist/_velopack/* dist/catalog.json dist/_release/*.zip  (GitHub Release v$V)"
