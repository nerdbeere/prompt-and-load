# Prompt & Load — Website, Logo & Distribution

Everything for the public website, brand logo, and fast local Windows `.exe` distribution lives inside `web/` (plus `.github/workflows/` for GitHub Actions). A `web/.gdignore` file keeps Godot from importing or packing this folder into the game build.

## Folder Layout

```text
web/
├── .gdignore                 # Keeps Godot out of this folder
├── index.html                # GitHub Pages & LAN download site
├── styles.css                # Game-matched palette, zero external CDNs
├── app.js                    # Auto-detects LAN Direct vs GitHub Releases
├── config.js                 # Optional custom-domain repo override
├── assets/
│   ├── shots/, weapons/     # Pictures from the game
│   ├── logo-mark.svg         # Square emblem (256x256)
│   ├── logo-mark-mono.svg    # One-colour white (#ffffff) stencil mark
│   ├── logo-full.svg         # Horizontal lockup (all text outlined, Godot-safe)
│   ├── logo-wordmark.svg     # Outlined wordmark only (for main menu title)
│   ├── favicon.svg           # Compact browser tab icon
│   └── fonts/                # Chakra Petch (Regular, SemiBold, Bold) + OFL.txt
└── scripts/
    ├── build_windows.sh      # Fast local Godot headless Windows .exe export
    ├── release.sh            # Build + publish .exe to GitHub Releases via gh
    └── serve_lan.py          # Zero-internet LAN web server for instant downloads
```

---

## Fast Iteration Workflows

### 1. Distribute via GitHub Releases (Public Repo + GitHub Pages)
Build locally on your Mac in seconds and upload straight to the `latest` GitHub Release (never committing `.exe` binaries into git history). The uploaded file is named after the tag, e.g. `prompt_and_load_v0.2.0.exe`:

```bash
# Rolling 'latest' release (fastest for rapid LAN iteration)
./web/scripts/release.sh

# Or a versioned release tag
./web/scripts/release.sh v0.2.0 --notes "Balanced shotguns and new arena cover"
```

The GitHub Pages site automatically detects `<owner>/<repo>` from `<owner>.github.io/<repo>/` and fetches the latest release version, size, date, and SHA-256 checksum.

### 2. Zero-Internet LAN Distribution (Slow / Offline LAN)
When internet is slow and everyone is on the same Wi-Fi/Ethernet, serve the exact same website + freshly built `.exe` directly from your Mac at full LAN speed:

```bash
python3 web/scripts/serve_lan.py --build
```

Share the printed `http://<your-lan-ip>:8080/` URL with your friends. The page automatically switches to **LAN Direct** mode and serves `build/prompt_and_load.exe` without touching the internet.

---

## One-Time GitHub Setup

1. Initialize git and push to a public GitHub repo:
   ```bash
   git init -b main
   git add .
   git commit -m "Initial commit"
   gh repo create prompt-and-load --public --source=. --push
   ```
2. In your GitHub repo, go to **Settings → Pages → Build and deployment → Source** and choose **GitHub Actions**.
3. Push any change in `web/` (or run the **Deploy GitHub Pages** workflow manually). Your site will be live at `https://<your-username>.github.io/<repo>/`.
4. Run `./web/scripts/release.sh` to publish your first `prompt_and_load_<tag>.exe`.

> **Optional:** To use the new logo as the Godot project icon as well, copy `web/assets/logo-mark.svg` over `icon.svg`.
