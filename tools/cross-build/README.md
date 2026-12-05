# Windows olmadan derleme

GitHub Actions çalışmadığında ya da elde Windows yokken, Windows paketleri Linux'ta üretilebilir:

```bash
tools/cross-build/build-all.sh 2.1.1
```

| Yığın | Yöntem | Durum |
|---|---|---|
| .NET WPF (9) | `dotnet publish -r win-x64 -p:EnableWindowsTargeting=true` | çalışıyor |
| WinUI 3 (2) | XAML derleyicisi Windows API'si istiyor (mono ile de olmuyor) | Windows gerekli |
| Electron / Vite (6) | `electron-builder --win dir`; better-sqlite3 Windows prebuild'i paketli | çalışıyor |
| Next.js + Prisma + Electron (5) | Prisma `binaryTargets = ["native", "windows"]`; sharp ve libsql'in Linux ikilileri Windows paketleriyle değiştirilir | çalışıyor |
| Python / PySide6 (8) | PyInstaller yerine: NuGet'teki resmi Windows Python + `pip --platform win_amd64` tekerlekleri + kaynak + `pystub` (net48, birkaç KB) başlatıcı | çalışıyor |
| Flutter (10) | Flutter Windows'u yalnızca Windows'ta derler | Windows gerekli |

Python paketlerinde `<Uygulama>.exe`, `python\pythonw.exe app\main.py` çalıştırır; `app\.launch-args` varsayılan argümanları tutar.
Çıktılar `dist/_release` (zip), `dist/catalog.json` ve `dist/_velopack` (Setup.exe) altındadır; GitHub Release'e bu dosyalar yüklenir.
