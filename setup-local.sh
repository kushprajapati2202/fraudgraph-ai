#!/usr/bin/env bash
# One command to set up FraudGraph locally (Linux, macOS or WSL). Safe to re-run.
#
#   bash setup-local.sh           # install everything, create .env, run the tests
#   bash setup-local.sh --run     # ...then start the API (:8000) and UI (:5173)
#   bash setup-local.sh --skip-checks
#
# Installs into your home directory, no sudo: uv (~/.local/bin), Python 3.12 venv
# (~/.venvs/fraudgraph), Node 20 (~/.local/node), SQLite DB (~/.cache/fraudgraph).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

run=0; checks=1
for arg in "$@"; do
  case "$arg" in
    --run) run=1 ;;
    --skip-checks) checks=0 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)"; exit 2 ;;
  esac
done

# Windows (Git Bash / MSYS / Cygwin): the toolchain is Linux, so re-run this script inside WSL.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    if command -v wsl.exe >/dev/null 2>&1; then
      echo "==> Windows shell detected; running setup inside WSL"
      exec wsl.exe --cd "$(pwd -W)" bash setup-local.sh "$@"
    fi
    echo "WSL not found. Install it (wsl --install) or, with Python 3.12 + Node 20 on Windows, run:"
    echo "  powershell -ExecutionPolicy Bypass -File scripts\\windows\\fg.ps1 setup -Native"
    exit 1 ;;
esac

for tool in curl tar xz; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing '$tool'. Install it first (e.g. sudo apt install curl tar xz-utils)."; exit 1; }
done

if [[ "$PWD" == /mnt/* ]]; then
  echo "Note: repo is on a Windows drive ($PWD). That works, but installs and tests run faster from ~/ in WSL."
fi

bash scripts/wsl/setup.sh

# Offer to add a Gemini key when .env has none (optional: deterministic features work without it).
if [ -t 0 ] && ! grep -qE '^GEMINI_API_KEY=.+' .env; then
  read -r -p "Paste a GEMINI_API_KEY (Enter to skip; get one at https://aistudio.google.com/apikey): " key
  if [ -n "$key" ]; then
    tmp="$(mktemp)"
    grep -v '^GEMINI_API_KEY=' .env > "$tmp" || true
    { echo "GEMINI_API_KEY=$key"; cat "$tmp"; } > .env && rm -f "$tmp"
    echo "==> Saved GEMINI_API_KEY to .env"
  fi
fi

if [ "$checks" -eq 1 ]; then
  bash scripts/wsl/check.sh
fi

echo
echo "Ready. Start it with:  bash scripts/wsl/dev.sh   then open http://127.0.0.1:5173"
echo "Single-URL mode:      bash scripts/wsl/serve.sh then open http://127.0.0.1:8000"
echo "From Windows:         .\\scripts\\windows\\fg.ps1 dev   (or: bash setup-local.sh --skip-checks --run)"

if [ "$run" -eq 1 ]; then
  exec bash scripts/wsl/dev.sh
fi
