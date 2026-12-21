#!/usr/bin/env bash
# =============================================================================
# update-check.sh — say how many package updates are waiting. Never installs.
#
#   update-check.sh            check now; print, and notify if not on a terminal
#   update-check.sh --install  link + enable the weekly user timer, once per machine
#   update-check.sh --enable   the same, even if it was turned off since
#
# Run weekly by systemd/update-check.timer (a USER unit — no root anywhere).
# Decided 2026-12-04, next_steps.md #9: the upgrade itself stays `up`, by hand.
# An unattended upgrade would need root with no terminal, and the upgrades that
# mattered on record needed a person right after — a login-screen theme broken
# by a Plasma release, a kernel waiting for a reboot, a .pacnew to merge. So
# this only counts, and names the packages that carry that kind of follow-up.
#
# Works with paru (Arch), apt and dnf — the same three `up` knows. Nothing is
# refreshed as root, so on apt the answer is only as fresh as the package lists
# (apt-daily.timer refreshes them on stock Debian/Ubuntu); their age is shown.
# =============================================================================

DOTFILES_DIR="${DOTFILES_DIR:-$HOME/.dotfiles}"
UNIT_SRC="$DOTFILES_DIR/systemd"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNITS="update-check.service update-check.timer"
MARKER="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/update-check-installed"

# Packages whose upgrade needs a person afterwards. Names, not versions; the
# `.arch` suffix dnf prints is stripped before matching.
#   kernel  → the new modules are not loaded until a reboot
#   desktop → a Plasma / SDDM release can break a customised login screen
TMPD=$(mktemp -d) || exit 1
trap 'rm -rf "$TMPD"' EXIT

KERNEL_RE='^(linux|linux-lts|linux-zen|linux-hardened|linux-image-.*|linux-generic.*|kernel|kernel-core)$'
DESKTOP_RE='^(sddm|kwin|plasma-.*)$'

# A notification sent to a locked screen is lost: the send succeeds, no popup
# appears after unlock, only the applet history keeps it, and a reboot wipes
# the history — measured 2026-12-21 on Cinnamon (the -t 0 popup sent 10:00:31
# was never seen despite an unlocked hour before shutdown). So notify() holds
# the popup until the screen is unlocked, up to this many seconds, then sends
# anyway; the journal says which happened. The real miss needed 30 minutes
# (locked 09:56, unlocked 10:30), so the cap is an hour, and the service's
# TimeoutStartSec is sized to contain it.
UNLOCK_WAIT_MAX=3600

# -----------------------------------------------------------------------------
# --install: link the units and enable the timer
# -----------------------------------------------------------------------------
# Called by install.sh and by `update`, so it must be quiet when there is
# nothing to do and must never undo a choice:
#
#   - Installed ONCE per machine, recorded by a marker file. A machine with the
#     marker and no enabled timer is a machine where someone turned it off, and
#     the next `update` must not turn it back on. The marker, not the links, is
#     the record: measured 2026-12-04, `systemctl --user disable` on a linked
#     unit deletes the link itself, so "links present" cannot mean "installed".
#     Back on deliberately:  update-check.sh --enable
#   - A real file where a link should be is reported, never replaced — same
#     rule as the slash commands in `update`.
install_units() {  # install_units [force]
    local force="${1:-}"
    # No systemd at all (Git Bash, a container): nothing to install, nothing to
    # say — there is no scheduler here to have missed.
    command -v systemctl &>/dev/null || return 0
    if ! systemctl --user show-environment &>/dev/null; then
        echo "! No systemd user session here — weekly update check not installed"
        return 0
    fi
    if ! command -v paru &>/dev/null && ! command -v apt &>/dev/null && ! command -v dnf &>/dev/null; then
        return 0
    fi

    if [ -f "$MARKER" ] && [ -z "$force" ]; then
        reload_if_changed
        return 0   # installed before; on or off is the user's call now
    fi

    # checkupdates lives in pacman-contrib. Without it the Arch check falls back
    # to nothing useful, so install it the way every other ensure_* step does.
    if command -v paru &>/dev/null && ! command -v checkupdates &>/dev/null; then
        echo "→ checkupdates not found — installing pacman-contrib (needed by the update check)..."
        paru -S --noconfirm pacman-contrib || echo "! pacman-contrib install failed — the Arch update check will report an error"
    fi

    mkdir -p "$UNIT_DIR"
    local u stale=""
    for u in $UNITS; do
        if [ -L "$UNIT_DIR/$u" ]; then
            :
        elif [ -e "$UNIT_DIR/$u" ]; then
            echo "! $u exists as a real file in $UNIT_DIR — not linked, not updating"
            stale=1
        else
            ln -s "$UNIT_SRC/$u" "$UNIT_DIR/$u"
        fi
    done
    [ -n "$stale" ] && return 0

    systemctl --user daemon-reload
    if systemctl --user enable --now update-check.timer &>/dev/null; then
        mkdir -p "$(dirname "$MARKER")"
        date '+%F %T' > "$MARKER"
        echo "→ weekly update check installed (Mondays 10:00, notify only)"
        echo "  off: systemctl --user disable --now update-check.timer"
    else
        echo "! update-check.timer linked but could not be enabled"
    fi
}

# A pulled change to a unit file is not seen by systemd until a reload — the
# symlink makes the new text live, not the new config.
reload_if_changed() {
    local u
    for u in $UNITS; do
        if [ "$(systemctl --user show -p NeedDaemonReload --value "$u" 2>/dev/null)" = "yes" ]; then
            systemctl --user daemon-reload && echo "→ update-check units reloaded"
            return 0
        fi
    done
}

# -----------------------------------------------------------------------------
# The check. Each backend prints one package name per line on stdout and
# returns 0, or returns non-zero with the reason on stderr. "No updates" is
# success with no lines.
# -----------------------------------------------------------------------------
check_arch() {
    local out err rc
    command -v checkupdates &>/dev/null \
        || { echo "checkupdates not found (pacman-contrib)" >&2; return 1; }

    # 0 = updates, 2 = none, anything else = failure.
    out=$(checkupdates 2>"$TMPD/err"); rc=$?
    err=$(cat "$TMPD/err" 2>/dev/null); rm -f "$TMPD/err"
    case $rc in
        0) printf '%s\n' "$out" | awk '{print $1}' ;;
        2) ;;
        *) echo "checkupdates failed (exit $rc): ${err:-no message}" >&2; return 1 ;;
    esac

    # AUR. paru -Qua exits 1 both when nothing is outdated and when it fails —
    # measured 2026-12-04: nothing outdated gives exit 1 and empty output. So
    # the tell is stderr, not the exit code.
    out=$(paru -Qua 2>"$TMPD/err"); rc=$?
    err=$(cat "$TMPD/err" 2>/dev/null); rm -f "$TMPD/err"
    if [ $rc -ne 0 ] && [ -n "$err" ]; then
        echo "paru -Qua failed: $err" >&2; return 1
    fi
    [ -n "$out" ] && printf '%s\n' "$out" | awk '{print "aur:" $1}'
    return 0
}

check_apt() {
    # Reads the local package lists; refreshing them needs root.
    apt list --upgradable 2>/dev/null | awk -F/ 'NR>1 && NF>1 {print $1}'
    return "${PIPESTATUS[0]}"
}

check_dnf() {
    # 100 = updates, 0 = none, 1 = failure. Run as the user, dnf refreshes
    # metadata into its own per-user cache. Only package lines are kept: three
    # columns, the first `name.arch`; the "Obsoleting" block is cut off.
    local out rc
    out=$(dnf -q check-update 2>&1); rc=$?
    case $rc in
        100) printf '%s\n' "$out" | awk '/^Obsoleting/ {exit} NF==3 && $1 ~ /\./ {sub(/\.[^.]*$/, "", $1); print $1}' ;;
        0)   ;;
        *)   echo "dnf check-update failed (exit $rc): $(printf '%s' "$out" | tail -n 3)" >&2; return 1 ;;
    esac
    return 0
}

# Is the screen locked? Asks whichever screensaver answers GetActive, and no
# answer anywhere means "treat as unlocked, send now". Probed 2026-12-21:
#   - Cinnamon owns org.freedesktop.ScreenSaver but answers "not implemented"
#     on both paths, so its own name has to be asked first.
#   - logind's LockedHint stayed "no" through a real lock on Cinnamon (sampled
#     every 2s across a lock/unlock), so it cannot be the signal.
#   - The two freedesktop paths are for kscreenlocker; unmeasured, no Plasma
#     box was at hand.
screen_locked() {
    local probe out
    for probe in \
        "org.cinnamon.ScreenSaver /org/cinnamon/ScreenSaver org.cinnamon.ScreenSaver" \
        "org.freedesktop.ScreenSaver /ScreenSaver org.freedesktop.ScreenSaver" \
        "org.freedesktop.ScreenSaver /org/freedesktop/ScreenSaver org.freedesktop.ScreenSaver"; do
        if out=$(busctl --user call $probe GetActive 2>/dev/null); then
            [ "$out" = "b true" ]; return
        fi
    done
    return 1
}

notify() {  # notify <urgency> <title> <body>
    if [ -t 1 ]; then return 0; fi   # by hand: the printout is enough
    # Both failure paths say so on stderr, which systemd puts in the journal.
    # They used to be silent, and that made "sent and lost by the desktop" and
    # "never sent" indistinguishable — 2026-12-21, a notification sent to a
    # locked Cinnamon screen was gone after unlock, and the journal could not
    # say which had happened. The function still returns 0: a failed popup must
    # not turn a successful check into a failed unit.
    if ! command -v notify-send &>/dev/null; then
        echo "notify-send not found — notification not shown" >&2
        return 0
    fi
    # Hold the popup until the screen is unlocked — see UNLOCK_WAIT_MAX above.
    if screen_locked; then
        local waited=0
        echo "screen locked — holding the notification (up to ${UNLOCK_WAIT_MAX}s)" >&2
        # 3s, not longer: the popup lasts only notification-duration (4s on
        # Cinnamon, which ignores -t 0 — measured 2026-12-21, ~5s observed), so
        # it has to land while the unlock still has the user's eyes. A 15s poll
        # put it on screen with nobody looking, and it was missed — same day.
        while [ "$waited" -lt "$UNLOCK_WAIT_MAX" ] && screen_locked; do
            sleep 3; waited=$((waited + 3))
        done
        if screen_locked; then
            echo "still locked after ${waited}s — sending anyway, it will only reach the history" >&2
        else
            echo "unlocked after ${waited}s — sending now" >&2
        fi
    fi
    # -t 0: stays until dismissed. A popup that expires on its own is lost when
    # the screen is locked or nobody is looking — 2026-12-07, sent at 10:00:49
    # with the lock screen up since 09:56, never seen.
    #
    # Cinnamon ignores that expire timeout: a normal popup lasts its own
    # notification-duration (4s by default) whatever -t asks, so "stays until
    # dismissed" is only reachable there as urgency critical — both measured
    # 2026-12-21. Plasma honours -t 0 (measured 2026-12-07), and the decision
    # there to prefer -t 0 over critical (critical punches through
    # do-not-disturb) stands untouched: the upgrade is per notification server.
    local urgency="$1"
    if [ "$urgency" = "normal" ] && busctl --user call org.freedesktop.Notifications \
            /org/freedesktop/Notifications org.freedesktop.Notifications \
            GetServerInformation 2>/dev/null | grep -qiw cinnamon; then
        urgency=critical
    fi
    local rc=0
    notify-send -t 0 -a "update-check" -i system-software-update -u "$urgency" "$2" "$3" || rc=$?
    [ "$rc" -ne 0 ] && echo "notify-send failed (exit $rc) — notification not shown" >&2
    return 0
}

run_check() {
    local backend
    if   command -v paru &>/dev/null; then backend=check_arch
    elif command -v apt  &>/dev/null; then backend=check_apt
    elif command -v dnf  &>/dev/null; then backend=check_dnf
    else echo "No supported package manager (paru/apt/dnf)"; return 1
    fi

    # A missed Monday is caught up at the next login (Persistent=true), which is
    # often before the network is up. Retry a few times before calling it a
    # failure; only a by-hand run skips the wait.
    local tries=5 pkgs err i
    [ -t 1 ] && tries=1
    for ((i = 1; i <= tries; i++)); do
        if pkgs=$($backend 2>"$TMPD/run-err"); then
            err=""; break
        fi
        err=$(cat "$TMPD/run-err" 2>/dev/null)
        [ $i -lt $tries ] && sleep 60
    done
    rm -f "$TMPD/run-err"

    if [ -n "$err" ]; then
        echo "Update check failed: $err"
        notify normal "Update check failed" "$err"
        return 1
    fi

    local total aur kernel desktop names
    pkgs=$(printf '%s\n' "$pkgs" | sed '/^$/d')
    total=$(printf '%s\n' "$pkgs" | sed '/^$/d' | wc -l)
    if [ "$total" -eq 0 ]; then
        echo "No updates pending."
        return 0
    fi
    aur=$(printf '%s\n' "$pkgs" | grep -c '^aur:')
    names=$(printf '%s\n' "$pkgs" | sed 's/^aur://')
    kernel=$(printf '%s\n' "$names" | grep -E "$KERNEL_RE" | tr '\n' ' ')
    desktop=$(printf '%s\n' "$names" | grep -E "$DESKTOP_RE" | grep -vE "$KERNEL_RE" | tr '\n' ' ')

    local body="$total update(s) pending"
    [ "$aur" -gt 0 ] && body="$body ($aur from AUR)"
    body="$body — run: up"
    [ -n "$kernel" ]  && body="$body
Kernel: ${kernel% } → reboot afterwards"
    [ -n "$desktop" ] && body="$body
Desktop: ${desktop% } → check the login screen afterwards"

    if command -v apt &>/dev/null && ! command -v paru &>/dev/null && [ -f /var/cache/apt/pkgcache.bin ]; then
        local age=$(( ($(date +%s) - $(stat -c %Y /var/cache/apt/pkgcache.bin)) / 86400 ))
        [ "$age" -ge 2 ] && body="$body
(package lists are $age days old)"
    fi

    printf '%s\n' "$body"
    [ -t 1 ] && printf '\n%s\n' "$names" | column 2>/dev/null
    notify normal "Updates available" "$body"
    return 0
}

case "${1:-}" in
    --install) install_units ;;
    --enable)  install_units force ;;
    "")        run_check ;;
    *)         echo "usage: $(basename "$0") [--install | --enable]" >&2; exit 2 ;;
esac
