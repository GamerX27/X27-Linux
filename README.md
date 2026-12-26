# X27-HTPC system image

An operating system for the PC under the TV. Turn it on and [X27-HTPC](https://git.xlabsx27.com/XlabsX27/X27-HTPC)
is there: films, series, music and apps, all worked with a remote. There is no desktop and no login screen.

Built with [BlueBuild](https://blue-build.org/) on Fedora Atomic 45.
Image: `ghcr.io/gamerx27/x27-htpc`, made from [recipe.yml](recipes/recipe.yml).

## What's in it

- **X27-HTPC**, built from the exact commit named in the recipe, in gamescope, so Home moves
  between it and running apps. On graphics without Vulkan it runs in cage instead, where Home closes the app
- **Codecs:** full ffmpeg from negativo17 (H.264, HEVC, AV1, AAC, AC-3, DTS and more) and
  Cisco's openh264
- **Hardware video** on AMD (`radeonsi`) and Intel (`iHD` for Broadwell and newer, `i965` for
  older) through VA-API. The image build fails if a codec or driver goes missing. No NVIDIA driver
- **Chromium**, for Patreon and other websites as TV apps. It has no Widevine, so Netflix,
  Disney+ and similar do not play
- **Flatpak**, empty. **Apps > Get more apps** installs from Flathub what you pick, such as VacuumTube
- TV remotes over HDMI-CEC, IR and Bluetooth remotes, gamepads, keyboards
- USB drives open when plugged in, and can be chosen under Settings > Libraries
- The stock Fedora kernel, so Secure Boot works

## Install

1. Get the ISO from [archive.org](https://archive.org/details/x27-htpc-installer), or
   [build it](#build-the-iso), and write it to a USB stick.
2. Start the PC from it, with a keyboard or mouse connected. Choose the disk and begin.
   **Everything on that disk is erased.**
3. Restart. From here on the remote is enough: setup goes through remote, network, picture,
   sound, time zone, media and apps.

**From another Fedora Atomic system**, the old X27-Linux included:

```
sudo rpm-ostree rebase ostree-unverified-registry:ghcr.io/gamerx27/x27-htpc:45
systemctl reboot
```

Then, once it is running, switch to verified updates. This needs [remote access](#remote-access):

```
sudo rpm-ostree rebase ostree-image-signed:docker://ghcr.io/gamerx27/x27-htpc:45
```

X27-HTPC runs as an account of its own, `tv`. Existing accounts and their files stay, but the TV
does not show them. Files on a drive under `/mnt` or in `/var/home/tv` can be added in Settings.

### Coming from X27-Linux

This replaces the X27-Linux desktop image. `ghcr.io/gamerx27/x27-linux` is **no longer built and
gets no more updates**, security fixes included. Move over with the commands above, or to plain
Fedora Kinoite to keep the desktop.

### Tags

- `:45` follows Fedora 45 and is rebuilt weekly. Use this one
- `:<date>-45`, such as `:20270103-45`, is one build that never changes
- `:latest` is the newest build, whatever Fedora version that is

## Updates

New versions download in the background and are used the next time the PC restarts. It never
restarts by itself. **Settings > System > System update** shows when one is ready and can
restart into it, or look for one now. Apps update by themselves too.

## Remote access

Off to begin with. **Settings > System > Remote access** turns on SSH and shows the address,
user name and a new password. The same password works on the text console, Ctrl+Alt+F3, and for
`sudo`. It turns itself off when the PC restarts.

## When something goes wrong

- If the TV interface keeps failing, a plain screen says why, and offers to try again, go back to
  the previous version, or turn on remote access. Arrows and OK work it
- If the PC does not get that far, choose the second entry in the start menu (hold Shift or
  press Esc while starting) to run the previous version
- `journalctl -u x27-tv` has the log. `sudo rpm-ostree rollback` goes back one version

## Changing things

Updating X27-HTPC in the image: push the change to its repo, then set `HTPC_COMMIT` in
[recipe.yml](recipes/recipe.yml) to that commit.

| | |
| --- | --- |
| `recipes/recipe.yml` | The base, packages, codecs and the checks |
| `files/systemd/system/x27-tv.service` | Starts the interface on the TV |
| `files/system/usr/libexec/x27-tv` | What X27-HTPC asks of the system: status, updates, access |
| `files/system/etc/polkit-1/rules.d/50-x27-tv.rules` | What it may do without a password |
| `iso/x27-htpc.tmpl` | The installer's presets |

Push to the `x27-tv` branch first. GitHub builds it under a tag of its own, starts it in a virtual
machine (`test/check.sh`) and keeps screenshots with the run. `:45` is only touched by `main`. To start a published image in a virtual machine, on a
PC with docker, KVM and about 25 GB free:

```
test/boot.sh disk && test/boot.sh start
test/boot.sh shot screen              # ~/test/x27-tv/screen.png
```

Pushes to `main` build and publish through GitHub Actions, as does a weekly rebuild on Sundays.
Each build gets a [release](../../releases) that lists what changed. CI runs on GitHub only;
Actions is turned off on the Forgejo mirror.

## Build the ISO

```
./scripts/build-iso.sh [--usb] [--tag TAG]
```

Needs docker, sudo and about 20 GB. It makes `iso-out/x27-htpc.iso` from the published image;
`--usb` also writes it to a USB drive you pick, erasing it. `--tag` is the tag the installed system follows,
`45` unless you say otherwise. A copy of the script outside this repo works too, and puts `iso-out/` in
the folder you run it from. The `build-iso` workflow does the same on GitHub.
