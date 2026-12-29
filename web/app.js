(() => {
  const cfg = window.PROMPT_AND_LOAD_CONFIG || {};
  const ASSET_NAME = cfg.assetName || "prompt_and_load.exe";

  const $ = (id) => document.getElementById(id);

  function formatBytes(bytes) {
    if (!bytes || bytes <= 0) return "";
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  function formatDate(iso) {
    if (!iso) return "";
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return "";
    return d.toLocaleDateString(undefined, {
      year: "numeric",
      month: "short",
      day: "numeric",
    });
  }

  function detectGitHubRepo() {
    if (cfg.repo && cfg.repo.includes("/")) return cfg.repo.trim();
    const host = window.location.hostname;
    if (host.endsWith(".github.io")) {
      const owner = host.slice(0, -".github.io".length);
      const segments = window.location.pathname.split("/").filter(Boolean);
      if (owner && segments.length > 0) {
        return `${owner}/${segments[0]}`;
      }
    }
    return "";
  }

  function isLocalHost() {
    const h = window.location.hostname;
    return (
      h === "localhost" ||
      h === "127.0.0.1" ||
      h === "0.0.0.0" ||
      h.startsWith("192.168.") ||
      h.startsWith("10.") ||
      /^172\.(1[6-9]|2\d|3[0-1])\./.test(h) ||
      h.endsWith(".local")
    );
  }

  function setSha(sha) {
    const row = $("sha-row");
    const el = $("sha-value");
    if (!sha || !row || !el) return;
    el.textContent = sha;
    row.hidden = false;
  }

  function updateDownloadUI({ url, releasesUrl, repoUrl, version, size, date, sha, isLan }) {
    const dlBtn = $("download-btn");
    const relBtn = $("releases-btn");
    const pill = $("source-pill");
    const pillText = $("source-pill-text");

    if (url && dlBtn) {
      dlBtn.href = url;
      dlBtn.removeAttribute("aria-disabled");
    }
    if (releasesUrl && relBtn) {
      relBtn.href = releasesUrl;
      relBtn.hidden = false;
    }
    if (repoUrl) {
      const footerRepo = $("footer-repo");
      if (footerRepo) footerRepo.href = repoUrl;
    }
    if (version) $("meta-version").textContent = version;
    if (size) $("meta-size").textContent = size;
    if (date) $("meta-date").textContent = date;
    if (sha) setSha(sha);

    if (isLan && pill && pillText) {
      pill.classList.add("is-lan");
      pillText.textContent = "LAN Direct";
    } else if (pillText) {
      pillText.textContent = "GitHub Releases";
    }
  }

  async function initDownloadSource() {
    // 1. Check if served by web/scripts/serve_lan.py (full LAN speed, zero internet).
    if (isLocalHost()) {
      try {
        const res = await fetch("/downloads/build_info.json", { cache: "no-store" });
        if (res.ok) {
          const info = await res.json();
          updateDownloadUI({
            url: `/downloads/${info.file || ASSET_NAME}`,
            version: info.version || "LAN build",
            size: formatBytes(info.size_bytes) || "Ready",
            date: formatDate(info.built_at) || "Local",
            sha: info.sha256 || "",
            isLan: true,
          });
          return;
        }
      } catch (_) {
        // Fall through to GitHub Releases.
      }
    }

    // 2. GitHub Pages / public distribution via GitHub Releases.
    const repo = detectGitHubRepo();
    if (!repo) {
      $("meta-version").textContent = "Set repo in config.js";
      return;
    }

    const repoUrl = `https://github.com/${repo}`;
    const releasesUrl = `${repoUrl}/releases`;
    const directUrl = `${repoUrl}/releases/latest/download/${ASSET_NAME}`;

    updateDownloadUI({
      url: directUrl,
      releasesUrl,
      repoUrl,
      version: "latest",
      size: "Windows x64",
      date: "GitHub Release",
      isLan: false,
    });

    try {
      const apiRes = await fetch(`https://api.github.com/repos/${repo}/releases/latest`, {
        headers: { Accept: "application/vnd.github+json" },
      });
      if (!apiRes.ok) return;
      const release = await apiRes.json();
      const exeAsset = (release.assets || []).find((a) => a.name === ASSET_NAME);
      const shaMatch = (release.body || "").match(/\b([a-f0-9]{64})\b/i);

      updateDownloadUI({
        url: exeAsset ? exeAsset.browser_download_url : directUrl,
        releasesUrl: release.html_url || releasesUrl,
        repoUrl,
        version: release.tag_name || "latest",
        size: exeAsset ? formatBytes(exeAsset.size) : "Windows x64",
        date: formatDate(release.published_at) || "Latest",
        sha: shaMatch ? shaMatch[1] : "",
        isLan: false,
      });
    } catch (_) {
      // Static fallback URL already set above.
    }
  }

  // Copy SHA-256 button
  const copyBtn = $("copy-sha-btn");
  if (copyBtn) {
    copyBtn.addEventListener("click", async () => {
      const sha = $("sha-value").textContent;
      if (!sha) return;
      try {
        await navigator.clipboard.writeText(sha);
        copyBtn.textContent = "Copied";
        setTimeout(() => {
          copyBtn.textContent = "Copy";
        }, 1600);
      } catch (_) {
        copyBtn.textContent = "Select manually";
      }
    });
  }

  // Deterministic preview of the in-game Prompt Weapon Forge
  function previewPrompt(raw) {
    const text = (raw || "").trim().toLowerCase();
    let archetype = "Rifle";
    let mode = "AUTO";
    let damage = 24;
    let rate = 8.0;
    let mag = 28;
    let recoil = 1.6;

    if (/shotgun|boom|buck|slug|pump|sawed/.test(text)) {
      archetype = "Shotgun";
      mode = "SHOTGUN";
      damage = 88;
      rate = 1.4;
      mag = 6;
      recoil = 4.6;
    } else if (/sniper|rail|long|bolt|scope|marksman/.test(text)) {
      archetype = "Sniper";
      mode = "SEMI";
      damage = 94;
      rate = 0.9;
      mag = 5;
      recoil = 4.2;
    } else if (/rocket|launcher|grenade|mortar|cannon|explosive/.test(text)) {
      archetype = "Launcher";
      mode = "SEMI";
      damage = 90;
      rate = 0.8;
      mag = 4;
      recoil = 4.8;
    } else if (/smg|submachine|mini|uzi|spray|needle|rapid/.test(text)) {
      archetype = "SMG";
      mode = "AUTO";
      damage = 14;
      rate = 13.5;
      mag = 40;
      recoil = 1.2;
    } else if (/pistol|revolver|handgun|deagle|magnum/.test(text)) {
      archetype = "Sidearm";
      mode = "SEMI";
      damage = 42;
      rate = 3.5;
      mag = 8;
      recoil = 2.4;
    } else if (/burst|carbine|pulse/.test(text)) {
      archetype = "Carbine";
      mode = "BURST";
      damage = 28;
      rate = 6.5;
      mag = 24;
      recoil = 1.8;
    }

    if (/heavy|giant|mega|cannon|brutal|chunky/.test(text)) {
      damage = Math.min(100, damage * 1.25);
      rate = Math.max(0.6, rate * 0.78);
      recoil = Math.min(6.0, recoil * 1.25);
    }
    if (/fast|rapid|hyper|turbo|light|quick/.test(text)) {
      rate = Math.min(15.0, rate * 1.25);
      damage = Math.max(8, damage * 0.85);
    }
    if (/laser|plasma|beam|neon|photon/.test(text)) {
      recoil = Math.max(0.4, recoil * 0.65);
    }
    if (/tiny|pocket|compact/.test(text)) {
      mag = Math.max(4, Math.round(mag * 0.75));
    }

    const titleWords = (raw || "Service Rifle")
      .trim()
      .split(/\s+/)
      .slice(0, 4)
      .map((w) => w.charAt(0).toUpperCase() + w.slice(1).toLowerCase());

    $("weapon-name").textContent = titleWords.join(" ");
    $("weapon-badge").textContent = `${archetype} · ${mode}`;

    $("bar-dmg").style.width = `${Math.min(100, Math.round(damage))}%`;
    $("val-dmg").textContent = Math.round(damage);

    $("bar-rate").style.width = `${Math.min(100, Math.round((rate / 15) * 100))}%`;
    $("val-rate").textContent = `${rate.toFixed(1)}/s`;

    $("bar-mag").style.width = `${Math.min(100, Math.round((mag / 60) * 100))}%`;
    $("val-mag").textContent = String(mag);

    $("bar-recoil").style.width = `${Math.min(100, Math.round((recoil / 6) * 100))}%`;
    $("val-recoil").textContent = `${recoil.toFixed(1)}°`;
  }

  const form = $("prompt-form");
  const input = $("prompt-input");
  const chips = document.querySelectorAll(".chip");

  if (form && input) {
    form.addEventListener("submit", (e) => {
      e.preventDefault();
      previewPrompt(input.value);
    });

    chips.forEach((chip) => {
      chip.addEventListener("click", () => {
        chips.forEach((c) => c.classList.remove("active"));
        chip.classList.add("active");
        input.value = chip.dataset.prompt || "";
        previewPrompt(input.value);
      });
    });

    previewPrompt(input.value);
  }

  initDownloadSource();
})();
