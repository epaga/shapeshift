#!/bin/bash
# Installs ShapeShift. Paste this into Terminal:
#
#   curl -fsSL https://raw.githubusercontent.com/epaga/shapeshift/main/install.sh | bash
#
# What it does:
#   1. Installs Apple's free Command Line Tools if they are missing (an Apple dialog asks you).
#   2. Downloads ShapeShift's source into ~/ShapeShift/Source. Your tools live next to it, in ~/ShapeShift/Tools.
#   3. Builds the app into ~/Applications and opens it.
# Running it again rebuilds the app and keeps your tools.
set -euo pipefail

REPO="${SHAPESHIFT_REPO:-epaga/shapeshift}"
DEST="${SHAPESHIFT_DIR:-$HOME/ShapeShift/Source}"
APPS="$HOME/Applications"

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\n\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

main() {
  [[ "$(uname)" == Darwin ]] || fail "ShapeShift is a Mac app."
  [[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ]] ||
    fail "ShapeShift needs macOS 26 (Tahoe) or later. You have $(sw_vers -productVersion). Update in System Settings → General → Software Update."

  if ! xcode-select -p >/dev/null 2>&1 || ! xcrun -f swiftc >/dev/null 2>&1; then
    say "ShapeShift needs Apple's Command Line Tools (free, about 1 GB)."
    echo "A window from Apple opens now. Click Install and accept the license."
    echo "This Terminal window waits until it is done. It can take 5 to 20 minutes."
    xcode-select --install >/dev/null 2>&1 || true
    until xcode-select -p >/dev/null 2>&1 && xcrun -f swiftc >/dev/null 2>&1; do sleep 5; done
    say "Command Line Tools are ready."
  fi

  if [[ -f "$DEST/build.sh" ]]; then
    say "ShapeShift is already in $DEST. Rebuilding it; your tools stay as they are."
  else
    [[ -e "$DEST" ]] && fail "$DEST already exists and is not ShapeShift. Move it away, or set SHAPESHIFT_DIR to another folder."
    say "Downloading ShapeShift into ${DEST}…"
    mkdir -p "$(dirname "$DEST")"
    git clone --quiet --depth 1 "${SHAPESHIFT_GIT_URL:-https://github.com/$REPO.git}" "$DEST"
  fi

  mkdir -p "$APPS"
  echo "$APPS" > "$DEST/.app-folder"

  say "Building ShapeShift. This takes about a minute the first time…"
  "$DEST/build.sh"

  say "ShapeShift is installed and open. 🎉"
  echo "  • It is in your Applications folder (in your home folder): find it with Spotlight, ⌘Space then “ShapeShift”."
  echo "  • Next: connect an AI. ShapeShift shows you how, or open ShapeShift → Settings (⌘,)."
  echo "  • Your tools are files in ~/ShapeShift/Tools."
}

main "$@"
