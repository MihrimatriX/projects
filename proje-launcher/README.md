# Proje Launcher

Bu monorepodaki uygulamaları ekran görüntülü kartlarla listeleyen, arayıp süzen ve tek tıkla açan WPF galeri (`DevProjects.exe`, .NET 10).

![Ekran görüntüsü](docs/ekran.png)

## Özellikler

- Her proje için kart: `docs/ekran.png` küçük resmi, ad, tek satır açıklama, yığın rozeti, exe durumu ve "Çalışıyor" etiketi
- Kenar çubuğu: tüm projeler, favoriler, son kullanılanlar; teknolojiye ve `assets/manifest.json` `category` alanına göre gruplar
- Türkçe harf duyarsız arama (`ogrenme` -> "Öğrenme"); ad, açıklama, etiket, klasör ve kategoride arar
- Exe filtresi: Hepsi / Exe var / Exe yok
- Detay sayfası: ekran görüntüleri, README girişi ve özellikleri, etiketler, klasör ve exe yolu
- Eylemler: aç, kaynaktan çalıştır, exe üret, testleri çalıştır, klasörü veya README'yi aç
- Durum çubuğunda çalışan uygulamalar ve araç zinciri denetimi
- Windows açık/koyu temasını ve vurgu rengini izleyen Fluent görünüm

## İki mod

- **Geliştirici modu:** Repo içinden açıldığında (yukarı doğru `launcher.ps1` bulunursa) projeleri klasörlerden okur. Kaynaktan çalıştırma, exe üretme ve test eylemleri bu moddadır.
- **Mağaza modu:** `DevProjectsLauncher-win-Setup.exe` ile kurulduğunda repo yoktur. Uygulama listesi GitHub Releases'teki `catalog.json` dosyasından gelir. Uygulamalar `%LOCALAPPDATA%\DevProjects\apps\` altına indirilir (SHA-256 doğrulamalı), güncellenir ve kaldırılır. Liste ağ yokken son önbellekten açılır. Başlatıcı kendi güncellemesini Velopack ile indirir ve durum çubuğunda "yeniden başlat" düğmesi gösterir.

Ortam değişkenleri: `DEVPROJECTS_MODE=store` (repo içinde mağaza modunu zorlar), `DEVPROJECTS_CATALOG_URL` (katalog adresi ya da yerel dosya).

## Çalıştırma

```powershell
.\run.ps1          # kaynaktan çalıştır
.\run.ps1 -Check   # testler
.\run.ps1 -UiTest  # FlaUI arayüz testleri (pencere açar)
.\publish.ps1      # exe -> ..\DevProjects.exe
```

Bu proje exe'yi `dist\` yerine repo köküne yazar; kök `launcher.ps1 -Wpf` onu orada arar.

## Kullanım

| Kısayol | İşlev |
|---|---|
| Ctrl+F | Arama kutusu |
| Ok tuşları | Kartlar arasında gezin |
| Enter | Seçili kartın detayı |
| Ctrl+Enter | Seçili projeyi aç |
| Esc | Detayı kapat, aramayı temizle, filtreleri sıfırla |
| Geri silme / Alt+← | Detaydan galeriye dön |
| F5 | Yenile |

## Veri

Favoriler ve son kullanılanlar `%LOCALAPPDATA%\DevProjects\state.json` içinde tutulur (`DEVPROJECTS_STATE_DIR` ile değiştirilebilir). Geliştirici modunda ağ erişimi yoktur. Mağaza modunda yalnızca katalog, ekran görüntüleri, uygulama paketleri ve launcher güncellemesi için GitHub'a bağlanır.
