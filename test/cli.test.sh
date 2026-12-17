#!/usr/bin/env bash
# cli/nightlight's dispatch, and the ~/.local/bin/nightlight shim (lib/shim.sh)
# against a claude stub that prints $TMP/plugins.json.
source "$(dirname "$0")/helpers.sh"

# fake_install <dir> <label>: an install folder whose scripts print the label,
# their name, $PWD and each arg.
fake_install() {
  local s
  mkdir -p "$1/cli" && cp "$NL/cli/nightlight" "$1/cli/"
  for s in overnight plan discover prd migrate tidy stats nightlight; do
    printf '#!/usr/bin/env bash\nprintf "%%s|" %q %q "$PWD" "$@"\n' "$2" "$s" > "$1/$s.sh"
  done
}

# plugin <id> <enabled> <dir> [extra-json]: one object of claude plugin list --json.
plugin() {
  local extra="${4:-}"; [[ -n "$extra" ]] || extra='{}'
  jq -cn --arg id "$1" --argjson on "$2" --arg dir "$3" --argjson x "$extra" \
    '{id: $id, version: "1.0.0", scope: "user", enabled: $on, installPath: $dir} + $x'
}
plugins() { printf '%s\n' "$@" | jq -s . > "$TMP/plugins.json"; }

setup_shim() {
  mkdir -p "$TMP/bin" "$TMP/home" "$TMP/work dir"
  printf '#!/usr/bin/env bash\n[[ "$*" == "plugin list --json" ]] || exit 9\ncat "$TMP/plugins.json"\n' > "$TMP/bin/claude"
  chmod +x "$TMP/bin/claude"
  export PATH="$TMP/bin:$PATH" HOME="$TMP/home"
  SHIM="$HOME/.local/bin/nightlight"
  bash "$NL/lib/shim.sh" > "$TMP/setup.out" || fail "writing the shim failed"
}
shim() { (cd "$TMP/work dir" && "$SHIM" "$@"); }

test_dispatch() {
  local s; fake_install "$TMP/nl" v1; mkdir -p "$TMP/work"; cd "$TMP/work" || return
  for s in overnight plan discover prd migrate tidy stats nightlight; do
    [[ -f "$NL/$s.sh" ]] || fail "no $s.sh in the repo"
    eq "$(bash "$TMP/nl/cli/nightlight" "$s" app --x "two words" '')" "v1|$s|$PWD|app|--x|two words||" "$s"
  done
}
test_dispatch_drops_an_inherited_caller_dir() {
  fake_install "$TMP/nl" v1; mkdir -p "$TMP/work"; cd "$TMP/work" || return
  echo 'echo "[${NL_CALLER_PWD-unset}]"' > "$TMP/nl/stats.sh"
  eq "$(NL_CALLER_PWD=/stale bash "$TMP/nl/cli/nightlight" stats)" "[unset]"
}
test_exit_status_passes_through() {
  fake_install "$TMP/nl" v1; echo 'exit 7' > "$TMP/nl/stats.sh"
  bash "$TMP/nl/cli/nightlight" stats; eq "$?" 7
}
test_unknown_or_missing_command() {
  local err
  err="$(bash "$NL/cli/nightlight" 2>&1)"; eq "$?" 2 "missing command"; has "$err" "usage: nightlight"
  err="$(bash "$NL/cli/nightlight" ../install 2>&1)"; eq "$?" 2 "unknown command"
  has "$err" "unknown command '../install'"; has "$err" "usage: nightlight"
}

test_shim_follows_the_install_path() {
  setup_shim; fake_install "$TMP/cache/1.0.0" v1; fake_install "$TMP/cache/1.1.0" v2
  plugins "$(plugin other@x true "$TMP/none")" "$(plugin nightlight@nightlight true "$TMP/cache/1.0.0")"
  eq "$(shim overnight app --limit 1)" "v1|overnight|$TMP/work dir|app|--limit|1|"
  plugins "$(plugin nightlight@nightlight true "$TMP/cache/1.1.0")"
  eq "$(shim overnight app)" "v2|overnight|$TMP/work dir|app|" "after an update"
}
test_shim_picks_the_enabled_copy() {
  setup_shim; fake_install "$TMP/market" market; fake_install "$TMP/synced" synced; fake_install "$TMP/folder" folder
  plugins "$(plugin nightlight@nightlight true "$TMP/market")" "$(plugin nightlight@synced true "$TMP/synced")"
  has "$(shim stats)" 'synced|stats|' "synced wins when both are on"
  plugins "$(plugin nightlight@nightlight true "$TMP/market")" "$(plugin nightlight@synced false "$TMP/synced")"
  has "$(shim stats)" 'market|stats|' "a disabled copy is skipped"
  plugins "$(plugin nightlight@nightlight true "$TMP/market" "$(jq -cn --arg d "$TMP/folder" '{readFromFolder: $d}')")"
  has "$(shim stats)" 'folder|stats|' "a plugin loaded in place from its marketplace folder"
}
test_shim_skips_other_projects_installs() {
  setup_shim; fake_install "$TMP/old" old; fake_install "$TMP/new" new
  local here; here="$(cd "$TMP/work dir" && pwd)"
  plugins "$(plugin nightlight@nightlight true "$TMP/old" '{"scope":"project","projectPath":"/elsewhere/repoA","lastUpdated":"2026-12-30T00:00:00Z"}')" \
    "$(plugin nightlight@nightlight true "$TMP/new" '{"lastUpdated":"2026-01-01T00:00:00Z"}')"
  has "$(shim stats)" 'new|stats|' "another project's install loses"
  plugins "$(plugin nightlight@nightlight true "$TMP/old" "$(jq -cn --arg p "$here" '{scope:"project",projectPath:$p,lastUpdated:"2026-12-30T00:00:00Z"}')")" \
    "$(plugin nightlight@nightlight true "$TMP/new" '{"lastUpdated":"2026-01-01T00:00:00Z"}')"
  has "$(shim stats)" 'old|stats|' "this project's install counts, newest first"
  local win; win="$(printf '%s' "$here" | sed -E 's|^/([a-z])/|\U\1:\\|; s|/|\\|g')"
  [[ "$win" == [A-Z]:* ]] || return 0 # not a drive-letter path here (Linux, macOS)
  plugins "$(plugin nightlight@nightlight true "$TMP/old" "$(jq -cn --arg p "$win" '{scope:"local",projectPath:$p}')")"
  has "$(shim stats)" 'old|stats|' "a C:\\ form of the project path matches"
}
test_shim_without_a_plugin() {
  local err; setup_shim
  plugins "$(plugin nightlight@nightlight false "$TMP/none")"
  err="$(shim overnight app 2>&1)" && fail "a disabled plugin fails"
  has "$err" "claude plugin install nightlight@nightlight"
  plugins; err="$(shim overnight app 2>&1)" && fail "no plugins fails"
  has "$err" "no enabled nightlight plugin"
  rm "$TMP/plugins.json"; err="$(shim overnight app 2>&1)" && fail "a claude error fails"
  has "$err" "'claude plugin list --json' failed"
}
test_shim_keeps_env_and_stdin() {
  setup_shim; fake_install "$TMP/nl" v1; plugins "$(plugin nightlight@nightlight true "$TMP/nl")"
  echo 'read -r line; echo "$NIGHTLIGHT_STATE_DIR $line"' > "$TMP/nl/stats.sh"
  eq "$(NIGHTLIGHT_STATE_DIR=/some/state shim stats <<< typed)" "/some/state typed"
}
test_writing_the_shim() {
  setup_shim
  [[ -x "$SHIM" ]] || fail "not executable"
  bash -n "$SHIM" || fail "the shim doesn't parse"
  has "$(cat "$TMP/setup.out")" "isn't on your PATH" "warns"
  echo '# old' >> "$SHIM"
  lacks "$(PATH="$HOME/.local/bin:$PATH" bash "$NL/lib/shim.sh")" "isn't on your PATH" "no warning when it is"
  lacks "$(cat "$SHIM")" '# old' "re-running overwrites it"
  eq "$(ls -A "$HOME/.local/bin")" nightlight "no temp file left"
}
test_someone_elses_command_is_kept() {
  local err; setup_shim; echo 'echo mine' > "$SHIM"
  err="$(bash "$NL/lib/shim.sh" 2>&1)" && fail "should refuse"
  has "$err" "isn't nightlight's shim"; eq "$(cat "$SHIM")" 'echo mine'
}

# claude.ai chat and Cowork refuse a plugin with a top-level bin/.
test_no_top_level_bin() {
  [[ ! -e "$NL/bin" ]] || fail "bin/ exists; the entry point belongs in cli/"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
