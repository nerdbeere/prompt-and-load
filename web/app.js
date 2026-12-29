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
    return d.toLocaleDateString(undefined, { year: "numeric", month: "short", day: "numeric" });
  }

  function detectGitHubRepo() {
    if (cfg.repo && cfg.repo.includes("/")) return cfg.repo.trim();
    const host = window.location.hostname;
    if (host.endsWith(".github.io")) {
      const owner = host.slice(0, -".github.io".length);
      const segments = window.location.pathname.split("/").filter(Boolean);
      if (owner && segments.length > 0) return `${owner}/${segments[0]}`;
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

  function updateUI({ url, releasesUrl, repoUrl, version, size, date, sha, isLan }) {
    if (url) $("download-btn").href = url;
    if (releasesUrl) {
      $("releases-btn").href = releasesUrl;
      $("releases-btn").hidden = false;
    }
    if (repoUrl) $("footer-repo").href = repoUrl;
    if (version) $("meta-version").textContent = version;
    if (size) $("meta-size").textContent = size;
    if (date) $("meta-date").textContent = date;
    if (sha) {
      $("sha-value").textContent = sha;
      $("sha-row").hidden = false;
    }
    if (isLan) {
      $("source-pill").classList.add("is-lan");
      $("source-pill-text").textContent = "LAN Direct";
    } else {
      $("source-pill-text").textContent = "GitHub Releases";
    }
  }

  async function init() {
    if (isLocalHost()) {
      try {
        const res = await fetch("/downloads/build_info.json", { cache: "no-store" });
        if (res.ok) {
          const info = await res.json();
          updateUI({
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

    const repo = detectGitHubRepo();
    if (!repo) {
      $("meta-version").textContent = "Set repo in config.js";
      return;
    }

    const repoUrl = `https://github.com/${repo}`;
    const releasesUrl = `${repoUrl}/releases`;
    const directUrl = `${repoUrl}/releases/latest/download/${ASSET_NAME}`;

    updateUI({
      url: directUrl,
      releasesUrl,
      repoUrl,
      version: "latest",
      size: "Windows x64",
      date: "GitHub Release",
      isLan: false,
    });

    // Prefer build-time release_info.json baked by GitHub Pages (no API rate limits).
    try {
      const bakedRes = await fetch("release_info.json", { cache: "no-cache" });
      if (bakedRes.ok) {
        const baked = await bakedRes.json();
        updateUI({
          url: baked.download_url || directUrl,
          releasesUrl: baked.releases_url || releasesUrl,
          repoUrl,
          version: baked.tag || "latest",
          size: formatBytes(baked.size_bytes) || "Windows x64",
          date: formatDate(baked.published_at) || "Latest",
          sha: baked.sha256 || "",
          isLan: false,
        });
        return;
      }
    } catch (_) {
      // Fall back to live GitHub API below.
    }

    try {
      const apiRes = await fetch(`https://api.github.com/repos/${repo}/releases/latest`, {
        headers: { Accept: "application/vnd.github+json" },
      });
      if (!apiRes.ok) return;
      const release = await apiRes.json();
      const exeAsset = (release.assets || []).find((a) => a.name === ASSET_NAME);
      const shaMatch = (release.body || "").match(/\b([a-f0-9]{64})\b/i);

      updateUI({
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
      // Fallback URL already set.
    }
  }

  const copyBtn = $("copy-sha-btn");
  if (copyBtn) {
    copyBtn.addEventListener("click", async () => {
      const sha = $("sha-value").textContent;
      if (!sha) return;
      try {
        await navigator.clipboard.writeText(sha);
        copyBtn.textContent = "Copied";
        setTimeout(() => { copyBtn.textContent = "Copy"; }, 1500);
      } catch (_) {}
    });
  }

  init();
})();
