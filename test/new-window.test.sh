#!/usr/bin/env bash
# lib/new-window.sh: the script a window runs, and the no-terminal fallback.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/new-window.sh"

test_window_script() {
  mkdir -p "$TMP/my dir"
  nl_window_script "$TMP/my dir" "printf '%s|' \"a b\" \"it's\"; pwd; (exit 3)" > "$TMP/w.sh"
  local out; out="$(bash "$TMP/w.sh" < /dev/null)"
  has "$out" "a b|it's|$TMP/my dir" "command runs from the given dir, quoting intact"
  has "$out" "exited (3). Press Enter to close." "status shown"
  [[ ! -e "$TMP/w.sh" ]] || fail "script removes itself"
}

test_headless_fallback() {
  mkdir -p "$TMP/bin"; printf '#!/bin/sh\necho Linux\n' > "$TMP/bin/uname"; chmod +x "$TMP/bin/uname"
  local out; out="$(PATH="$TMP/bin:$PATH" DISPLAY='' WAYLAND_DISPLAY='' nl_open_window 'echo hi')"
  has "$out" "no terminal window to open here"
  local script; script="$(sed -n 's/^  bash //p' <<< "$out")"
  [[ -f "$script" ]] || fail "printed script exists: $script"
  eq "$(dirname "$script")" "$(nl_abspath "$TMP/state")" "in the state dir"
  has "$(cat "$script")" $'\necho hi\n'
}

test_window_pins_the_state_dir() {
  mkdir -p "$TMP/bin"; printf '#!/bin/sh\necho Linux\n' > "$TMP/bin/uname"; chmod +x "$TMP/bin/uname"
  local out script; out="$(PATH="$TMP/bin:$PATH" DISPLAY='' WAYLAND_DISPLAY='' nl_open_window 'echo "$NIGHTLIGHT_STATE_DIR"')"
  script="$(sed -n 's/^  bash //p' <<< "$out")"
  eq "$(NIGHTLIGHT_STATE_DIR=elsewhere bash "$script" < /dev/null | head -1)" "$(nl_abspath "$TMP/state")" "a fresh shell uses the session's state dir"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
