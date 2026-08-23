#!/usr/bin/env bash
# Restore GNOME look-and-feel: themes, extension settings, wallpaper.
# Idempotent. Run after the extensions themselves are installed, otherwise
# their settings load into keys nothing reads yet (harmless, but they will
# not take effect until the extension exists).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> dconf settings"
load() {
  local f="$HERE/dconf/$1.dconf" path="$2"
  [ -s "$f" ] || { echo "    skip $1 (empty)"; return; }
  dconf load "$path" < "$f" && echo "    loaded $1 -> $path"
}
load interface        /org/gnome/desktop/interface/
load background       /org/gnome/desktop/background/
load screensaver      /org/gnome/desktop/screensaver/
load wm-preferences   /org/gnome/desktop/wm/preferences/
load mutter           /org/gnome/mutter/
load peripherals      /org/gnome/desktop/peripherals/
load shell-extensions /org/gnome/shell/extensions/
load shell            /org/gnome/shell/

echo "==> wallpapers"
mkdir -p "$HOME/backgrounds"
cp -an "$HERE/backgrounds/." "$HOME/backgrounds/" 2>/dev/null || true
echo "    -> ~/backgrounds"

echo "==> themes"
# The GTK/shell theme is Orchis, installed from upstream rather than vendored
# here: the built variants are ~65 MB, which does not belong in git.
if [ -d "$HOME/.themes/OrchisPurple-Dark-Compact" ]; then
  echo "    Orchis already present"
else
  cat <<'MSG'
    Orchis is NOT installed. To rebuild it:
      git clone --depth 1 https://github.com/vinceliuice/Orchis-theme.git /tmp/Orchis
      /tmp/Orchis/install.sh -t purple -c dark -s compact
    Icon theme (Yaru-purple) ships with Ubuntu's yaru-theme-icon package.
MSG
fi

echo "==> extensions"
echo "    see extensions.txt; settings are already loaded above"
echo "done. Log out and back in for the shell theme to apply."
