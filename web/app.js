(() => {
  const cfg = window.PROMPT_AND_LOAD_CONFIG || {};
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
    if (url) document.querySelectorAll("[data-download]").forEach((link) => { link.href = url; });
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
    $("source-pill").hidden = !isLan;
  }

  async function init() {
    if (isLocalHost()) {
      try {
        const res = await fetch("/downloads/build_info.json", { cache: "no-store" });
        if (res.ok) {
          const info = await res.json();
          updateUI({
            url: `/downloads/${info.file}`,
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
    // The file is named after its version, so without the metadata below only the page is known.
    const latestUrl = `${repoUrl}/releases/latest`;

    updateUI({
      url: latestUrl,
      releasesUrl,
      repoUrl,
      version: "latest",
      size: "Windows, 64-bit",
      isLan: false,
    });

    // Prefer build-time release_info.json baked by GitHub Pages (no API rate limits).
    try {
      const bakedRes = await fetch("release_info.json", { cache: "no-cache" });
      if (bakedRes.ok) {
        const baked = await bakedRes.json();
        updateUI({
          url: baked.download_url || latestUrl,
          releasesUrl: baked.releases_url || releasesUrl,
          repoUrl,
          version: baked.tag || "latest",
          size: formatBytes(baked.size_bytes) || "Windows, 64-bit",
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
      const exeAsset = (release.assets || []).find((a) => a.name.endsWith(".exe"));
      const shaMatch = (release.body || "").match(/\b([a-f0-9]{64})\b/i);

      updateUI({
        url: exeAsset ? exeAsset.browser_download_url : latestUrl,
        releasesUrl: release.html_url || releasesUrl,
        repoUrl,
        version: release.tag_name || "latest",
        size: exeAsset ? formatBytes(exeAsset.size) : "Windows, 64-bit",
        date: formatDate(release.published_at) || "Latest",
        sha: shaMatch ? shaMatch[1] : "",
        isLan: false,
      });
    } catch (_) {
      // Fallback URL already set.
    }
  }

  // Real weapons from resources/weapons, with the numbers the game shows.
  const WEAPONS = [
    { file: "shark_week", prompt: "launcher that shoots homing sharks", name: "Shark Week", rarity: "Rare", stats: "75 damage, 1.1 shots a second, 4 rounds", abilities: ["Shots chase enemies", "Fires sharks"], flavor: "They can smell fear. And lag." },
    { file: "ping_pong", prompt: "revolver whose bullets bounce until they find someone", name: "Ping Pong Pistol", rarity: "Uncommon", stats: "55 damage, 2.4 shots a second, 6 rounds", abilities: ["Shots bounce towards enemies"], flavor: "The house always wins. The ceiling helps." },
    { file: "vampire_weekend", prompt: "blood red burst rifle that drinks", name: "Vampire Weekend", rarity: "Rare", stats: "26 damage, 10 shots a second, 18 rounds", abilities: ["Target takes more damage", "Hits heal you"], flavor: "Exsanguination, but make it fashion." },
    { file: "happy_meal", prompt: "machine that fires cheeseburgers at people", name: "Happy Meal", rarity: "Epic", stats: "80 damage, 1.6 shots a second, 6 rounds", abilities: ["Shots fly in an arc", "Explodes", "Fires burgers"], flavor: "Would you like splash damage with that?" },
    { file: "event_horizon", prompt: "sniper that opens black holes", name: "Event Horizon", rarity: "Rare", stats: "55 damage, 0.8 shots a second, 2 rounds", abilities: ["Hold to charge a bigger shot", "Opens a black hole"], flavor: "Does not come with a return policy." },
    { file: "return_to_sender", prompt: "boomerang donut gun", name: "Return to Sender", rarity: "Rare", stats: "48 damage, 2.2 shots a second, 8 rounds", abilities: ["Shots come back", "Fires donuts"], flavor: "It's not littering if it comes back." },
  ];
  const RARITY_COLORS = {"Common": "#d8d3c4", "Uncommon": "#5fbf4a", "Rare": "#4a90e8", "Epic": "#a855e0", "Legendary": "#ff9a1f"};

  function showWeapon(weapon) {
    const image = $("weapon-image");
    image.src = `assets/weapons/${weapon.file}.webp`;
    image.alt = weapon.name;
    $("weapon-rarity").textContent = weapon.rarity;
    $("weapon-rarity").style.setProperty("--rarity", RARITY_COLORS[weapon.rarity]);
    $("weapon-name").textContent = weapon.name;
    $("weapon-stats").textContent = weapon.stats;
    $("weapon-abilities").replaceChildren(...weapon.abilities.map((text) => Object.assign(document.createElement("li"), { textContent: text })));
    $("weapon-flavor").textContent = weapon.flavor;
    image.classList.remove("is-new");
    void image.offsetWidth; // Restarts the animation.
    image.classList.add("is-new");
    for (const button of $("prompts").children) button.setAttribute("aria-pressed", String(button.dataset.file === weapon.file));
  }

  for (const weapon of WEAPONS) {
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.file = weapon.file;
    button.textContent = `“${weapon.prompt}”`;
    button.addEventListener("click", () => showWeapon(weapon));
    $("prompts").append(button);
  }
  showWeapon(WEAPONS[0]);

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
