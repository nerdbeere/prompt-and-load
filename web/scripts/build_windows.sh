#!/usr/bin/env bash
set -euo pipefail

# Local Windows .exe export for Prompt & Load (fast iteration on macOS / Linux).
# Does not modify any game files; writes output to <repo>/build/.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
OUTPUT_EXE="${BUILD_DIR}/prompt_and_load.exe"
PRESET_NAME="Windows Desktop"

find_godot() {
  if [[ -n "${GODOT_BIN:-}" && -x "${GODOT_BIN}" ]]; then
    echo "${GODOT_BIN}"
    return
  fi
  if command -v godot >/dev/null 2>&1; then
    command -v godot
    return
  fi
  if [[ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
    echo "/Applications/Godot.app/Contents/MacOS/Godot"
    return
  fi
  echo "ERROR: Godot binary not found. Set GODOT_BIN=/path/to/Godot or install /Applications/Godot.app." >&2
  exit 1
}

GODOT="$(find_godot)"

# Safety check: never leak .env into exported PCK.
if ! grep -q '\.env' "${ROOT_DIR}/export_presets.cfg"; then
  echo "ERROR: export_presets.cfg does not exclude .env! Aborting build." >&2
  exit 1
fi

mkdir -p "${BUILD_DIR}"

echo "==> Exporting '${PRESET_NAME}' with ${GODOT}"
"${GODOT}" --headless --path "${ROOT_DIR}" --export-release "${PRESET_NAME}" "${OUTPUT_EXE}"

if [[ ! -f "${OUTPUT_EXE}" ]]; then
  echo "ERROR: Export finished but ${OUTPUT_EXE} was not created." >&2
  echo "       Make sure Godot export templates are installed for your Godot version." >&2
  exit 1
fi

SIZE_BYTES="$(stat -f%z "${OUTPUT_EXE}" 2>/dev/null || stat -c%s "${OUTPUT_EXE}")"
SIZE_MB="$(awk "BEGIN {printf \"%.1f\", ${SIZE_BYTES}/1048576}")"
SHA256="$(shasum -a 256 "${OUTPUT_EXE}" | awk '{print $1}')"
BUILT_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
GIT_SHA="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo "local")"

printf "%s  prompt_and_load.exe\n" "${SHA256}" > "${OUTPUT_EXE}.sha256"

cat > "${BUILD_DIR}/build_info.json" <<EOF
{
  "file": "prompt_and_load.exe",
  "version": "${VERSION_TAG:-local-${GIT_SHA}}",
  "commit": "${GIT_SHA}",
  "built_at": "${BUILT_AT}",
  "size_bytes": ${SIZE_BYTES},
  "sha256": "${SHA256}"
}
EOF

echo "==> Built:  ${OUTPUT_EXE} (${SIZE_MB} MB)"
echo "==> SHA256: ${SHA256}"
