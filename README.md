# 🧹 snapd-remover

A Bash script that **completely removes `snapd`** from Ubuntu — including all installed snaps, leftover directories, mount points, and apt hooks to prevent accidental reinstallation.

> ⚠️ **This action is irreversible.** All snap packages and their data will be deleted. Make sure to back up anything important before running.

---

## Features

- Stops and disables all `snapd` systemd services
- Removes all installed snaps with dependency-aware retry logic (up to 5 passes)
- Force-unmounts leftover `squashfs` mount points
- Purges `snapd`, `snap-confine`, `ubuntu-core-launcher`, and `squashfuse`
- Cleans up `/snap`, `/var/snap`, `/var/lib/snapd`, `/var/cache/snapd`, `~/snap`, and more
- Removes snap entries from `/etc/fstab` (with automatic backup)
- Marks `snapd` as **held** via `apt-mark hold` to prevent re-installation
- Creates `/etc/apt/preferences.d/no-snap.pref` to block `snapd` at the apt level
- Color-coded output with `[INFO]`, `[OK]`, `[WARN]`, `[ERROR]` labels
- Interactive confirmation prompt (skippable with `--yes`)

---

## Requirements

- Ubuntu (20.04, 22.04, 24.04 or newer)
- `bash` 4.0+
- Must be run as **root** (`sudo`)

The script will warn but continue on non-Ubuntu Debian-based systems.

---

## Usage

### Run

```bash
# Clone or download the script, then:
chmod +x main.sh
sudo main.sh
```

### One-liner (no confirmation)

```bash
sudo main.sh --yes
```

### All options

```
Usage: sudo bash main.sh [OPTIONS]

Options:
  --yes       Skip the confirmation prompt (non-interactive / CI use)
  --no-hold   Do NOT mark snapd as held in apt (not recommended)
  --help      Show help message and exit
```

---

## What it does, step by step

| Step | Action |
|------|--------|
| 1 | Stop and disable `snapd.socket`, `snapd.service`, `snapd.seeded.service`, `snapd.apparmor.service` |
| 2 | Remove all installed snaps via `snap remove --purge` with up to 5 retry passes |
| 3 | Force-unmount all remaining `squashfs` snap mount points |
| 4 | Purge `snapd` and related packages via `apt-get remove --purge` + `autoremove` |
| 5 | Delete all snap directories; clean up `/etc/fstab` (backup saved as `/etc/fstab.bak.<timestamp>`) |
| 6 | Mark `snapd` as held and create an apt preferences file to block reinstallation |

---

## Firefox warning

On **Ubuntu 22.04+**, Firefox ships as a snap by default. Removing `snapd` will also remove Firefox.

Before running this script, switch to the Mozilla PPA version:

```bash
# Add Mozilla PPA
sudo add-apt-repository ppa:mozillateam/ppa

# Set PPA priority so it takes precedence over the snap
echo '
Package: *
Pin: release o=LP-PPA-mozillateam
Pin-Priority: 1001
' | sudo tee /etc/apt/preferences.d/mozilla-firefox

# Install Firefox from PPA
sudo apt install firefox
```

---

## After running

A **reboot is recommended** to fully clean up any lingering kernel-level mount points:

```bash
sudo reboot
```

To verify snapd is gone:

```bash
snap version         # should say: command not found
systemctl status snapd  # should say: could not be found
ls /snap             # should not exist
```

---

## Undoing the block (re-enabling snapd)

If you ever change your mind:

```bash
# Remove apt hold
sudo apt-mark unhold snapd

# Remove apt preferences block
sudo rm /etc/apt/preferences.d/no-snap.pref

# Re-install snapd
sudo apt install snapd
```

---

## License

MIT — do whatever you want with it.
