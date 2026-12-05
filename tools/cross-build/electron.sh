#!/bin/bash
# kullanım: electron.sh <proje> <build-script>
R=$(cd "$(dirname "$0")/../.." && pwd)
d=$1; bs=$2
cd $R/$d || exit 1
mkdir -p $R/dist/_logs
{
  npm ci --no-audit --no-fund || exit 2
  npm run $bs || exit 3
  rm -rf release/win-unpacked
  npx electron-builder --win dir --x64 || exit 4
  rm -rf $R/dist/$d && mkdir -p $R/dist/$d && cp -r release/win-unpacked/. $R/dist/$d/ || exit 5
} > $R/dist/_logs/$d.log 2>&1
echo "$d rc=$? exes=$(ls $R/dist/$d/*.exe 2>/dev/null|wc -l) $(du -sh $R/dist/$d 2>/dev/null|cut -f1)"
