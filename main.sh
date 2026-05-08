#!/usr/bin/env bash
# ============================================================
#  snapd-remover | main.sh — Complete snapd removal for Ubuntu
#  Usage: sudo bash main.sh [--yes] [--no-hold]
#
#  Options:
#    --yes       Skip confirmation prompt (non-interactive)
#    --no-hold   Do not pin snapd as held package (not recommended)
#    --help      Show this help
# ============================================================

set -euo pipefail

# ── Colors ──────────────────────────────────────────────────
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

# ── Helpers ─────────────────────────────────────────────────
info()    { echo -e "${CYAN}[INFO]${RESET}  $*"; }
success() { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERROR]${RESET} $*" >&2; }
die()     { error "$*"; exit 1; }

separator() { echo -e "${BOLD}──────────────────────────────────────────${RESET}"; }

# ── Argument parsing ────────────────────────────────────────
AUTO_YES=false
DO_HOLD=true

for arg in "$@"; do
    case "$arg" in
        --yes)     AUTO_YES=true ;;
        --no-hold) DO_HOLD=false ;;
        --help|-h)
            echo -e "${BOLD}main.sh${RESET} — Completely remove snapd from Ubuntu"
            echo ""
            echo "Usage: sudo bash main.sh [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --yes       Skip confirmation prompt"
            echo "  --no-hold   Don't mark snapd as held (allows accidental reinstall)"
            echo "  --help      Show this message"
            exit 0
            ;;
        *) warn "Unknown option: $arg (ignored)" ;;
    esac
done

# ── Root check ──────────────────────────────────────────────
[[ "$EUID" -eq 0 ]] || die "This script must be run as root. Try: sudo bash $0"

# ── OS check ────────────────────────────────────────────────
if [[ ! -f /etc/os-release ]]; then
    die "Cannot detect OS. This script is designed for Ubuntu."
fi
source /etc/os-release
if [[ "${ID:-}" != "ubuntu" ]]; then
    warn "Detected OS: ${PRETTY_NAME:-unknown}. This script targets Ubuntu."
    warn "Continuing anyway — use at your own risk."
fi

# ── Header ──────────────────────────────────────────────────
clear
separator
echo -e "${BOLD}        snapd Complete Removal Script${RESET}"
echo -e "        Target: ${PRETTY_NAME:-Ubuntu}"
separator
echo ""
warn "This will:"
echo "  1. Stop and disable all snap services"
echo "  2. Remove ALL installed snaps (including their data)"
echo "  3. Uninstall snapd and its directories"
echo "  4. Remove snap leftover mounts from /etc/fstab"
if $DO_HOLD; then
echo "  5. Pin snapd as 'held' to prevent automatic reinstall"
fi
echo ""

# ── Confirmation ────────────────────────────────────────────
if ! $AUTO_YES; then
    echo -e "${YELLOW}${BOLD}Are you sure you want to continue? [y/N]${RESET} " 
    read -r REPLY
    echo ""
    [[ "$REPLY" =~ ^[Yy]$ ]] || { info "Aborted by user."; exit 0; }
fi

# ── Step 1: Stop snapd services ─────────────────────────────
separator
info "Step 1/6 — Stopping snapd services..."
separator

for svc in snapd.socket snapd.service snapd.seeded.service snapd.apparmor.service; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        systemctl stop "$svc" && success "Stopped $svc"
    else
        info "$svc is not running (skipped)"
    fi
done

for svc in snapd.socket snapd.service; do
    if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
        systemctl disable --now "$svc" 2>/dev/null || true
        success "Disabled $svc"
    fi
done

echo ""

# ── Step 2: Remove installed snaps ─────────────────────────
separator
info "Step 2/6 — Removing installed snap packages..."
separator

if command -v snap &>/dev/null; then
    # Collect all installed snaps (exclude "snapd" itself — handle last)
    SNAPS=$(snap list 2>/dev/null | awk 'NR>1 && $1 != "snapd" {print $1}' || true)

    if [[ -z "$SNAPS" ]]; then
        info "No user-installed snaps found."
    else
        # Snaps often have dependencies; retry up to 5 times
        for ATTEMPT in 1 2 3 4 5; do
            REMAINING=$(snap list 2>/dev/null | awk 'NR>1 && $1 != "snapd" {print $1}' || true)
            [[ -z "$REMAINING" ]] && break
            info "Pass $ATTEMPT — removing: $(echo "$REMAINING" | tr '\n' ' ')"
            while IFS= read -r snap_name; do
                snap remove --purge "$snap_name" 2>/dev/null && success "Removed snap: $snap_name" || warn "Could not remove $snap_name (will retry)"
            done <<< "$REMAINING"
        done
    fi

    # Remove snapd snap itself
    if snap list snapd &>/dev/null 2>&1; then
        snap remove --purge snapd 2>/dev/null && success "Removed snap: snapd" || warn "snapd snap not removable at this stage"
    fi
else
    info "snap command not found — skipping snap removal."
fi

echo ""

# ── Step 3: Kill leftover snap mounts ───────────────────────
separator
info "Step 3/6 — Unmounting leftover snap mount points..."
separator

MOUNTED=$(mount | grep 'type squashfs' | awk '{print $3}' || true)
if [[ -n "$MOUNTED" ]]; then
    while IFS= read -r mp; do
        umount -f "$mp" 2>/dev/null && success "Unmounted $mp" || warn "Could not unmount $mp"
    done <<< "$MOUNTED"
else
    info "No snap squashfs mounts found."
fi

echo ""

# ── Step 4: Uninstall snapd package ─────────────────────────
separator
info "Step 4/6 — Uninstalling snapd packages..."
separator

PKGS=(snapd snap-confine ubuntu-core-launcher squashfuse)
for pkg in "${PKGS[@]}"; do
    if dpkg -l "$pkg" &>/dev/null 2>&1; then
        apt-get remove --purge -y "$pkg" && success "Purged package: $pkg"
    else
        info "Package $pkg is not installed (skipped)"
    fi
done

apt-get autoremove --purge -y 2>/dev/null || true
success "autoremove complete"

echo ""

# ── Step 5: Remove leftover directories ─────────────────────
separator
info "Step 5/6 — Removing leftover snap directories..."
separator

SNAP_DIRS=(
    /snap
    /var/snap
    /var/lib/snapd
    /var/cache/snapd
    /usr/lib/snapd
    "$HOME/snap"
    /root/snap
)

for dir in "${SNAP_DIRS[@]}"; do
    if [[ -d "$dir" ]]; then
        rm -rf "$dir" && success "Removed $dir"
    else
        info "$dir does not exist (skipped)"
    fi
done

# Remove snap entries from /etc/fstab
if grep -q '/snap' /etc/fstab 2>/dev/null; then
    cp /etc/fstab /etc/fstab.bak.$(date +%s)
    sed -i '/\/snap/d' /etc/fstab
    success "Cleaned /etc/fstab (backup saved)"
else
    info "No snap entries in /etc/fstab"
fi

echo ""

# ── Step 6: Hold snapd to prevent reinstall ─────────────────
separator
if $DO_HOLD; then
    info "Step 6/6 — Pinning snapd as 'held' package..."
    separator
    if apt-mark hold snapd 2>/dev/null; then
        success "snapd is now marked as held (apt will not reinstall it automatically)"
    else
        warn "Could not mark snapd as held (it may already be removed from apt)"
    fi
else
    info "Step 6/6 — Skipping hold (--no-hold was specified)"
    separator
    warn "snapd is NOT held — some packages (e.g. firefox from ubuntu repo) may pull it back."
fi

echo ""

# ── Optional: Create apt preferences to block snap ──────────
APT_PREF_FILE="/etc/apt/preferences.d/no-snap.pref"
if [[ ! -f "$APT_PREF_FILE" ]]; then
    cat > "$APT_PREF_FILE" << 'EOF'
# Block snapd from being installed by apt
Package: snapd
Pin: release a=*
Pin-Priority: -1
EOF
    success "Created $APT_PREF_FILE (blocks apt from installing snapd)"
fi

# ── Summary ─────────────────────────────────────────────────
separator
echo -e "${GREEN}${BOLD}  snapd has been completely removed!${RESET}"
separator
echo ""
echo -e "  ${BOLD}What was done:${RESET}"
echo "  ✔  snapd services stopped and disabled"
echo "  ✔  All snap packages removed"
echo "  ✔  snapd and related packages purged"
echo "  ✔  Snap directories cleaned"
echo "  ✔  /etc/fstab cleaned"
$DO_HOLD && echo "  ✔  snapd marked as held in apt"
echo "  ✔  apt preferences set to block snapd"
echo ""
echo -e "  ${YELLOW}Note:${RESET} If you use Firefox, install it from the Mozilla PPA:"
echo "  https://support.mozilla.org/en-US/kb/install-firefox-linux"
echo ""
echo -e "  ${YELLOW}Note:${RESET} A reboot is recommended to clean up lingering mounts."
echo ""
