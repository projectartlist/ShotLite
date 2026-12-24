<div align="center">

# ShotLite

**Ultra hafif, sıfır bağımlılıklı, yerel (native) macOS ekran görüntüsü, çizim, Beautify Studio, Pin ve çevrimdışı OCR uygulaması.**

*Saf Swift 6 + AppKit + ScreenCaptureKit ile geliştirildi. ~15 MB boşta RAM. 0 KB boşta IOSurface. 2.8 MB `.app` paketi.*

[English](README.md) · **Türkçe**

[![CI](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml/badge.svg)](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml)
[![Sürüm](https://img.shields.io/github/v/release/projectartlist/ShotLite?label=s%C3%BCr%C3%BCm&color=0A84FF)](https://github.com/projectartlist/ShotLite/releases/latest)
![Platform](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white)
![Bağımlılık](https://img.shields.io/badge/Ba%C4%9F%C4%B1ml%C4%B1l%C4%B1k-0-2EA043?style=flat)
![Paket Boyutu](https://img.shields.io/badge/Uygulama%20Paketi-2.8%20MB-6E56CF?style=flat)
![Lisans](https://img.shields.io/badge/Lisans-MIT-blue?style=flat)

<br />

<img src="docs/assets/menubar-studio-tr.png" alt="ShotLite Menü Çubuğu Stüdyosu — Yakala ve Ayarlar (Türkçe)" width="880" />

</div>

---

## Neden ShotLite?

Modern ekran görüntüsü araçlarının çoğu içinde gömülü bir tarayıcı motoru taşır, her yakalamadan sonra onlarca megabaytlık GPU `IOSurface` belleğini boşta tutar ya da ağır CoreML/Vision modellerini kalıcı olarak RAM'de bekletir.

**ShotLite**, sıkı macOS bellek ve kare süresi bütçeleriyle tasarlandı — kısayola bastığınız milisaniyeye kadar menü çubuğunda neredeyse sıfır iz bırakır:

| Ölçüt | ShotLite (Apple Silicon Gerçek Ölçüm) | Tipik Electron / Ağır Ekran Görüntüsü Aracı |
| :--- | :---: | :---: |
| **Soğuk Boşta RAM** (`vmmap` footprint) | **~14.7 MB** | 150–400 MB |
| **Yakalama Sonrası Boşta RAM** | **~29 MB** (18.2 MB dirty) | 250–600 MB |
| **Boşta `IOSurface` Belleği** | **0 KB** | 20–120 MB |
| **Boşta OCR / Vision RAM** | **0 KB** (izole 94 KB alt süreç) | 80–250 MB kalıcı |
| **Toplam `.app` Paket Boyutu** | **2.8 MB** (`1.1 MB` ana + `94 KB` OCR) | 120–350 MB |
| **Harici Bağımlılık** | **0** (%100 Apple yerel çerçeveleri) | Onlarca / Chromium + Node |
| **Seçim & Çizim Katmanı** | **120 FPS GPU `CAShapeLayer`** | 30–60 FPS CPU yeniden çizim |

### Bu Kadar Hafif Kalmasını Sağlayan Mimari

- **Sıfır Boşta Backing Store:** Tüm geçici pencereler ve paneller (yakalama katmanı, menü çubuğu paneli, hızlı önizleme kartı, bildirimler, geri sayım, kısayol düzenleyici, Beautify Studio, sabitlenmiş pin'ler) kapanır kapanmaz pencere backing store'larını serbest bırakır ve `malloc_zone_pressure_relief` tetikler.
- **Sıfır Kalıcı RAM'li İzole OCR (`ShotLiteOCR`):** Apple Vision çerçevesi ayrı ve yalnızca **94 KB** boyutundaki `ShotLiteOCR` alt süreci içinde çalışır. Görüntü kareleri boru (pipe) üzerinden sıkıştırmasız 16 baytlık `"SLRW"` ham BGRA8888 biçiminde aktarılır (zlib PNG encode/decode yükü yok), metin panoya kopyalandığı anda alt süreç kapanır — ana uygulamada **0 KB** Vision/CoreML belleği kalır.
- **120 FPS GPU Katmanı:** Dondurulmuş ekran karesi doğrudan statik bir GPU `CALayer` üzerinde durur. Karartma maskesi, artı göstergesi, manyetik hizalama rehberleri ve boyut tutamaçları tam ekran CPU `draw(_:)` olmadan `CAShapeLayer` ile çizilir.
- **Sıfır Kopya Piksel Örnekleme:** Canlı HEX renk seçici ve büyüteç, piksel verisini doğrudan `CGImage.dataProvider` belleğinden okur (`~5 ns/piksel`, kare başına 0 bellek tahsisi).

---

## Stüdyo Güzelleştir / Beautify Studio (%100 Yerel CoreGraphics)

Ham ekran görüntülerini tek tuşla (`G`) sunuma hazır görsellere dönüştürün — WebView yok, bulut yüklemesi yok, takılma yok:

<div align="center">
  <img src="docs/assets/beautify-showcase.png" alt="ShotLite Beautify Studio Örneği" width="760" />
</div>

- **8 Stüdyo Teması:** `Akıllı` (ekran görüntünüzden otomatik uyumlu renk paleti çıkarır), `Tahoe`, `Gece`, `Gün Batımı`, `Zümrüt`, `Prizma`, `Obsidyen` ve `Stüdyo`.
- **3 Çerçeve Stili:** `Yalın`, `Cam` çerçeve ve yerel `macOS` pencere başlığı.
- **En-Boy Oranları ve İnce Ayarlar:** `Oto`, `16:9`, `4:3`, `1:1` oranları; canlı kenar boşluğu, köşe yuvarlaklığı, gölge derinliği ve deterministik film dokusu (grain) kaydırıcıları — tümü birleştirilmiş (coalesced) arka plan kuyruğuyla akıcı önizlenir.

---

## Özellikler

- **Esnek Yakalama Modları:**
  - **Alan Yakala (`⌥⇧A`):** Büyüteç, canlı piksel boyutları ve ok tuşlarıyla piksel hassasiyetinde hizalama.
  - **Akıllı Pencere Seçimi (`Space`):** İmleçle gezip herhangi bir macOS penceresini tek tıkla yakalayın.
  - **Tam Ekran (`⌥⇧F`):** `ScreenCaptureKit` ile çoklu monitörde paralel ve anlık yakalama.
  - **3 Saniye Zamanlayıcı:** Açılır menüler ve hover durumları için şık geri sayım HUD'ı.
- **12 Dahili Çizim Aracı + Tam Geri Al / İleri Al:**
  - Dikdörtgen (`1`), Elips (`2`), Ok (`3`), Kavisli Ok (`4`), Çizgi (`5`), Serbest Kalem (`6`), Fosforlu (`7`), Numaralı Adım Rozeti (`8`), Odak Spotu (`9`), Bulanıklaştırma (`B`), Mozaik Piksel (`M`) ve Satır İçi Metin (`T`) — ayrıca `0` Seç/Taşı/Boyutlandır ve `⌘Z` / `⇧⌘Z` Geri Al/İleri Al.
  - Renk paleti ve çizgi kalınlığı için yüzen stil çubuğu.
- **Ekrana Sabitle / Pin (`P`):**
  - Yakaladığınız herhangi bir görseli tüm pencerelerin üstünde çerçevesiz referans kartı olarak sabitleyin.
  - Kaydırma tekerleğiyle yakınlaştırma (`%25`–`%400`), `Option + Sürükle` ile doğrudan Slack/Figma/Finder'a PNG aktarımı, hızlı kopyala/kaydet kontrolleri.
- **Çevrimdışı Metin Okuma / OCR (`⌥⇧T` veya `O`):**
  - Ekrandaki herhangi bir alandan (kod, görsel, video, PDF) Apple Vision ile %100 çevrimdışı metin okuyup anında panoya kopyalayın.
- **Canlı HEX Renk Seçici (`C`):**
  - Herhangi bir yakalama ekranında sürüklemeden önce `C` tuşuna basarak — ya da doğrudan Renk Seçici'yi açarak — imleç altındaki `#RRGGBB` rengini kopyalayın.
- **Hızlı Önizleme Kartı ve Son Yakalamalar:**
  - Disk destekli sürükle-bırak önizleme kartı (RAM'de ham PNG tutulmaz); tek tıkla kopyala, Beautify, Sabitle, OCR ve Finder'da Göster eylemleri.
- **Çift Dilli Arayüz (`Oto | EN | TR`):**
  - macOS sistem dilini otomatik algılar (`tr` sistemlerde Türkçe, diğer tüm sistemlerde İngilizce) ve Ayarlar veya sağ-tık menüsünden uygulamayı yeniden başlatmadan anında `Oto`, `EN` ve `TR` arasında geçiş yapmanızı sağlar.
- **Özelleştirilebilir Genel Kısayollar:**
  - Çakışma kontrollü dahili Kısayol Düzenleyici; Carbon global kısayollarını kullanır (Erişilebilirlik izni gerektirmez).

---

## Klavye Kısayolları

### Genel Kısayollar (Ayarlardan Özelleştirilebilir)

| Kısayol | İşlem |
| :--- | :--- |
| `⌥⇧A` | Alan Yakala (etkileşimli katman) |
| `⌥⇧F` | Tam Ekran Yakala |
| `⌥⇧T` | Çevrimdışı OCR (Ekrandan Metin Kopyala) |

### Yakalama Katmanı İçinde

| Tuş | İşlem |
| :--- | :--- |
| `Space` | Akıllı Pencere Seçimi modunu aç/kapat (sürüklemeden önce) |
| `C` | İmleç altındaki canlı `#HEX` rengini kopyala (sürüklemeden önce) |
| `1` – `9` | Dikdörtgen, Elips, Ok, Kavisli Ok, Çizgi, Kalem, Fosforlu, Adım, Odak |
| `B` / `M` / `T` | Bulanıklaştır / Mozaik / Metin |
| `0` | Seç / Taşı / Boyutlandır aracı |
| `G` / `P` / `O` | Beautify Studio'da Aç / Ekrana Sabitle / Seçimde OCR Çalıştır |
| `⌘Z` / `⇧⌘Z` | Çizimi Geri Al / İleri Al |
| `Ok` / `⇧Ok` | Seçimi `1 px` / `10 px` kaydır |
| `Enter` / `⌘C` | Çizimli yakalamayı panoya kopyala |
| `⌘S` / `⇧⌘S` | Hızlı Kaydet / Farklı Kaydet |
| `Esc` | İptal et |

---

## Mimari

ShotLite, sıfır harici bağımlılıklı 3 hedefli temiz bir Swift Paketi olarak yapılandırılmıştır:

```text
ShotLite/
├── Package.swift                 # Swift 6.0 paketi (macOS 14+, 0 harici bağımlılık)
├── Sources/
│   ├── ShotLiteCore/             # Saf, birim testli motor (CoreGraphics/CoreText/ImageIO)
│   │   ├── AnnotationRenderer.swift
│   │   ├── Annotations.swift
│   │   ├── BeautifyRenderer.swift
│   │   ├── Geometry.swift
│   │   ├── HotKeySpec.swift
│   │   ├── ImageEncoder.swift    # PNG/JPEG + sıkıştırmasız "SLRW" ham BGRA IPC
│   │   ├── Localization.swift    # Eşzamanlılık güvenli Oto/EN/TR yerelleştirme
│   │   ├── MemoryStats.swift     # phys_footprint + malloc_zone_pressure_relief
│   │   └── PixelSampler.swift    # Sıfır kopya FastPixelSampler (~5 ns/piksel)
│   ├── ShotLite/                 # AppKit menü çubuğu UI, ScreenCaptureKit, katman ve HUD'lar
│   └── ShotLiteOCR/              # 94 KB izole Vision OCR yardımcı çalıştırılabilir dosyası
├── Tests/ShotLiteCoreTests/      # Swift Testing paketi (22 birim testi)
└── scripts/
    ├── test.sh                   # Hem Xcode hem bağımsız Command Line Tools ile çalışır
    └── build-app.sh              # Release derleme (CMO + dead_strip) ve .app paketleyici
```

---

## İndir ve Kur

### Seçenek 1: Hazır Sürümü İndir (Apple Silicon)

1. [**GitHub Releases**](https://github.com/projectartlist/ShotLite/releases/latest) sayfasından **`ShotLite-v1.4.0-macos-arm64.dmg`** (veya `.zip`) dosyasını indirin.
2. **ShotLite.app** uygulamasını `/Applications` klasörüne sürükleyin.
3. ShotLite şu an açık kaynak topluluk derlemesi (ad-hoc imzalı, Apple notarized değil) olduğu için ilk açılıştan önce macOS karantina özniteliğini bir kez temizleyin:
   ```bash
   xattr -cr /Applications/ShotLite.app
   open /Applications/ShotLite.app
   ```

> Intel Mac kullanıyorsanız veya yerelde kendiniz derlemek istiyorsanız aşağıdaki Seçenek 2'yi kullanabilirsiniz — sıfır harici bağımlılıkla derleme ~15 saniye sürer.

### Seçenek 2: Kaynaktan Derleme ve Kurulum

#### Gereksinimler

- **macOS 14.0 (Sonoma)** veya üzeri (Apple Silicon veya Intel)
- **Swift 6.0+** (Xcode 16+ veya Apple Command Line Tools)

#### 1. Klonla ve Testleri Çalıştır

```bash
git clone https://github.com/projectartlist/ShotLite.git
cd ShotLite
bash scripts/test.sh
```

#### 2. Derle ve `/Applications/ShotLite.app` Olarak Kur

```bash
bash scripts/build-app.sh --install
open /Applications/ShotLite.app
```

> **macOS Ekran Kaydı İzni:** İlk yakalamada macOS **Ekran ve Sistem Sesi Kaydı** izni isteyecektir (`Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Sesi Kaydı`). **ShotLite**'ı etkinleştirip uygulamayı bir kez yeniden başlatmanız yeterlidir. Genel kısayollar Carbon kullandığı için Erişilebilirlik izni gerektirmez.

#### Geliştiriciler İçin Derleme Seçenekleri

- `/Applications` altına kurmadan yalnız paket üretmek için:
  ```bash
  bash scripts/build-app.sh
  ```
  Çıktı `build/ShotLite.app` konumuna yazılır.
- Özel bundle kimliği veya imzalama kimliği ile derlemek için:
  ```bash
  SHOTLITE_BUNDLE_ID="com.yourname.ShotLite" SHOTLITE_SIGN_IDENTITY="-" bash scripts/build-app.sh
  ```

---

## Katkıda Bulunma

Katkılarınız memnuniyetle karşılanır! Başlamadan önce [CONTRIBUTING.md](CONTRIBUTING.md) dosyasına göz atın — ShotLite sıfır harici bağımlılık, sıfır derleyici uyarısı, sıkı boşta RAM / `0 KB IOSurface` disiplini ve kullanıcıya görünen tüm metinlerde tam İngilizce + Türkçe desteği ilkelerini korur.

## Lisans

MIT Lisansı — ayrıntılar için [LICENSE](LICENSE) dosyasına bakın.
