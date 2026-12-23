#!/usr/bin/env bash
# Finds PRD work nobody has planned yet, sourced by overnight.sh and plan.sh so
# a repo whose only new work is a PRD isn't skipped. /nightlight:plan-tasks reads
# the PRDs itself; the format is write-prd's (its SKILL.md, Format).

# Prints "<file>\t<unit>" for every unit not done in <repo>'s ready PRDs
# (docs/prd/*.md whose Status isn't draft or done). Units are the entries under
# "## Proposed issues", else the milestones; "?" stands for a ready PRD whose
# units this can't read, so an older, looser PRD still counts.
nl_prd_units() {
  local f
  for f in "$1"/docs/prd/*.md; do
    [[ -f "$f" ]] || continue
    awk -v file="$(basename "$f")" '
      # First word of a heading or entry; "?" when it holds no number.
      function id(s) { sub(/[[:space:]].*/, "", s); gsub(/[:.,*]+$/, "", s); return s ~ /[0-9]/ ? s : "?" }
      { sub(/\r$/, "") }
      /^```/ { fence = !fence }
      fence { next }
      /^## / { section = $0; cur = "" }
      section == "" && /^Status:/ && status == "" { status = tolower($2); gsub(/[^a-z]/, "", status) }
      section ~ /^## Milestones/ && /^### / { s = $0; sub(/^### +/, "", s); cur = "m" (++m); ms[m] = id(s) }
      section ~ /^## Proposed issues/ && /^[-*] \*\*/ { s = $0; sub(/^[-*] \*\*/, "", s); cur = "p" (++p); ps[p] = id(s) }
      cur != "" && tolower($0) ~ /(^|[[:space:]])status: done/ { done[cur] = 1 }
      END {
        if (status == "draft" || status == "done") exit
        for (i = 1; i <= m; i++) if (done["m" i]) shipped[ms[i]] = 1
        if (p) for (i = 1; i <= p; i++) { parent = ps[i]; sub(/\..*/, "", parent); if (!done["p" i] && !(parent in shipped)) out[++n] = ps[i] }
        else for (i = 1; i <= m; i++) if (!done["m" i]) out[++n] = ms[i]
        if (!p && !m) out[++n] = "?"
        for (i = 1; i <= n; i++) if (!seen[out[i]]++) print file "\t" out[i]
      }' "$f"
  done
}

# The units above that may still need planning. In local mode it drops those
# TASKS.md or the archive already references; a tracker isn't asked, since that
# is one lookup per unit, so there the caller checks. Needs load_task_source.
nl_prd_pending() {
  local repo="$1" file unit re f
  local -a tracked=()
  if [[ "$TASK_SOURCE" == local ]]; then
    for f in "$repo/TASKS.md" "$repo"/docs/tasks-archive/*.md; do [[ ! -f "$f" ]] || tracked+=("$f"); done
  fi
  while IFS=$'\t' read -r file unit; do
    [[ -n "$file" ]] || continue
    re="docs/prd/$file"
    [[ "$unit" == "?" ]] || re="$re $unit"
    re="$(sed 's/[][\\.*^$+?(){}|]/\\&/g' <<< "$re")"
    # M1 must not match M10 or M1.2.
    [[ "$unit" == "?" ]] || re="$re(\\.?\$|\\.?[^A-Za-z0-9._-])"
    [[ ${#tracked[@]} -eq 0 ]] || ! grep -Eq -- "$re" "${tracked[@]}" || continue
    printf '%s\t%s\n' "$file" "$unit"
  done < <(nl_prd_units "$repo")
}

# Dry-run note for <repo> <name>, on stderr like the other notes.
nl_prd_note() {
  local pending n files
  pending="$(nl_prd_pending "$1")"
  [[ -n "$pending" ]] || return 0
  n="$(grep -c . <<< "$pending")"
  files="$(cut -f1 <<< "$pending" | sort -u | paste -sd ' ' -)"
  if [[ "$TASK_SOURCE" == local ]]; then echo "unplanned: $2 has $n PRD unit(s) needing planning ($files)" >&2
  else echo "prds: $2 has $n PRD unit(s) to check against the tracker ($files)" >&2; fi
}
