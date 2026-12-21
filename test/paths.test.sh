#!/usr/bin/env bash
# lib/paths.sh: repo resolution from the caller's directory, on any platform.
source "$(dirname "$0")/helpers.sh"
source "$NL/lib/paths.sh"

# The platform's spelling of an existing dir: C:/... on Git Bash (what nl_abspath
# returns there for Claude Code's trust store), the physical path elsewhere.
native() { (cd "$1" && { pwd -W 2>/dev/null || pwd -P; }); }

setup() { mkdir -p "$TMP/repos/app" "$TMP/work/here/sub" "$TMP/repos/here"; PROJECT_REPOS_DIR="$TMP/repos" NL_CALLER_PWD="$TMP/work/here"; }

test_abspath_works_without_pwd_W() {
  eq "$(nl_abspath "$TMP")" "$(native "$TMP")"
  nl_abspath "$TMP/missing" && fail "missing dir fails"
  return 0
}
test_relative_paths_use_the_callers_dir() {
  setup
  eq "$(nl_resolve_repo .)" "$(native "$TMP/work/here")" "dot is the caller's repo, not nightlight"
  eq "$(nl_resolve_repo ./sub)" "$(native "$TMP/work/here/sub")"
  eq "$(nl_resolve_repo ../here)" "$(native "$TMP/work/here")"
}
test_names_and_absolute_paths() {
  setup
  eq "$(nl_resolve_repo app)" "$(native "$TMP/repos/app")" "bare name under PROJECT_REPOS_DIR"
  eq "$(nl_resolve_repo here)" "$(native "$TMP/repos/here")" "PROJECT_REPOS_DIR wins for a bare name"
  eq "$(nl_resolve_repo "$TMP/repos/app")" "$(native "$TMP/repos/app")"
  [[ ! -e "$NL/.git" ]] || eq "$(nl_resolve_repo "$(basename "$NL")")" "$(native "$NL")" "a clone's own name"
  PROJECT_REPOS_DIR="$TMP/none"; eq "$(nl_resolve_repo sub)" "$(native "$TMP/work/here/sub")" "bare name falls back to the caller's dir"
}
test_missing_repo_fails() {
  setup
  local err; err="$(nl_resolve_repo nope 2>&1)" && fail "should fail"
  has "$err" "can't find repo 'nope'"
}
test_unset_repos_dir_isnt_the_filesystem_root() {
  mkdir -p "$TMP/work/here/sub"
  eq "$(PROJECT_REPOS_DIR="" NL_CALLER_PWD="$TMP/work/here" nl_resolve_repo sub)" "$(native "$TMP/work/here/sub")"
  [[ -d /tmp ]] && [[ "$(PROJECT_REPOS_DIR="" NL_CALLER_PWD="$TMP/work/here" nl_resolve_repo tmp 2>/dev/null)" != "$(nl_abspath /tmp)" ]] || fail "tmp resolved to /tmp"
}
test_a_clone_tries_the_folder_beside_it() {
  mkdir -p "$TMP/c/nightlight/plugin/lib" "$TMP/c/some-repo" "$TMP/c/nightlight/.git"
  cp "$NL/lib/paths.sh" "$TMP/c/nightlight/plugin/lib/"
  local r; r() { PROJECT_REPOS_DIR="" NL_CALLER_PWD="$1" bash -c "source '$TMP/c/nightlight/plugin/lib/paths.sh'; nl_resolve_repo \"\${2:-some-repo}\"" _ "$1" "${2:-}"; }
  eq "$(r "$TMP/c/nightlight")" "$(native "$TMP/c/some-repo")" "from the clone's folder"
  eq "$(r "$TMP/c/nightlight/plugin")" "$(native "$TMP/c/some-repo")" "from the plugin folder"
  eq "$(r "$TMP" nightlight)" "$(native "$TMP/c/nightlight")" "the clone's own name is the clone, not plugin/"
  r "$TMP" 2>/dev/null && fail "from elsewhere a bare name isn't looked up beside the clone"
  return 0
}
test_repos_root_from_a_repo_subfolder() {
  git init -q "$TMP/app" && mkdir -p "$TMP/app/src/deep" "$TMP/home"
  eq "$(HOME="$TMP/home" NL_CALLER_PWD="$TMP/app/src/deep" PROJECT_REPOS_DIR="" nl_repos_root)" "$(native "$TMP/app")"
  eq "$(HOME="$TMP/home" NL_CALLER_PWD="$NL/lib" PROJECT_REPOS_DIR="$TMP/app" nl_repos_root)" "$(native "$TMP/app")" "nightlight's own subfolder still falls back"
}
test_find_repos_skips_linked_worktrees() {
  git init -q -b main "$TMP/w/main" && git -C "$TMP/w/main" commit -q --allow-empty -m i
  git -C "$TMP/w/main" worktree add -q "$TMP/w/feature" -b feat
  eq "$(nl_find_repos "$TMP/w")" "$(native "$TMP/w/main")" "the worktree isn't a second repo"
  eq "$(nl_find_repos "$TMP/w/feature")" "$(native "$TMP/w/feature")" "unless it's the root"
}
test_repo_key_disambiguates_only_on_a_collision() {
  mkdir -p "$TMP/work/api" "$TMP/personal/api" "$TMP/s"
  local a b
  a="$(nl_repo_key "$TMP/s" "$TMP/work/api")"; eq "$a" api "first keeps the folder name"
  eq "$(nl_repo_key "$TMP/s" "$TMP/work/api")" api "same repo again"
  b="$(nl_repo_key "$TMP/s" "$TMP/personal/api")"; [[ "$b" == api-* ]] || fail "second same-named repo is told apart: $b"
  eq "$(nl_repo_key "$TMP/s" "$TMP/personal/api")" "$b" "stable"
  rmdir "$TMP/work/api"
  eq "$(nl_repo_key "$TMP/s" "$TMP/personal/api")" api "a moved or removed owner frees the name"
}

# A plugin install folder is named for its version: that name isn't a repo.
test_an_install_folders_name_isnt_a_repo() {
  mkdir -p "$TMP/cache/1.0.0" "$TMP/work/1.0.0" && cp -r "$NL/lib" "$TMP/cache/1.0.0/"
  eq "$(NL_CALLER_PWD="$TMP/work" PROJECT_REPOS_DIR="" bash -c "source '$TMP/cache/1.0.0/lib/paths.sh'; nl_resolve_repo 1.0.0")" "$(native "$TMP/work/1.0.0")"
}
# repos: <path>... as git checkouts under $TMP/r (a .git dir is enough).
repos() { local p; for p; do mkdir -p "$TMP/r/$p/.git"; done; }
test_find_repos_walks_down_and_stops_at_a_repo() {
  repos a b/c b/d/e deep/1/2/3/4/f a/vendor/inner
  mkdir -p "$TMP/r/.hidden/x/.git" "$TMP/r/n/node_modules/y/.git" "$TMP/r/plain"
  ln -s "$TMP/r/a" "$TMP/r/link"
  eq "$(nl_find_repos "$TMP/r")" "$(printf '%s\n' "$(native "$TMP/r")"/{a,b/c,b/d/e})" "depth 4, no repo inside a repo, no hidden, node_modules or links"
  eq "$(NIGHTLIGHT_SCAN_DEPTH=6 nl_find_repos "$TMP/r" | grep -c deep)" 1 "NIGHTLIGHT_SCAN_DEPTH"
  eq "$(nl_find_repos "$TMP/r/b/c")" "$(native "$TMP/r/b/c")" "a repo as the root is just that repo"
  eq "$(nl_find_repos "$TMP/r/plain")" "" "no repos"
}
test_repos_root() {
  mkdir -p "$TMP/docs" "$TMP/home" "$TMP/repos"
  eq "$(NL_CALLER_PWD="$TMP/docs" PROJECT_REPOS_DIR="$TMP/repos" nl_repos_root)" "$(native "$TMP/docs")" "the caller's folder wins"
  eq "$(NL_CALLER_PWD="$NL/lib" PROJECT_REPOS_DIR="$TMP/repos" nl_repos_root)" "$(native "$TMP/repos")" "from nightlight's folder: PROJECT_REPOS_DIR"
  eq "$(HOME="$TMP/home" NL_CALLER_PWD="$TMP/home" PROJECT_REPOS_DIR="$TMP/repos" nl_repos_root)" "$(native "$TMP/repos")" "from home: PROJECT_REPOS_DIR"
  local err; err="$(HOME="$TMP/home" NL_CALLER_PWD="$TMP/home" PROJECT_REPOS_DIR="" nl_repos_root 2>&1)" && fail "home with nothing set fails"
  has "$err" "no repo given"
}
test_rules_file() {
  eq "$(nl_rules_file)" "$(native "$NL")/rules/overnight.md"
  mkdir -p "$TMP/nl/lib" && cp "$NL/lib/paths.sh" "$TMP/nl/lib/"
  local err; err="$(source "$TMP/nl/lib/paths.sh"; nl_rules_file 2>&1)" && fail "a missing rules file fails"
  has "$err" "workflow rules are missing"
}
test_scripts_use_the_helpers() {
  local f
  for f in plan.sh discover.sh migrate.sh tidy.sh overnight.sh; do
    has "$(sed -n '1,/^cd "\$(dirname "\$0")"/p' "$NL/$f")" 'NL_CALLER_PWD=' "$f keeps the caller's dir"
    has "$(cat "$NL/$f")" 'source lib/paths.sh' "$f loads the helpers"
  done
  eq "$(grep -ln 'pwd -W' "$NL"/*.sh "$NL"/lib/*.sh | grep -v paths.sh)" "" "pwd -W only in lib/paths.sh"
  eq "$(grep -ln '"\$PROJECT_REPOS_DIR"/\*/' "$NL"/*.sh)" "" "no script lists repos itself (nl_find_repos)"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
