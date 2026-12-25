(() => {
  const copyStrings = {
    en: {
      eyebrow: "Swift 6 · AppKit · ScreenCaptureKit · Zero Dependencies · MIT",
      heroTitle: 'Screen capture engineered for <span class="metric-accent">10.8 MB</span> of RAM.',
      heroLead:
        "Native macOS menu-bar screenshots, 60 FPS MP4/GIF clip recording, flexible Before/After visual pixel diffing, 1-click secret redaction, and process-isolated offline OCR — with 0 KB idle GPU leakage.",
      ctaDownload: "Download v1.6.0 (.dmg)",
      headerDownload: "Download",
      ctaGithub: "View on GitHub",
      heroSubnote: "macOS 14.0+ · Apple Silicon · 100% offline, zero telemetry, MIT open source.",
      navDiff: "Before / After",
      navBench: "Benchmarks",
      navFeatures: "Capabilities",
      navInstall: "Install",
      stat1Label: "Cold Idle Physical RAM",
      stat1Meta: "vmmap --summary (11.2 MB peak)",
      stat2Label: "Retained GPU IOSurface",
      stat2Meta: "Deterministic backing-store close",
      stat3Label: "Native Release Binary",
      stat3Meta: "1.4 MB app + 116 KB OCR helper",
      stat4Label: "Dependencies & Network Calls",
      stat4Meta: "Pure Swift 6, 100% on-device",
      diffKicker: "Signature Workflow · 1 → 2",
      diffTitle: "Before / After Visual Diff — without locking your window.",
      diffDesc:
        "Pick region 1, make your UI or code change anywhere on screen, then pick region 2 freely. ShotLite auto-aligns ±10px drift, renders an interactive split curtain, highlights changed pixels in X-Ray mode, and copies a clean PR card in one keystroke.",
      playgroundCaption: "Drag divider or press ← / → keys",
      playgroundCaptionRight: "Interactive Browser Preview",
      showcaseCaption:
        "Real 2× Retina output from ShotLite v1.6.0: draggable Before/After curtain, moveable Step 2 guide frame, and Pixel Diff X-Ray (% changed).",
      benchKicker: "Measured on Apple Silicon",
      benchTitle: "Built like a systems utility, not an embedded browser.",
      benchDesc:
        "Heavy screen tools bundle Chromium, leave 20–120 MB GPU surfaces orphaned in WindowServer, or keep Vision/CoreML graphs resident forever. ShotLite treats every megabyte as a bug.",
      benchRamTitle: "Cold Idle Physical Footprint (RAM)",
      benchLower: "Lower is better",
      benchGpuTitle: "Retained IOSurface GPU Memory (Idle)",
      benchAfterClose: "After closing overlays",
      benchSizeTitle: "Installed App Size on Disk",
      benchHeavyLabel: "Typical Electron / Heavy Suite",
      mech1Title: "Deterministic Backing-Store Teardown",
      mech1Desc:
        "Every ephemeral overlay, HUD, and pin routes teardown through <code>releaseBackingStoreAndClose()</code> + <code>malloc_zone_pressure_relief</code>, returning idle <code>IOSurface</code> usage to 0 KB.",
      mech2Title: "Process-Isolated 116 KB Vision OCR Helper",
      mech2Desc:
        "Apple Vision/CoreML allocates 80–150 MB of private heap that never fully unloads in-process. ShotLite streams raw BGRA pixels via <code>SLRW</code> IPC to <code>ShotLiteOCR</code> and reclaims 100% of ML RAM on exit.",
      mech3Title: "Hardware WindowServer Cropping",
      mech3Desc:
        "60 FPS clips, scrolling capture, and Before/After passes configure <code>SCStreamConfiguration.sourceRect</code> so cropping happens directly on the display compositor.",
      featKicker: "Full Visual Toolkit",
      featTitle: "Everything engineers & designers reach for daily.",
      featDesc:
        "No bloated editor tabs, no cloud sign-in, no subscription paywalls. Every tool launches straight from the 120 FPS capture overlay.",
      featClipTitle: "60 FPS MP4 & GIF89a Clips + Dev Privacy Tools",
      featClipDesc:
        "Record hardware-accelerated H.264 MP4 or quantized GIF89a with click pulses and password-safe shortcut keycasting. Hit X to auto-redact API keys, JWTs, IBANs, and emails offline, or I for the edge-snapping pixel ruler.",
      featBeautifyTitle: "Beautify Studio & Presentation Frames",
      featBeautifyDesc:
        "Extract adaptive ambient gradients from your capture, wrap in macOS dark chrome or hairline bezels, add cached zero-overhead film grain, and copy Retina output to clipboard in milliseconds.",
      mini1Title: "120 FPS GPU Overlay & Loupe",
      mini1Desc: "CAShapeLayer selection with 5 ns/px zero-copy pixel sampling and instant #HEX color copy (C).",
      mini2Title: "Full-Page Scrolling Capture",
      mini2Desc: "Sticky-header-aware 1D luma vertical stitcher for long docs, code diffs, and webpages.",
      mini3Title: "Ghost Click-Through Pins",
      mini3Desc: "Pin any screenshot above windows, tune opacity (⌥Scroll), and toggle click-through overlay (L).",
      mini4Title: "Offline Vision OCR & QR",
      mini4Desc: "Extract text and decode QR codes/barcodes completely locally via isolated ShotLiteOCR.",
      mini5Title: "Vector Markup & Fixed-Point Blur",
      mini5Desc: "14 annotation tools with undo/redo, step badges, spotlight, and fixed-point Gaussian blur.",
      mini6Title: "Zero-Friction Drag & Save",
      mini6Desc: "Disk-backed Quick Preview HUD (0 MB PNG RAM) with Option+Drag file promises into Slack, GitHub, or Figma.",
      installKicker: "Get ShotLite v1.6.0",
      installTitle: "Install in ten seconds.",
      installDesc:
        "Install via our official Homebrew Cask tap (automatically clears macOS quarantine), download the prebuilt .dmg, or build from source in ~15 seconds.",
      tabBrew: "Homebrew Cask (Recommended)",
      tabDmg: "Prebuilt Release (.dmg)",
      tabSource: "Build from Source",
      brewNote:
        'Clears the ad-hoc quarantine attribute automatically via Homebrew 7 <code>postflight_steps</code>. View cask at <a href="https://github.com/projectartlist/homebrew-tap" target="_blank" rel="noopener">projectartlist/homebrew-tap</a>.',
      dmgNote:
        'Download directly from <a href="https://github.com/projectartlist/ShotLite/releases/latest" target="_blank" rel="noopener">GitHub Releases (v1.6.0)</a>, drag to <code>/Applications</code>, then run <code>xattr -cr /Applications/ShotLite.app</code> once.',
      sourceNote:
        "Requires macOS 14.0+ and Swift 6.0+ (Xcode 16+ or Command Line Tools). Runs 32 unit & security regression tests before building.",
      copy: "Copy",
      copied: "Copied",
      xrayOff: "X-Ray Diff (D)",
      xrayOn: "X-Ray Active · 38.4% Δ",
      footerLeft: "ShotLite · Pure Swift 6 · MIT License · Zero Telemetry"
    },
    tr: {
      eyebrow: "Swift 6 · AppKit · ScreenCaptureKit · Sıfır Bağımlılık · MIT",
      heroTitle: '<span class="metric-accent">10.8 MB</span> RAM için tasarlanmış macOS ekran stüdyosu.',
      heroLead:
        "Saf Swift 6 ile yazılmış menü çubuğu yakalama, 60 FPS MP4/GIF klip kaydı, esnek Önce/Sonra piksel fark stüdyosu, tek tuşla gizli anahtar maskeleme ve izole çevrimdışı OCR — boşta 0 KB GPU sızıntısı.",
      ctaDownload: "v1.6.0 İndir (.dmg)",
      headerDownload: "İndir",
      ctaGithub: "GitHub'da İncele",
      heroSubnote: "macOS 14.0+ · Apple Silicon · %100 çevrimdışı, sıfır telemetri, MIT açık kaynak.",
      navDiff: "Önce / Sonra",
      navBench: "Ölçümler",
      navFeatures: "Özellikler",
      navInstall: "Kurulum",
      stat1Label: "Soğuk Boşta Fiziksel RAM",
      stat1Meta: "vmmap --summary (11.2 MB tepe)",
      stat2Label: "Boşta Tutulan GPU IOSurface",
      stat2Meta: "Deterministik pencere temizliği",
      stat3Label: "Derlenmiş Yerel Binary",
      stat3Meta: "1.4 MB uygulama + 116 KB OCR",
      stat4Label: "Bağımlılık & Ağ İsteği",
      stat4Meta: "Saf Swift 6, %100 cihaz içinde",
      diffKicker: "Öne Çıkan Akış · 1 → 2",
      diffTitle: "Pencereyi sabitlemeden Önce / Sonra Piksel Farkı.",
      diffDesc:
        "1. alanı seç, ekranda istediğin değişikliği yap, ardından 2. alanı özgürce işaretle. ShotLite ±10px kaymayı otomatik hizalar, sürüklenebilir karşılaştırma perdesi ve X-Ray fark vurgusu sunar, tek kısayolla PR kartı kopyalar.",
      playgroundCaption: "Perdeyi sürükle veya ← / → tuşlarını kullan",
      playgroundCaptionRight: "Canlı Tarayıcı Önizlemesi",
      showcaseCaption:
        "ShotLite v1.6.0 gerçek 2× Retina çıktısı: sürüklenebilir Önce/Sonra perdesi, taşınabilir 2. Adım rehber çerçevesi ve Piksel Farkı X-Ray (% değişim).",
      benchKicker: "Apple Silicon Canlı Ölçüm",
      benchTitle: "Gömülü tarayıcı değil, gerçek bir sistem aracı.",
      benchDesc:
        "Ağır ekran uygulamaları Chromium taşır, kapandıktan sonra WindowServer'da 20–120 MB GPU tamponu bırakır veya Vision/CoreML modellerini RAM'den hiç atmaz. ShotLite her megabaytı hata olarak ele alır.",
      benchRamTitle: "Soğuk Boşta Fiziksel RAM Kullanımı",
      benchLower: "Düşük daha iyidir",
      benchGpuTitle: "Boşta Tutulan IOSurface GPU Belleği",
      benchAfterClose: "Pencereler kapandıktan sonra",
      benchSizeTitle: "Diskteki Kurulum Boyutu",
      benchHeavyLabel: "Tipik Electron / Ağır Ekran Aracı",
      mech1Title: "Deterministik GPU Tamponu Temizliği",
      mech1Desc:
        "Tüm geçici kaplama, HUD ve pin pencereleri kapanırken <code>releaseBackingStoreAndClose()</code> + <code>malloc_zone_pressure_relief</code> çalıştırır; boşta <code>IOSurface</code> 0 KB'a iner.",
      mech2Title: "116 KB İzole Vision OCR Alt Süreci",
      mech2Desc:
        "Apple Vision/CoreML bir kez yüklenince 80–150 MB RAM tutar. ShotLite ham BGRA pikselleri <code>SLRW</code> protokolüyle <code>ShotLiteOCR</code> sürecine aktarır; iş bitince OS ML belleğinin %100'ünü geri alır.",
      mech3Title: "Donanım WindowServer Kırpma",
      mech3Desc:
        "60 FPS klip kaydı, uzun sayfa yakalama ve Önce/Sonra adımları <code>SCStreamConfiguration.sourceRect</code> kullanır; kırpma doğrudan görüntü birleştiricide yapılır.",
      featKicker: "Eksiksiz Görsel Stüdyo",
      featTitle: "Yazılımcı ve tasarımcıların her gün kullandığı her şey.",
      featDesc:
        "Şişkin düzenleme sekmeleri, bulut girişi veya abonelik yok. Her araç doğrudan 120 FPS yakalama katmanından tek tuşla açılır.",
      featClipTitle: "60 FPS MP4/GIF Klip Kaydı + Gizlilik Araçları",
      featClipDesc:
        "Donanım hızlandırmalı H.264 MP4 veya GIF89a kaydı, tıklama halkası ve parola korumalı kısayol göstergesi. X ile API anahtarı, JWT, IBAN ve e-postaları çevrimdışı gizle; I ile kenar yakalayan piksel cetvelini aç.",
      featBeautifyTitle: "Stüdyo Güzelleştirme & Sunum Çerçeveleri",
      featBeautifyDesc:
        "Görselden uyumlu ortam gradyanı çıkar, koyu macOS pencere çerçevesine oturt, önbellekli film greni ekle ve Retina sunum kartını milisaniyeler içinde panoya kopyala.",
      mini1Title: "120 FPS GPU Seçim & Büyüteç",
      mini1Desc: "5 ns/px sıfır-kopya piksel örnekleme ve C tuşuyla anında #HEX renk kopyalama.",
      mini2Title: "Uzun Sayfa (Scrolling) Yakalama",
      mini2Desc: "Sabit üst çubukları tanıyan 1B luma motoruyla uzun doküman ve kod sayfalarını dikey birleştir.",
      mini3Title: "Hayalet (Click-Through) Pinler",
      mini3Desc: "Ekran görüntüsünü pencerelerin üstüne sabitle, saydamlığını ayarla (⌥Kaydır) ve tıklama geçir (L).",
      mini4Title: "Çevrimdışı Vision OCR & QR",
      mini4Desc: "İzole ShotLiteOCR alt süreciyle metin çıkar ve QR/barkodları tamamen yerel olarak çöz.",
      mini5Title: "Vektörel Çizim & Hızlı Bulanıklaştırma",
      mini5Desc: "14 çizim aracı, geri/ileri al geçmişi, adım rozeti, odak ışığı ve sabit noktalı hızlı blur.",
      mini6Title: "Anında Sürükle & Paylaş",
      mini6Desc: "0 MB PNG RAM kullanan disk destekli önizleme kartından Slack, GitHub veya Figma'ya sürükle.",
      installKicker: "ShotLite v1.6.0 Kurulumu",
      installTitle: "On saniyede kur, hemen kullan.",
      installDesc:
        "Resmî Homebrew Cask kanalından (karantina bayrağını otomatik temizler) kur, hazır .dmg paketini indir veya ~15 saniyede kaynak koddan derle.",
      tabBrew: "Homebrew Cask (Önerilen)",
      tabDmg: "Hazır Paket (.dmg)",
      tabSource: "Kaynak Koddan Derle",
      brewNote:
        'Homebrew 7 <code>postflight_steps</code> adımıyla karantina bayrağını otomatik temizler. Cask deposu: <a href="https://github.com/projectartlist/homebrew-tap" target="_blank" rel="noopener">projectartlist/homebrew-tap</a>.',
      dmgNote:
        '<a href="https://github.com/projectartlist/ShotLite/releases/latest" target="_blank" rel="noopener">GitHub Releases (v1.6.0)</a> üzerinden indirin, <code>/Applications</code> içine taşıyın ve ilk açılışta bir kez <code>xattr -cr /Applications/ShotLite.app</code> çalıştırın.',
      sourceNote:
        "macOS 14.0+ ve Swift 6.0+ (Xcode 16+ veya Command Line Tools) gerekir. Derlemeden önce 32 birim ve güvenlik testini çalıştırır.",
      copy: "Kopyala",
      copied: "Kopyalandı",
      xrayOff: "X-Ray Fark (D)",
      xrayOn: "X-Ray Açık · %38.4 Δ",
      footerLeft: "ShotLite · Saf Swift 6 · MIT Lisansı · Sıfır Telemetri"
    }
  };

  let currentLang = "en";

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
  }

  document.querySelectorAll(".lang-btn").forEach((btn) => {
    btn.addEventListener("click", () => applyLanguage(btn.dataset.lang));
  });

  // Auto-detect Turkish browser locale gently if user hasn't picked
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

  // Install Tabs
  const tabBtns = document.querySelectorAll(".tab-btn");
  const tabPanels = document.querySelectorAll(".tab-panel");
  tabBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.getAttribute("aria-controls");
      tabBtns.forEach((b) => b.setAttribute("aria-selected", b === btn ? "true" : "false"));
      tabPanels.forEach((p) => p.classList.toggle("active", p.id === target));
    });
  });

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
        // Fallback ignored if clipboard blocked on non-HTTPS local preview
      }
    });
  });
})();
