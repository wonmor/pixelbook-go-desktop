# Pixelbook Go desktop

Everything I changed on my Pixelbook Go's Ubuntu desktop, and one script that does all of it.
The look is part macOS Big Sur, part ChromeOS: Mac window buttons, a black dock and top bar, ChromeOS icons,
the Google logo and Google Sans.

    git clone https://github.com/wonmor/pixelbook-go-desktop
    cd pixelbook-go-desktop
    ./setup.sh --wallpaper ~/Pictures/your-photo.jpg

It shows what it will do and asks before starting. Restart when it finishes. Made for **Ubuntu 26.04 with GNOME 50**.
On other computers it leaves out the Pixelbook-only parts by itself.

| Option | Does |
|---|---|
| `--only theme,icons` | Sets up only those parts |
| `--skip apps,android` | Sets up everything else |
| `--wallpaper FILE` | Uses your picture on the desktop, lock screen and login screen |
| `--undo` | Puts back your earlier settings and app styling |
| `--help` | Lists the parts |

## Every change

### Theme and colours (`theme`, `settings`)
- WhiteSur Dark, a macOS Big Sur style theme, for the top bar, menus and apps
- Dark style, blue accent colour
- Solid black menus, quick settings, calendar, notifications, dialogs and app switcher
- Solid black app folders, both closed and open, turning dark grey when pointed at
- Thin dark grey outline around quick settings menus, so black on black stays readable
- Solid black top bar with white text, no blur
- Lock screen shows the wallpaper sharp, without blur or dimming
- Battery percentage, 12-hour clock with weekday and date, no hot corner
- New windows open in the centre

### Top left logo (`icons`, `settings`)
- Apple logo changed to the Google "G", then from four colours to white
- Logo menu with lock and power options; the Activities button is hidden

### Icons and pointer (`icons`, `cursors`)
- ChromeOS icons, built from Chromium's own artwork
- Matching round icons drawn for Files, Settings, Terminal, Calculator, Text Editor, Clocks and other GNOME apps
- ChromeOS style folders and trash
- The dock's app button is three dots instead of nine
- McMojave (macOS) pointers

### Fonts (`fonts`)
- Google Sans for the desktop, documents and window titles, instead of SF Pro
- Google Sans Code in the terminal and code, instead of SF Mono
- The same for web pages and apps that ask for the default font, SF Mono or Apple's system font
- Apple's SF fonts hidden, if installed
- KDE, Qt and older GTK apps use Google Sans too

### Window buttons (`buttons`)
- Red, yellow and green at the top left, in the order close, minimize, maximize
- **They zoom like on iPadOS and macOS:** all three grow to 1.3 times their size when you point at them, and the one
  you press or touch grows to 1.7 times, with a short 0.16 second animation
- The same buttons in older GTK 3 apps, growing from 16 to 22 pixels without moving anything around them
- Grey when the window is not in front, in GTK 3 apps

### Dock (`extensions`, `settings`)
- Floating black dock that hides when a window needs the space
- No magnification, no lifting, a small bounce when an app opens
- More padding and more space between icons, smaller icons, slightly rounded corners, no outline
- Fainter separator, black app name labels
- White dot under running apps, 1.8 times further below the icon than the dock normally puts it
- Trash and app button shown
- Pinned: Files, Chromium, Spotify, Terminal, Settings
- Minimized windows get sucked into the dock (magic lamp)

### Touchscreen (`extensions`, our own `dock-blur-bridge@local`)
- One-finger scrolling with glide in the terminal and Claude Code
- Scrolling keeps working after a three-finger swipe; fingers GNOME forgets to report as lifted are dropped after 0.7 seconds
- Holding a finger still, and touching the title bar or tabs, work as before
- Tapping the dock's app button and trash works; before, only a mouse click did
- 3, 4 or 5 finger swipes on the screen; GNOME accepts only 3
- Connects Blur my Shell to this dock, in case you turn dock blur back on

### Touchpad and scrolling (`scroll`, `claude`, `settings`)
- Two-finger scrolling at 70% speed, with a check at login that it still works
- Pixelbook Go touchpad reports a finer resolution, which halves scrolling speed again
- Natural scrolling, tap to click, two-finger right click, faster pointer
- Claude Code: scroll speed 0.5, no speed-up on fast swipes, full-screen view, dark theme

### Keyboard (`keyboard`)
- Top row works as printed: back, refresh, full screen, overview, brightness, play, volume
- **Assistant key** opens a new terminal with a new Claude Code session
- **Assistant + Space** (or Super + /) opens search
- Search key + top row gives F1 to F10; Alt + Backspace is Delete; Alt + brightness changes the keyboard light; Ctrl + overview takes a screenshot

### Search (`search`)
- [Natural Language Search](https://github.com/wonmor/natural-language-search-linux): apps, files, settings and sums as you type, and plain-language requests through Claude Code

### Login screen (`login`)
- Your wallpaper instead of the theme's built-in picture
- Dark password box with clear white text and outline, shadows behind names and messages, darker buttons
- Rebuilt automatically after every system update; if that ever fails, Ubuntu's own login screen is used

### Hardware (`sound`, `camera`)
- Speakers: Intel AVS sound driver settings for MrChromebox firmware
- Built-in microphone: two-channel profile, because the firmware offers two channels and Ubuntu expects four
- Camera: [driver and colour correction](https://github.com/wonmor/pixelbook-go-camera) for the Sony IMX208
- On mains power the computer never sleeps by itself; automatic screen brightness is off

### Apps (`apps`, `android`)
- Steam, Spotify, Zoom, Dropbox, Obsidian
- LibreOffice, GIMP, OBS Studio, Chromium
- Docker, VS Code, GitHub CLI, JetBrains Toolbox, Android Studio, Claude Code, Codex
- Zoom starts with the camera fix
- Waydroid with Google Play for Android apps, with internet access that works alongside Docker

### Surviving updates and upgrades (`keep`)
See [below](#how-it-survives-updates-and-upgrades).

### Tried and changed back
Dock blur, a white dock, and ChromeOS window buttons on the right.

### Made along the way
[Sans Everywhere](https://github.com/wonmor/sans-everywhere) (just the fonts, on any desktop) and
[Glass Capture](https://github.com/wonmor/glass-capture) (records Google Glass).

## How it survives updates and upgrades

Three layers: most things live where Ubuntu does not touch them, a check at every login repairs the rest, and a full
restore runs after moving to a new Ubuntu version.

**1. Out of the way of updates**

| Part | How |
|---|---|
| Theme, icons, pointers, fonts, extensions, settings | In the home folder, which updates and upgrades leave alone |
| Extensions | Automatic extension updates are blocked with a read-only folder, so an untested version cannot replace a working one |
| New GNOME versions | GNOME is told not to refuse an extension only because of its version number |
| Camera | Its own copy in `/opt`, separate from Ubuntu's camera software |
| Microphone | A `dpkg-divert`, so sound updates do not overwrite the two-channel profile |
| Assistant key, top row, touchpad, speakers | Separate files in `/etc` that belong to no Ubuntu package |
| Login screen | An apt hook rebuilds it after every package install or update, from the current Ubuntu theme. If that fails, it falls back to Ubuntu's own login screen, so you can always sign in |

**2. Checked at every login** by `black-shell-check`

- Puts back anything missing: theme, icons, pointers, fonts, extensions, logo, black menus, window button styling and the
  Assistant key's launcher
- Puts back settings that were wiped, and only those, so your own later changes are kept
- Checks the login screen, Assistant key, camera, microphone, Android and apps. These need your password to repair, so it
  shows a notification with the exact command
- `wsf-login-check` does the same for scrolling speed, and keeps the installer in case an update removes it

**3. After an upgrade to a new Ubuntu or GNOME version**

- It notices that the version changed and puts back the whole saved look, after keeping a copy of what was there
- `fix-apps` turns the apps' own package sources back on, which Ubuntu upgrades switch off, and reinstalls missing apps
- `fix-waydroid` does the same for Android apps, and keeps their data

Changed something on purpose? Run `black-shell-save`, and that becomes the look to restore.

**What it cannot promise:** a new GNOME version can break an extension until its maker updates it, and a new camera software
version needs the camera driver rebuilt. A clean reinstall removes everything, but `./setup.sh` brings it back.

## Left out on purpose
Personal photos, accounts, private apps and a few personal settings.

## Before you run it
- It needs your password, about 15 GB free for everything, and a while to download. `--skip apps,android` is much smaller.
- The `keyboard` part keeps an existing `/etc/keyd/cros.conf` if it already has an `[assistant]` section, and replaces it otherwise.
- The first run saves your current settings in `~/.local/share/black-shell-style/before-setup`. `--undo` uses that copy.
- `--undo` does not remove apps, drivers or the login screen look. To undo those:
  - Login screen: `sudo rm /etc/apt/apt.conf.d/99login-screen-style && sudo update-alternatives --remove gdm-theme.gresource /usr/local/share/gnome-shell/login-contrast.gresource && sudo cp /etc/gdm3/greeter.dconf-defaults.before-setup /etc/gdm3/greeter.dconf-defaults`
  - Assistant key: `sudo rm /etc/udev/hwdb.d/62-assistant-key.hwdb && sudo systemd-hwdb update`
  - Scrolling: `wsf disable`, and `sudo rm /etc/udev/hwdb.d/61-pixelbook-touchpad.hwdb && sudo systemd-hwdb update`
  - Camera: `./uninstall.sh` in the pixelbook-go-camera repository
- What was tested: the look, fonts, extensions and settings parts were run in an empty home folder and compared with
  the original desktop. The parts that need a password were set up step by step on the original laptop, and have not
  been run from this script on a fresh one.

## Credits
Downloaded from their makers during setup: [WhiteSur](https://github.com/vinceliuice/WhiteSur-gtk-theme) and
[McMojave cursors](https://github.com/vinceliuice/McMojave-cursors) by vinceliuice,
[Dash2Dock Lite](https://github.com/icedman/dash2dock-lite), [Blur my Shell](https://github.com/aunetx/blur-my-shell),
[Logo Menu](https://github.com/Aryan20/Logomenu), [Magic Lamp](https://github.com/hermes83/compiz-alike-magic-lamp-effect),
[Wayland Scroll Factor](https://github.com/daniel-g-carrasco/wayland-scroll-factor), [keyd](https://github.com/rvaiya/keyd),
[Waydroid](https://waydro.id) and Google Sans (SIL Open Font License).

Included here: icons from Chromium (BSD licence, `keep/chromeos-icons-LICENSE`), arranged with
[cros-icon-theme](https://github.com/neo-lacros/cros-icon-theme); some symbols from GNOME's apps and icon theme;
login styles from GNOME Shell, Yaru and WhiteSur; GTK 3 button pictures from WhiteSur. Those keep their own licences.
The scripts and the rest are MIT licensed.

Not affiliated with Google, Apple, Canonical or Anthropic. Google, the Google logo, ChromeOS and Pixelbook are
trademarks of Google LLC. macOS is a trademark of Apple Inc.
