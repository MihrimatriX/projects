#!/bin/bash
# Next standalone + Prisma + Electron kabugu (publish.ps1 akışının Linux→Windows karşılığı)
R=$(cd "$(dirname "$0")/../.." && pwd)
d=$1
cd $R/$d || exit 1
mkdir -p $R/dist/_logs
(
  set -e
  [ -f .env ] || [ ! -f .env.example ] || cp .env.example .env
  # Windows sorgu motoru da üretilsin (cross-build); yerel motor testler/prisma için kalır.
  # Prisma 7 (driver adapter) motor kullanmaz; yalnizca 6 ve oncesinde Windows motoru eklenir.
  grep -q '"prisma": "^7' package.json || grep -q binaryTargets prisma/schema.prisma || sed -i '/provider *= *"prisma-client-js"/a\  binaryTargets = ["native", "windows"]' prisma/schema.prisma
  npm ci --no-audit --no-fund
  if [ -n "$PRE" ]; then eval "$PRE"; fi
  NEXT_STANDALONE=1 npm run build
  S=desktop/stage; rm -rf $S
  cp -r .next/standalone $S
  mkdir -p $S/.next && cp -r .next/static $S/.next/static
  [ -d public ] && cp -r public $S/public
  rm -f $S/.env $S/prisma/*.db*
  # Linux yerel ikilileri yerine Windows olanlar (Prisma motoru, sharp, libsql)
  if ls node_modules/.prisma/client/query_engine-windows* >/dev/null 2>&1; then
    mkdir -p $S/node_modules/.prisma/client
    cp node_modules/.prisma/client/query_engine-windows* $S/node_modules/.prisma/client/
  fi
  rm -f $S/node_modules/.prisma/client/libquery_engine-*.so.node
  winpkg() { # winpkg <linux-paket-dizini> <windows-paket-adi>
    local dir=$1 name=$2 v t
    v=$(node -p "require('$PWD/$dir/package.json').version")
    t=$(mktemp -d); (cd $t && npm pack -q "$name@$v" >/dev/null && tar xzf *.tgz)
    mkdir -p "$(dirname $dir)/${name#*/}" && cp -r $t/package/. "$(dirname $dir)/${name#*/}/" && rm -rf $t
  }
  for dir in $(find $S/node_modules -type d -path "*/@img/sharp-linux-x64"); do winpkg $dir @img/sharp-win32-x64; done
  for dir in $(find $S/node_modules -type d -path "*/@libsql/linux-x64-gnu"); do winpkg $dir @libsql/win32-x64-msvc; done
  find $S/node_modules -type d \( -path "*/@img/sharp-linux*" -o -path "*/@img/sharp-libvips-linux*" -o -path "*/@libsql/linux-*" \) -prune -exec rm -rf {} +
  if [ -n "$EXTRA" ]; then eval "$EXTRA"; else node scripts/create-db.mjs $S/template.db; fi
  cd desktop
  npm ci --no-audit --no-fund
  rm -rf out
  npx electron-builder --win dir --x64
  cd ..
  rm -rf $R/dist/$d && mkdir -p $R/dist/$d
  cp -r desktop/out/win-unpacked/. $R/dist/$d/
  cp -r $S $R/dist/$d/resources/server

) > $R/dist/_logs/$d.log 2>&1
rc=$?
echo "$d rc=$rc exes=$(ls $R/dist/$d/*.exe 2>/dev/null|wc -l) $(du -sh $R/dist/$d 2>/dev/null|cut -f1)"
