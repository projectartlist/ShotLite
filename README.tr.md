<div align="center">

# ShotLite

**Donanım sınırında yerel macOS ekran stüdyosu — 10.9 MB boşta RAM, 180.3 FPS SIMD4 NEON Beautify, +1.36 MB sıfır-tuval Streaming PNG, 9.1× 4K Pin Vault, Apple Silicon Metal Compute GIF ve %100 Display P3.**

*Saf Swift 6 · AppKit · ScreenCaptureKit · Metal · ARM64 NEON · XNU `mmap`/`munmap` · Sıfır dış bağımlılık · 0 KB boşta `IOSurface` · 3.3 MB `.app` paketi.*

[English](README.md) · **Türkçe** · [Etkileşimli Benchmark Sitesi](https://projectartlist.github.io/ShotLite/) · [Sürüm Notları](CHANGELOG.md) · [İndir (Releases)](https://github.com/projectartlist/ShotLite/releases/latest)

[![CI](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml/badge.svg)](https://github.com/projectartlist/ShotLite/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/projectartlist/ShotLite?color=0A84FF)](https://github.com/projectartlist/ShotLite/releases/latest)
![Platform](https://img.shields.io/badge/macOS-14.0%2B-161618?style=flat&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?style=flat&logo=swift&logoColor=white)
![Idle RAM](https://img.shields.io/badge/Bo%C5%9Fta%20RAM-10.9%20MB-30D158?style=flat)
![Beautify](https://img.shields.io/badge/SIMD4%20Beautify-180.3%20FPS-0A84FF?style=flat)
![Color](https://img.shields.io/badge/Renk-Display%20P3%20%25100-BF5AF2?style=flat)
![Dependencies](https://img.shields.io/badge/Ba%C4%9F%C4%B1ml%C4%B1l%C4%B1k-0-2EA043?style=flat)
![Homebrew](https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&logo=homebrew&logoColor=white)
![License](https://img.shields.io/badge/Lisans-MIT-0A84FF?style=flat)

<br />

<img src="docs/assets/menubar-studio-tr.png" alt="ShotLite Neutral Carbon Menü Çubuğu Stüdyosu — Yakala ve Ayarlar (Türkçe)" width="920" />

</div>

---

## Donanım Sınırı Benchmark Karşılaştırması

Çoğu macOS ekran yakalama aracı sizi iki kötü seçenek arasında bırakır: hafif araçlar yalnız basit kırpma sunar; kapsamlı paketler ise 500 MB'a varan Electron/Chromium tarayıcı motoru taşır, WindowServer içinde onlarca megabayt sahipsiz GPU `IOSurface` sızdırır, uzun sayfa çıktısında 240+ MB tuval şişirir veya geniş renk gamını sRGB'ye kırpar.

**ShotLite**, doğrudan Apple Silicon donanım sınırına göre yazılmıştır — **XNU `mmap`/`munmap` sanal sayfaları, 4-genişlikli ARM64 SIMD4 NEON vektör matematiği, Apple GPU Unified-Memory Metal Compute shader'ları ve 64-bit SWAR piksel taraması** — eksiksiz görsel stüdyoyu **10.9 MB** soğuk boşta RAM içinde çalıştırır.

| Doğrulanmış Apple Silicon Ölçümü (macOS 26 · `vmmap --summary` & Canlı Hatlar) | ShotLite (Donanım Sınırı Motoru) | Tipik Electron / Ağır Ekran Aracı | Kazanç |
| :--- | :---: | :---: | :---: |
| **Soğuk Boşta Fiziksel RAM** *(0 KB `IOSurface`, sıfır SF Symbol açılışı)* | **10.9 MB** | 180 – 500 MB *(+20–120 MB GPU)* | **45×'e kadar az** |
| **SIMD4 NEON Beautify Önizleme** *(120Hz ProMotion 8.33 ms bütçesinden hızlı)* | **5.55 ms** (**180.3 FPS**) | 40 – 70 ms (< 25 FPS CPU/CI) | **> 120Hz ProMotion** |
| **Retina Analitik `glassBezel` Çıktı** *(satır içi SDF, 0 KB kırpma maskesi)* | **22.23 ms** (Tam 2× Retina) | 90 – 250 ms | **4–10× hızlı** |
| **Uzun Sayfa PNG (`2560 × 12.200 px` · 125 MB ham)** — `StreamingPNGEncoder` | **+1.36 MB** kodlayıcı RAM | ~240 MB (`CGImage` + `ImageIO`) | **~150× düşük tepe** |
| **10 × 4K Sabit Pin (`331.8 MB` ham)** — `LosslessPinVault` | **36.64 MB** (**3.66 MB / pin**) | 331.8+ MB (ham bitmap) | **9.1× az RAM** |
| **Sabit Görsel Sürükle / Kopyala Gecikmesi** *(kayıpsız Display P3 PNG)* | **< 0.001 ms** (yeniden kodlama yok) | 80 – 350 ms kodlama beklemesi | **Anlık** |
| **GIF89a Kodlama Motoru** *(Metal shader + 4-slot asenkron halka)* | **Metal Compute** · **200 FPS** durağan atlama | 15 – 30 FPS CPU / `ffmpeg` | **Sıfır-kopya GPU** |
| **Yakalama Sonrası Bellek İadesi** *(XNU `DirectPageMemory`)* | **Anında %100 `munmap`** (`0 KB` artık) | `libmalloc` / JS yığın tutumu | **Sıfır sızıntı** |
| **Renk Hattı ve Gam Doğruluğu** | **%100 Kayıpsız Display P3** (`iCCP`) | sRGB kırpması / solma | **Bit-birebir P3** |
| **Kurulum Boyutu ve Bağımlılıklar** | **1.7 MB** uygulama + **119 KB** OCR (**0 bağ.**) | 150 – 350 MB (Chromium, Node, `ffmpeg`) | **~100× küçük** |

---

## Donanım Sınırı Motor Mimarisi

```mermaid
flowchart LR
    SC["ScreenCaptureKit<br/>Donanım sourceRect · Display P3"] --> DPM["DirectPageMemory<br/>XNU mmap / munmap · %100 İade"]

    DPM --> PNG["StreamingPNGEncoder<br/>+1.36 MB RAM · 2-Satır Paeth<br/>Display P3 iCCP + @2x pHYs"]
    DPM --> VAULT["LosslessPinVault<br/>10× 4K yalnız 36.64 MB (9.1×)<br/>&lt;0.001 ms Kayıpsız PNG Sürükleme"]
    DPM --> NEON["BeautifyRenderer<br/>SIMD4 NEON fastErf4 · 5.55 ms (180.3 FPS)<br/>22.23 ms Analitik glassBezel"]
    DPM --> GIF["FastGIFEncoder<br/>4-Slot Paylaşımlı Halka · SWAR 200 FPS Atlama<br/>Metal quantize_gif_subrect · 12-bit LZW"]
    DPM --> OCR["ShotLiteOCR (119 KB)<br/>Zlib'siz SLRW IPC · 0 KB Boşta ML RAM"]
```

### Altı Donanım Sınırı Mühendislik Kararı

1. **10.9 MB Soğuk Boşta RAM · `0 KB` `IOSurface` · Sıfır SF Symbol Açılışı:**
   ShotLite soğuk açılışta menü çubuğu simgesini saf prosedürel `NSBezierPath` ile çizer; böylece macOS CoreUI SF Symbol kataloğunu hiç belleğe yüklemez. Kapanan her geçici kaplama, HUD ve pin penceresi `NSWindow.releaseBackingStoreAndClose()` + `malloc_zone_pressure_relief` çalıştırarak boşta GPU `IOSurface` kullanımını **`0 KB`** düzeyine indirir.
2. **XNU `DirectPageMemory` (`mmap` / `munmap`) — Anında %100 Bellek İadesi:**
   `libmalloc` ile ayrılan çok megabaytlı görüntü tamponları `free()` sonrasında bile `MALLOC_LARGE_CACHE` / `xzone` önbelleğinde kalır ve `phys_footprint` hesabından düşmez. `DirectPageBuffer` doğrudan sayfa hizalı anonim XNU sanal bellek haritaları (`mmap(MAP_PRIVATE | MAP_ANON)`) açar, `CGImage`, `Data` ve Unified-Memory `MTLBuffer(bytesNoCopy:)` katmanlarına **sıfır bayt kopyasıyla** devreder ve son referans düştüğü mikrosaniyede **`munmap`** çağırarak kirli fiziksel RAM'in **%100'ünü anında XNU çekirdeğine iade eder**.
3. **Sıfır-Tuval `StreamingPNGEncoder` (`+1.36 MB` vs `~240 MB` Tepe — ~150× Daha Düşük RAM):**
   `2560 × 12.200 px` (`125 MB` ham) uzun Retina ekran görüntüsünü standart CoreGraphics + `ImageIO` ile kaydetmek tüm ham tuvali ve kodlayıcı yığınlarını bellekte açar (`~240 MB` tepe). `StreamingPNGEncoder`; `IHDR`, Display P3 `iCCP`, `@2x` Retina `pHYs` (144 DPI), `/usr/lib/libz.dylib` üzerinden adaptif `Sub`/`Up`/`Paeth` filtreli `IDAT` ve `IEND` bloklarını `< 120 KB` dönen 2-satırlık tamponla **satır satır** akıtır — yalnızca **`+1.36 MB`** kodlayıcı RAM'i harcar.
4. **`LosslessPinVault` — 10 × 4K Pin (`331.8 MB` Ham) Yalnız `36.64 MB` RAM'de (`9.1×` Kazanç):**
   Ekrana sabitlenen büyük görseller kayıpsız Display P3 PNG baytları olarak kasada sıkıştırılır, ekranda 1:1 keskin Retina `DirectPageCanvas` önizlemesi tutulur ve dev ham 4K bitmap anında `munmap` edilir (`3.66 MB / pin`). `Option + Sürükle` ve kopyalamada kayıpsız PNG verisi yeniden kodlama olmadan **`< 0.001 ms`** içinde teslim edilir; yakınlaştırma (`> 1.05×`) veya Önce/Sonra fark analizi istendiğinde tam çözünürlüklü tuval anında açılır.
5. **180.3 FPS SIMD4 NEON `BeautifyRenderer` (`5.55 ms` Önizleme · `22.23 ms` Retina `glassBezel`):**
   Ağır çok geçişli CoreImage/CPU blur katmanları yerine 4-genişlikli ARM64 NEON vektörlü `fastErf4(SIMD4<Float>)` analitik Gaussian gölge motoru (sıfır `exp()`, sıfır dal) ve satır içi alt-piksel SDF buzlu `glassBezel` çerçeve (`0 KB` kırpma maskesi) kullanılır — **`5.55 ms` (`180.3 FPS`)** canlı önizleme (120Hz ProMotion'ın `8.33 ms` bütçesinin çok altında) ve **`22.23 ms`** tam 2× Retina Display P3 çıktı üretir.
6. **Apple Silicon Metal Compute GIF Shader (`FastGIFEncoder`) + 4-Slot Halka + 200 FPS Atlama:**
   `SCStream` kareleri sıfır CPU↔GPU kopyasıyla doğrudan Unified Memory (`MTLResourceStorageModeShared`) içindeki **4-slot asenkron üretici-tüketici halkasına** yazar (`~0.15 ms` devir). 64-bit SWAR fark tarayıcı durağan kareleri **200 FPS** hızında sıfır işle atlar; değişen alt dikdörtgenlerde `quantize_gif_subrect` Metal Compute shader'ı (Xiaolin Wu 3B RGB555 LUT + delta şeffaflık + `4×4` Bayer mikro-dither) çalışırken `O(1)` 12-bit LZW doğrudan diske akar.

---

## Önce / Sonra Görsel Fark Stüdyosu (`1 → 2`)

Pull request incelemeleri, tasarım kalite kontrolü (QA) ve performans doğrulaması için tasarlandı. Harici bir görsel editörü açmadan veya milimetrik hiza derdi yaşamadan herhangi iki ekran durumunu anında kıyaslayın.

<div align="center">
  <img src="docs/assets/before-after-showcase.png" alt="ShotLite Önce / Sonra Görsel Fark Stüdyosu — Bölünmüş Perde, Esnek 2. Adım HUD ve Piksel Farkı X-Ray" width="920" />
</div>

- **Tüm Monitörlerde Esnek 2 Adımlı Yakalama:**
  1. **Çerçeveyi Çek (`Çerçeveyi Taşı`):** İlk kareyi (`1/2 · Önce`) seçin; kod veya tasarım değişikliğinizi yapın. İsterseniz kesikli çerçevenin tutamacından başka bir konuma ya da monitöre sürükleyip **Çerçeveyi Çek** düğmesine basın.
  2. **Tek Tık Kalıp Vizörü (`Alan Seç`):** **Alan Seç** ile ekrandaki herhangi bir ikinci bölgeyi yakalayın. İmleci gezdirdiğinizde 1. kareyle birebir aynı boyutta kesikli kalıp vizörü görünür; tek tıkla aynı boyutta ikinci kareyi çekebilir veya serbestçe farklı boyutta yeni bir alan seçebilirsiniz.
  3. **Pencereden Pencereye Kıyaslama (`Space`):** **Alan Seç** modunda `Space` tuşuna basarak iki ayrı pencereyi doğrudan karşılaştırın.
- **Otomatik `±10 px` 64-bit SWAR Piksel Hizalama:** El seçiminden kaynaklanan `1–10 px` kaymaları otomatik çakıştırır; değişmeyen kenarlarda sahte fark haleleri oluşmaz.
- **120Hz ProMotion Bölünmüş Perde, X-Ray (`D`) ve Display P3 PR Kartı (`⌘E`):**
  - 120Hz akıcılıkta **Önce / Sonra** perdesini sürükleyin, **`D`** ile değişen pikselleri kırmızı X-Ray katmanında (`% değişim` rozetiyle) inceleyin veya **`⌘E`** ile GitHub PR, Linear ya da Slack'e yapıştırmaya hazır Display P3 sunum kartını panoya kopyalayın.
  - Ekrana sabitlediğiniz herhangi bir Pin penceresinde **`⌘R`** tuşuna basarak aynı alanı yeniden çekip anında canlı Önce / Sonra karşılaştırmasına dönüştürebilirsiniz.

---

## Yerel 60 FPS Klip Kaydedici ve Geliştirici Araçları

<div align="center">
  <img src="docs/assets/clip-and-devtools-showcase.png" alt="ShotLite 60 FPS Klip Kaydedici, Gizli Veri Maskeleme ve Kenar Yakalayan Piksel Cetveli" width="920" />
</div>

### Yerel 60 FPS H.264 & Metal Compute GIF Kaydedici (`MP4` ve `GIF89a`)
- **`ffmpeg` Gerektirmeyen Donanım Hattı:** **Klip Kaydet** modunda seçtiğiniz bölgeyi veya pencereyi (`Space`), `ScreenCaptureKit` (`SCStreamConfiguration.sourceRect`) donanım kırpmasıyla **60 FPS H.264 `.mp4`** veya Apple Silicon Metal Compute shader + 4-slot halka + 200 FPS durağan kare atlamalı **`GIF89a` `.gif`** olarak kaydeder.
- **Canlı Tıklama Halkası & Gizlilik Korumalı Kısayol Rozeti:** Fare tıklamalarında çift halkalı dalga efekti ve yalnız gerçek komut kısayollarında (`⌘ K`, `⇧ ⌘ P`, `F5`) kısayol rozeti çizer. Düz metin yazımı, Türkçe/Avrupa klavye `Option + harf` sembolleri (`@`, `€`, `{`, `}`) ve macOS **Secure Event Input** şifre alanları kesin olarak filtrelenir.
- **Anında Sürükle-Bırak Çıktı:** Kayıt biter bitmez sağ altta açılan Hızlı Önizleme kartından dosyayı doğrudan GitHub PR, Slack veya Finder'a sürükleyebilir ya da panoya kopyalayabilirsiniz.

### Tek Tuşla Gizli Anahtar & PII Maskeleme (`X`)
- **Çevrimdışı Sır & Kişisel Veri Tespiti (`PIIRedactor`):** Seçim ekranında **`X`** tuşuna bastığınızda kelime düzeyinde çevrimdışı Vision OCR, yapısal anahtar kalıpları ve Luhn kart doğrulaması çalışır.
- **Cerrahi Gaussian Bulanıklaştırma:** API anahtarlarını (`sk_live_...`, `ghp_...`, `AKIA...`, Slack/Google/Bearer belirteçleri), `.env` gizli atamalarını (`SECRET=`, `TOKEN=`, `PASSWORD=`, `API_KEY=`), JWT'leri, parolalı URL'leri, e-posta adreslerini, IBAN'ları, telefon numaralarını ve Luhn doğrulamalı kart numaralarını otomatik bulanıklaştırır; güvenli satırları (`NODE_ENV=production`, `PORT=8080`) ve örnek yer tutucuları olduğu gibi korur.
- **Proaktif Gizli Veri Kalkanı:** Ayarlar'da açıkken, maskelenmemiş bir yakalamada canlı anahtar tespit edilirse Hızlı Önizleme kartında koruyucu uyarı rozeti gösterir.

### 64-bit SWAR Kenar Yakalayan Piksel ve Nokta Cetveli (`I`)
- **`< 0.05 ms` Sıfır-Kopya Işın Ölçümü (`PixelRuler`):** Yakalama ekranında **`I`** tuşuna basarak (veya menüden **Ekran Cetveli**ni açarak) sıfır-kopya `FastPixelSampler` tamponu üzerinde 4 yönlü 64-bit SWAR kenar tespiti yapın; tıklayarak Retina `px` / mantıksal `pt` ölçüm etiketini kalıcı olarak damgalayın.

### Sıfır-Tuval Uzun Sayfa Yakalama (`Uzun Sayfa`)
- **Sabit Başlık Korumalı Dikey Birleştirme (`ScrollStitcher` + `StreamingPNGEncoder`):** Kaydırılabilir bir alanı seçip doğal hızda aşağı kaydırın. ShotLite 1B Rec.601 luma satır eşleştirmesiyle sabit üst/alt çubukları ayıklar ve `2560 × 12.200 px` (`125 MB` ham) uzun sayfayı yalnızca **`+1.36 MB`** kodlayıcı RAM'iyle kayıpsız Display P3 PNG olarak kaydeder.

### Çevrimdışı Metin (OCR) ve Akıllı QR / Barkod Okuyucu (`⌥⇧T` / `O`)
- **Sıfır Kalıcı Yapay Zeka Belleği (`119 KB` İzole Yardımcı):** `VNRecognizeTextRequest` ve `VNDetectBarcodesRequest` sorgularını bağımsız `ShotLiteOCR` sürecinde, zlib'siz `"SLRW"` ham BGRA kanalı / sıfır-RAM dosya aktarımıyla paralel çalıştırır. Süreç bitince ana uygulamada **`0 KB`** Vision/CoreML belleği kalır.

---

## Beautify Stüdyosu, `LosslessPinVault` ve Çizim Araçları

<div align="center">
  <img src="docs/assets/beautify-showcase.png" alt="ShotLite Güzelleştirme Stüdyosu ve Apple Silicon Canlı Bellek Telemetrisi" width="920" />
</div>

### 180.3 FPS SIMD4 NEON Stüdyo Güzelleştir (`G`)
- **8 Stüdyo Arka Planı:** `Akıllı` (Display P3 uyumlu renk paletini görselden otomatik çıkarır), `Obsidyen`, `Tahoe`, `Gece`, `Gün Batımı`, `Zümrüt`, `Prizma` ve açık `Stüdyo` kağıt yüzeyi.
- **3 Çerçeve Stili & 4 En-Boy Oranı:** `Yalın`, analitik SDF buzlu `Cam` (`glassBezel` — `0 KB` kırpma maskesi) ve yerel `macOS` trafik ışıklı pencere başlığı; `Oto`, `16:9`, `4:3` ve `1:1` oranları.
- **120Hz ProMotion Üstü Akıcılık:** Kenar boşluğu, köşe yuvarlaklığı, çok katmanlı analitik Gaussian gölge ve önbellekli film grenini **`5.55 ms` (`180.3 FPS`)** hızında ayarlayın; **`22.23 ms`** içinde tam 2× Retina Display P3 çıktı alın.

### `LosslessPinVault` Referans Pinleri ve Hayalet Şablon (`P` / `L`)
- **10 × 4K Pin Yalnız `36.64 MB` RAM'de:** Kod parçalarını veya Figma tasarımlarını tüm masaüstlerinin üzerinde sabitleyin (`3.66 MB / pin`, `9.1×` kazanç); `Option + Sürükle` ile kayıpsız Display P3 PNG dosyasını **`< 0.001 ms`** içinde Finder, Slack, Figma veya GitHub'a bırakın.
- **Yarı Saydam Hayalet Modu (`L`):** Pin saydamlığını düşürüp **`L`** tuşuna basarak tıklama geçiren Hayalet Modu'nu açın; tasarım şablonunun tam *altındaki* canlı arayüzü piksel pikseline kodlayın.

### 14 Katman Aracı + Tam Geri Al / İleri Al (`⌘Z` / `⇧⌘Z`)
- Dikdörtgen (`1`), Oval (`2`), Ok (`3`), Kavisli Bezier Ok (`4`), Çizgi (`5`), Kalem (`6`), Fosforlu Kalem (`7`), Numaralı Adım Rozeti (`8`), Odak Işığı (`9`), Sabit Noktalı Hızlı Bulanıklaştırma (`B`), Mozaik (`M`), Metin (`T`), Gizli Veri Maskeleme (`X`), Piksel Cetveli (`I`), Canlı `#HEX` Renk Seçici (`C`) ve Seç / Taşı / Boyutlandır (`0`).

---

## Klavye Kısayolları

### Genel Kısayollar (Ayarlar'dan Özelleştirilebilir)

| Kısayol | İşlem |
| :--- | :--- |
| `⌥⇧A` | Alan Yakala (120Hz ProMotion etkileşimli seçim katmanı) |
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
| `I` | **64-bit SWAR Kenar Yakalayan Piksel Cetveli** (tıklayarak ölçümü damgala) |
| `0` | Çizimleri Seç / Taşı / Boyutlandır |
| `G` / `P` / `O` | **Stüdyo Güzelleştir** / **Ekrana Sabitle (`LosslessPinVault`)** / **Metin & QR Kopyala (OCR)** |
| `⌘Z` / `⇧⌘Z` | Geri Al / İleri Al |
| `Ok` / `⇧Ok` | Seçimi `1 px` / `10 px` hassas kaydır |
| `Enter` / `⌘C` | Display P3 çıktısını panoya kopyala (veya Klip / Uzun Sayfa başlat-bitir) |
| `⌘S` / `⇧⌘S` | Hızlı Kaydet / Farklı Kaydet |
| `Esc` | İptal |

### Pin ve Önce / Sonra Karşılaştırma Penceresinde

| Tuş / Hareket | İşlem |
| :--- | :--- |
| `Perdeyi Sürükle` | Canlı 120Hz **Önce / Sonra** bölünmüş perdeyi kaydır |
| `D` | **Piksel Farkı X-Ray** görünümünü aç/kapat (`% değişim` vurgusu) |
| `⌘E` | Stüdyo **Önce / Sonra Sunum Kartını** (Display P3 PNG) panoya kopyala |
| `⌘R` | Sabitlenen alanı yeniden çekip canlı **Önce / Sonra** moduna geç |
| `L` | Tıklama geçiren **Hayalet Şablon (Ghost Mode)** kilidini aç |
| `Kaydır` / `⌥Kaydır` | Yakınlaştır (`%25 – %400`) / Saydamlığı ayarla (`%15 – %100`) |
| `⌥ + Sürükle` | `< 0.001 ms` içinde kayıpsız PNG dosyasını Finder, Slack, Figma veya GitHub'a sürükle |

---

## Proje Yapısı

ShotLite; sıfır dış bağımlılık, sıfır derleyici uyarısı ve sıkı XNU sayfa izolasyonuyla kurgulanmış 3 hedefli bir **Swift 6.0** paketidir:

```text
ShotLite/
├── Package.swift                            # Swift 6.0 (macOS 14+, 0 dış bağımlılık)
├── Sources/
│   ├── ShotLiteCore/                        # Saf, deterministik, birim testli donanım sınırı motoru
│   │   ├── AnnotationRenderer.swift         # Sabit noktalı hızlı blur, vektörel çizim ve Display P3 çıktı
│   │   ├── Annotations.swift                # Değer tipli çizim modeli ve Geri/İleri Al geçmişi
│   │   ├── BeautifyRenderer.swift           # SIMD4 NEON fastErf4 gölge (5.55 ms) & analitik glassBezel
│   │   ├── DirectPageMemory.swift           # XNU mmap/munmap anonim VM tamponları (%100 RAM iadesi)
│   │   ├── FastGIFEncoder.swift             # Metal Compute GIF shader, 4-slot halka & 200 FPS atlama
│   │   ├── Geometry.swift                   # Retina koordinat dönüşümleri ve manyetik hizalama
│   │   ├── HotKeySpec.swift                 # Carbon kısayol serileştirme ve tuş başlığı ayrıştırıcı
│   │   ├── ImageDiffEngine.swift            # 64-bit SWAR ±10px hizalama, X-Ray ve Display P3 PR kartı
│   │   ├── ImageEncoder.swift               # Display P3 renk hattı, JPEG ve sıfır-kopya SLRW IPC
│   │   ├── Localization.swift               # Kilit-güvenli, sıfır I/O yerelleştirme (Oto/EN/TR)
│   │   ├── LosslessPinVault.swift           # 9.1× sıkıştırmalı 4K pin kasası (<0.001 ms PNG sürükleme)
│   │   ├── MemoryStats.swift                # phys_footprint ölçümü ve malloc_zone_pressure_relief
│   │   ├── PIIRedactor.swift                # Kelime bazlı sır, API anahtarı, JWT, IBAN ve Luhn tespitçisi
│   │   ├── PixelRuler.swift                 # <0.05 ms 64-bit SWAR 4 yönlü kenar cetveli (px & pt)
│   │   ├── PixelSampler.swift               # Sıfır-kopya FastPixelSampler (~5 ns/px) ve luma satırları
│   │   ├── ScrollStitcher.swift             # Sabit başlık korumalı 1B luma dikey kare birleştirici
│   │   └── StreamingPNGEncoder.swift        # Sıfır-tuval Display P3 akışlı PNG (+1.36 MB kodlayıcı RAM)
│   ├── ShotLite/                            # AppKit Neutral Carbon arayüzü, sıfır-SF-Symbol açılış & kaydediciler
│   └── ShotLiteOCR/                         # 119 KB izole Vision OCR + QR/Barkod yardımcı dosyası
├── Tests/ShotLiteCoreTests/                 # 44 Swift Testing birim, bellek ve güvenlik regresyon testi
├── site/                                    # Etkileşimli EN/TR Donanım Sınırı Benchmark sitesi (GitHub Pages)
└── scripts/
    ├── test.sh                              # 44 testlik tam paketi çalıştırır (Xcode veya bağımsız CLT)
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

### Seçenek 2: En Güncel Donanım Sınırı Motorunu Kaynak Koddan Derleme (~15 Saniye)

**Gereksinimler:** macOS 14.0+ (Apple Silicon veya Intel) ve Swift 6.0+ (Xcode 16+ veya Apple Command Line Tools).

```bash
git clone https://github.com/projectartlist/ShotLite.git
cd ShotLite

# 1. Tüm 44 birim, bellek ve güvenlik testini çalıştır
bash scripts/test.sh

# 2. Optimize release paketini (CMO + dead_strip) derle ve /Applications içine kur
bash scripts/build-app.sh --install
open /Applications/ShotLite.app
```

### Seçenek 3: Hazır Kurulum Paketi (`.dmg` / `.zip`)

1. [**GitHub Releases**](https://github.com/projectartlist/ShotLite/releases/latest) sayfasından son sürümü indirin.
2. **`ShotLite.app`** uygulamasını `/Applications` klasörüne sürükleyin.
3. Topluluk derlemesi ad-hoc imzalı olduğu için ilk açılıştan önce karantina bayrağını bir kez temizleyin:
   ```bash
   xattr -cr /Applications/ShotLite.app
   open /Applications/ShotLite.app
   ```

> **İzinler:** İlk yakalamada macOS bir kez **Ekran ve Sistem Sesi Kaydı** izni ister (`Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Sesi Kaydı`). Genel kısayollar yerel Carbon API'sini kullanır ve **Erişilebilirlik (Accessibility)** izni gerektirmez.

---

## Katkıda Bulunma

Katkılarınızı memnuniyetle bekliyoruz! Pull request açmadan önce lütfen [CONTRIBUTING.md](CONTRIBUTING.md) belgesini okuyun — ShotLite; **sıfır dış bağımlılık**, **sıfır derleyici uyarısı**, **`0 KB` boşta `IOSurface` sızıntısı**, **%100 Display P3 renk doğruluğu** ve **tam İngilizce + Türkçe (`L10n`) dil eşitliği** kurallarını korur.

## Lisans

[MIT Lisansı](LICENSE) altında yayınlanmıştır.
