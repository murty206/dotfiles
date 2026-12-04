# =============================================================================
# aliases.sh — Murty's portable shell aliases
# Repo:   https://github.com/murty206/dotfiles
# Usage:
#   Managed automatically by install.sh.
#   To install on a new machine:
#     bash <(curl -fsSL https://raw.githubusercontent.com/murty206/dotfiles/main/install.sh)
#   To update aliases on any machine:
#     update
# =============================================================================

DOTFILES_DIR="$HOME/.dotfiles"

# -----------------------------------------------------------------------------
# Zsh history
# -----------------------------------------------------------------------------
# Guarded, because bash sources this file too: Git Bash on Windows, where
# install.sh never runs and the source line goes in by hand (WINDOWS.md).
#
# Both halves of the block belong to zsh, and each failed a different way there:
#
#   setopt x4  fails loudly - four "command not found" lines on every shell
#              open. Harmless on its own; noise at startup is how a real error
#              learns to hide.
#   HISTFILE   fails silently, which is the one that costs something. It is a
#              bash variable as much as a zsh one, so bash accepts it and writes
#              its own history into ~/.zsh_history, abandoning ~/.bash_history
#              without a word.
#
# SAVEHIST is inert under bash (it wants HISTFILESIZE) and HISTSIZE means the
# same in both, but they are guarded with the rest: the block is one setting,
# and splitting it would leave the next reader working out which lines are zsh's.
#
# Bash gets the same depth, by its own names. next_steps.md #3b, decided
# 2026-09-14: the two arms are not symmetric and cannot be, which is why this is
# an if/else and not three shared lines above it.
#
#   HISTSIZE      means the same in both - entries kept in the running shell
#   SAVEHIST      is zsh's name for the on-disk limit; bash calls it HISTFILESIZE
#   HISTFILE      is set only under zsh. Bash's own default is ~/.bash_history
#                 and it is correct; naming it here would only be a chance to
#                 point it at the wrong file, which is the bug this guard fixed.
if [ -n "$ZSH_VERSION" ]; then
    HISTFILE=~/.zsh_history
    HISTSIZE=10000
    SAVEHIST=10000
    setopt APPEND_HISTORY       # append to history file, don't overwrite
    setopt SHARE_HISTORY        # share history between all open terminals
    setopt HIST_IGNORE_DUPS     # don't save duplicate commands
    setopt HIST_IGNORE_SPACE    # don't save commands starting with a space
else
    HISTSIZE=10000
    HISTFILESIZE=10000
fi

# -----------------------------------------------------------------------------
# Kitty keyboard protocol reset
# -----------------------------------------------------------------------------
# A program that turns on kitty's keyboard protocol (Claude Code, Neovim) turns
# it off again on exit. When an ssh session drops, that exit never reaches the
# local terminal: the protocol stays on and the prompt gets raw escape codes.
# With NumLock on, Up arrives as ESC[1;129A and zsh prints "29A"; Delete
# prints "129~". Seen 2026-11-12 after an ssh timeout.
#
# Reset at every prompt. Nothing that wants the protocol is running at a prompt,
# and the next program that does will turn it back on itself.
#
# zsh only (add-zsh-hook), and only under kitty: other terminals have no use
# for the sequence.
if [ -n "$ZSH_VERSION" ] && [ "$TERM" = "xterm-kitty" ]; then
    autoload -Uz add-zsh-hook
    _reset_kitty_kbd() { printf '\e[=0;1u'; }
    add-zsh-hook precmd _reset_kitty_kbd
fi

# -----------------------------------------------------------------------------
# Self-update
# -----------------------------------------------------------------------------
function update() {
    echo "→ Pulling latest dotfiles..."
    git -C "$DOTFILES_DIR" pull --rebase || return 1

    # Ensure symlinks are in place
    if [ -f "$DOTFILES_DIR/kitty.conf" ] && [ ! -L "$HOME/.config/kitty/kitty.conf" ]; then
        ln -sf "$DOTFILES_DIR/kitty.conf" "$HOME/.config/kitty/kitty.conf"
        echo "→ kitty.conf symlinked"
    fi

    if [ -f "$DOTFILES_DIR/starship.toml" ] && [ ! -L "$HOME/.config/starship.toml" ]; then
        ln -sf "$DOTFILES_DIR/starship.toml" "$HOME/.config/starship.toml"
        echo "→ starship.toml symlinked"
    fi

    # Claude Code slash commands. Looped rather than named one by one, so a
    # command added to the repo reaches every machine on the next `update`
    # without an install.sh re-run. Editing an already-linked file needs no
    # step at all — the symlink points straight at the repo.
    if [ -d "$DOTFILES_DIR/claude-commands" ]; then
        mkdir -p "$HOME/.claude/commands"
        for _cmd in "$DOTFILES_DIR"/claude-commands/*.md; do
            [ -e "$_cmd" ] || continue
            _target="$HOME/.claude/commands/$(basename "$_cmd")"
            if [ -L "$_target" ]; then
                :
            elif [ -f "$_target" ]; then
                # Never clobber a hand-written command, but do not fail quietly
                # either: a real file here means this machine stopped receiving
                # updates for that command, and nothing else would say so. On a
                # Windows box installed by copy this is the normal state and the
                # line is the cue to re-copy — see WINDOWS.md.
                echo "! $(basename "$_cmd") exists as a real file — not linked, not updating (see WINDOWS.md)"
            else
                ln -s "$_cmd" "$_target"
                echo "→ $(basename "$_cmd") symlinked"
            fi
        done
        unset _cmd _target
    fi

    if [ -f "$DOTFILES_DIR/claude-global.md" ] \
       && [ ! -L "$HOME/.claude/CLAUDE.md" ] && [ ! -f "$HOME/.claude/CLAUDE.md" ]; then
        mkdir -p "$HOME/.claude"
        ln -s "$DOTFILES_DIR/claude-global.md" "$HOME/.claude/CLAUDE.md"
        echo "→ global CLAUDE.md symlinked"
    fi

    # Git identity and mailmap — the same two things install.sh sets, re-checked
    # here so a machine configured before they existed catches up.
    #
    # Quiet when correct, and it never rewrites an identity: a host that
    # deliberately commits under a work name is the mirror image of the problem
    # this guards against. Like the "exists as a real file" line above, the
    # warning is the whole mechanism — it repeats every `update` until the
    # machine is fixed by hand.
    if [ -f "$DOTFILES_DIR/.mailmap" ] \
       && [ "$(git config --global mailmap.file 2>/dev/null)" != "$DOTFILES_DIR/.mailmap" ]; then
        git config --global mailmap.file "$DOTFILES_DIR/.mailmap"
        echo "→ git mailmap pointed at dotfiles"
    fi

    _gn="$(git config --global user.name 2>/dev/null)"
    _ge="$(git config --global user.email 2>/dev/null)"
    if [ -z "$_gn" ] && [ -z "$_ge" ]; then
        git config --global user.name  "murty"
        git config --global user.email "murty206@gmail.com"
        echo "→ git identity set to murty <murty206@gmail.com>"
    elif [ "$_gn" != "murty" ] || [ "$_ge" != "murty206@gmail.com" ]; then
        echo "! git identity is ${_gn:-<unset>} <${_ge:-<unset>}>, not murty <murty206@gmail.com> — not changed"
        echo "  git config --global user.name murty && git config --global user.email murty206@gmail.com"
    fi
    unset _gn _ge

    # Pull in anything install.sh would have set up but this machine is missing
    ensure_tty_clock
    ensure_gh
    ensure_speedtest
    ensure_tldr

    # Weekly pending-updates notification (a systemd user timer). Installs once
    # per machine and stays silent after that — including on a machine where it
    # was turned off, which it leaves off. Mirrors install.sh section 15.
    [ -f "$DOTFILES_DIR/update-check.sh" ] && bash "$DOTFILES_DIR/update-check.sh" --install

    source "$DOTFILES_DIR/aliases.sh"
    echo "✓ Aliases updated and reloaded."
}

# -----------------------------------------------------------------------------
# Dependency bootstrap — mirrors install.sh, re-checked on every `update`
# -----------------------------------------------------------------------------

# tty-clock backs the `clock` alias. Installs it only when missing.
function ensure_tty_clock() {
    command -v tty-clock &>/dev/null && return 0

    echo "→ tty-clock not found — installing (needed by 'clock')..."
    if command -v paru &>/dev/null;    then paru -S --noconfirm tty-clock
    elif command -v apt &>/dev/null;   then sudo apt install -y tty-clock
    elif command -v dnf &>/dev/null;   then sudo dnf install -y tty-clock
    else
        echo "! No supported package manager — install tty-clock manually."
        return 1
    fi
}

# tldr is the offline fallback for `cs`. The client is tealdeer — the package
# is `tealdeer` on all three distros, the binary is `tldr`, so the guard checks
# the command. It ships with no pages: `--update` fetches the cache, and without
# it the first `tldr` call errors instead of answering.
# Mirrors the tealdeer section in install.sh; keep the two in step.
function ensure_tldr() {
    command -v tldr &>/dev/null && return 0

    echo "→ tldr not found — installing tealdeer (fallback for 'cs')..."
    if command -v paru &>/dev/null;    then paru -S --noconfirm tealdeer
    elif command -v apt &>/dev/null;   then sudo apt install -y tealdeer
    elif command -v dnf &>/dev/null;   then sudo dnf install -y tealdeer
    else
        echo "! No supported package manager — install tealdeer manually."
        return 1
    fi
    command -v tldr &>/dev/null && tldr --update
}

# GitHub CLI. Note the package name is NOT the command name on Arch — the
# binary is `gh`, the package is `github-cli`, so the guard checks the command
# and the install uses the distro's own name for it.
function ensure_gh() {
    if ! command -v gh &>/dev/null; then
        echo "→ gh not found — installing GitHub CLI..."
        if command -v paru &>/dev/null;    then paru -S --noconfirm github-cli
        elif command -v apt &>/dev/null;   then sudo apt install -y gh
        elif command -v dnf &>/dev/null;   then sudo dnf install -y gh
        else
            echo "! No supported package manager — install gh manually."
            return 1
        fi
        echo "→ gh installed."
    fi

    # Checked whether or not gh was just installed. The previous version
    # returned early the moment the binary existed, so the common case — gh
    # present, never logged in — was the one case it could not report. Login is
    # per machine and travels with nothing, so nagging is all `update` can do
    # about it; the nag repeats until it is done, same as the identity warning.
    if ! gh auth status &>/dev/null; then
        echo "! gh is not authenticated — run:  gh auth login"
        echo "  (GitHub.com → SSH; skip the key upload if your key is already on the account)"
    fi
}

# Ookla's official speedtest client backs the `speed` alias. It is in no
# distro's repos, so this fetches the vendor's static binary — the same route
# install.sh already takes for Starship and fastfetch, and one code path for all
# three distros instead of three package branches.
#
# The distro-packaged `speedtest-cli` (sivel's) was the first choice and is the
# wrong one: upstream archived it after v2.1.3 in 2021, and the legacy endpoint
# it still calls now geolocates this connection ~2200 km away, so it picks a
# French server and reports a 512 ms ping on a link that measures 102 ms to
# Ankara. Ookla's own client is frozen at 1.2.0 too, but it is first-party
# against the backend Ookla actually operates, and it resolves correctly.
#
# Installed as `ookla-speedtest`, NOT `speedtest`: Debian's speedtest-cli
# package also ships /usr/bin/speedtest, and ~/.local/bin comes first in PATH,
# so the short name would silently shadow it and neither would be obvious.
#
# Ookla publishes no checksums or signatures, so the tarball is pinned to a
# sha256 taken from a verified download. A mismatch aborts this one install and
# says so rather than running an unexpected binary; `update` carries on.
# Mirrors the speedtest-cli section in install.sh; keep the two in step —
# including the version, the architecture map and the hash.
function ensure_speedtest() {
    command -v ookla-speedtest &>/dev/null && return 0

    local ver="1.2.0" arch sum url tmp
    case "$(uname -m)" in
        x86_64)  arch="x86_64"
                 sum="5690596c54ff9bed63fa3732f818a05dbc2db19ad36ed68f21ca5f64d5cfeeb7" ;;
        # Ookla builds these too, but no hash has been verified for them here —
        # add one the first time such a machine appears rather than guessing.
        aarch64) arch="aarch64"; sum="" ;;
        armv7l)  arch="armhf";   sum="" ;;
        i686)    arch="i386";    sum="" ;;
        *) echo "! No Ookla build for $(uname -m) — 'speed' will not work."; return 1 ;;
    esac

    echo "→ ookla-speedtest not found — downloading (needed by 'speed')..."
    url="https://install.speedtest.net/app/cli/ookla-speedtest-${ver}-linux-${arch}.tgz"
    tmp=$(mktemp -d) || return 1

    if ! curl -fsSL "$url" -o "$tmp/ookla.tgz"; then
        echo "! Download failed: $url"
        rm -rf "$tmp"; return 1
    fi

    if [ -n "$sum" ]; then
        if ! printf '%s  %s\n' "$sum" "$tmp/ookla.tgz" | sha256sum -c --status -; then
            echo "! Checksum mismatch — not installing. Expected $sum"
            echo "  If Ookla rebuilt $ver, verify the download by hand and update the hash."
            rm -rf "$tmp"; return 1
        fi
    else
        echo "  (no pinned checksum for $arch — skipping verification)"
    fi

    if ! tar xzf "$tmp/ookla.tgz" -C "$tmp" speedtest 2>/dev/null; then
        echo "! Tarball did not contain the expected binary."
        rm -rf "$tmp"; return 1
    fi

    mkdir -p "$HOME/.local/bin"
    mv "$tmp/speedtest" "$HOME/.local/bin/ookla-speedtest"
    chmod +x "$HOME/.local/bin/ookla-speedtest"
    rm -rf "$tmp"
    echo "→ ookla-speedtest installed to ~/.local/bin"

    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) echo "! ~/.local/bin is not on PATH — 'speed' will not find it." ;;
    esac
}

# -----------------------------------------------------------------------------
# Navigation
# -----------------------------------------------------------------------------
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias ll='ls -lah'
alias ls='ls --color=auto'
alias grep='grep --color=auto'


# -----------------------------------------------------------------------------
# System
# -----------------------------------------------------------------------------
alias cls='clear && printf "\e[3J"'
alias reload='source ~/.zshrc 2>/dev/null || source ~/.bashrc'
alias path='echo $PATH | tr ":" "\n"'
alias hist='history | grep'                  # usage: hist <keyword>
alias ports='ss -tulnp'
alias myip='curl ifconfig.me'
alias df='df -h'
alias du='du -h'
alias free='free -h'
alias watch='watch -n 1'
alias cp='cp -iv'
alias mv='mv -iv'
alias mkdir='mkdir -pv'
alias clock='tty-clock -c -B'                # centered terminal clock, blinking colon
alias countdown='bash "$DOTFILES_DIR/countdown.sh"'   # countdown to a wall-clock time

# -----------------------------------------------------------------------------
# Package management (auto-detects distro)
# -----------------------------------------------------------------------------
alias als='alias'

# Every `up` run is logged — one file per run, in ~/.local/state/up/. Added
# 2026-09-21. The package manager already records what it installed
# (/var/log/pacman.log, /var/log/apt/history.log, dnf history); what it does
# not record is the *build*: an AUR package that fails to compile prints the
# reason once, to a terminal that then closes. Met that day with webkit2gtk —
# the failure had to be re-run to be read. Three helpers, so each distro branch
# below wraps only its own commands and keeps its own prompts:
#
#   _up_begin  picks the log path and drops logs older than 90 days
#   _up_run    runs one command string under `script`, appending to the log.
#              `script` hands the command a real terminal, so paru's colours,
#              progress bars and the PKGBUILD pager behave exactly as unlogged.
#              A plain `| tee` would not: the same tools see a pipe on stdout
#              and switch to non-interactive output. Where `script` is missing
#              (Git Bash has none) the command runs unlogged and says so.
#   _up_end    cleans the log, prints its path and returns the run's exit code
#   _up_clean  rewrites the log as plain text — see below
#
# A sudo password is never echoed, so it is never in the file.
#
# The log is cleaned once the run is over. Added 2026-10-12. `script` records
# every byte the terminal was sent, and a progress bar is drawn by sending the
# same line again and again: the first real apt run came to 1,551,267 bytes, of
# which 99,797 were left after cleaning — 1,305 lines, none of them a redraw.
# What _up_clean keeps is what the scrollback would have shown at the end:
#
#   - of a line rewritten with carriage returns, only its last state
#   - nothing drawn on the alternate screen (a pager, a whiptail dialog) — the
#     terminal throws that away on exit too, and flattened it is one
#     7,000-character line
#   - nothing drawn between "save cursor" and "restore cursor" — apt's status
#     bar at the bottom row
#   - no escape codes, so the file is read with plain `less` and `grep`
#
# The colours go with them. That is the trade: the log exists to be searched
# after the fact, and the run itself is still shown in full colour, because
# cleaning happens after `script` has exited, not in a pipe in front of it.
#
# `command` on every tool in there: this file aliases mv to `mv -iv`, and an
# alias is expanded when a function is *defined*, so a bare `mv` would stop and
# ask before overwriting the log at the end of every run.
UP_LOGDIR="$HOME/.local/state/up"

function _up_begin() {
    mkdir -p "$UP_LOGDIR"
    find "$UP_LOGDIR" -name '*.log' -mtime +90 -delete 2>/dev/null
    UP_LOG="$UP_LOGDIR/$(date +%Y-%m-%d_%H%M%S).log"
}

function _up_run() {
    if command -v script &>/dev/null; then
        script -qeac "$1" "$UP_LOG"
    else
        echo "! script not found — running unlogged" >&2
        eval "$1"
    fi
}

function _up_clean() {
    [ -f "$1" ] || return 0
    local esc=$'\033' cr=$'\r' bel=$'\a' on=$'\001' off=$'\002'
    # In order: mark alternate-screen on/off with one byte each, so "up to the
    # next off" can be written as a character class; drop a dialog that opened
    # and closed on one line, then one that spans several — an interrupted run
    # never sends the "off", so script's own footer ends the range as well;
    # CSI (with # as the delimiter: its intermediate bytes are the range
    # space-to-slash, and a backslash is literal inside a bracket, so escaping
    # the slash would widen the range to everything up to "\" and eat text);
    # OSC; the status bar; any other two-byte escape; then the carriage
    # returns. LC_ALL=C because `.` refuses to cross a byte that is not valid
    # UTF-8, and a build log is where those turn up.
    LC_ALL=C command sed -E \
        -e "s/${esc}\[\?(1049|1047|47)h/${on}/g" \
        -e "s/${esc}\[\?(1049|1047|47)l/${off}/g" \
        -e "s/${on}[^${off}]*${off}//g" \
        -e "/${on}/,/${off}|^Script done on /{ /${on}/!{ /${off}|^Script done on /!d; }; s/${on}.*//; s/.*${off}//; }" \
        -e "s#${esc}\[[0-9;?]*[ -/]*[@-~]##g" \
        -e "s/${esc}\][^${bel}${esc}]*${bel}//g" \
        -e "s/${esc}7[^${esc}]*${esc}8//g" \
        -e "s/${esc}.//g" \
        -e "s/${cr}+\$//" \
        -e "s/.*${cr}//" \
        -e 's/[[:space:]]+$//' \
        "$1" | command cat -s > "$1.tmp"
    # The pipeline's status is cat's, so a sed that failed outright would leave
    # an empty file and report success. A real log is never empty — script's
    # header line is always in it — so empty means keep the raw one.
    if [ -s "$1.tmp" ]; then
        command mv -f "$1.tmp" "$1"
    else
        command rm -f "$1.tmp"
    fi
}

function _up_end() {
    local rc=$1
    _up_clean "$UP_LOG"
    echo
    echo "log: $UP_LOG"
    [ "$rc" -ne 0 ] && echo "up: exit $rc" >&2
    return "$rc"
}

# Must happen before the if/elif below, not inside it. bash parses that whole
# compound command before running any of it, so an `up` alias left over from a
# previous source would still be live when `up() {` is parsed — and bash expands
# aliases in a function definition's name, which is a syntax error that kills
# the rest of this file.
unalias up 2>/dev/null

if command -v paru &>/dev/null; then
    # Arch Linux. `paru -Syu` is what bare `paru` does; spelled out so the
    # log's own header (script records the command) reads without knowing that.
    up() {
        _up_begin
        _up_run 'paru -Syu && paru -c'
        _up_end $?
    }
    alias i='paru -S --noconfirm'
    alias rm-pkg='paru -Rns --noconfirm'
    alias search='paru -Ss'
    alias pkg-info='paru -Qi'
elif command -v apt &>/dev/null; then
    # Debian / Ubuntu
    # A function rather than an alias, because `apt autoremove -y` is the one
    # step of a routine upgrade that can delete something you still need.
    # Anything no longer in the archive looks like garbage to it — an
    # interpreter kept alive for a venv, a library some hand-built binary links
    # against. So print the plan and ask instead of assuming.
    #
    # Set UP_KEEP in local.sh to an extended regex of package names that must
    # never be autoremoved on this machine; a match turns the prompt into a
    # refusal. Example:
    #   UP_KEEP='python3\.11|libav|libvpx'
    #
    # The plan, the refusal and the answer go into the log too (tee / >>), so a
    # log reads as the whole run and not just the two apt commands.
    up() {
        _up_begin
        _up_run 'sudo apt update && sudo apt upgrade -y' || { _up_end $?; return; }
        local plan hits reply
        plan=$(apt-get --dry-run --purge autoremove 2>/dev/null \
               | awk '/^(Remv|Purg) /{print $2}')
        if [ -z "$plan" ]; then
            echo "autoremove: nothing to remove" | tee -a "$UP_LOG"
            _up_end 0; return
        fi
        {
            echo
            echo "autoremove wants to remove $(printf '%s\n' "$plan" | wc -l) package(s):"
            printf '%s\n' "$plan" | sed 's/^/  /'
        } | tee -a "$UP_LOG"
        if [ -n "${UP_KEEP:-}" ]; then
            hits=$(printf '%s\n' "$plan" | grep -E "$UP_KEEP")
            if [ -n "$hits" ]; then
                {
                    echo
                    echo "refusing — these match UP_KEEP:"
                    printf '%s\n' "$hits" | sed 's/^/  /'
                    echo "nothing removed. Find out why they went orphaned first."
                } | tee -a "$UP_LOG"
                _up_end 1; return
            fi
        fi
        echo
        printf 'remove them? [y/N] '
        read -r reply
        echo "remove them? [y/N] $reply" >> "$UP_LOG"
        case "$reply" in
            [yY]|[yY][eE][sS]) _up_run 'sudo apt autoremove -y' ;;
            *) echo "skipped — run 'sudo apt autoremove' by hand if you want them gone" | tee -a "$UP_LOG" ;;
        esac
        _up_end $?
    }
    alias i='sudo apt install -y'
    alias rm-pkg='sudo apt remove --purge -y'
    alias search='apt search'
    alias pkg-info='apt show'
elif command -v dnf &>/dev/null; then
    # Fedora / RHEL
    up() {
        _up_begin
        _up_run 'sudo dnf upgrade -y && sudo dnf autoremove -y'
        _up_end $?
    }
    alias i='sudo dnf install -y'
    alias rm-pkg='sudo dnf remove -y'
    alias search='dnf search'
    alias pkg-info='dnf info'
fi

# What the weekly timer would say, now: pending updates, kernel and desktop
# packages named. Counts only — `up` still does the upgrade. See update-check.sh.
alias upcheck='bash "$DOTFILES_DIR/update-check.sh"'


# -----------------------------------------------------------------------------
# Power / reboot
# -----------------------------------------------------------------------------
alias r='systemctl reboot -i'
alias poweroff='systemctl poweroff -i'
alias poweroff-timer-on='sudo systemctl enable --now poweroff-daily.timer'
alias poweroff-timer-off='sudo systemctl disable --now poweroff-daily.timer'


# -----------------------------------------------------------------------------
# Systemd
# -----------------------------------------------------------------------------
alias svs='sudo systemctl status'
alias sr='sudo systemctl restart'
alias sS='sudo systemctl start'
alias st='sudo systemctl stop'
alias sl='systemctl list-units --type=service --state=running'
alias jl='sudo journalctl -xe'
alias jf='sudo journalctl -fu'              # usage: jf <service>


# -----------------------------------------------------------------------------
# Editor
# -----------------------------------------------------------------------------
alias e='nano '
alias _='sudo '


# -----------------------------------------------------------------------------
# Python
# -----------------------------------------------------------------------------
alias py='python'
alias py3='python3'
# activate: a function, not an alias, and it lives with the other functions
# below - it needs a branch, and an alias cannot carry one legibly.
alias pipi='pip install --break-system-packages'
alias pipr='pip install -r requirements.txt --break-system-packages'


# -----------------------------------------------------------------------------
# Git
# -----------------------------------------------------------------------------
alias g='git'
alias gs='git status'
alias ga='git add .'
alias gc='git commit -m'
alias gp='git push'
alias gpl='git pull'
alias gl='git log --oneline --graph --decorate'
alias gd='git diff'
alias gb='git branch'
alias gco='git checkout'


# -----------------------------------------------------------------------------
# CAN bus / embedded dev (STM32)
# -----------------------------------------------------------------------------

# Bring up CAN interface — usage: canup [iface] [bitrate]
# defaults: can0, 500000
function canup() {
    local iface=${1:-can0}
    local baud=${2:-500000}
    sudo ip link set "$iface" up type can bitrate "$baud"
    echo "CAN: $iface up at $baud bps"
}

# Bring down CAN interface — usage: candown [iface]
function candown() {
    local iface=${1:-can0}
    sudo ip link set "$iface" down
    echo "CAN: $iface down"
}

# Dump live CAN traffic — usage: canlog [iface] [id]
function canlog() {
    local iface=${1:-can0}
    local id=$2

    if [ -n "$id" ]; then
        candump "$iface,$id:7FF"
    else
        candump "$iface"
    fi
}

# Show CAN interface details — usage: canstat [iface]
function canstat() {
    local iface=${1:-can0}
    ip -details link show "$iface"
}


# -----------------------------------------------------------------------------
# Network
# -----------------------------------------------------------------------------
alias pingg='ping -c 4 8.8.8.8'
alias flushdns='resolvectl flush-caches 2>/dev/null || sudo systemd-resolve --flush-caches'
# Ping / download / upload against the nearest Ookla server, ~30s. The two
# accept flags only matter on a machine's first run — Ookla's client blocks on a
# licence prompt otherwise, which would hang `speed` with no explanation. Append
# flags as usual: `speed -f json` for machine-readable output, `speed -L` to
# list nearby servers, `speed -s <id>` to pin one.
alias speed='ookla-speedtest --accept-license --accept-gdpr'


# -----------------------------------------------------------------------------
# Functions
# -----------------------------------------------------------------------------

# Cheat sheet lookup: cs tar, cs python, etc.
#
# Falls back to tldr when cheat.sh fails. `-f` is what makes that work: without
# it curl exits 0 on an HTTP 500 and prints the server's error page as if it
# were the answer — which is how this was found, on 2026-11-06, with every
# cheat.sh query returning 500. A timeout takes the same path.
function cs() {
    curl -sf -m 7 "http://cheat.sh/$1" && return
    echo "cheat.sh did not answer — falling back to tldr" >&2
    if command -v tldr &>/dev/null; then tldr "$1"
    else echo "! tldr not installed — run 'update' to install it" >&2; return 1; fi
}

# Make directory and cd into it
function mkcd() { mkdir -p "$1" && cd "$1"; }

# Activate the venv in this directory, on either platform.
#
# `python -m venv` lays out a different tree per platform: Windows gets
# .venv/Scripts and no .venv/bin, Linux and macOS get .venv/bin and no
# .venv/Scripts. Measured on Windows 11 / Python 3.14.3, 2026-09-14 -
# `python -m venv --without-pip .venv` produced Include, Lib, Scripts,
# pyvenv.cfg and no bin.
#
# The Windows Scripts/activate is a POSIX sh script that Python ships for this
# exact case, so Git Bash sources it unmodified - sourcing it there sets
# VIRTUAL_ENV and puts Scripts/python on PATH.
#
# This used to be `alias activate='source .venv/bin/activate'`, hardcoded to
# the Linux path. It was the quiet kind of broken: `source` is a builtin, so
# the alias always *resolved* and only failed at the moment it was used.
#
# Scripts is preferred over bin per next_steps.md #2. A tree carrying both is
# not a case that arises from `python -m venv` - it would mean one .venv shared
# across platforms, which does not work anyway.
function activate() {
    if [ -f .venv/Scripts/activate ]; then          # Windows
        source .venv/Scripts/activate
    elif [ -f .venv/bin/activate ]; then            # Linux, macOS
        source .venv/bin/activate
    else
        echo "activate: no venv here - tried .venv/Scripts and .venv/bin" >&2
        return 1
    fi
}

# Create and activate venv (skips creation if .venv already exists)
function venv() {
    [ ! -d .venv ] && { python -m venv .venv || return 1; }
    activate
}

# Extract any archive with timer and status report
function extract() {
    local start_time=$SECONDS
    local green='\033[0;32m'
    local red='\033[0;31m'
    local blue='\033[0;34m'
    local nc='\033[0m'

    if [[ ! -f "$1" ]]; then
        echo -e "${red}Error:${nc} '$1' is not a valid file."
        return 1
    fi

    local exit_code=0
    case "${1:l}" in
        *.tar.bz2|*.tbz2) tar xjf "$1"  || exit_code=$? ;;
        *.tar.gz|*.tgz)   tar xzf "$1"  || exit_code=$? ;;
        *.tar.xz|*.txz)   tar xJf "$1"  || exit_code=$? ;;
        *.tar)             tar xf "$1"   || exit_code=$? ;;
        *.bz2)             bunzip2 "$1"  || exit_code=$? ;;
        *.rar)             unrar x "$1"  || exit_code=$? ;;
        *.gz)              gunzip "$1"   || exit_code=$? ;;
        *.zip)             unzip "$1"    || exit_code=$? ;;
        *.7z)              7z x "$1"     || exit_code=$? ;;
        *.xz)              xz -d "$1"   || exit_code=$? ;;
        *)
            echo -e "${red}Error:${nc} Unknown format '$1'"
            return 1
            ;;
    esac

    local elapsed=$(( SECONDS - start_time ))
    if [ $exit_code -eq 0 ]; then
        echo -e "${green}Success:${nc} '$1' extracted in ${blue}${elapsed}s${nc}."
    else
        echo -e "${red}Error:${nc} Extraction failed after ${elapsed}s."
        return $exit_code
    fi
}

# Quick backup of a file
function bak() { cp "$1" "$1.bak"; }

# -----------------------------------------------------------------------------
# Machine-local overrides
# -----------------------------------------------------------------------------
# This repo is public — nothing host-specific belongs in it. Absolute paths,
# project shortcuts and the like go in local.sh, which is gitignored.
[ -f "$DOTFILES_DIR/local.sh" ] && source "$DOTFILES_DIR/local.sh"

# =============================================================================
