(() => {
  const copyStrings = {
    en: {
      skipLink: "Skip to content",
      navBench: "Hardware Lab",
      navArch: "Architecture",
      navDiff: "Before / After",
      navFeatures: "Studio",
      navInstall: "Install",
      headerDownload: "Download",
      eyebrow: "Apple Silicon Hardware-Limit Engine · Swift 6 · Metal · NEON · XNU mmap",
      heroTitle:
        'macOS screen studio at the <span class="title-chrome">hardware limit</span>.<br /><span class="title-emerald">10.9 MB</span> idle RAM.',
      heroLead:
        "Engineered directly on Apple Silicon primitives — 0 KB idle IOSurface, 180.3 FPS SIMD4 NEON Beautify, +1.36 MB zero-canvas Streaming PNG, 9.1× 4K LosslessPinVault, Metal Compute GIF, and 100% Display P3 color fidelity.",
      ctaDownload: "Download for macOS",
      ctaBench: "Launch Benchmark Lab",
      heroSubnote:
        "macOS 14.0+ · Apple Silicon · 1.7 MB binary · 44 verified tests · 0 dependencies · MIT Open Source",
      stat1Label: "Cold Idle Physical RAM",
      stat1Meta: "0 KB IOSurface · 0 SF Symbol cold launch",
      stat2Label: "SIMD4 NEON Beautify",
      stat2Meta: ">120Hz ProMotion · 22.23 ms glassBezel 2×",
      stat3Label: "Zero-Canvas Streaming PNG",
      stat3Meta: "2560×12200 px (125 MB raw) vs ~240 MB peak",
      stat4Label: "10× 4K LosslessPinVault",
      stat4Meta: "3.66 MB/pin · <0.001 ms lossless PNG drag",

      benchKicker: "Interactive Telemetry · Apple Silicon",
      benchTitle: "Hardware-Limit Benchmark Lab",
      benchDesc:
        "Every claim backed by live Apple Silicon measurements. Switch subsystems, slide 4K pin counts, inspect 120Hz ProMotion frame pacing, and fire a real XNU munmap memory cycle.",

      labTabIdle: "Cold Idle RAM",
      labTabBeautify: "SIMD4 Beautify",
      labTabPng: "Streaming PNG",
      labTabVault: "10× 4K PinVault",
      labTabMetal: "Metal GIF Shader",
      labTabMmap: "XNU mmap & P3",

      idleBadge: "UP TO 45× LOWER MEMORY THAN ELECTRON",
      idleTitle: "10.9 MB cold idle RAM. 0 KB IOSurface. Zero SF Symbols on launch.",
      idleDesc:
        "At cold launch, ShotLite draws its menu bar reticle with a procedural NSBezierPath — skipping macOS CoreUI SF Symbol catalogs entirely. Closing any overlay runs releaseBackingStoreAndClose() + malloc_zone_pressure_relief so idle GPU IOSurface stays locked at 0 KB.",
      idleFact1: "Cold physical footprint",
      idleFact2: "Retained GPU IOSurface",
      idleFact3: "SF Symbols loaded at start",
      idleVizTitle: "Proportional Memory Map (vmmap --summary)",
      lowerBetter: "45× smaller",
      idleSub1: "10.9 MB total · 0 KB IOSurface · 0 KB Vision ML",
      idleComp1: "Standard Native Capture App",
      idleSub2: "App Heap + Retained Backing Stores + CoreUI/Vision",
      idleComp2: "Typical Electron / Heavy Suite",

      beautifyBadge: "FASTER THAN 120HZ PROMOTION (8.33 MS BUDGET)",
      beautifyTitle: "5.55 ms (180.3 FPS) SIMD4 NEON preview. 22.23 ms Retina glassBezel.",
      beautifyDesc:
        "BeautifyRenderer evaluates multi-layer Gaussian shadows and frosted glass bezels analytically on 4-wide ARM64 NEON lanes via fastErf4(SIMD4<Float>) — zero branches, zero exp(), zero CoreImage/Metal idle RAM, and a 0 KB clip mask.",
      beautifyMode1: "Live Preview · 5.55 ms",
      beautifyMode2: "2× Retina glassBezel · 22.23 ms",
      beautifyTagPreview: "180.3 FPS · Under 8.33 ms",
      beautifyTagRetina: "22.23 ms · Full 2× Retina SDF",
      beautifyFact1: "Interactive preview rate",
      beautifyFact2: "Full 2× glassBezel export",
      beautifyFact3: "Clip mask & CoreImage RAM",
      beautifyVizTitle: "Frame Budget vs 120Hz ProMotion",
      beautifyBar1: "ShotLite SIMD4 NEON Preview",
      beautifyBar2: "ShotLite Analytic glassBezel 2× Retina",
      beautifyBar3: "Conventional Multi-Pass Blur + Shadow",

      pngBadge: "~150× LOWER PEAK RAM ON FULL-PAGE SCROLLS",
      pngTitle: "2560 × 12,200 px (125 MB raw) encoded in just +1.36 MB RAM.",
      pngDesc:
        "Standard CoreGraphics + ImageIO must materialize an entire uncompressed bitmap plus internal encoder heaps (~240 MB peak). StreamingPNGEncoder streams scanlines directly through a <120 KB rolling 2-row Sub/Up/Paeth + libz pipeline with embedded Display P3 iCCP and @2x pHYs.",
      pngFact1: "Peak encoder RAM delta",
      pngFact2: "CGImage + ImageIO peak",
      pngFact3: "Raw 2560×12200 capture",
      pngVizTitle: "Zero-Canvas Scanline Streamer vs Full Canvas",
      pngSub1: "Zero full canvas · streaming IDAT · Display P3",
      pngComp: "CGImage + ImageIO",
      pngSub2: "Full uncompressed bitmap materialized in RAM",

      vaultBadge: "9.1× MEMORY GAIN · <0.001 MS LOSSLESS DRAG",
      vaultTitle: "10 × 4K floating pins (331.8 MB raw) parked in 36.64 MB RAM.",
      vaultDesc:
        "LosslessPinVault stores parked pins as lossless Display-P3 PNG bytes, keeps a crisp 1:1 Retina preview, and immediately munmaps the giant 4K bitmap. Option+Drag and clipboard copy deliver exact lossless PNG bytes in <0.001 ms with zero re-encoding.",
      vaultSliderLabel: "Simulate Floating 4K Pins (3840×2160)",
      vaultVizTitle: "Live 4K Pin Vault Telemetry",
      vaultRawLabel: "Uncompressed 4K Bitmap Retention",
      vaultRawSub: "33.18 MB raw BGRA bitmap kept resident per 4K window",
      vaultPinWord: "4K Pin",
      vaultPinsWord: "4K Pins",
      vaultSavedPrefix: "Saved",
      vaultSubTemplate: "3.66 MB / pin · <0.001 ms lossless PNG drag · 9.1× gain",

      metalBadge: "ZERO CPU↔GPU COPIES · 200 FPS STATIC SKIP",
      metalTitle: "Metal Compute GIF shader + 4-slot async ring.",
      metalDesc:
        "SCStream writes straight into Apple Silicon Unified Memory (MTLResourceStorageModeShared). A 64-bit SWAR scanner skips unchanged frames at 200 FPS with zero work; changed sub-rects run Wu 3D variance quantization + quantize_gif_subrect Metal shader with 4×4 Bayer micro-dithering while 12-bit LZW streams to disk.",
      metalFact1: "Zero-work static skip",
      metalFact2: "O(1) Unified-Memory ring",
      metalFact3: "Metal + Wu + 12-bit LZW",
      metalVizTitle: "Apple Silicon Unified-Memory GIF Pipeline",
      metalStep1: "Shared MTLBuffer, ~0.15 ms capture handoff, zero stalls",
      metalStep2: "200 FPS zero-work skip when screen is static",
      metalStep3: "Wu RGB555 LUT + delta transparency + 4×4 Bayer dither",
      metalStep4: "Bresenham centisecond pacing, zero full-clip RAM buffering",

      mmapBadge: "100% INSTANT RAM RETURN · 100% DISPLAY P3",
      mmapTitle: "Direct XNU mmap/munmap + end-to-end lossless Display P3.",
      mmapDesc:
        "Multi-megabyte buffers allocated through libmalloc linger inside MALLOC_LARGE_CACHE / xzone even after free(). DirectPageBuffer maps anonymous XNU VM pages directly and calls munmap the microsecond references drop — returning 100% of dirty physical RAM while keeping wide-gamut Display P3 color intact.",
      mmapSimBtn: "Fire 4K Capture → Close Cycle",
      mmapSimRunning: "Capturing 4K Display P3 frame…",
      mmapReady: "Idle · 10.9 MB physical RAM",
      mmapAfterDrop: "munmap() complete · 100% RAM returned (10.9 MB)",
      mmapVizTitle: "phys_footprint After Closing Capture Session",
      mmapShotNote: "100% dirty pages reclaimed immediately by XNU kernel",
      mmapShotActive: "1× zero-copy anonymous mmap pages active during capture",
      mmapLegacyLabel: "Standard Allocator (libmalloc / Electron)",
      mmapLegacyNote: "MADV_FREE & JS heap pages remain counted in phys_footprint",
      mmapLegacyActive: "2× buffered copy + Chromium/malloc heap expansion",
      p3Note:
        "100% Lossless Display P3 preserved across Capture → Beautify → PinVault → Streaming PNG (iCCP)",

      matrixTitle: "Verified Hardware-Limit Scoreboard",
      matrixSub:
        "Apple Silicon · macOS 26 · Measured via vmmap --summary, Swift Testing & live pipelines",
      matrixPill: "0 External Dependencies · 44 Tests",
      thMetric: "Subsystem / Benchmark",
      thShotlite: "ShotLite (Hardware-Limit Engine)",
      thOther: "Typical Heavy / Electron Suite",
      thDelta: "Advantage",
      row1Name: "Cold Idle Physical RAM",
      row2Name: "Beautify Preview & Retina Export",
      row3Name: "2560×12200 px Scroll PNG RAM",
      row4Name: "10× 4K Floating Pins (331.8 MB raw)",
      row5Name: "GIF89a Encoding Engine",
      row6Name: "Memory Reclamation & Color Pipeline",

      archKicker: "Under the Hood · Zero Dependencies",
      archTitle: "Six systems breakthroughs. Zero shortcuts.",
      archDesc:
        "Every core primitive lives in deterministic, unit-tested Swift 6 modules with zero third-party packages and zero compiler warnings.",
      mech1Title: "XNU mmap / munmap Zero-Copy Buffers",
      mech1Desc:
        "Direct <code>mmap(MAP_PRIVATE | MAP_ANON)</code> pixel pages hand off to <code>CGImage</code> and <code>MTLBuffer(bytesNoCopy:)</code> with zero copies and return 100% of physical RAM on <code>munmap</code>.",
      mech2Title: "Zero-Canvas Display P3 PNG Streamer",
      mech2Desc:
        "Writes spec-compliant Display P3 <code>iCCP</code>, <code>pHYs</code>, and adaptive Paeth <code>IDAT</code> scanlines with &lt;120 KB rolling scratch — keeping 2560×12200 exports at <code>+1.36 MB</code> RAM.",
      mech3Title: "Compressed 4K Pin Memory Vault",
      mech3Desc:
        "Parks full-resolution captures as lossless Display P3 PNG bytes while rendering crisp 1:1 Retina previews; serves <code>Option+Drag</code> PNG payloads in <code>&lt;0.001 ms</code>.",
      mech4Title: "SIMD4 NEON Analytic Shadows & Glass",
      mech4Desc:
        "Vectorized <code>fastErf4(SIMD4&lt;Float&gt;)</code> and sub-pixel SDF <code>glassBezel</code> deliver <code>5.55 ms</code> (180.3 FPS) previews and <code>22.23 ms</code> Retina output with <code>0 KB</code> clip masks.",
      mech5Title: "Metal Compute GIF & 4-Slot Async Ring",
      mech5Desc:
        "<code>quantize_gif_subrect</code> runs on Apple GPU cores over Unified Memory, paired with 64-bit SWAR <code>200 FPS</code> static frame skipping and Wu color quantization.",
      mech6Title: "Process-Isolated Vision OCR & QR",
      mech6Desc:
        "Streams raw BGRA pixels via zero-zlib <code>SLRW</code> IPC to a 119 KB helper binary so Apple Vision's 80–150 MB heap is 100% reclaimed by macOS on exit.",

      diffKicker: "Signature Workflow · 1 → 2",
      diffTitle: "Before / After Visual Diff — without locking your window.",
      diffDesc:
        "Pick region 1, make your UI or code change anywhere on screen, then pick region 2 freely. ShotLite auto-aligns ±10px drift with 64-bit SWAR scanning, renders a 120Hz ProMotion split curtain, highlights changed pixels in X-Ray mode, and copies a Display P3 PR card in one keystroke.",
      diffToolbarTitle: "Before / After Diff Studio",
      mockBeforeTitle: "Heavy Capture Suite · Activity Monitor",
      mockBeforeBadge: "Electron / Standard",
      mockAfterTitle: "ShotLite Engine · Activity Monitor",
      mockIdleRam: "Idle Physical RAM",
      mockScrollPeak: "Scroll PNG Peak",
      pillBefore: "BEFORE",
      pillAfter: "AFTER",
      xrayChip: "PIXEL DIFF X-RAY · 41.2% CHANGED · 0px DRIFT",
      xrayHeadline: "±10px 64-bit SWAR registration aligned · Changed pixels isolated",
      playgroundCaption: "Drag divider or press ← / → keys · Press D for X-Ray",
      playgroundCaptionRight: "Interactive Preview",
      showcaseCaption:
        "Real 2× Retina Display P3 output from ShotLite: draggable Before/After curtain, moveable Step 2 guide frame, and Pixel Diff X-Ray (% changed).",

      featKicker: "Full Visual Toolkit",
      featTitle: "Everything engineers & designers reach for daily.",
      featDesc:
        "No bloated editor tabs, no cloud sign-in, no subscription paywalls. Every tool launches straight from the 120Hz ProMotion capture overlay.",
      featClipTitle: "60 FPS H.264 & Metal Compute GIF + Dev Privacy Tools",
      featClipDesc:
        "Record hardware-cropped H.264 MP4 or Apple Silicon Metal Compute GIF89a with 200 FPS static-frame skip, click pulses, and password-safe keycasting. Hit X to auto-redact API keys, JWTs, IBANs, and emails offline, or I for the 64-bit SWAR pixel ruler.",
      featBeautifyTitle: "180.3 FPS SIMD4 Beautify Studio & Analytic Glass Bezel",
      featBeautifyDesc:
        "Extract adaptive ambient gradients in Display P3, wrap in analytic SDF frosted glassBezel or macOS chrome, add cached film grain, and preview at 5.55 ms (180.3 FPS) with 22.23 ms full Retina export.",
      mini1Title: "120Hz ProMotion Overlay & Loupe",
      mini1Desc:
        "CAShapeLayer selection with 5 ns/px zero-copy pixel sampling and instant #HEX color copy (C).",
      mini2Title: "Zero-Canvas Scrolling Capture",
      mini2Desc:
        "Sticky-header-aware 1D luma stitcher piped straight into StreamingPNGEncoder — 125 MB raw in +1.36 MB RAM.",
      mini3Title: "LosslessPinVault & Ghost Mode",
      mini3Desc:
        "Hold 10× 4K pins in 36.64 MB RAM, drag lossless PNGs in <0.001 ms, and toggle click-through Ghost overlay (L).",
      mini4Title: "Offline Vision OCR & QR",
      mini4Desc:
        "Extract text and decode QR codes/barcodes completely locally via isolated 119 KB ShotLiteOCR.",
      mini5Title: "Vector Markup, PII Shield & Ruler",
      mini5Desc:
        "14 annotation tools with undo/redo, fixed-point Gaussian blur, offline secret redactor (X), and 64-bit SWAR ruler (I).",
      mini6Title: "100% Lossless Wide-Gamut Pipeline",
      mini6Desc:
        "Bit-exact Display P3 color profiles preserved across ScreenCaptureKit, Beautify, PinVault, and PNG exports.",

      installKicker: "Get ShotLite",
      installTitle: "Install in ten seconds.",
      installDesc:
        "Install via our official Homebrew Cask tap (automatically clears macOS quarantine), build the latest Hardware-Limit Engine from source in ~15 seconds, or download a prebuilt release.",
      tabBrew: "Homebrew Cask (Recommended)",
      tabSource: "Build Latest from Source (main)",
      tabDmg: "Prebuilt Release (.dmg)",
      brewNote:
        'Clears the ad-hoc quarantine attribute automatically via Homebrew 7 <code>postflight_steps</code>. View cask at <a href="https://github.com/projectartlist/homebrew-tap" target="_blank" rel="noopener">projectartlist/homebrew-tap</a>.',
      dmgNote:
        'Download directly from <a href="https://github.com/projectartlist/ShotLite/releases/latest" target="_blank" rel="noopener">GitHub Releases</a>, drag to <code>/Applications</code>, then run <code>xattr -cr /Applications/ShotLite.app</code> once.',
      sourceNote:
        "Requires macOS 14.0+ and Swift 6.0+ (Xcode 16+ or Command Line Tools). Runs 44 unit, memory & security regression tests before building the 3.3 MB release bundle.",
      copy: "Copy",
      copied: "Copied",
      xrayOff: "X-Ray Diff (D)",
      xrayOn: "X-Ray Active · 41.2% Δ",
      footerLeft: "ShotLite · Pure Swift 6 · Hardware-Limit Engine · MIT License · Zero Telemetry"
    },
    tr: {
      skipLink: "İçeriğe geç",
      navBench: "Donanım Labı",
      navArch: "Mimari",
      navDiff: "Önce / Sonra",
      navFeatures: "Stüdyo",
      navInstall: "Kurulum",
      headerDownload: "İndir",
      eyebrow: "Apple Silicon Donanım Sınırı Motoru · Swift 6 · Metal · NEON · XNU mmap",
      heroTitle:
        '<span class="title-chrome">Donanım sınırında</span> macOS ekran stüdyosu.<br />Boşta <span class="title-emerald">10.9 MB</span> RAM.',
      heroLead:
        "Doğrudan Apple Silicon çekirdekleriyle yazıldı — 0 KB boşta IOSurface, 180.3 FPS SIMD4 NEON Beautify, +1.36 MB sıfır-tuval Streaming PNG, 9.1× 4K LosslessPinVault, Metal Compute GIF ve %100 kayıpsız Display P3.",
      ctaDownload: "macOS için İndir",
      ctaBench: "Benchmark Labını Aç",
      heroSubnote:
        "macOS 14.0+ · Apple Silicon · 1.7 MB binary · 44 doğrulanmış test · 0 bağımlılık · MIT Açık Kaynak",
      stat1Label: "Soğuk Boşta Fiziksel RAM",
      stat1Meta: "0 KB IOSurface · sıfır SF Symbol soğuk açılış",
      stat2Label: "SIMD4 NEON Beautify",
      stat2Meta: ">120Hz ProMotion · 22.23 ms glassBezel 2×",
      stat3Label: "Sıfır-Tuval Streaming PNG",
      stat3Meta: "2560×12200 px (125 MB ham) · ~150× düşük tepe RAM",
      stat4Label: "10× 4K LosslessPinVault",
      stat4Meta: "3.66 MB/pin · <0.001 ms kayıpsız PNG sürükleme",

      benchKicker: "Canlı Telemetri · Apple Silicon",
      benchTitle: "Donanım Sınırı Benchmark Labı",
      benchDesc:
        "Her iddia Apple Silicon üzerinde doğrulanmış ölçümlerle desteklenir. Alt sistemleri gez, 4K pin sayısını kaydır, 120Hz ProMotion bütçesini incele ve XNU munmap bellek döngüsünü canlı ateşle.",

      labTabIdle: "Boşta RAM",
      labTabBeautify: "SIMD4 Beautify",
      labTabPng: "Streaming PNG",
      labTabVault: "10× 4K PinVault",
      labTabMetal: "Metal GIF Shader",
      labTabMmap: "XNU mmap & P3",

      idleBadge: "ELECTRON ARAÇLARINDAN 45× DAHA DÜŞÜK RAM",
      idleTitle: "10.9 MB soğuk boşta RAM. 0 KB IOSurface. Açılışta sıfır SF Symbol.",
      idleDesc:
        "Soğuk açılışta ShotLite menü çubuğu nişangâhını saf prosedürel NSBezierPath ile çizer; macOS CoreUI SF Symbol kataloğunu hiç belleğe yüklemez. Kapanan her pencere releaseBackingStoreAndClose() + malloc_zone_pressure_relief çağırarak GPU IOSurface kullanımını 0 KB'a kilitler.",
      idleFact1: "Soğuk fiziksel bellek",
      idleFact2: "Boşta tutulan GPU IOSurface",
      idleFact3: "Açılışta yüklenen SF Symbol",
      idleVizTitle: "Orantılı Bellek Haritası (vmmap --summary)",
      lowerBetter: "45× daha küçük",
      idleSub1: "10.9 MB toplam · 0 KB IOSurface · 0 KB Vision ML",
      idleComp1: "Standart Yerel Ekran Aracı",
      idleSub2: "Uygulama Yığını + Tutulan Tamponlar + CoreUI/Vision",
      idleComp2: "Tipik Electron / Ağır Ekran Paketi",

      beautifyBadge: "120HZ PROMOTION BÜTÇESİNDEN (8.33 MS) HIZLI",
      beautifyTitle: "5.55 ms (180.3 FPS) SIMD4 NEON önizleme. 22.23 ms Retina glassBezel.",
      beautifyDesc:
        "BeautifyRenderer çok katmanlı Gaussian gölgeleri ve buzlu cam çerçeveyi 4-genişlikli ARM64 NEON fastErf4(SIMD4<Float>) ile analitik hesaplar — sıfır dal, sıfır exp(), sıfır CoreImage/Metal boşta RAM ve 0 KB kırpma maskesi.",
      beautifyMode1: "Canlı Önizleme · 5.55 ms",
      beautifyMode2: "2× Retina glassBezel · 22.23 ms",
      beautifyTagPreview: "180.3 FPS · 8.33 ms Altında",
      beautifyTagRetina: "22.23 ms · Tam 2× Retina SDF",
      beautifyFact1: "Canlı önizleme hızı",
      beautifyFact2: "Tam 2× glassBezel çıktı",
      beautifyFact3: "Maske & CoreImage RAM",
      beautifyVizTitle: "Kare Bütçesi vs 120Hz ProMotion",
      beautifyBar1: "ShotLite SIMD4 NEON Önizleme",
      beautifyBar2: "ShotLite Analitik glassBezel 2× Retina",
      beautifyBar3: "Geleneksel Çok Geçişli Blur + Gölge",

      pngBadge: "UZUN SAYFADA ~150× DAHA DÜŞÜK TEPE RAM",
      pngTitle: "2560 × 12.200 px (125 MB ham) görsel yalnız +1.36 MB RAM ile.",
      pngDesc:
        "Standart CoreGraphics + ImageIO tüm ham bitmap'i ve iç kodlayıcı yığınlarını bellekte açmak zorundadır (~240 MB tepe). StreamingPNGEncoder satırları <120 KB dönen 2-satırlık Sub/Up/Paeth + libz hattından doğrudan akıtır; Display P3 iCCP ve @2x pHYs gömer.",
      pngFact1: "Kodlayıcı tepe RAM artışı",
      pngFact2: "CGImage + ImageIO tepesi",
      pngFact3: "Ham 2560×12200 yakalama",
      pngVizTitle: "Sıfır-Tuval Satır Akışı vs Tam Tuval",
      pngSub1: "Tam tuval yok · akışlı IDAT · Display P3",
      pngComp: "CGImage + ImageIO",
      pngSub2: "Tüm sıkıştırılmamış bitmap bellekte açılır",

      vaultBadge: "9.1× BELLEK KAZANCI · <0.001 MS KAYIPSIZ SÜRÜKLEME",
      vaultTitle: "10 adet 4K sabit görsel (331.8 MB ham) yalnız 36.64 MB RAM'de.",
      vaultDesc:
        "LosslessPinVault sabitlenen pinleri kayıpsız Display P3 PNG baytları olarak saklar, ekranda 1:1 keskin Retina önizleme tutar ve dev 4K bitmap'i anında munmap ile iade eder. Option+Sürükle ve kopyalamada PNG verisi yeniden kodlanmadan <0.001 ms'de teslim edilir.",
      vaultSliderLabel: "Sabit 4K Pin Sayısını Simüle Et (3840×2160)",
      vaultVizTitle: "Canlı 4K Pin Kasası Telemetrisi",
      vaultRawLabel: "Sıkıştırılmamış 4K Bitmap Tutumu",
      vaultRawSub: "Her 4K pencere için bellekte tutulan 33.18 MB ham BGRA",
      vaultPinWord: "4K Pin",
      vaultPinsWord: "4K Pin",
      vaultSavedPrefix: "Kazanç",
      vaultSubTemplate: "3.66 MB / pin · <0.001 ms kayıpsız PNG sürükleme · 9.1× kazanç",

      metalBadge: "SIFIR CPU↔GPU KOPYASI · 200 FPS DURAĞAN ATLAMA",
      metalTitle: "Apple Silicon Metal Compute GIF shader + 4-slot asenkron halka.",
      metalDesc:
        "SCStream kareleri doğrudan Apple Silicon Unified Memory (MTLResourceStorageModeShared) içine yazar. 64-bit SWAR tarayıcı durağan kareleri 200 FPS'te sıfır işle atlar; değişen bölgelerde Wu 3B niceleme + quantize_gif_subrect Metal shader ve 4×4 Bayer dither çalışırken 12-bit LZW diske akar.",
      metalFact1: "Sıfır-iş durağan atlama",
      metalFact2: "O(1) Unified-Memory halka",
      metalFact3: "Metal + Wu + 12-bit LZW",
      metalVizTitle: "Apple Silicon Unified-Memory GIF Hattı",
      metalStep1: "Paylaşımlı MTLBuffer, ~0.15 ms aktarım, yakalamada sıfır takılma",
      metalStep2: "Ekran durağanken 200 FPS hızında sıfır-iş kare atlama",
      metalStep3: "Wu RGB555 LUT + delta şeffaflık + 4×4 Bayer mikro-dither",
      metalStep4: "Bresenham zamanlama, tüm klibi RAM'de biriktirmeden diske akış",

      mmapBadge: "ANINDA %100 BELLEK İADESİ · %100 DİSPLAY P3",
      mmapTitle: "Doğrudan XNU mmap/munmap + uçtan uca kayıpsız Display P3.",
      mmapDesc:
        "libmalloc ile ayrılan büyük görüntü tamponları free() sonrası bile MALLOC_LARGE_CACHE / xzone önbelleğinde kalır. DirectPageBuffer anonim XNU sanal sayfaları açar ve son referans düşünce munmap çağırarak kirli fiziksel RAM'in %100'ünü anında iade eder.",
      mmapSimBtn: "4K Yakalama → Kapatma Döngüsünü Ateşle",
      mmapSimRunning: "4K Display P3 kare yakalanıyor…",
      mmapReady: "Boşta · 10.9 MB fiziksel RAM",
      mmapAfterDrop: "munmap() tamamlandı · %100 RAM anında iade (10.9 MB)",
      mmapVizTitle: "Yakalama Kapandıktan Sonra phys_footprint",
      mmapShotNote: "Kirli sayfaların %100'ü XNU çekirdeğine anında iade edilir",
      mmapShotActive: "Yakalama sırasında 1× sıfır-kopya anonim mmap sayfaları aktif",
      mmapLegacyLabel: "Standart Ayırıcı (libmalloc / Electron)",
      mmapLegacyNote: "MADV_FREE ve JS yığın sayfaları phys_footprint içinde kalır",
      mmapLegacyActive: "2× tampon kopyası + Chromium/malloc yığın büyümesi",
      p3Note:
        "Yakalama → Beautify → PinVault → Streaming PNG (iCCP) boyunca %100 kayıpsız Display P3",

      matrixTitle: "Doğrulanmış Donanım Sınırı Karşılaştırma Tablosu",
      matrixSub:
        "Apple Silicon · macOS 26 · vmmap --summary, Swift Testing ve canlı hat ölçümleri",
      matrixPill: "0 Dış Bağımlılık · 44 Test",
      thMetric: "Alt Sistem / Ölçüt",
      thShotlite: "ShotLite (Donanım Sınırı Motoru)",
      thOther: "Tipik Ağır / Electron Ekran Aracı",
      thDelta: "Kazanç",
      row1Name: "Soğuk Boşta Fiziksel RAM",
      row2Name: "Beautify Önizleme & Retina Çıktı",
      row3Name: "2560×12200 px Uzun Sayfa PNG RAM",
      row4Name: "10× 4K Sabit Pin (331.8 MB ham)",
      row5Name: "GIF89a Kodlama Motoru",
      row6Name: "Bellek İadesi & Renk Hattı",

      archKicker: "Kaputun Altı · Sıfır Bağımlılık",
      archTitle: "Altı sistem kırılımı. Sıfır kestirme.",
      archDesc:
        "Her çekirdek mekanizma sıfır dış paket ve sıfır derleyici uyarısıyla deterministik, birim testli Swift 6 modüllerinde yaşar.",
      mech1Title: "XNU mmap / munmap Sıfır-Kopya Tamponlar",
      mech1Desc:
        "Doğrudan <code>mmap(MAP_PRIVATE | MAP_ANON)</code> sayfaları <code>CGImage</code> ve <code>MTLBuffer(bytesNoCopy:)</code> katmanına kopyasız geçer; <code>munmap</code> ile %100 RAM anında iade edilir.",
      mech2Title: "Sıfır-Tuval Display P3 PNG Akış Motoru",
      mech2Desc:
        "Display P3 <code>iCCP</code>, <code>pHYs</code> ve adaptif Paeth <code>IDAT</code> satırlarını &lt;120 KB dönen tamponla yazar; 2560×12200 çıktı yalnızca <code>+1.36 MB</code> RAM kullanır.",
      mech3Title: "Sıkıştırmalı 4K Pin Bellek Kasası",
      mech3Desc:
        "Tam çözünürlüklü pinleri kayıpsız Display P3 PNG olarak park eder, 1:1 keskin Retina önizleme sunar; <code>Option+Sürükle</code> çıktısını <code>&lt;0.001 ms</code>'de teslim eder.",
      mech4Title: "SIMD4 NEON Analitik Gölge & Cam Çerçeve",
      mech4Desc:
        "Vektörlü <code>fastErf4(SIMD4&lt;Float&gt;)</code> ve alt-piksel SDF <code>glassBezel</code> ile <code>5.55 ms</code> (180.3 FPS) önizleme ve <code>22.23 ms</code> Retina çıktı, <code>0 KB</code> kırpma maskesi.",
      mech5Title: "Metal Compute GIF & 4-Slot Asenkron Halka",
      mech5Desc:
        "<code>quantize_gif_subrect</code> Apple GPU çekirdeklerinde Unified Memory üzerinde çalışır; 64-bit SWAR <code>200 FPS</code> durağan kare atlama ve Wu niceleme eşlik eder.",
      mech6Title: "İzole 119 KB Vision OCR & QR Alt Süreci",
      mech6Desc:
        "Ham BGRA pikselleri zlib'siz <code>SLRW</code> IPC ile 119 KB yardımcı ikiliye aktarır; Apple Vision'ın 80–150 MB yığını süreç bitince macOS tarafından %100 geri alınır.",

      diffKicker: "Öne Çıkan Akış · 1 → 2",
      diffTitle: "Pencereyi sabitlemeden Önce / Sonra Piksel Farkı.",
      diffDesc:
        "1. alanı seç, ekranda istediğin değişikliği yap, ardından 2. alanı özgürce işaretle. ShotLite 64-bit SWAR tarama ile ±10px kaymayı otomatik hizalar, 120Hz ProMotion karşılaştırma perdesi ve X-Ray fark vurgusu sunar, tek kısayolla Display P3 PR kartı kopyalar.",
      diffToolbarTitle: "Önce / Sonra Fark Stüdyosu",
      mockBeforeTitle: "Ağır Ekran Paketi · Etkinlik Monitörü",
      mockBeforeBadge: "Electron / Standart",
      mockAfterTitle: "ShotLite Motoru · Etkinlik Monitörü",
      mockIdleRam: "Boşta Fiziksel RAM",
      mockScrollPeak: "Uzun PNG Tepe RAM",
      pillBefore: "ÖNCE",
      pillAfter: "SONRA",
      xrayChip: "PİKSEL FARKI X-RAY · %41.2 DEĞİŞİM · 0px KAYMA",
      xrayHeadline: "±10px 64-bit SWAR hizalandı · Değişen pikseller ayrıştırıldı",
      playgroundCaption: "Perdeyi sürükle veya ← / → tuşlarını kullan · X-Ray için D",
      playgroundCaptionRight: "Canlı Önizleme",
      showcaseCaption:
        "ShotLite gerçek 2× Retina Display P3 çıktısı: sürüklenebilir Önce/Sonra perdesi, taşınabilir 2. Adım rehber çerçevesi ve Piksel Farkı X-Ray (% değişim).",

      featKicker: "Eksiksiz Görsel Stüdyo",
      featTitle: "Yazılımcı ve tasarımcıların her gün kullandığı her şey.",
      featDesc:
        "Şişkin düzenleme sekmeleri, bulut girişi veya abonelik yok. Her araç doğrudan 120Hz ProMotion yakalama katmanından tek tuşla açılır.",
      featClipTitle: "60 FPS H.264 & Metal Compute GIF + Gizlilik Araçları",
      featClipDesc:
        "Donanım kırpmalı H.264 MP4 veya 200 FPS durağan kare atlamalı Apple Silicon Metal Compute GIF89a kaydet. X ile API anahtarı, JWT, IBAN ve e-postaları çevrimdışı gizle; I ile 64-bit SWAR kenar yakalayan piksel cetvelini aç.",
      featBeautifyTitle: "180.3 FPS SIMD4 Beautify Stüdyosu & Analitik Cam Çerçeve",
      featBeautifyDesc:
        "Display P3 ortam gradyanı çıkar, analitik SDF buzlu glassBezel veya macOS pencere çerçevesine oturt, önbellekli film greni ekle ve 5.55 ms (180.3 FPS) önizlemeyle 22.23 ms Retina çıktı al.",
      mini1Title: "120Hz ProMotion Seçim & Büyüteç",
      mini1Desc: "5 ns/px sıfır-kopya piksel örnekleme ve C tuşuyla anında #HEX renk kopyalama.",
      mini2Title: "Sıfır-Tuval Uzun Sayfa Yakalama",
      mini2Desc:
        "Sabit üst çubukları ayıklayan 1B luma motoru doğrudan StreamingPNGEncoder'a akar — 125 MB ham yalnız +1.36 MB RAM.",
      mini3Title: "LosslessPinVault & Hayalet Modu",
      mini3Desc:
        "10× 4K pini 36.64 MB RAM'de tut, <0.001 ms'de kayıpsız PNG sürükle ve tıklama geçiren Hayalet Modu'nu (L) aç.",
      mini4Title: "Çevrimdışı Vision OCR & QR",
      mini4Desc:
        "İzole 119 KB ShotLiteOCR alt süreciyle metin çıkar ve QR/barkodları tamamen yerel olarak çöz.",
      mini5Title: "Vektörel Çizim, PII Kalkanı & Cetvel",
      mini5Desc:
        "14 çizim aracı, geri/ileri al, hızlı blur, çevrimdışı sır maskeleme (X) ve 64-bit SWAR cetvel (I).",
      mini6Title: "%100 Kayıpsız Geniş Renk Hattı",
      mini6Desc:
        "ScreenCaptureKit, Beautify, PinVault ve PNG çıktıları boyunca bit-düzeyinde Display P3 renk doğruluğu.",

      installKicker: "ShotLite Kurulumu",
      installTitle: "On saniyede kur, hemen kullan.",
      installDesc:
        "Resmî Homebrew Cask kanalından (karantina bayrağını otomatik temizler) kur, son Donanım Sınırı Motorunu ~15 saniyede kaynak koddan derle veya hazır paketi indir.",
      tabBrew: "Homebrew Cask (Önerilen)",
      tabSource: "Kaynak Koddan Derle (main)",
      tabDmg: "Hazır Paket (.dmg)",
      brewNote:
        'Homebrew 7 <code>postflight_steps</code> adımıyla karantina bayrağını otomatik temizler. Cask deposu: <a href="https://github.com/projectartlist/homebrew-tap" target="_blank" rel="noopener">projectartlist/homebrew-tap</a>.',
      dmgNote:
        '<a href="https://github.com/projectartlist/ShotLite/releases/latest" target="_blank" rel="noopener">GitHub Releases</a> üzerinden indirin, <code>/Applications</code> içine taşıyın ve ilk açılışta bir kez <code>xattr -cr /Applications/ShotLite.app</code> çalıştırın.',
      sourceNote:
        "macOS 14.0+ ve Swift 6.0+ (Xcode 16+ veya Command Line Tools) gerekir. 3.3 MB release paketini derlemeden önce 44 birim, bellek ve güvenlik testini çalıştırır.",
      copy: "Kopyala",
      copied: "Kopyalandı",
      xrayOff: "X-Ray Fark (D)",
      xrayOn: "X-Ray Açık · %41.2 Δ",
      footerLeft: "ShotLite · Saf Swift 6 · Donanım Sınırı Motoru · MIT Lisansı · Sıfır Telemetri"
    }
  };

  let currentLang = "en";
  let pinCount = 10;
  let beautifyMode = "preview";
  let mmapState = "idle";
  let mmapTimer = null;

  // Cursor spotlight tracking (subtle Linear/Raycast sheen)
  if (!window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
    document.querySelectorAll(".spotlight-card").forEach((card) => {
      card.addEventListener("pointermove", (e) => {
        const rect = card.getBoundingClientRect();
        card.style.setProperty("--mx", `${e.clientX - rect.left}px`);
        card.style.setProperty("--my", `${e.clientY - rect.top}px`);
      });
    });
  }

  // Smooth scroll reveal (progressive enhancement)
  if ("IntersectionObserver" in window && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
    document.documentElement.classList.add("js-ready");
    const obs = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add("in-view");
            obs.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.08 }
    );
    document.querySelectorAll(".reveal").forEach((el) => obs.observe(el));
  }

  // Build 10 visual 4K pin tiles
  const pinTilesWrap = document.getElementById("pin-tiles");
  if (pinTilesWrap) {
    for (let i = 1; i <= 10; i++) {
      const tile = document.createElement("div");
      tile.className = "pin-tile";
      tile.textContent = `4K #${i}`;
      pinTilesWrap.appendChild(tile);
    }
  }

  function updateVaultSimulation(count) {
    pinCount = Math.max(1, Math.min(10, Number(count) || 10));
    const dict = copyStrings[currentLang];
    const shotMb = pinCount * 3.664;
    const rawMb = pinCount * 33.18;
    const savedMb = rawMb - shotMb;

    const readout = document.getElementById("pin-count-readout");
    const savedPill = document.getElementById("vault-saved-pill");
    const shotVal = document.getElementById("vault-shotlite-mb");
    const rawVal = document.getElementById("vault-raw-mb");
    const shotBar = document.getElementById("vault-shotlite-bar");
    const rawBar = document.getElementById("vault-raw-bar");
    const shotSub = document.getElementById("vault-shotlite-sub");

    if (readout) {
      readout.textContent = `${pinCount} × ${pinCount === 1 ? dict.vaultPinWord : dict.vaultPinsWord}`;
    }
    if (savedPill) savedPill.textContent = `${dict.vaultSavedPrefix} ${savedMb.toFixed(1)} MB`;
    if (shotVal) shotVal.textContent = `${shotMb.toFixed(2)} MB`;
    if (rawVal) rawVal.textContent = `${rawMb.toFixed(1)} MB`;
    if (shotBar) shotBar.style.width = `${Math.max(2, (shotMb / 331.8) * 100)}%`;
    if (rawBar) rawBar.style.width = `${Math.max(8, (rawMb / 331.8) * 100)}%`;
    if (shotSub) shotSub.textContent = dict.vaultSubTemplate;

    if (pinTilesWrap) {
      pinTilesWrap.querySelectorAll(".pin-tile").forEach((tile, idx) => {
        tile.classList.toggle("off", idx >= pinCount);
      });
    }
  }

  function updateBeautifyMode(mode) {
    beautifyMode = mode === "retina" ? "retina" : "preview";
    const dict = copyStrings[currentLang];
    const tag = document.getElementById("beautify-live-tag");
    const previewBar = document.getElementById("beautify-bar-preview");
    const retinaBar = document.getElementById("beautify-bar-retina");

    document.querySelectorAll("[data-beautify-mode]").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.beautifyMode === beautifyMode);
    });
    if (tag) {
      tag.textContent = beautifyMode === "retina" ? dict.beautifyTagRetina : dict.beautifyTagPreview;
    }
    if (previewBar) previewBar.style.opacity = beautifyMode === "preview" ? "1" : "0.45";
    if (retinaBar) retinaBar.style.opacity = beautifyMode === "retina" ? "1" : "0.55";
  }

  document.querySelectorAll("[data-beautify-mode]").forEach((btn) => {
    btn.addEventListener("click", () => updateBeautifyMode(btn.dataset.beautifyMode));
  });

  function renderMmapState() {
    const dict = copyStrings[currentLang];
    const statusEl = document.getElementById("mmap-sim-status");
    const shotVal = document.getElementById("mmap-shotlite-val");
    const shotBar = document.getElementById("mmap-shotlite-bar");
    const shotNote = document.getElementById("mmap-shotlite-note");
    const legVal = document.getElementById("mmap-legacy-val");
    const legBar = document.getElementById("mmap-legacy-bar");
    const legNote = document.getElementById("mmap-legacy-note");

    if (!statusEl || !shotVal || !shotBar || !legVal || !legBar) return;

    if (mmapState === "capturing") {
      statusEl.textContent = dict.mmapSimRunning;
      shotVal.textContent = "44.1 MB";
      shotBar.style.width = "14%";
      if (shotNote) shotNote.textContent = dict.mmapShotActive;
      legVal.textContent = "418.0 MB";
      legBar.style.width = "96%";
      if (legNote) legNote.textContent = dict.mmapLegacyActive;
    } else if (mmapState === "released") {
      statusEl.textContent = dict.mmapAfterDrop;
      shotVal.textContent = "10.9 MB";
      shotBar.style.width = "3.5%";
      if (shotNote) shotNote.textContent = dict.mmapShotNote;
      legVal.textContent = "312.4 MB";
      legBar.style.width = "76%";
      if (legNote) legNote.textContent = dict.mmapLegacyNote;
    } else {
      statusEl.textContent = dict.mmapReady;
      shotVal.textContent = "10.9 MB";
      shotBar.style.width = "3.5%";
      if (shotNote) shotNote.textContent = dict.mmapShotNote;
      legVal.textContent = "268.0 MB";
      legBar.style.width = "68%";
      if (legNote) legNote.textContent = dict.mmapLegacyNote;
    }
  }

  function applyLanguage(lang) {
    currentLang = copyStrings[lang] ? lang : "en";
    const dict = copyStrings[currentLang];
    document.documentElement.lang = currentLang;

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (dict[key]) el.textContent = dict[key];
    });

    document.querySelectorAll("[data-i18n-html]").forEach((el) => {
      const key = el.getAttribute("data-i18n-html");
      if (dict[key]) el.innerHTML = dict[key];
    });

    const heroImg = document.getElementById("hero-studio-img");
    if (heroImg) {
      heroImg.src =
        currentLang === "tr" ? "assets/menubar-studio-tr.png" : "assets/menubar-studio.png";
    }

    document.querySelectorAll(".lang-btn").forEach((btn) => {
      btn.setAttribute("aria-pressed", btn.dataset.lang === currentLang ? "true" : "false");
    });

    const xrayBtn = document.getElementById("xray-toggle");
    if (xrayBtn) {
      const active = xrayBtn.getAttribute("aria-pressed") === "true";
      xrayBtn.textContent = active ? dict.xrayOn : dict.xrayOff;
    }

    document.querySelectorAll(".copy-btn").forEach((btn) => {
      if (!btn.classList.contains("copied")) {
        btn.textContent = dict.copy;
      }
    });

    updateVaultSimulation(pinCount);
    updateBeautifyMode(beautifyMode);
    renderMmapState();
  }

  // Accessible tablists (click + ArrowLeft/ArrowRight/Home/End)
  function bindTablist(tabSelector, panelSelector) {
    const tabs = Array.from(document.querySelectorAll(tabSelector));
    const panels = Array.from(document.querySelectorAll(panelSelector));
    if (!tabs.length) return;

    function activate(tab, moveFocus) {
      const targetId = tab.getAttribute("aria-controls");
      tabs.forEach((t) => {
        const selected = t === tab;
        t.setAttribute("aria-selected", selected ? "true" : "false");
        t.setAttribute("tabindex", selected ? "0" : "-1");
      });
      panels.forEach((p) => p.classList.toggle("active", p.id === targetId));
      if (moveFocus) tab.focus();
    }

    tabs.forEach((tab, idx) => {
      tab.setAttribute("tabindex", tab.getAttribute("aria-selected") === "true" ? "0" : "-1");
      tab.addEventListener("click", () => activate(tab, false));
      tab.addEventListener("keydown", (e) => {
        if (e.key === "ArrowRight") {
          e.preventDefault();
          activate(tabs[(idx + 1) % tabs.length], true);
        } else if (e.key === "ArrowLeft") {
          e.preventDefault();
          activate(tabs[(idx - 1 + tabs.length) % tabs.length], true);
        } else if (e.key === "Home") {
          e.preventDefault();
          activate(tabs[0], true);
        } else if (e.key === "End") {
          e.preventDefault();
          activate(tabs[tabs.length - 1], true);
        }
      });
    });
  }

  bindTablist(".lab-tab", ".lab-panel");
  bindTablist(".tab-btn", ".tab-panel");

  // 4K PinVault slider
  const pinSlider = document.getElementById("pin-slider");
  if (pinSlider) {
    pinSlider.addEventListener("input", (e) => updateVaultSimulation(e.target.value));
  }

  // XNU mmap / munmap lifecycle simulator
  const mmapBtn = document.getElementById("mmap-sim-btn");
  if (mmapBtn) {
    mmapBtn.addEventListener("click", () => {
      if (mmapTimer) clearTimeout(mmapTimer);
      const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      mmapState = "capturing";
      renderMmapState();
      mmapTimer = setTimeout(
        () => {
          mmapState = "released";
          renderMmapState();
        },
        reduced ? 120 : 820
      );
    });
  }

  // Language toggle
  document.querySelectorAll(".lang-btn").forEach((btn) => {
    btn.addEventListener("click", () => applyLanguage(btn.dataset.lang));
  });

  if (navigator.language && navigator.language.toLowerCase().startsWith("tr")) {
    applyLanguage("tr");
  } else {
    applyLanguage("en");
  }

  // Interactive Before / After Slider
  const diffStage = document.getElementById("diff-stage");
  const xrayBtn = document.getElementById("xray-toggle");
  let splitPct = 50;
  let dragging = false;

  function setSplit(pct) {
    splitPct = Math.max(8, Math.min(92, pct));
    diffStage.style.setProperty("--split", `${splitPct}%`);
    diffStage.setAttribute("aria-valuenow", String(Math.round(splitPct)));
  }

  function updateFromClientX(clientX) {
    const rect = diffStage.getBoundingClientRect();
    if (!rect.width) return;
    setSplit(((clientX - rect.left) / rect.width) * 100);
  }

  if (diffStage) {
    diffStage.addEventListener("pointerdown", (e) => {
      if (diffStage.classList.contains("xray-active")) return;
      dragging = true;
      diffStage.setPointerCapture(e.pointerId);
      updateFromClientX(e.clientX);
    });
    diffStage.addEventListener("pointermove", (e) => {
      if (!dragging) return;
      updateFromClientX(e.clientX);
    });
    diffStage.addEventListener("pointerup", () => {
      dragging = false;
    });
    diffStage.addEventListener("pointercancel", () => {
      dragging = false;
    });
    diffStage.addEventListener("keydown", (e) => {
      if (e.key === "ArrowLeft") {
        e.preventDefault();
        setSplit(splitPct - 5);
      } else if (e.key === "ArrowRight") {
        e.preventDefault();
        setSplit(splitPct + 5);
      } else if (e.key.toLowerCase() === "d") {
        e.preventDefault();
        xrayBtn?.click();
      }
    });
  }

  if (xrayBtn && diffStage) {
    xrayBtn.addEventListener("click", () => {
      const next = xrayBtn.getAttribute("aria-pressed") !== "true";
      xrayBtn.setAttribute("aria-pressed", next ? "true" : "false");
      diffStage.classList.toggle("xray-active", next);
      const dict = copyStrings[currentLang];
      xrayBtn.textContent = next ? dict.xrayOn : dict.xrayOff;
    });
  }

  // Copy Buttons
  document.querySelectorAll(".copy-btn").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const text = btn.getAttribute("data-copy");
      if (!text) return;
      try {
        await navigator.clipboard.writeText(text);
        const dict = copyStrings[currentLang];
        btn.classList.add("copied");
        btn.textContent = dict.copied;
        setTimeout(() => {
          btn.classList.remove("copied");
          btn.textContent = copyStrings[currentLang].copy;
        }, 1600);
      } catch {
        // Clipboard API may be unavailable on non-HTTPS previews
      }
    });
  });
})();
