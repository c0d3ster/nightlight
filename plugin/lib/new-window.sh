#!/usr/bin/env bash
# usage: bash lib/new-window.sh "<command line>"
#
# Runs a command line in a new terminal window, from nightlight's root, and
# returns at once. On Windows, /nightlight:overnight launches the run this way
# (through lib/detach.sh) so it shows its live output in a window you can watch,
# instead of hiding inside the agent's session and dying with it. Pass a whole
# `;` chain to run several repos one after another in one window.
#
# Terminal: Git Bash's mintty on Windows (a login shell with its icon, as its
# shortcut opens), else the default Windows console; a Windows console running
# the same distro under WSL; Terminal.app on macOS; $TERMINAL or the first of
# x-terminal-emulator, gnome-terminal, konsole, xterm on a Linux desktop. The window stays open after the command
# for its summary; closing it early stops the command. With no terminal to
# open (headless Linux, mintty missing), prints a command to run instead.

source "$(dirname "${BASH_SOURCE[0]}")/paths.sh"

# The script the window runs: the command, then a pause showing its status.
nl_window_script() {
  local nl="$1" cmd="$2"
  # Ctrl+C reaches the run and this script alike. The run exits 130 and the `;`
  # chain would go on to the next repo; the trap fires once it has, and ends it.
  printf '#!/usr/bin/env bash\ncd %q || exit 1\n' "$nl"
  printf '%s\n' "trap 'rm -f -- \"\$0\"; echo; echo \"interrupted. Press Enter to close.\"; read -r _; exit 130' INT"
  printf '%s\n' "$cmd"
  printf 'status=$?\nrm -f -- "$0"\necho\necho "exited ($status). Press Enter to close."\nread -r _\n'
}

nl_open_window() {
  local cmd="${1:?usage: new-window.sh \"<command line>\"}"
  local nl state script term as icon launched=0
  nl="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # At the state dir's top, not in logs/: a logs/ made here would get in the way
  # of moving an older clone's logs/ in (nl_state's notice).
  state="$(nl_state_dir)" || return 1
  script="$state/new-window-$(date +%Y%m%d-%H%M%S)-$$.sh"
  # A fresh shell doesn't have this session's variables: pin the state dir.
  cmd="$(printf 'export NIGHTLIGHT_STATE_DIR=%q' "$state")"$'\n'"$cmd"
  nl_window_script "$nl" "$cmd" > "$script"

  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      launched=1
      # Login shell, like the Git Bash shortcut: loads ~/.bashrc and its PATH.
      icon=/mingw64/share/git/git-for-windows.ico
      if command -v mintty >/dev/null && [[ -f "$icon" ]]; then
        mintty -i "$icon" -t nightlight /usr/bin/bash -l "$script" >/dev/null 2>&1 &
      elif command -v mintty >/dev/null; then
        mintty -t nightlight /usr/bin/bash -l "$script" >/dev/null 2>&1 &
      else
        # No mintty: the default Windows console (Windows Terminal or conhost).
        cmd //c start "" "$(cygpath -w "$(command -v bash)")" -l "$script" >/dev/null 2>&1 || launched=0
      fi ;;
    Darwin)
      as="bash $(printf '%q' "$script")"; as="${as//\\/\\\\}"; as="${as//\"/\\\"}"
      osascript -e "tell application \"Terminal\" to do script \"$as\"" \
        -e 'tell application "Terminal" to activate' >/dev/null && launched=1 ;;
    *)
      if [[ -n "${WSL_DISTRO_NAME:-}" ]] && command -v cmd.exe >/dev/null; then
        # WSL: a Windows console running this same distro.
        cmd.exe /c start "" wsl.exe -d "$WSL_DISTRO_NAME" -e bash -l "$script" >/dev/null 2>&1 && launched=1
      elif [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
        for term in "${TERMINAL:-}" x-terminal-emulator gnome-terminal konsole xterm; do
          [[ -n "$term" ]] && command -v "$term" >/dev/null || continue
          case "${term##*/}" in
            gnome-terminal) "$term" -- bash "$script" >/dev/null 2>&1 & ;;
            *) "$term" -e bash "$script" >/dev/null 2>&1 & ;;
          esac
          launched=1; break
        done
      fi ;;
  esac

  if [[ "$launched" == 1 ]]; then
    disown 2>/dev/null || true
    echo "opened a new terminal window running it"
  else
    echo "no terminal window to open here; run this in a terminal instead:"
    echo "  bash $script"
  fi
}

[[ "${BASH_SOURCE[0]}" != "$0" ]] || nl_open_window "$@"
