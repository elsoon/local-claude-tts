#!/usr/bin/env bash
# Installs on-demand, fully local text-to-speech for Claude Code (Linux).
#
#   bash install.sh              CPU-only PyTorch (~0.8 GB). Works on any machine.
#   bash install.sh --gpu        PyTorch with CUDA (~5.7 GB). Uses an NVIDIA GPU; can still run on CPU.
#   bash install.sh --reinstall  Rebuild the Python environment even if it is already there.
#
# Safe to re-run: an existing environment with the right PyTorch build is kept.
set -euo pipefail
cd "$(dirname "$0")"

GPU=0
REINSTALL=0
for arg in "$@"; do
  case "$arg" in
    --gpu) GPU=1 ;;
    --reinstall) REINSTALL=1 ;;
    -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)"; exit 1 ;;
  esac
done

APP="$HOME/.local/share/cc-tts"
BIN="$HOME/.local/bin"
SETTINGS="$HOME/.claude/settings.json"
VENV="$APP/venv"
MARKETPLACE="local-claude-tts"
PLUGIN="speak"

missing=()
command -v espeak-ng >/dev/null || missing+=(espeak-ng)
command -v pacat     >/dev/null || missing+=("pacat (Ubuntu/Debian: pulseaudio-utils, Arch: libpulse)")
if ((${#missing[@]})); then
  echo "Please install first: ${missing[*]}"
  echo "  Ubuntu/Debian: sudo apt install espeak-ng pulseaudio-utils"
  echo "  Arch:          sudo pacman -S --needed espeak-ng libpulse"
  exit 1
fi
if ! command -v uv >/dev/null; then
  echo "Please install uv first (Kokoro needs Python 3.10-3.12; uv provides it):"
  echo "  curl -LsSf https://astral.sh/uv/install.sh | sh"
  exit 1
fi

# ------------------------------------------------------------------ Python environment
want=$([ "$GPU" = 1 ] && echo cuda || echo cpu)
have=$("$VENV/bin/python" -c 'import torch, kokoro; print("cuda" if torch.version.cuda else "cpu")' 2>/dev/null || true)
mkdir -p "$APP" "$BIN"
if [ "$have" = "$want" ] && [ "$REINSTALL" = 0 ]; then
  echo "==> Python environment already has the $want build of PyTorch, keeping it (--reinstall to rebuild)"
else
  [ -n "$have" ] && echo "==> Replacing the $have environment with a $want one"
  # --seed adds pip: misaki uses it to fetch its spaCy English model on first run.
  # --clear replaces an existing environment (e.g. when switching CPU <-> GPU).
  uv venv --clear --seed --python 3.12 "$VENV"
  if ((GPU)); then
    echo "==> Installing PyTorch with CUDA (GPU build, a few GB)"
    VIRTUAL_ENV="$VENV" uv pip install --quiet torch
  else
    echo "==> Installing CPU-only PyTorch (about 1 GB; use --gpu for the CUDA build)"
    VIRTUAL_ENV="$VENV" uv pip install --quiet torch --index-url https://download.pytorch.org/whl/cpu
  fi
  # torch is already satisfied above, so this keeps the chosen build.
  VIRTUAL_ENV="$VENV" uv pip install --quiet "kokoro>=0.9.4" numpy
fi

echo "==> Installing the speak command into $BIN"
{ echo "#!$VENV/bin/python"; tail -n +2 speak; } > "$BIN/speak"
chmod 755 "$BIN/speak"

echo "==> Downloading the voice model and voices (one time; afterwards everything runs offline)"
"$VENV/bin/python" - <<'PY'
import warnings; warnings.filterwarnings("ignore")
from kokoro import KPipeline
for lang, voices in {"a": ["af_heart", "af_bella", "am_michael", "am_fenrir"], "b": ["bf_emma", "bm_george"]}.items():
    p = KPipeline(lang_code=lang, repo_id="hexgrad/Kokoro-82M")
    for v in voices:
        for _ in p("Ready.", voice=v):
            pass
        print("   voice ready:", v)
import torch; print("   CUDA available:", torch.cuda.is_available())
PY

# ------------------------------------------------------------------ Claude Code plugin (/speak)
if ! command -v claude >/dev/null; then
  echo
  echo "NOTE: 'claude' not found, so the /speak command was not installed. Once Claude Code is"
  echo "installed, re-run this script (or: claude plugin marketplace add \"$PWD\" &&"
  echo "claude plugin install $PLUGIN@$MARKETPLACE)."
else
  # Earlier versions loaded the plugin via CLAUDE_CODE_PLUGIN_DIRS; remove that so it isn't loaded twice.
  if [ -f "$SETTINGS" ] && grep -q "CLAUDE_CODE_PLUGIN_DIRS" "$SETTINGS"; then
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
    python3 - "$SETTINGS" "$PWD/claude-mod" <<'PY'
import json, sys
path, mod = sys.argv[1], sys.argv[2]
s = json.load(open(path))
env = s.get("env", {})
if env.get("CLAUDE_CODE_PLUGIN_DIRS", "").rstrip("/") == mod:
    del env["CLAUDE_CODE_PLUGIN_DIRS"]
    if not env:
        s.pop("env", None)
    json.dump(s, open(path, "w"), indent=2)
    print("==> Removed the old CLAUDE_CODE_PLUGIN_DIRS entry (backup saved next to settings.json)")
PY
  fi
  echo "==> Installing the /speak command as a Claude Code plugin (read from this folder)"
  # A local-folder marketplace is read from the folder itself, so edits here apply after /reload-plugins.
  claude plugin marketplace list 2>/dev/null | grep -q "$PWD" || claude plugin marketplace add "$PWD"
  claude plugin install "$PLUGIN@$MARKETPLACE"
fi

echo
echo "Done. Restart your Claude Code sessions, then inside one type:   /speak"
echo "Check everything with:  speak doctor"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "NOTE: add $BIN to your PATH." ;; esac
