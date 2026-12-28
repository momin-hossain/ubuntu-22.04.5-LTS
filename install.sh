#!/bin/bash
# =====================================================================
#  install.sh - rebuild Momen's Ubuntu 22.04 setup on a fresh install.
#
#    ./install.sh            everything
#    ./install.sh apps       only apps (Chrome, VS Code, XAMPP, Node, Git...)
#    ./install.sh home       only your files, scripts, extensions, settings
#    ./install.sh system     only system tweaks (disks, boot logo, login screen...)
#    ./install.sh speed      only speed fixes - safe on any Ubuntu 22.04 PC
#    ./install.sh updates    only automatic security updates (Ubuntu + Chrome)
#    ./install.sh previews   only Files video/photo previews (Mac style, no film holes)
#    ./install.sh screenshot only the camera-button fix (screenshot on a real click only)
#    ./install.sh ram        only the "PC freezes when RAM is full" fix (zram + earlyoom +
#                            browser memory saver) - safe on any Ubuntu 22.04 PC
#
#  When it finishes: RESTART the PC. Extensions switch on at next login.
#  Made for Ubuntu 22.04 / GNOME 42 only.
# =====================================================================
set -u
R="$(cd "$(dirname "$0")" && pwd)"
PART="${1:-all}"
NODE_VER=22.20.0
GIT_VER=2.46.1
XAMPP_VER=8.2.12
step() { echo; echo "=================== $* ==================="; }
want() { [ "$PART" = all ] || [ "$PART" = "$1" ]; }

grep -q 'jammy' /etc/os-release || { echo "This is for Ubuntu 22.04 only. Stopping."; exit 1; }
[ "$EUID" -ne 0 ] || { echo "Run as your normal user (not sudo). It will ask for the password."; exit 1; }
sudo -v || exit 1
( while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) 2>/dev/null &

auto_updates() {  # security updates (Ubuntu + Chrome) on; nothing else is changed
[ -f /etc/apt/apt.conf.d/20auto-upgrades ] && sudo cp -n /etc/apt/apt.conf.d/20auto-upgrades /etc/apt/apt.conf.d/20auto-upgrades.bak
sudo tee /etc/apt/apt.conf.d/20auto-upgrades >/dev/null <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "0";
APT::Periodic::AutocleanInterval "7";
APT::Periodic::Unattended-Upgrade "1";
EOF
# Chrome only updates through apt on Linux: let security auto-updates include it.
echo 'Unattended-Upgrade::Origins-Pattern { "origin=Google LLC"; };' | sudo tee /etc/apt/apt.conf.d/51chrome-auto >/dev/null
sudo systemctl enable --now apt-daily.timer apt-daily-upgrade.timer 2>/dev/null
}

ram_fix() {  # stop the PC freezing when RAM fills up (many VS Code / Chrome / Brave windows)
# A PPA that renamed itself (e.g. ondrej/php -> "deprecated") makes apt update fail: accept it.
sudo apt-get update -qq --allow-releaseinfo-change
dpkg -s zram-tools earlyoom >/dev/null 2>&1 || sudo apt-get install -y zram-tools earlyoom

# zram: compressed swap in RAM, as big as RAM (only uses real memory as it fills; ~3:1 for
# browser/editor memory). Used before any disk swapfile.
[ -f /etc/default/zramswap ] && sudo cp -n /etc/default/zramswap /etc/default/zramswap.bak
printf 'ALGO=zstd\nPERCENT=100\nPRIORITY=100\n' | sudo tee /etc/default/zramswap >/dev/null
sudo systemctl restart zramswap && echo "  + zram swap ($(swapon --show=NAME,SIZE --noheadings | awk '/zram/{print $2}'))"
echo 'vm.page-cluster = 0' | sudo tee /etc/sysctl.d/99-zram-speed.conf >/dev/null
echo 'vm.swappiness = 100' | sudo tee /etc/sysctl.d/99-zram-swappiness.conf >/dev/null
sudo sysctl -q -p /etc/sysctl.d/99-zram-speed.conf; sudo sysctl -q -p /etc/sysctl.d/99-zram-swappiness.conf
echo "  + swappiness 100, page-cluster 0"

# earlyoom: RAM < 5% and swap < 20% -> close the biggest browser tab / node / next-server
# right away instead of the desktop hanging. Never the desktop itself.
[ -f /etc/default/earlyoom ] && sudo cp -n /etc/default/earlyoom /etc/default/earlyoom.bak
echo 'EARLYOOM_ARGS="-m 5 -s 20 -r 3600 --prefer ^(chrome|brave|next-server|node)$ --avoid ^(gnome-shell|Xwayland|gdm.*|systemd.*|Xorg)$"' \
  | sudo tee /etc/default/earlyoom >/dev/null
sudo systemctl enable earlyoom >/dev/null 2>&1; sudo systemctl restart earlyoom && echo "  + earlyoom"
# two OOM killers fight each other: earlyoom replaces systemd-oomd
sudo systemctl disable --now systemd-oomd.service systemd-oomd.socket >/dev/null 2>&1; echo "  - systemd-oomd"

# Chrome + Brave: Memory Saver on, no running in the background after the last window closes.
# (Browsers then say "Managed by your organization" - normal.)
for d in /etc/opt/chrome/policies/managed /etc/brave/policies/managed; do
  sudo mkdir -p "$d"
  printf '{\n  "HighEfficiencyModeEnabled": true,\n  "MemorySaverModeSavings": 1,\n  "BackgroundModeEnabled": false\n}\n' \
    | sudo tee "$d/speed.json" >/dev/null
done
echo "  + Chrome / Brave memory saver (reopen the browsers)"

# Fewer snap images to mount at boot: drop old disabled revisions, keep 2 from now on.
sudo snap set system refresh.retain=2
snap list --all | awk '/disabled/{print $1, $3}' | while read -r n r; do sudo snap remove "$n" --revision="$r" >/dev/null && echo "  - snap $n r$r"; done
}

# ---------------------------------------------------------------------
if want apps; then
step "Apt packages"
sudo apt update
sudo apt install -y curl wget git rsync jq wmctrl zenity imagemagick inotify-tools net-tools \
  ldmtool ntfs-3g ibus-avro ksnip gnome-screenshot gnome-tweaks gnome-shell-extension-manager \
  gnome-session-canberra dconf-cli libglib2.0-bin build-essential ffmpegthumbnailer gnome-sushi python3-pil
if [ -f "$R/packages/apt-manual.txt" ]; then
  apt-cache --generate pkgnames | sort -u > /tmp/avail.txt
  comm -12 "$R/packages/apt-manual.txt" /tmp/avail.txt > /tmp/want.txt
  echo "Installing $(wc -l < /tmp/want.txt) saved packages..."
  xargs -a /tmp/want.txt sudo apt install -y || \
    while read -r p; do sudo apt install -y "$p" >/dev/null 2>&1 || echo "  skip $p"; done < /tmp/want.txt
fi

step "Google Chrome"
if ! command -v google-chrome >/dev/null; then
  wget -qO /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
    && sudo apt install -y /tmp/chrome.deb
fi

step "VS Code"
if ! command -v code >/dev/null; then
  echo "code code/add-microsoft-repo boolean true" | sudo debconf-set-selections
  wget -qO /tmp/code.deb 'https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-x64' \
    && sudo apt install -y /tmp/code.deb
fi
if [ -f "$R/packages/vscode-extensions.txt" ] && command -v code >/dev/null; then
  while read -r e; do [ -n "$e" ] && code --install-extension "$e" --force >/dev/null 2>&1 && echo "  + $e"; done \
    < "$R/packages/vscode-extensions.txt"
fi

step "Snap apps"
if [ -f "$R/packages/snap.txt" ]; then
  while read -r s; do
    case "$s" in core*|snapd|bare|gnome-*|gtk-common-themes|snapd-desktop-integration|snap-store|firefox) continue;; esac
    snap list "$s" >/dev/null 2>&1 || sudo snap install "$s" 2>/dev/null || sudo snap install "$s" --classic
  done < "$R/packages/snap.txt"
fi

step "Node.js $NODE_VER (nvm)"
if [ ! -d "$HOME/.nvm" ]; then
  wget -qO- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
fi
export NVM_DIR="$HOME/.nvm"; . "$NVM_DIR/nvm.sh"
nvm install "$NODE_VER" && nvm alias default "$NODE_VER" && npm install -g yarn nodemon

step "Git $GIT_VER"
if ! git --version | grep -q "$GIT_VER"; then
  sudo apt install -y libssl-dev libcurl4-gnutls-dev libexpat1-dev gettext zlib1g-dev
  ( cd /tmp && wget -q "https://mirrors.edge.kernel.org/pub/software/scm/git/git-$GIT_VER.tar.gz" \
    && tar -xzf "git-$GIT_VER.tar.gz" && cd "git-$GIT_VER" \
    && make -j"$(nproc)" prefix=/usr/local NO_TCLTK=YesPlease all >/dev/null \
    && sudo make prefix=/usr/local NO_TCLTK=YesPlease install >/dev/null && echo "  git $GIT_VER installed" )
fi

step "XAMPP $XAMPP_VER"
if [ ! -d /opt/lampp ]; then
  wget -qO /tmp/xampp.run "https://sourceforge.net/projects/xampp/files/XAMPP%20Linux/$XAMPP_VER/xampp-linux-x64-$XAMPP_VER-0-installer.run/download" \
    && chmod +x /tmp/xampp.run && sudo /tmp/xampp.run --mode unattended \
    && sudo chown -R "$USER:$USER" /opt/lampp/htdocs
fi
fi

# ---------------------------------------------------------------------
if want home; then
step "Your files, scripts and extensions"
rsync -a "$R/home/" "$HOME/"
chmod +x "$HOME"/.local/bin/* "$HOME"/.local/share/nautilus/scripts/* 2>/dev/null
mkdir -p "$HOME/Pictures/Lockscreen"
# re-download any extension zips from extensions.gnome.org? no - copied from backup.
gtk-update-icon-cache -f "$HOME/.local/share/icons/Momen" >/dev/null 2>&1
for d in "$HOME"/.local/share/gnome-shell/extensions/*/schemas; do
  [ -d "$d" ] && glib-compile-schemas "$d" 2>/dev/null
done

step "GNOME settings (dock, top bar, shortcuts, keyboard, extensions)"
[ -f "$R/dconf/gnome.ini" ] && dconf load /org/gnome/ < "$R/dconf/gnome.ini" && echo "  + gnome"
[ -f "$R/dconf/ibus.ini" ]  && dconf load /desktop/ibus/ < "$R/dconf/ibus.ini" && echo "  + ibus (Banglish)"
[ -f "$R/dconf/gtk.ini" ]   && dconf load /org/gtk/ < "$R/dconf/gtk.ini" && echo "  + gtk"

step "Clock format (24 Sep 11:21:45 PM)"
sudo locale-gen en_GB.UTF-8 >/dev/null && sudo update-locale LC_TIME=en_GB.UTF-8
fi

# ---------------------------------------------------------------------
if want home || want previews; then
step "Files: video, photo and cover-art previews (Mac style)"
# Ubuntu has no video thumbnailer once totem is gone. ffmpegthumbnailer makes the
# frame; /usr/local/bin/mac-thumb rounds the corners and adds a border + shadow.
# It must live under /usr: Files runs thumbnailers in a sandbox that can't see ~.
dpkg -s ffmpegthumbnailer gnome-sushi python3-pil >/dev/null 2>&1 || sudo apt install -y ffmpegthumbnailer gnome-sushi python3-pil
sudo install -m 755 "$R/system/usr/local/bin/mac-thumb" /usr/local/bin/mac-thumb && echo "  + /usr/local/bin/mac-thumb"
mkdir -p "$HOME/.local/share/thumbnailers" "$HOME/.local/share/dbus-1/services" "$HOME/.local/bin" "$HOME/.local/lib"
cp "$R"/home/.local/share/thumbnailers/*.thumbnailer "$HOME/.local/share/thumbnailers/" && echo "  + video / audio cover / webp previews"
# Files 42 paints its own film holes on every video preview. A tiny add-on, loaded
# only into Files, stops that one image from loading. Built here from source.
if gcc -O2 -shared -fPIC -o "$HOME/.local/lib/nautilus-nofilm.so" "$R/home/.local/share/mac-thumb/src/nautilus-nofilm.c" -ldl; then
  sed "s|/home/[^/]*/|$HOME/|" "$R/home/.local/share/dbus-1/services/org.gnome.Nautilus.service" \
    > "$HOME/.local/share/dbus-1/services/org.gnome.Nautilus.service"
  cp "$R/home/.local/bin/nautilus" "$HOME/.local/bin/nautilus" && chmod +x "$HOME/.local/bin/nautilus"
  echo "  + no film holes on video previews, no Recent / Starred in the sidebar"
fi
gsettings set org.gnome.nautilus.preferences show-image-thumbnails 'always'
gsettings set org.gnome.nautilus.preferences thumbnail-limit 4096   # MB; default 50 skipped most videos
rm -rf "$HOME/.cache/thumbnails"
nautilus -q 2>/dev/null; killall -q nautilus
echo "  + previews for files up to 4 GB; old previews cleared"
fi

# ---------------------------------------------------------------------
if want home || want previews; then
step "Files: This PC (drives with free space, like Windows)"
# ~/This PC shows each drive with a usage bar and "183 GB free of 310 GB";
# the sidebar shows "D:  183 GB free". drive-space.timer refreshes it every minute.
cp "$R/home/.local/bin/drive-space" "$HOME/.local/bin/" && chmod +x "$HOME/.local/bin/drive-space"
mkdir -p "$HOME/.config/systemd/user"
cp "$R"/home/.config/systemd/user/drive-space.{service,timer} "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now drive-space.timer >/dev/null 2>&1 && "$HOME/.local/bin/drive-space" && echo "  + This PC"
fi

# ---------------------------------------------------------------------
if want home || want previews; then
step "Files: previews inside the Trash"
# Trash items are trash:///... which thumbnailers can't open; trash-thumbs makes the
# preview from the real file. trash-thumbs.path runs it when something is trashed.
cp "$R/home/.local/bin/trash-thumbs" "$HOME/.local/bin/" && chmod +x "$HOME/.local/bin/trash-thumbs"
cp "$R"/home/.config/systemd/user/trash-thumbs.{service,path} "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now trash-thumbs.path >/dev/null 2>&1 && "$HOME/.local/bin/trash-thumbs" && echo "  + Trash previews"
fi

# ---------------------------------------------------------------------
if want screenshot; then
step "Camera button: screenshot only on a real click"
# Old button fired on mouse PRESS, so the area selector caught the next click
# anywhere (browsing, clicking around) as a tiny accidental screenshot.
# Fixed button fires on press+release on the icon; snap-annotate allows one
# selector at a time and throws away selections under 20 px.
dpkg -s gnome-screenshot ksnip imagemagick >/dev/null 2>&1 || sudo apt install -y gnome-screenshot ksnip imagemagick
E=.local/share/gnome-shell/extensions/screenshot-button@momen
mkdir -p "$HOME/$E" "$HOME/.local/bin"
cp "$R/home/$E/"* "$HOME/$E/"
install -m 755 "$R/home/.local/bin/snap-annotate" "$HOME/.local/bin/snap-annotate"
if ! gnome-extensions enable screenshot-button@momen 2>/dev/null; then
  cur=$(gsettings get org.gnome.shell enabled-extensions)
  case "$cur" in
    *screenshot-button@momen*) ;;
    "@as []"|"[]") gsettings set org.gnome.shell enabled-extensions "['screenshot-button@momen']" ;;
    *) gsettings set org.gnome.shell enabled-extensions "${cur%]}, 'screenshot-button@momen']" ;;
  esac
fi
echo "  + camera button fixed - log out and back in to load it"
echo "    check later: journalctl --user -t snap-annotate -b  (one line per screenshot start)"
fi

# ---------------------------------------------------------------------
if want system; then
S="$R/system"
put() {  # put <absolute path>  -> copy from backup to system, keep .bak
  [ -e "$S$1" ] || return 1
  [ -e "$1" ] && [ ! -e "$1.bak" ] && sudo cp -a "$1" "$1.bak"
  sudo mkdir -p "$(dirname "$1")"
  sudo cp -a "$S$1" "$(dirname "$1")/" && sudo chown -R root:root "$1" && echo "  + $1"
}

step "Windows disks D / E / F"
if put /etc/systemd/system/ldm-volumes.service; then
  sudo systemctl daemon-reload
  sudo systemctl enable ldm-volumes.service
  sudo ldmtool create all >/dev/null 2>&1
  if [ -f "$S/fstab-lines.txt" ]; then
    sudo cp -n /etc/fstab /etc/fstab.bak
    while read -r line; do
      dev=$(echo "$line" | awk '{print $1}'); mp=$(echo "$line" | awk '{print $2}')
      grep -qF "$dev " /etc/fstab && continue
      if [ -b "$dev" ]; then sudo mkdir -p "$mp"; echo "$line" | sudo tee -a /etc/fstab >/dev/null; echo "  + fstab $mp"
      else echo "  skip $mp (disk not found on this PC)"; fi
    done < "$S/fstab-lines.txt"
    sudo systemctl daemon-reload; sudo mount -a 2>/dev/null
  fi
  sudo systemctl disable NetworkManager-wait-online.service 2>/dev/null
fi

step "Boot menu + HP boot logo"
if put /etc/default/grub; then sudo update-grub >/dev/null 2>&1; fi
if [ -d "$S/usr/share/plymouth/themes/hp-spinner" ]; then
  put /usr/share/plymouth/themes/hp-spinner
  sudo update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth \
    /usr/share/plymouth/themes/hp-spinner/hp-spinner.plymouth 150 >/dev/null
  sudo update-alternatives --set default.plymouth /usr/share/plymouth/themes/hp-spinner/hp-spinner.plymouth
  echo "  updating boot image (1-2 min)..."; sudo update-initramfs -u >/dev/null 2>&1
fi

step "Login screen (no Ubuntu logo, your picture, no blue box)"
put /etc/gdm3/greeter.dconf-defaults && sudo dpkg-reconfigure gdm3 >/dev/null 2>&1
if put /usr/local/sbin/set-login-bg; then
  sudo chmod 755 /usr/local/sbin/set-login-bg
  [ -f "$HOME/Pictures/lockscreen.jpg" ] && sudo /usr/local/sbin/set-login-bg "$HOME/Pictures/lockscreen.jpg"
fi

step "Bluetooth + session settings"
put /etc/bluetooth/main.conf && sudo systemctl restart bluetooth
put /etc/systemd/logind.conf

step "Speed: NVIDIA card off"
# HP laptop has Intel HD 620 (drives the screen) + NVIDIA 930MX. The nouveau driver
# kept waking the NVIDIA card -> stutters. Block it and let the card power down.
# (nvidia-driver-470 does NOT build on kernel 6.8 here - don't install it.)
if lspci | grep -qi nvidia; then
  put /etc/modprobe.d/blacklist-nouveau.conf
  put /etc/udev/rules.d/80-nvidia-pm.rules && sudo udevadm control --reload
  echo "  updating boot image..."; sudo update-initramfs -u >/dev/null 2>&1
fi

step "Password-free buttons (Dev Services, login picture)"
for f in "$S"/etc/sudoers.d/*; do
  [ -f "$f" ] || continue
  if sudo visudo -cf "$f" >/dev/null; then
    sudo install -m 440 -o root -g root "$f" "/etc/sudoers.d/$(basename "$f")" && echo "  + sudoers $(basename "$f")"
  else echo "  skip $(basename "$f") (invalid)"; fi
done
fi

# ---------------------------------------------------------------------
if want speed; then
step "Speed: heavy extensions off"
for e in compiz-alike-magic-lamp-effect@hermes83.github.com CoverflowAltTab@palatis.blogspot.com \
  netspeed@momen sysmon@momen desktop-clocks@momen; do
  gnome-extensions disable "$e" 2>/dev/null && echo "  - $e"
done

step "Speed: keep animations ON (Chrome needs them)"
# Animations off makes Chrome tell every website "prefers-reduced-motion: reduce",
# so web animations (framer-motion, CSS) stop. Keep them on.
gsettings set org.gnome.desktop.interface enable-animations true && echo "  + animations on"

step "Speed: background apps off at login"
mkdir -p "$HOME/.config/autostart"
for a in update-notifier org.gnome.Evolution-alarm-notify ubuntu-advantage-notification \
  tracker-miner-fs-3 ubuntu-report-on-upgrade; do
  printf '[Desktop Entry]\nType=Application\nName=%s\nHidden=true\n' "$a" > "$HOME/.config/autostart/$a.desktop"
  echo "  - $a"
done
rm -f "$HOME/.config/autostart/geoclue-demo-agent.desktop"
systemctl --user mask --now tracker-miner-fs-3.service tracker-extract-3.service >/dev/null 2>&1 && echo "  + file indexer (Tracker) masked"

step "Speed: faster boot, quiet updates"
sudo systemctl disable NetworkManager-wait-online.service 2>/dev/null; echo "  + NetworkManager-wait-online off"
sudo systemctl disable --now cups-browsed.service 2>/dev/null; echo "  + network printer auto-discovery off (printing still works)"
# Firmware checks and the update popup stay off. Security updates stay ON but
# run at the lowest CPU/disk priority, so you never feel them.
sudo systemctl disable --now fwupd-refresh.timer update-notifier-download.timer update-notifier-motd.timer 2>/dev/null
echo "  + firmware checks + update popup off"
auto_updates
for s in apt-daily apt-daily-upgrade; do
  sudo mkdir -p "/etc/systemd/system/$s.service.d"
  printf '[Service]\nNice=19\nIOSchedulingClass=idle\nCPUWeight=10\n' | sudo tee "/etc/systemd/system/$s.service.d/low-priority.conf" >/dev/null
done
sudo systemctl daemon-reload
echo "  + security updates (Ubuntu + Chrome) automatic, lowest priority"
sudo snap refresh --unhold >/dev/null 2>&1; sudo snap set system refresh.timer=sun,12:00-14:00 && echo "  + snaps update once a week (Sun 12-14)"

step "Speed: no freezing when RAM is full (zram + earlyoom + browser memory saver)"
ram_fix
fi

# ---------------------------------------------------------------------
if [ "$PART" = ram ]; then   # already part of "speed" and "all"
step "No freezing when RAM is full (zram + earlyoom + browser memory saver)"
ram_fix
echo; swapon --show; systemctl is-active zramswap earlyoom
echo " Done. No restart needed. Close and reopen Chrome / Brave."
exit 0
fi

# ---------------------------------------------------------------------
if [ "$PART" = updates ]; then   # already part of "speed" and "all"
step "Automatic security updates (Ubuntu + Chrome)"
dpkg -s unattended-upgrades >/dev/null 2>&1 || { sudo apt-get update; sudo apt-get install -y unattended-upgrades; }
auto_updates
echo "  + security updates (Ubuntu + Chrome) automatic"
systemctl is-enabled apt-daily.timer apt-daily-upgrade.timer
exit 0
fi

echo
echo "=========================================================="
echo " DONE. Restart the PC now. After login everything is back."
echo " Then make a new GitHub SSH key:  ssh-keygen -t ed25519"
echo "=========================================================="
