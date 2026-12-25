<div align="center">

# ShotLite

**macOS için yerel ekran yakalama, 60 FPS klip kaydedici, Önce / Sonra görsel fark stüdyosu, gizli veri kalkanı ve çevrimdışı OCR — boşta yalnızca 10.8 MB RAM.**

*Saf Swift 6 · AppKit · ScreenCaptureKit · Sıfır dış bağımlılık · 0 KB boşta `IOSurface` · ~3.1 MB `.app` paketi.*

[English](README.md) · **Türkçe** · [Web Sitesi](https://projectartlist.github.io/ShotLite/) · [Sürüm Notları](CHANGELOG.md) · [İndir (Releases)](https://github.com/projectartlist/ShotLite/releases/latest)

[![CI](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml/badge.svg)](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/projectartlist/ShotLite?color=0A84FF)](https://github.com/projectartlist/ShotLite/releases/latest)
![Platform](https://img.shields.io/badge/macOS-14.0%2B-161618?style=flat&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white)
![Idle RAM](https://img.shields.io/badge/Bo%C5%9Fta%20RAM-10.8%20MB-30D158?style=flat)
![Dependencies](https://img.shields.io/badge/Ba%C4%9F%C4%B1ml%C4%B1l%C4%B1k-0-2EA043?style=flat)
![Homebrew](https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&logo=homebrew&logoColor=white)
![License](https://img.shields.io/badge/Lisans-MIT-0A84FF?style=flat)

<br />

<img src="docs/assets/menubar-studio-tr.png" alt="ShotLite v1.6.0 Neutral Carbon Menü Çubuğu Stüdyosu — Yakala ve Ayarlar (Türkçe)" width="920" />

</div>

---

## Neden ShotLite?

Modern ekran yakalama araçları çoğunlukla iki uç arasında sıkışır: hafif araçlar yalnızca basit kırpma yapar; kapsamlı paketler ise gömülü tarayıcı motorları taşır, kapandıktan sonra bile bellekte onlarca megabayt sahipsiz GPU `IOSurface` tamponu bırakır veya Vision/CoreML modellerini sürekli RAM'de tutar.

**ShotLite**, yazılım geliştiriciler, tasarımcılar ve ürün ekipleri için eksiksiz bir görsel stüdyoyu — **etkileşimli yakalama, 60 FPS MP4/GIF klip kaydı, esnek 2-bölgeli Önce / Sonra piksel karşılaştırma, uzun sayfa (scrolling) birleştirme, tek tuşla gizli anahtar/PII maskeleme, kenar yakalayan piksel cetveli, hayalet referans şablonları (Ghost Pin), Güzelleştirme Stüdyosu ve çevrimdışı OCR + QR okuma** — Etkinlik Monitörü'nde neredeyse görünmez kalarak sunar.

| Ölçüt (Apple Silicon, macOS 26 `vmmap --summary` Canlı Ölçümü) | ShotLite v1.6.0 | Tipik Ağır / Electron Ekran Araçları |
| :--- | :---: | :---: |
| **Soğuk Boşta Fiziksel RAM** | **10.8 MB** (`11.2 MB` tepe) | 180 – 450 MB |
| **Boşta Tutulan `IOSurface` GPU Belleği** | **0 KB** | 20 – 120 MB |
| **Boşta Vision / OCR / QR Belleği** | **0 KB** (`116 KB` izole alt süreç) | 80 – 250 MB |
| **Derlenmiş Binary Boyutu (`arm64`, CMO + `dead_strip`)** | **1.4 MB** uygulama + **116 KB** OCR | 120 – 350 MB |
| **Üçüncü Parti Bağımlılık / Ağ İsteği** | **0 / 0** (%100 çevrimdışı ve yerel) | Chromium, Node, `ffmpeg`, telemetri SDK'ları |
| **Seçim Katmanı & Klip Hattı** | **120 FPS GPU `CAShapeLayer`** · **60 FPS H.264** | 30 – 60 FPS CPU yeniden çizim |

---

## Önce / Sonra Görsel Fark Stüdyosu (`1 → 2`)

Pull request incelemeleri, tasarım kalite kontrolü (QA) ve performans iyileştirmeleri için tasarlandı. Harici bir görsel editörü açmadan veya milimetrik hiza derdi yaşamadan herhangi iki ekran durumunu anında kıyaslayın.

<div align="center">
  <img src="docs/assets/before-after-showcase.png" alt="ShotLite Önce / Sonra Görsel Fark Stüdyosu — Bölünmüş Perde, Esnek 2. Adım HUD ve Piksel Farkı X-Ray" width="920" />
</div>

- **Tüm Monitörlerde Esnek 2 Adımlı Yakalama:**
  1. **Çerçeveyi Çek (`Çerçeveyi Taşı`):** İlk kareyi (`1/2 · Önce`) seçin; kod veya tasarım değişikliğinizi yapın. İsterseniz kesikli mavi çerçevenin üstündeki tutamaçtan çerçeveyi başka bir konuma ya da monitöre sürükleyip **Çerçeveyi Çek** düğmesine basın.
  2. **Tek Tık Kalıp Vizörü (`Alan Seç`):** **Alan Seç** düğmesiyle ekrandaki herhangi bir ikinci bölgeyi yakalayın. İmleci gezdirdiğinizde 1. kareyle birebir aynı boyutta kesikli kalıp vizörü görünür; tek tıkla aynı boyutta ikinci kareyi çekebilir veya serbestçe farklı boyutta yeni bir dikdörtgen çizebilirsiniz (en-boy oranı bozulmadan ortak tuvale oturtulur).
  3. **Pencereden Pencereye Kıyaslama (`Space`):** **Alan Seç** modunda `Space` tuşuna basarak iki ayrı pencereyi doğrudan karşılaştırın.
- **Otomatik `±10 px` Piksel Hizalama:** Hızlı 2B mutlak fark toplamı (SAD) hizalama motoru, el seçiminden kaynaklanan `1–10 px` kaymaları otomatik çakıştırır; değişmeyen kenarlarda sahte fark haleleri oluşmaz.
- **Bölünmüş Perde, Piksel Farkı X-Ray (`D`) ve PR Kartı (`⌘E`):**
  - 120 FPS akıcılıkta **Önce / Sonra** perdesini sürükleyin, **`D`** ile değişen pikselleri kırmızı X-Ray katmanında (`% değişim` rozetiyle) inceleyin veya **`⌘E`** ile GitHub PR, Linear ya da Slack'e yapıştırmaya hazır sunum kartını panoya kopyalayın.
  - Ekrana sabitlediğiniz herhangi bir Pin penceresinde **`⌘R`** tuşuna basarak aynı alanı yeniden çekip anında canlı Önce / Sonra karşılaştırmasına dönüştürebilirsiniz.

---

## Yerel 60 FPS Klip Kaydedici ve Geliştirici Araçları

<div align="center">
  <img src="docs/assets/clip-and-devtools-showcase.png" alt="ShotLite 60 FPS Klip Kaydedici, Gizli Veri Maskeleme ve Kenar Yakalayan Piksel Cetveli" width="920" />
</div>

### Yerel 60 FPS Stüdyo Klip Kaydedici (`MP4` ve `GIF89a`)
- **`ffmpeg` Gerektirmeyen Donanım Hattı:** **Klip Kaydet** modunda seçtiğiniz bölgeyi veya pencereyi (`Space`), `ScreenCaptureKit` (`SCStreamConfiguration.sourceRect`) donanım kırpması ve `AVAssetWriter` / `ImageIO` ile **60 FPS H.264 `.mp4`** veya döngüsel **`GIF89a` `.gif`** olarak kaydeder.
- **Canlı Tıklama Halkası & Gizlilik Korumalı Kısayol Rozeti:** Fare tıklamalarında çift halkalı dalga efekti ve yalnız gerçek komut kısayollarında (`⌘ K`, `⇧ ⌘ P`, `F5`) kısayol rozeti çizer. Düz metin yazımı, Türkçe/Avrupa klavye `Option + harf` sembolleri (`@`, `€`, `{`, `}`) ve macOS **Secure Event Input** şifre alanları kesin olarak filtrelenir; parola ve yazışmalar asla videoya sızmaz.
- **Anında Sürükle-Bırak Çıktı:** Kayıt biter bitmez sağ altta açılan Hızlı Önizleme kartından dosyayı doğrudan GitHub PR, Slack veya Finder'a sürükleyebilir ya da panoya kopyalayabilirsiniz.

### Tek Tuşla Gizli Anahtar & PII Maskeleme (`X`)
- **Çevrimdışı Sır & Kişisel Veri Tespiti (`PIIRedactor`):** Seçim ekranında **`X`** tuşuna bastığınızda kelime düzeyinde çevrimdışı Vision OCR, yapısal anahtar kalıpları ve Luhn kart doğrulaması çalışır.
- **Cerrahi Gaussian Bulanıklaştırma:** API anahtarlarını (`sk_live_...`, `ghp_...`, `AKIA...`, Slack/Google/Bearer belirteçleri), `.env` gizli atamalarını (`SECRET=`, `TOKEN=`, `PASSWORD=`, `API_KEY=`), JWT'leri, parolalı URL'leri, e-posta adreslerini, IBAN'ları, telefon numaralarını ve Luhn doğrulamalı kart numaralarını otomatik bulanıklaştırır; güvenli satırları (`NODE_ENV=production`, `PORT=8080`) ve örnek yer tutucuları (`example@example.com`, `YOUR_API_KEY`) olduğu gibi korur.
- **Proaktif Gizli Veri Kalkanı:** Ayarlar'da açıkken, maskelenmemiş bir yakalamada canlı anahtar tespit edilirse Hızlı Önizleme kartında koruyucu uyarı rozeti gösterir.

### Kenar Yakalayan Piksel ve Nokta Cetveli (`I`)
- **`< 0.05 ms` Sıfır-Kopya Işın Ölçümü (`PixelRuler`):** Yakalama ekranında **`I`** tuşuna basarak (veya menüden **Ekran Cetveli**ni açarak) sıfır-kopya `FastPixelSampler` tamponu üzerinde 4 yönlü kenar tespiti yapın.
- **Retina `px` ve Mantıksal `pt` Okuması:** Bileşen genişliklerini, yüksekliklerini ve boşluklarını canlı lazer kılavuzlarla ölçün; tıklayarak ölçüm etiketini ekran görüntüsüne kalıcı olarak damgalayın.

### Uzun Sayfa Yakalama (`Uzun Sayfa`)
- **Sabit Başlık Korumalı Dikey Birleştirme (`ScrollStitcher`):** Kaydırılabilir bir alanı seçip doğal hızda aşağı kaydırın (trackpad, fare tekerleği, `↓`, `Page Down` veya `Space`). ShotLite dikey hareketi 1B Rec.601 luma satır eşleştirmesiyle (`FastPixelSampler.sampleLumaRow`) izler, sabit üst/alt çubukları (sticky header/footer) ayıklar ve `18.000 px` yüksekliğe kadar kesintisiz tek görsel üretir.

### Çevrimdışı Metin (OCR) ve Akıllı QR / Barkod Okuyucu (`⌥⇧T` / `O`)
- **Sıfır Kalıcı Yapay Zeka Belleği:** `VNRecognizeTextRequest` ve `VNDetectBarcodesRequest` sorgularını **116 KB** boyutundaki bağımsız `ShotLiteOCR` yardımcı sürecinde, zlib sıkıştırmasız `"SLRW"` ham BGRA kanalı üzerinden paralel çalıştırır. Çok satırlı metinleri ve çözülen QR/barkod içeriklerini %100 çevrimdışı panoya kopyalar ve süreç anında kapanarak ana uygulamada **0 KB** Vision/CoreML belleği bırakır.

---

## Güzelleştirme Stüdyosu, Hayalet Referans Pinleri ve Çizim Araçları

<div align="center">
  <img src="docs/assets/beautify-showcase.png" alt="ShotLite Güzelleştirme Stüdyosu ve Apple Silicon Canlı Bellek Telemetrisi" width="920" />
</div>

### Stüdyo Güzelleştir (`G`) — %100 Yerel CoreGraphics
- **8 Stüdyo Arka Planı:** `Akıllı` (ekran görüntüsünden uyumlu renk paletini otomatik çıkarır), `Obsidyen`, `Tahoe`, `Gece`, `Gün Batımı`, `Zümrüt`, `Prizma` ve açık `Stüdyo` kağıt yüzeyi.
- **3 Çerçeve Stili & 4 En-Boy Oranı:** `Yalın`, `Cam` çerçeve ve yerel `macOS` trafik ışıklı pencere başlığı; `Oto`, `16:9`, `4:3` ve `1:1` oranları.
- **Akıcı Arka Plan Önizlemesi:** Kenar boşluğu, köşe yuvarlaklığı, çok katmanlı gölge derinliği ve önbellekli film grenini 60+ FPS akıcılıkta ayarlayıp tam çözünürlükte dışa aktarın.

### Ekrana Sabitleme (Pin) ve Hayalet Hizalama Şablonu (`P` / `L`)
- **Her Zaman Üstte Referans Kartları:** Kod parçalarını, tasarımları veya karşılaştırmaları tüm masaüstlerinin üzerinde tutun (`%25 – %400` yakınlaştırma, `Option + Sürükle` ile Finder/Slack/Figma'ya anında PNG aktarımı).
- **Yarı Saydam Hayalet Modu (`L`):** Pin saydamlığını düşürüp **`L`** tuşuna basarak tıklama geçiren (click-through) Hayalet Modu'nu açın; Figma tasarım şablonunun tam *altındaki* canlı arayüzü piksel pikseline kodlayıp menü çubuğundan tek tıkla kilidi açın.

### 14 Katman Aracı + Tam Geri Al / İleri Al (`⌘Z` / `⇧⌘Z`)
- **Çizim ve Vurgulama:** Dikdörtgen (`1`), Oval (`2`), Ok (`3`), Kavisli Bezier Ok (`4`), Çizgi (`5`), Kalem (`6`), Fosforlu Kalem (`7`), Numaralı Adım Rozeti (`8`), Odak Işığı (`9`), Sabit Noktalı Hızlı Bulanıklaştırma (`B`), Mozaik (`M`), Metin (`T`), Gizli Veri Maskeleme (`X`), Piksel Cetveli (`I`), Canlı `#HEX` Renk Seçici (`C`) ve Seç / Taşı / Boyutlandır (`0`).

---

## Klavye Kısayolları

### Genel Kısayollar (Ayarlar'dan Özelleştirilebilir)

| Kısayol | İşlem |
| :--- | :--- |
| `⌥⇧A` | Alan Yakala (120 FPS etkileşimli seçim katmanı) |
| `⌥⇧F` | Tam Ekran Yakala |
| `⌥⇧T` | Çevrimdışı Metin ve QR / Barkod Oku (OCR) |

### Yakalama Ekranı İçinde

| Tuş | İşlem |
| :--- | :--- |
| `Space` | Akıllı Pencere Seçimi (sürüklemeden önce, Klip veya 2. Adım seçiminde) |
| `C` | İmleç altındaki canlı `#HEX` rengini kopyala |
| `1` – `9` | Dikdörtgen, Oval, Ok, Kavisli Ok, Çizgi, Kalem, Fosforlu, Adım Rozeti, Odak Işığı |
| `B` / `M` / `T` | Bulanıklaştır / Mozaik / Metin |
| `X` | Seçim içindeki **Gizli Anahtarları & Kişisel Verileri Otomatik Maskele** |
| `I` | **Kenar Yakalayan Piksel Cetveli** (tıklayarak ölçümü damgala) |
| `0` | Çizimleri Seç / Taşı / Boyutlandır |
| `G` / `P` / `O` | **Stüdyo Güzelleştir** / **Ekrana Sabitle (Pin)** / **Metin & QR Kopyala (OCR)** |
| `⌘Z` / `⇧⌘Z` | Geri Al / İleri Al |
| `Ok` / `⇧Ok` | Seçimi `1 px` / `10 px` hassas kaydır |
| `Enter` / `⌘C` | Panoya kopyala (veya Klip / Uzun Sayfa modunu başlat-bitir) |
| `⌘S` / `⇧⌘S` | Hızlı Kaydet / Farklı Kaydet |
| `Esc` | İptal |

### Pin ve Önce / Sonra Karşılaştırma Penceresinde

| Tuş / Hareket | İşlem |
| :--- | :--- |
| `Perdeyi Sürükle` | Canlı **Önce / Sonra** bölünmüş perdeyi kaydır |
| `D` | **Piksel Farkı X-Ray** görünümünü aç/kapat (`% değişim` vurgusu) |
| `⌘E` | Stüdyo **Önce / Sonra Sunum Kartını** (PNG) panoya kopyala |
| `⌘R` | Sabitlenen alanı yeniden çekip canlı **Önce / Sonra** moduna geç |
| `L` | Tıklama geçiren **Hayalet Şablon (Ghost Mode)** kilidini aç |
| `Kaydır` / `⌥Kaydır` | Yakınlaştır (`%25 – %400`) / Saydamlığı ayarla (`%15 – %100`) |
| `⌥ + Sürükle` | Anında PNG dosyasını Finder, Slack, Figma veya GitHub'a sürükle |

---

## Mimari

ShotLite; sıfır dış bağımlılık, sıfır derleyici uyarısı ve sıkı bellek izolasyonuyla kurgulanmış 3 hedefli bir **Swift 6.0** paketidir:

```text
ShotLite/
├── Package.swift                            # Swift 6.0 (macOS 14+, 0 dış bağımlılık)
├── Sources/
│   ├── ShotLiteCore/                        # Saf, deterministik, birim testli çekirdek motor
│   │   ├── AnnotationRenderer.swift         # Sabit noktalı hızlı blur, vektörel çizim ve Retina çıktı
│   │   ├── Annotations.swift                # Değer tipli çizim modeli ve Geri/İleri Al geçmişi
│   │   ├── BeautifyRenderer.swift           # Akıllı palet çıkarıcı, çerçeveler ve önbellekli film greni
│   │   ├── Geometry.swift                   # Retina koordinat dönüşümleri ve manyetik hizalama
│   │   ├── HotKeySpec.swift                 # Carbon kısayol serileştirme ve tuş başlığı ayrıştırıcı
│   │   ├── ImageDiffEngine.swift            # ±10px 2B hizalama, X-Ray fark motoru ve PR sunum kartı
│   │   ├── ImageEncoder.swift               # PNG, JPEG, GIF89a ve sıfır-kopya "SLRW" ham BGRA IPC
│   │   ├── Localization.swift               # Kilit-güvenli, sıfır I/O çalışma zamanı yerelleştirme (Oto/EN/TR)
│   │   ├── MemoryStats.swift                # phys_footprint ölçümü ve malloc_zone_pressure_relief
│   │   ├── PIIRedactor.swift                # Kelime bazlı sır, API anahtarı, JWT, IBAN ve Luhn tespitçisi
│   │   ├── PixelRuler.swift                 # <0.05ms 4 yönlü kenar yakalayıcı piksel cetveli (px & pt)
│   │   ├── PixelSampler.swift               # Sıfır-kopya FastPixelSampler (~5ns/piksel) ve luma satırları
│   │   └── ScrollStitcher.swift             # Sabit başlık korumalı 1B luma dikey kare birleştirici
│   ├── ShotLite/                            # AppKit Neutral Carbon arayüzü, ScreenCaptureKit ve kaydediciler
│   └── ShotLiteOCR/                         # 116 KB izole Vision OCR + QR/Barkod yardımcı çalıştırılabilir dosyası
├── Tests/ShotLiteCoreTests/                 # 32 Swift Testing birim ve güvenlik regresyon testi
└── scripts/
    ├── test.sh                              # Tam test paketini çalıştırır (Xcode veya bağımsız CLT)
    └── build-app.sh                         # Release CMO + dead_strip derleyici ve .app paketleyici
```

---

## İndirme ve Kurulum

### Seçenek 1: Homebrew Cask (Önerilen — Apple Silicon)

Resmî [`projectartlist/homebrew-tap`](https://github.com/projectartlist/homebrew-tap) deposu üzerinden kurun (`ShotLite.app` paketini otomatik olarak `/Applications` klasörüne kurar ve macOS karantina bayrağını temizler):

```bash
brew tap projectartlist/tap
brew trust projectartlist/tap   # Homebrew 7+ sürümlerinde ilk seferde bir kez gerekir
brew install --cask projectartlist/tap/shotlite
```

### Seçenek 2: Hazır Kurulum Paketi (`.dmg` / `.zip`)

1. [**GitHub Releases**](https://github.com/projectartlist/ShotLite/releases/latest) sayfasından güncel **`ShotLite-v1.6.0-macos-arm64.dmg`** (veya `.zip`) dosyasını indirin.
2. **`ShotLite.app`** uygulamasını `/Applications` klasörüne sürükleyin.
3. Açık kaynak topluluk derlemesi ad-hoc imzalı olduğu için ilk açılıştan önce karantina bayrağını bir kez temizleyin:
   ```bash
   xattr -cr /Applications/ShotLite.app
   open /Applications/ShotLite.app
   ```

### Seçenek 3: Kaynak Koddan Derleme (~15 Saniye, Sıfır Bağımlılık)

**Gereksinimler:** macOS 14.0+ (Apple Silicon veya Intel) ve Swift 6.0+ (Xcode 16+ veya Apple Command Line Tools).

```bash
git clone https://github.com/projectartlist/ShotLite.git
cd ShotLite

# 1. Tüm 32 birim ve güvenlik testini çalıştır
bash scripts/test.sh

# 2. Optimize release paketini (CMO + dead_strip) derle ve /Applications içine kur
bash scripts/build-app.sh --install
open /Applications/ShotLite.app
```

> **İzinler:** İlk yakalamada macOS bir kez **Ekran ve Sistem Sesi Kaydı** izni ister (`Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Sesi Kaydı`). Genel kısayollar yerel Carbon API'sini kullanır ve **Erişilebilirlik (Accessibility)** izni gerektirmez.

---

## Katkıda Bulunma

Katkılarınızı memnuniyetle bekliyoruz! Pull request açmadan önce lütfen [CONTRIBUTING.md](CONTRIBUTING.md) belgesini okuyun — ShotLite; **sıfır dış bağımlılık**, **sıfır derleyici uyarısı**, **`0 KB` boşta `IOSurface` sızıntısı** ve **tam İngilizce + Türkçe (`L10n`) dil eşitliği** kurallarını korur.

## Lisans

[MIT Lisansı](LICENSE) altında yayınlanmıştır.
