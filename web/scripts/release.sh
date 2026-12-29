#!/usr/bin/env bash
set -euo pipefail

# Build locally and publish prompt_and_load.exe to GitHub Releases via `gh`.
#
# Usage:
#   ./web/scripts/release.sh                 # Fast LAN iteration: updates rolling 'latest' release
#   ./web/scripts/release.sh v0.2.0          # Creates/updates a tagged release v0.2.0
#   ./web/scripts/release.sh --skip-build    # Uploads existing build/prompt_and_load.exe
#
# The uploaded file carries the tag in its name: prompt_and_load_v0.2.0.exe

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
OUTPUT_EXE="${BUILD_DIR}/prompt_and_load.exe"
SHA_FILE="${OUTPUT_EXE}.sha256"

TAG="latest"
SKIP_BUILD=0
NOTES=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --notes|-n)
      NOTES="${2:-}"
      shift 2
      ;;
    -h|--help)
      sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      TAG="$1"
      shift
      ;;
  esac
done

if ! command -v gh >/dev/null 2>&1; then
  echo "ERROR: GitHub CLI (gh) is required. Install with: brew install gh" >&2
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  echo "ERROR: Not logged in to GitHub CLI. Run: gh auth login" >&2
  exit 1
fi

if [[ "${SKIP_BUILD}" -eq 0 ]]; then
  VERSION_TAG="${TAG}" "${SCRIPT_DIR}/build_windows.sh"
fi

if [[ ! -f "${OUTPUT_EXE}" ]]; then
  echo "ERROR: ${OUTPUT_EXE} not found. Run without --skip-build first." >&2
  exit 1
fi

cd "${ROOT_DIR}"

BUILT_AT="$(date -u +"%Y-%m-%d %H:%M UTC")"
GIT_SHA="$(git rev-parse --short HEAD 2>/dev/null || echo "local")"
SHA256="$(awk '{print $1}' "${SHA_FILE}" 2>/dev/null || shasum -a 256 "${OUTPUT_EXE}" | awk '{print $1}')"

ASSET="prompt_and_load_${TAG}.exe"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT
cp "${OUTPUT_EXE}" "${STAGE_DIR}/${ASSET}"
printf "%s  %s\n" "${SHA256}" "${ASSET}" > "${STAGE_DIR}/${ASSET}.sha256"

if [[ -z "${NOTES}" ]]; then
  NOTES="Windows Desktop build (\`${GIT_SHA}\`, ${BUILT_AT})

- **File:** \`${ASSET}\` (single-file Windows x86_64 executable, embedded PCK)
- **SHA-256:** \`${SHA256}\`

### Quick Start
1. Download \`${ASSET}\`
2. Double-click to launch (click **More info -> Run anyway** if Windows SmartScreen prompts)
3. Host a LAN match or join via automatic LAN discovery (UDP 7777/7778)"
fi

# The website passes it on, and the game only updates to a file with this checksum.
if [[ "${NOTES}" != *"${SHA256}"* ]]; then
  NOTES="${NOTES}

SHA-256: \`${SHA256}\`"
fi

if gh release view "${TAG}" >/dev/null 2>&1; then
  echo "==> Updating existing GitHub Release '${TAG}'..."
  gh release upload "${TAG}" "${STAGE_DIR}/${ASSET}" "${STAGE_DIR}/${ASSET}.sha256" --clobber
  gh release edit "${TAG}" --notes "${NOTES}" --latest
else
  echo "==> Creating GitHub Release '${TAG}'..."
  gh release create "${TAG}" "${STAGE_DIR}/${ASSET}" "${STAGE_DIR}/${ASSET}.sha256" \
    --title "Prompt & Load (${TAG})" \
    --notes "${NOTES}" \
    --latest
fi

echo "==> Published! Direct download URL:"
REPO_URL="$(gh repo view --json url -q .url)"
echo "    ${REPO_URL}/releases/download/${TAG}/${ASSET}"
