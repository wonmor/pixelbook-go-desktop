#!/bin/bash
# Set up the whole desktop in one go: ./setup.sh
# See ./setup.sh --help for choosing parts, using your own wallpaper, and undoing the look.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
keep=~/.local/share/black-shell-style
ext=~/.local/share/gnome-shell/extensions
icons=~/.local/share/icons
all=(packages theme icons cursors fonts extensions search buttons settings claude keyboard scroll sound camera login apps android keep)
declare -A about=(
  [packages]="Small tools the other parts need"
  [theme]="WhiteSur Dark (macOS Big Sur look) with solid black menus"
  [icons]="ChromeOS icons, three-dot app button, white Google logo"
  [cursors]="McMojave (macOS) mouse pointers"
  [fonts]="Google Sans everywhere, Google Sans Code in the terminal"
  [extensions]="Dock, blur, logo menu, minimize animation, touchscreen fixes"
  [search]="Spotlight-style search that understands plain language"
  [buttons]="Red, yellow and green window buttons that grow when touched"
  [settings]="Dock, top bar, colours, wallpaper and every other setting"
  [claude]="Claude Code: slower, steadier scrolling and full-screen view"
  [keyboard]="Top-row keys, and the Assistant key opens Claude Code (Pixelbook)"
  [scroll]="Slower two-finger scrolling"
  [sound]="Speakers and built-in microphone (Pixelbook Go)"
  [camera]="Camera driver with colour correction (Pixelbook Go)"
  [login]="Login screen photo and readable password box"
  [apps]="Steam, Spotify, Zoom, LibreOffice, Docker and more"
  [android]="Android apps with Google Play (Waydroid)"
  [keep]="Check at every login, and repair what an update removed"
)
usage() {
  cat <<U
Usage: ./setup.sh [options]
  --only a,b        Set up only these parts
  --skip a,b        Set up everything except these parts
  --wallpaper FILE  Use this picture for the desktop, lock screen and login screen
  --yes             Do not ask before starting
  --undo            Put back the settings and app styling from before the first run
Parts:
U
  for p in "${all[@]}"; do printf '  %-11s %s\n' "$p" "${about[$p]}"; done
}
die() { echo "$1" >&2; exit 1; }

only= skip= wallpaper= yes= undo=
while [ $# -gt 0 ]; do
  case $1 in
    --only|--skip|--wallpaper) [ $# -ge 2 ] || die "$1 needs a value"; printf -v "${1#--}" %s "$2"; shift 2;;
    --yes) yes=1; shift;; --undo) undo=1; shift;;
    -h|--help) usage; exit;; *) usage >&2; exit 2;;
  esac
done
[ "$(id -u)" != 0 ] || die "Run this as yourself, not with sudo. It asks for your password when it needs it."
first=$keep/before-setup
setting_names() { cut -f1 "$here/styles/settings.list"; printf '/org/gnome/desktop/%s\n' background/picture-uri background/picture-uri-dark screensaver/picture-uri; }

if [ -n "$undo" ]; then
  [ -f "$first/settings.dconf" ] || die "There is no saved copy from before setup."
  systemctl --user disable black-shell-check.service 2>/dev/null
  dconf reset -f /org/gnome/shell/extensions/; dconf load / < "$first/settings.dconf"
  while read -r k; do dconf reset "$k"; done < "$first/unset-keys"
  for d in gtk-3.0 gtk-4.0 fontconfig xsettingsd; do rm -rf ~/.config/"$d"; [ ! -e "$first/$d" ] || cp -a "$first/$d" ~/.config/; done
  rm -f ~/.gtkrc-2.0; [ ! -e "$first/.gtkrc-2.0" ] || cp -a "$first/.gtkrc-2.0" ~/
  echo "Your earlier settings and app styling are back. Log out and in. Installed apps, drivers and the login screen were left as they are; see README.md."
  exit
fi

. /etc/os-release
[ "${ID:-}" = ubuntu ] || die "This is made for Ubuntu."
command -v gnome-shell >/dev/null || die "This is made for the GNOME desktop."
[ "$(gnome-shell --version | grep -oE '[0-9]+' | head -1)" = 50 ] || echo "Note: this was made for GNOME 50. Some extensions may not load on yours."
model=$(cat /sys/class/dmi/id/product_name 2>/dev/null); vendor=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)
[ -z "$wallpaper" ] || [ -f "$wallpaper" ] || die "No such picture: $wallpaper"
[ -z "$wallpaper" ] || wallpaper=$(realpath "$wallpaper")
for p in ${only//,/ } ${skip//,/ }; do [ -n "${about[$p]:-}" ] || die "Unknown part: $p"; done
parts=()
for p in "${all[@]}"; do
  [ -z "$only" ] || [[ ,$only, == *,$p,* ]] || continue
  [[ ,$skip, != *,$p,* ]] || continue
  case $p in
    keyboard) [ "$vendor" = Google ] || { echo "Leaving out $p: this is not a Google laptop."; continue; };;
    sound|camera) [ "$model" = Atlas ] || { echo "Leaving out $p: this is not a Pixelbook Go."; continue; };;
  esac
  parts+=("$p")
done
[ ${#parts[@]} -gt 0 ] || die "Nothing to do."
echo "This will set up:"; for p in "${parts[@]}"; do printf '  %-11s %s\n' "$p" "${about[$p]}"; done
if [ -z "$yes" ]; then read -rp "Continue? [y/N] " a; [[ $a == [yY]* ]] || exit 1; fi

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$keep"; cp -r "$here/keep/." "$keep/"; sed -i "s#@HOME@#$HOME#g" "$keep/99-hide-sf-fonts.conf"
if [ ! -f "$first/settings.dconf" ]; then
  mkdir -p "$first"
  setting_names | while read -r k; do [ -n "$(dconf read "$k")" ] || echo "$k"; done > "$first/unset-keys"
  for d in gtk-3.0 gtk-4.0 fontconfig xsettingsd; do [ ! -e ~/.config/$d ] || cp -a ~/.config/$d "$first/"; done
  [ ! -e ~/.gtkrc-2.0 ] || cp -a ~/.gtkrc-2.0 "$first/"
  dconf dump / > "$first/settings.dconf"
fi

apt_install() { sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"; }
fetch() { # address, file, sha256 (optional)
  curl -fsSL --retry 3 -o "$2" "$1" || return 1
  [ -z "${3:-}" ] || echo "$3  $2" | sha256sum -c --quiet - || { echo "The download from $1 is not the expected file."; return 1; }
}
clone() { # address, commit, folder
  git init -q "$3" && git -C "$3" fetch -q --depth 1 "$1" "$2" && git -C "$3" checkout -q FETCH_HEAD
}

do_packages() {
  sudo apt-get update -q
  apt_install git curl unzip sassc libglib2.0-dev-bin libglib2.0-bin dconf-cli gtk-update-icon-cache fontconfig ffmpeg python3 \
    gnome-shell-extensions gnome-shell-extension-manager ptyxis localsearch tinysparql libnotify-bin
}

do_theme() {
  clone https://github.com/vinceliuice/WhiteSur-gtk-theme d5782652d412137e26fb8ff55b55a5572e4c6995 "$work/whitesur" || return 1
  # Dark, solid title bars, Finder-style Files, 30% panel, rounded when maximized; also styles newer GNOME apps
  find ~/.config/gtk-4.0 -maxdepth 1 -type l -delete 2>/dev/null
  (cd "$work/whitesur" && ./install.sh -c dark -o normal -N mojave --round --shell -i apple -p 30 -l </dev/null) || return 1
  local css=~/.themes/WhiteSur-Dark/gnome-shell/gnome-shell.css f
  [ -f "$css" ] || return 1
  for f in menus login-contrast; do { echo; cat "$here/keep/$f.css"; } >> "$css"; done
}

do_icons() {
  mkdir -p "$icons/custom"
  tar -C "$icons" -xzf "$here/keep/chromeos-icons.tar.gz" || return 1
  cp "$here/keep/google-logo-white.svg" "$icons/custom/"; cp "$here/styles/google-logo-colour.svg" "$icons/custom/google-logo.svg"
}

do_cursors() {
  clone https://github.com/vinceliuice/McMojave-cursors 7d0bfc1f91028191cdc220b87fd335a235ee4439 "$work/cursors" || return 1
  mkdir -p "$icons/McMojave-cursors"; cp -r "$work/cursors/dist/." "$icons/McMojave-cursors/"
}

do_fonts() {
  local base=https://raw.githubusercontent.com/google/fonts/main/ofl d=~/.local/share/fonts f fc=~/.config/fontconfig
  mkdir -p "$d/Google-Sans" "$d/Google-Sans-Code" "$fc/conf.d"
  for f in 'GoogleSans[GRAD,opsz,wght].ttf' 'GoogleSans-Italic[GRAD,opsz,wght].ttf' OFL.txt; do [ -s "$d/Google-Sans/$f" ] || curl -gfsSL --retry 3 -o "$d/Google-Sans/$f" "$base/googlesans/$f" || return 1; done
  for f in 'GoogleSansCode[wght].ttf' 'GoogleSansCode-Italic[wght].ttf' OFL.txt; do [ -s "$d/Google-Sans-Code/$f" ] || curl -gfsSL --retry 3 -o "$d/Google-Sans-Code/$f" "$base/googlesanscode/$f" || return 1; done
  cp "$keep/fonts.conf" "$fc/fonts.conf"; cp "$keep/99-hide-sf-fonts.conf" "$fc/conf.d/"
  tar -C "$d" -czf "$keep/google-fonts.tar.gz" Google-Sans Google-Sans-Code
  fc-cache -f
  # KDE and Qt apps
  if command -v kwriteconfig6 >/dev/null; then
    for f in font menuFont toolBarFont; do kwriteconfig6 --file kdeglobals --group General --key $f 'Google Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'; done
    kwriteconfig6 --file kdeglobals --group WM --key activeFont 'Google Sans,10,-1,5,700,0,0,0,0,0,0,0,0,0,0,1'
  fi
}

do_extensions() {
  local u v sum
  while read -r u v sum; do
    fetch "https://extensions.gnome.org/download-extension/$u.shell-extension.zip?version_tag=$v" "$work/$u.zip" "$sum" || return 1
    mkdir -p "$ext/$u"; unzip -qo "$work/$u.zip" -d "$ext/$u" || return 1
    [ ! -d "$ext/$u/schemas" ] || glib-compile-schemas "$ext/$u/schemas"
  done <<'L'
dash2dock-lite@icedman.github.com 71180 14db6849ba6edcb63f25032007e182d2b7d842568e9c1386587d7a08c6c53abe
blur-my-shell@aunetx 80569 d59eddfe41c3e9c4ef770a93299066a2e92ee65d81415eae069ba5633a0caf0a
logomenu@aryan_k 75631 78e6507d9aa033a17e7e2997ac5a1190b327b97ba019a313f1a9285854753ed2
compiz-alike-magic-lamp-effect@hermes83.github.com 76122 a3a445a0f0329b581fec6edd2c33f143eec9b267cbb9b028bb6d7bff990cc420
L
  cp -r "$here/keep/dock-blur-bridge@local" "$ext/"
  # Stop extensions replacing themselves with versions that were not tested here
  mkdir -p ~/.local/share/gnome-shell/extension-updates; chmod 555 ~/.local/share/gnome-shell/extension-updates
}

do_search() {
  git clone -q --depth 1 https://github.com/wonmor/natural-language-spotlight-search "$work/search" && "$work/search/install.sh"
}

do_buttons() {
  mkdir -p ~/.config/gtk-3.0 ~/.config/gtk-4.0 ~/.config/xsettingsd
  find ~/.config/gtk-3.0 -maxdepth 1 -type l -delete
  cp -r "$here/styles/gtk-3.0/." ~/.config/gtk-3.0/
  cp "$here/styles/gtk4-settings.ini" ~/.config/gtk-4.0/settings.ini; cp "$here/styles/gtk4-colors.css" ~/.config/gtk-4.0/colors.css
  cp "$here/styles/gtk4-window_decorations.css" ~/.config/gtk-4.0/window_decorations.css
  cp "$here/styles/xsettingsd.conf" ~/.config/xsettingsd/; cp "$here/styles/gtkrc-2.0" ~/.gtkrc-2.0
  local css=~/.config/gtk-4.0/gtk.css
  # The theme makes this a link; use a real file, so the theme's own copy stays as it was
  [ ! -L "$css" ] || cp --remove-destination "$(readlink -f "$css")" "$css"
  [ -f "$css" ] || { echo "Set up the theme part first."; return 1; }
  grep -qF 'end mac window buttons' "$css" || { printf "@import 'colors.css';\n\n\n"; cat "$here/styles/gtk4-buttons.css"; } >> "$css"
}

do_settings() {
  local k v id
  while IFS=$'\t' read -r k v; do
    case $k in
      */shell/enabled-extensions) # keep the ones you already use
        v=$(python3 -c 'import ast,sys
def l(s): return ast.literal_eval(s.replace("@as ","") or "[]")
a,b=l(sys.argv[1]),l(sys.argv[2]); print(a+[x for x in b if x not in a])' "$(dconf read "$k")" "$v");;
      */media-keys/custom-keybindings)
        v=$(python3 -c 'import ast,sys
def l(s): return ast.literal_eval(s.replace("@as ","") or "[]")
a,b=l(sys.argv[1]),l(sys.argv[2]); print(a+[x for x in b if x not in a])' "$(dconf read "$k")" "$v");;
    esac
    dconf write "$k" "${v//@HOME@/$HOME}" || echo "Could not set $k"
  done < "$here/styles/settings.list"
  id=$(gsettings get org.gnome.Ptyxis default-profile-uuid 2>/dev/null | tr -d "'")
  [ -z "$id" ] || dconf write "/org/gnome/Ptyxis/Profiles/$id/palette" "'macos'"
  if [ -n "$wallpaper" ]; then
    mkdir -p ~/.local/share/backgrounds; cp "$wallpaper" ~/.local/share/backgrounds/
    v="'file://$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$HOME/.local/share/backgrounds/$(basename "$wallpaper")")'"
    for k in background/picture-uri background/picture-uri-dark screensaver/picture-uri; do dconf write "/org/gnome/desktop/$k" "$v"; done
  fi
}

do_claude() {
  command -v claude >/dev/null || [ -x ~/.local/bin/claude ] || { fetch https://claude.ai/install.sh "$work/claude.sh" && bash "$work/claude.sh"; } || return 1
  python3 - <<'P'
import json, os
p = os.path.expanduser('~/.claude/settings.json')
s = json.load(open(p)) if os.path.exists(p) else {}
s.setdefault('env', {})['CLAUDE_CODE_SCROLL_SPEED'] = '0.5'
s.update(tui='fullscreen', theme='dark', wheelScrollAccelerationEnabled=False)
os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p + '.new', 'w') as f: json.dump(s, f, indent=2)
os.replace(p + '.new', p)
P
}

do_keyboard() {
  if ! command -v keyd >/dev/null; then
    apt_install build-essential && clone https://github.com/rvaiya/keyd f564288ac2b19d2305a5b39023c474805ff8fce5 "$work/keyd" || return 1
    make -C "$work/keyd" && sudo make -C "$work/keyd" install || return 1
  fi
  sudo install -D -m644 "$here/hardware/local-overrides.quirks" /etc/libinput/local-overrides.quirks
  install -D -m755 "$here/home/new-claude-terminal" ~/.local/bin/new-claude-terminal
  sudo systemctl enable --now keyd && sudo bash "$keep/fix-assistant-key" && touch "$keep/used-keyboard"
}

do_scroll() {
  local deb=wayland-scroll-factor_1.0.7-1_amd64.deb d=~/.local/share/wsf-keep
  mkdir -p "$d" ~/.config/systemd/user ~/.local/bin; chmod 755 "$work"
  fetch https://github.com/daniel-g-carrasco/wayland-scroll-factor/releases/download/v1.0.7/$deb "$work/$deb" 7d567ee4416b3083e710a6684ff64165e1c9539a6310550cea19a58e42d2b5ac || return 1
  cp "$work/$deb" "$d/"; command -v wsf >/dev/null || apt_install "$work/$deb" || return 1
  wsf set --scroll-vertical 0.7 --scroll-horizontal 0.7 && wsf enable || return 1
  if [ "$model" = Atlas ]; then sudo install -m644 "$here/hardware/61-pixelbook-touchpad.hwdb" /etc/udev/hwdb.d/ && sudo systemd-hwdb update; fi
  install -m755 "$here/home/wsf-login-check" ~/.local/bin/; cp "$here/home/wsf-login-check.service" ~/.config/systemd/user/
  systemctl --user daemon-reload; systemctl --user enable wsf-login-check.service
}

do_sound() {
  sudo install -m644 "$here/hardware/snd-avs.conf" /etc/modprobe.d/snd-avs.conf
  # MrChromebox firmware offers two microphone channels, but Ubuntu's profile expects four
  local p=/usr/share/alsa/ucm2/conf.d/avs_dmic/Google-Atlas-1.0.conf
  if [ ! -e "$p.ubuntu" ]; then sudo dpkg-divert --local --rename --divert "$p.ubuntu" --add "$p" || return 1; fi
  sudo ln -sfn ../../Intel/avs/avs_dmic/DMIC-2ch.conf "$p"
  systemctl --user restart wireplumber
}

do_camera() {
  git clone -q --depth 1 https://github.com/wonmor/pixelbook-go-camera "$work/camera" && (cd "$work/camera" && ./install.sh)
}

do_login() {
  local pic=$wallpaper
  [ -n "$pic" ] || pic=$(gsettings get org.gnome.desktop.background picture-uri-dark | python3 -c 'import sys,urllib.parse;u=sys.stdin.read().strip().strip(chr(39));print(urllib.parse.unquote(u[7:]) if u.startswith("file://") else "")')
  if [ -z "$pic" ] || ! ffmpeg -loglevel error -y -i "$pic" -frames:v 1 -vf "scale='min(3840,iw)':-2" -q:v 3 "$keep/login-background.jpg"; then
    echo "Using a black login background, because the wallpaper is not a picture this can convert."
    ffmpeg -loglevel error -y -f lavfi -i color=black:s=1920x1080 -frames:v 1 "$keep/login-background.jpg" || return 1
  fi
  [ -f /etc/gdm3/greeter.dconf-defaults.before-setup ] || sudo cp -a /etc/gdm3/greeter.dconf-defaults /etc/gdm3/greeter.dconf-defaults.before-setup
  sudo bash "$keep/fix-login-screen" && touch "$keep/used-login"
}

do_apps() {
  local t=$work/apps url f bad=; mkdir -p "$t"; chmod 755 "$work" "$t"
  sudo bash "$keep/fix-apps" || bad=1
  if ! command -v zoom >/dev/null; then fetch https://zoom.us/client/latest/zoom_amd64.deb "$t/zoom.deb" && apt_install "$t/zoom.deb" libxcb-xtest0 || bad=1; fi
  if [ -x /opt/libcamera-imx208/bin/with-camera ] && [ -f /usr/share/applications/Zoom.desktop ]; then
    mkdir -p ~/.local/share/applications
    sed 's#^Exec=/usr/bin/zoom#Exec=/opt/libcamera-imx208/bin/with-camera /usr/bin/zoom#' /usr/share/applications/Zoom.desktop > ~/.local/share/applications/Zoom.desktop
  fi
  apt_install adb code gh || bad=1
  [ -e /snap/chromium ] || sudo snap install chromium || bad=1
  [ -x ~/.local/bin/codex ] || { fetch https://chatgpt.com/codex/install.sh "$t/codex.sh" && CODEX_NON_INTERACTIVE=true sh "$t/codex.sh"; } || bad=1
  mkdir -p ~/.local/opt
  if [ ! -d ~/.local/opt/jetbrains-toolbox ]; then
    url=$(curl -fsSL 'https://data.services.jetbrains.com/products/releases?code=TBA&latest=true&type=release' | python3 -c 'import json,sys;print(json.load(sys.stdin)["TBA"][0]["downloads"]["linux"]["link"])')
    fetch "$url" "$t/toolbox.tgz" && mkdir "$t/tb" && tar -C "$t/tb" --strip-components=1 -xzf "$t/toolbox.tgz" && mv "$t/tb" ~/.local/opt/jetbrains-toolbox &&
      launcher jetbrains-toolbox "JetBrains Toolbox" bin/jetbrains-toolbox bin/toolbox-tray-color.png || bad=1
  fi
  if [ ! -d ~/.local/opt/android-studio ]; then
    url=$(curl -fsSL https://developer.android.com/studio | grep -oE 'https://[^" ]*android-studio-[^" ]*linux\.tar\.gz' | head -1)
    fetch "$url" "$t/studio.tgz" && tar -C ~/.local/opt -xzf "$t/studio.tgz" && launcher android-studio "Android Studio" bin/studio bin/studio.svg || bad=1
  fi
  touch "$keep/used-apps"; [ -z "$bad" ]
}
launcher() { # folder, name, program, icon
  local o=~/.local/opt/$1; mkdir -p ~/.local/share/applications
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec="%s" %%f\nIcon=%s\nTerminal=false\nCategories=Development;\n' "$2" "$o/$3" "$o/$4" > ~/.local/share/applications/"$1".desktop
}

do_android() {
  sudo bash "$keep/fix-waydroid" || return 1
  touch "$keep/used-android"
  [ -f /var/lib/waydroid/images/system.img ] || sudo waydroid init -s GAPPS || return 1
  echo "To use Google Play, register this device once: open Waydroid, then follow https://docs.waydro.id/faq/google-play-certification"
}

do_keep() {
  mkdir -p ~/.local/bin ~/.config/systemd/user
  install -m755 "$here/home/black-shell-save" "$here/home/black-shell-check" "$here/home/new-claude-terminal" ~/.local/bin/
  cp "$here/home/black-shell-check.service" ~/.config/systemd/user/
  ~/.local/bin/black-shell-save || return 1
  echo "ubuntu $VERSION_ID gnome $(gnome-shell --version | grep -oE '[0-9]+' | head -1)" > "$keep/release"
  systemctl --user daemon-reload; systemctl --user enable black-shell-check.service
}

failed=()
for p in "${parts[@]}"; do
  echo; echo "== $p: ${about[$p]}"
  "do_$p" || { failed+=("$p"); echo "!! $p did not finish"; }
done
echo
if [ ${#failed[@]} -gt 0 ]; then echo "Not finished: ${failed[*]}. The rest is set up. To retry: ./setup.sh --only $(IFS=,; echo "${failed[*]}")"; else echo "Everything is set up."; fi
echo "Restart the computer to see it all."
[ ${#failed[@]} -eq 0 ]
