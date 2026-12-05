#!/bin/bash
# python.sh <proje> <ExeAdi> [ikon] [varsayilan-argumanlar]
# Windows Python (nuget "python") + win_amd64 tekerlekleri + kaynak + net48 baslatici.
R=$(cd "$(dirname "$0")/../.." && pwd)
SC=${CROSS_WORK:-$R/dist/_cross}
d=$1; name=$2; icon=$3; largs=$4
out=$R/dist/$d
mkdir -p $R/dist/_logs
(
  set -e
  if [ ! -f $SC/python-win/pythonw.exe ]; then  # python.org yerine NuGet'teki resmi "python" paketi
    mkdir -p $SC && curl -sSfL -o $SC/python.nupkg https://api.nuget.org/v3-flatcontainer/python/3.12.10/python.3.12.10.nupkg
    rm -rf $SC/py-pkg && unzip -q $SC/python.nupkg -d $SC/py-pkg && mv $SC/py-pkg/tools $SC/python-win
  fi
  rm -rf $out; mkdir -p $out/app
  cp -r $SC/python-win $out/python
  python3 -m pip install -q --disable-pip-version-check --no-compile --target $out/python/Lib/site-packages \
    --platform win_amd64 --python-version 3.12 --implementation cp --only-binary=:all: -r $R/$d/requirements.txt
  cd $R/$d
  tar --exclude=./tests --exclude=./test --exclude=./docs --exclude=./build --exclude=./dist --exclude=./.venv \
      --exclude='*.ps1' --exclude='*.sh' --exclude='*.spec' --exclude='requirements*.txt' --exclude=./packaging \
      --exclude='__pycache__' --exclude='.pytest_cache' --exclude=pytest.ini -cf - . | tar -xf - -C $out/app
  # PySide6 gelistirici araclari ve kullanilmayan Qt modulleri (yalnizca boyut)
  P=$out/python/Lib/site-packages/PySide6
  if [ -d $P ]; then
    (cd $P && rm -rf include typesystems glue examples && find . -maxdepth 1 -name '*.exe' ! -name QtWebEngineProcess.exe -delete)
    find $P/translations -name '*.qm' ! -name '*_tr*' ! -name '*_en*' -delete 2>/dev/null || true
    if ! grep -rqE "QtWebEngine" $out/app --include=*.py; then
      (cd $P && rm -rf resources QtWebEngineProcess.exe Qt6WebEngine*.dll QtWebEngine*.pyd QtWebEngine*.pyi translations/qtwebengine_locales)
    fi
    if ! grep -rqE "QtQuick|QtQml|QtWebEngine" $out/app --include=*.py; then
      (cd $P && rm -rf qml Qt6Quick*.dll Qt6Qml*.dll QtQuick*.pyd QtQml.pyd QtQuick*.pyi QtQml.pyi)
    fi
  fi
  find $out/python/Lib/site-packages -type d -name tests -path '*site-packages/*/tests' -prune -exec rm -rf {} + 2>/dev/null || true
  [ -n "$largs" ] && printf '%s' "$largs" > $out/app/.launch-args
  ic=""; [ -n "$icon" ] && ic="-p:ApplicationIcon=$R/$d/$icon"
  dotnet build $R/tools/cross-build/pystub/PyStub.csproj -c Release -v q -p:EnableWindowsTargeting=true \
    -p:AssemblyName=$name -p:Product="$name" $ic -o $SC/stub-$d >/dev/null
  cp $SC/stub-$d/$name.exe $SC/stub-$d/$name.exe.config $out/
  rm -rf $R/tools/cross-build/pystub/obj $R/tools/cross-build/pystub/bin
) > $R/dist/_logs/$d.log 2>&1
echo "$d rc=$? exes=$(ls $out/*.exe 2>/dev/null|wc -l) $(du -sh $out 2>/dev/null|cut -f1)"
