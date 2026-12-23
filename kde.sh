#!/usr/bin/env bash
# Save or restore my KDE Plasma setup.
#   ./kde.sh save                      copy this machine's KDE setup into the repo
#   ./kde.sh install [--no-packages]   set up KDE from the repo (run while logged out of Plasma)
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIGS=(kdeglobals kwinrc kglobalshortcutsrc kscreenlockerrc powerdevilrc
         plasmashellrc plasma-org.kde.plasma.desktop-appletsrc)
DATA=(kwin/scripts/krohnkite plasma/plasmoids/local.dwmpager)
APT_PACKAGES=(kde-plasma-desktop bluedevil kde-config-screenlocker)
PACMAN_PACKAGES=(plasma-meta)

save() {
  mkdir -p "$REPO/.config" "$REPO/.local/share"
  # Drops wallpapers, desktop file names and per-machine sections. The repo is on GitHub.
  python3 - "$HOME" "$REPO" "${CONFIGS[@]}" <<'PY'
import os, re, shutil, sys
home, repo, names = sys.argv[1], sys.argv[2], sys.argv[3:]
APPLETS = "plasma-org.kde.plasma.desktop-appletsrc"
assets = os.path.join(repo, ".local/share/kde-setup")

def sections(text):
    out = [["", []]]
    for line in text.splitlines():
        if line.startswith("["):
            out.append([line, []])
        else:
            out[-1][1].append(line)
    return out

for name in names:
    src = os.path.join(home, ".config", name)
    if not os.path.exists(src):
        print(f"skipped (not found): {name}")
        continue
    secs = sections(open(src, encoding="utf-8").read())
    if name == APPLETS:
        # Keep panels only. Plasma creates the desktops itself on a new machine.
        panels = {re.match(r"\[Containments\]\[(\d+)\]$", h).group(1) for h, b in secs
                  if re.match(r"\[Containments\]\[\d+\]$", h) and "plugin=org.kde.panel" in b}
    kept = []
    for head, body in secs:
        if "Wallpaper" in head or head.startswith(("[Tiling]", "[Xwayland]", "[ScreenMapping]")):
            continue
        m = re.match(r"\[Containments\]\[(\d+)\]", head)
        if m and m.group(1) not in panels:
            continue
        if name == "kglobalshortcutsrc":
            body = [l for l in body if not l.startswith("switch-to-activity-")]
        new = []
        for line in body:
            m = re.match(r"customButtonImage=(/.+)", line)
            if m and os.path.isfile(m.group(1)):
                os.makedirs(assets, exist_ok=True)
                base = os.path.basename(m.group(1))
                shutil.copyfile(m.group(1), os.path.join(assets, base))
                line = f"customButtonImage=@HOME@/.local/share/kde-setup/{base}"
            new.append(line.replace(home + "/", "@HOME@/"))
        kept.append("\n".join(([head] if head else []) + new).strip("\n"))
    with open(os.path.join(repo, ".config", name), "w", encoding="utf-8") as f:
        f.write("\n\n".join(k for k in kept if k) + "\n")
    print(f"saved {name}")
PY
  for d in "${DATA[@]}"; do
    [ -d "$HOME/.local/share/$d" ] || { echo "skipped (not found): $d"; continue; }
    rm -rf "${REPO:?}/.local/share/$d"
    mkdir -p "$REPO/.local/share/$(dirname "$d")"
    cp -r "$HOME/.local/share/$d" "$REPO/.local/share/$d"
    echo "saved $d"
  done
  echo "Done. Review with: git -C $REPO diff"
}

install_setup() {
  if pgrep -u "$(id -u)" -x plasmashell >/dev/null && [ "${KDE_FORCE:-0}" != 1 ]; then
    echo "Plasma is running and would overwrite these files."
    echo "Log out, press Ctrl+Alt+F3, log in there and run this again."
    exit 1
  fi
  if [ "${1:-}" != "--no-packages" ]; then
    if command -v pacman >/dev/null; then sudo pacman -Syu --needed "${PACMAN_PACKAGES[@]}"
    elif command -v apt >/dev/null; then sudo apt update && sudo apt install "${APT_PACKAGES[@]}"
    else echo "No apt or pacman found: install KDE Plasma yourself."; fi
  fi
  local backup f d
  backup="$HOME/kde-backup-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$backup/.config" "$backup/.local/share" "$HOME/.config" "$HOME/.local/share"
  for f in "${CONFIGS[@]}"; do
    [ -f "$REPO/.config/$f" ] || continue
    [ ! -f "$HOME/.config/$f" ] || cp -p "$HOME/.config/$f" "$backup/.config/"
    sed "s|@HOME@|$HOME|g" "$REPO/.config/$f" > "$HOME/.config/$f"
    chmod 600 "$HOME/.config/$f"
  done
  # The snap and native Ghostty packages use different launcher names.
  if ! command -v snap >/dev/null || ! snap list ghostty >/dev/null 2>&1; then
    sed -i 's/ghostty_ghostty\.desktop/com.mitchellh.ghostty.desktop/' "$HOME/.config/kglobalshortcutsrc"
  fi
  for d in "${DATA[@]}" kde-setup; do
    [ -d "$REPO/.local/share/$d" ] || continue
    if [ -d "$HOME/.local/share/$d" ]; then
      mkdir -p "$backup/.local/share/$(dirname "$d")"
      mv "$HOME/.local/share/$d" "$backup/.local/share/$d"
    fi
    mkdir -p "$HOME/.local/share/$(dirname "$d")"
    cp -r "$REPO/.local/share/$d" "$HOME/.local/share/$d"
  done
  echo "Done. Old files are in $backup. Log in to Plasma (Wayland) to see the setup."
}

case "${1:-}" in
  save) save ;;
  install) shift; install_setup "$@" ;;
  *) sed -n '2,4p' "$0"; exit 1 ;;
esac
