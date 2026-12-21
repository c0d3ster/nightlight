#!/usr/bin/env bash
# The plugin and marketplace manifests, and the plugin directory's file rules
# (everything under plugin/ is what installs and the directory get)
# (docs/prd/plugin-packaging.md, Layout). The hook command is in guard.test.sh.
source "$(dirname "$0")/helpers.sh"
cd "$NL" || exit 1
P=.claude-plugin/plugin.json M="$REPO/.claude-plugin/marketplace.json"
IMAGES='\.(png|jpe?g|gif|svg|webp|ico)$'

test_manifests_parse() {
  jq -e . "$P" >/dev/null || fail "plugin.json invalid"
  jq -e . "$M" >/dev/null || fail "marketplace.json invalid"
  eq "$(jq -r .name "$P")" nightlight "plugin name"
  eq "$(jq -c '[.name, (.owner.name | length > 0), .plugins]' "$M")" '["nightlight",true,[{"name":"nightlight","source":"./plugin"}]]' "marketplace"
}
test_manifest_paths_exist() {
  local p
  while IFS= read -r p; do
    [[ "$p" == ./* && "$p" != *..* ]] || fail "$p must start with ./ and have no .."
    [[ -e "$p" ]] || fail "$p does not exist"
  done < <(jq -r '.icon, ([.skills] | flatten[]), ([.agents] | flatten[])' "$P")
}
test_every_skill_and_agent_is_covered() {
  local d f skills agents
  skills="$(jq -r '[.skills] | flatten[] | rtrimstr("/")' "$P")"; agents="$(jq -r '.agents[]' "$P")"
  for d in .claude/skills/*/; do
    d="${d%/}"
    grep -qxF -e "./$d" -e "./${d%/*}" <<< "$skills" || fail "$d not covered by plugin.json"
    # The bare /<skill> name only works while the skill sets name:.
    eq "$(sed -n '/^---$/,/^---$/s/^name: //p' "$d/SKILL.md")" "${d##*/}" "$d name: field"
  done
  for f in .claude/agents/*.md; do grep -qxF "./$f" <<< "$agents" || fail "$f not in plugin.json"; done
}
test_directory_file_rules() {
  local files; files="$(git ls-files)"
  [[ -n "$files" ]] || fail "git ls-files printed nothing"
  eq "$(git ls-files -s | awk '$1 == "120000"')" "" "no symlinks"
  eq "$(grep -E '(^|/)(\.\.|\.DS_Store|Thumbs\.db)(/|$)' <<< "$files")" "" "no .. or OS junk files"
  (( $(wc -l <<< "$files") <= 512 )) || fail "more than 512 files"
  eq "$(grep -viE "$IMAGES" <<< "$files" | tr '\n' '\0' | xargs -0 grep -IL '')" "" "no binaries but images"
  eq "$(grep -viE "$IMAGES" <<< "$files" | tr '\n' '\0' | xargs -0 wc -c | awk '$2 != "total" && $1 >= 262144')" "" "non-image files under 256 KiB"
  [[ -s LICENSE ]] || fail "no LICENSE"
  (( $(wc -w < README.md) >= 40 )) || fail "README under 40 words"
}
# Installs copy the mode git records; a Windows checkout can't show it is wrong.
test_guard_is_executable() {
  eq "$(git ls-files -s lib/guard.sh | cut -d' ' -f1)" 100755 "lib/guard.sh mode"
}
# Sessions started in a checkout of this repo read the root copy; the runner reads the plugin's.
test_settings_copies_match() {
  cmp -s .claude/settings.json "$REPO/.claude/settings.json" || fail "plugin/.claude/settings.json and .claude/settings.json differ"
}
# A package.json with a lockfile at the plugin root is held for review.
test_no_lockfile() {
  eq "$(git ls-files pnpm-lock.yaml package-lock.json yarn.lock bun.lock bun.lockb)" "" "no lockfile"
}

for f in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do t "${f#test_}" "$f"; done
done_testing
