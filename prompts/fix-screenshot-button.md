# Prompt: fix the camera (screenshot) button

Paste everything below the line into Claude Code on the other Ubuntu 22.04 PC,
opened in this repo's folder (clone it first if needed:
`git clone https://github.com/momin-hossain/ubuntu-22.04.5-LTS.git`).

Or skip Claude and just run `./install.sh screenshot`, then log out and back in.

---

On this Ubuntu 22.04 (GNOME 42) PC, the camera icon on the right of the top bar
should start an area screenshot only when I click that icon. Instead, screenshots
often start by themselves while I'm browsing and clicking anywhere. Fix it on this
PC using this repo.

Background (already diagnosed on another PC with the same setup):
- The button is the GNOME extension `screenshot-button@momen`, installed at
  `~/.local/share/gnome-shell/extensions/screenshot-button@momen/`. It runs
  `~/.local/bin/snap-annotate` (area select with `gnome-screenshot -a`, then
  annotate in `ksnip`).
- The old button fired on mouse *press*. The area selector then opened while the
  button was still held, so the next click anywhere became a tiny accidental
  screenshot. Old `snap-annotate` also let several selectors stack up.
- The fixed versions are in this repo under `home/` (git commit efe37c8): the
  button fires only on a left press + release on the icon (ignores double clicks),
  and `snap-annotate` allows one selector at a time and throws away selections
  under 20 px.

Do this:
1. Compare the installed files with the repo copies:
   `home/.local/share/gnome-shell/extensions/screenshot-button@momen/` and
   `home/.local/bin/snap-annotate`. Tell me whether this PC has the old version.
2. Check nothing else starts screenshots: custom keyboard shortcuts
   (`gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings`
   and each binding's command) and `~/.config/autostart/`.
3. Run `./install.sh screenshot` (it may ask for my sudo password to install
   gnome-screenshot / ksnip / imagemagick if missing - if you can't enter it, give
   me the command to run). Don't run other install.sh modes; they overwrite my
   personal settings.
4. Tell me to log out and back in (Wayland only loads a changed extension at login).
5. After I've logged back in, confirm the new code is loaded: gnome-shell's start
   time (`ps -o lstart= -p $(pgrep -x gnome-shell)`) must be later than the
   extension file's modified time.
6. To check for stray screenshots later: `journalctl --user -t snap-annotate -b`
   prints one line per screenshot start. Lines I didn't cause by clicking the
   camera mean something else is starting it - investigate the "started by" name.
