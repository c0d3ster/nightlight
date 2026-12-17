#!/usr/bin/env bash
# usage: bash lib/shim.sh
# Writes ~/.local/bin/nightlight, the terminal command for a plugin install.
# /nightlight:setup runs it. Re-running it overwrites the shim, but never a file
# it didn't write.
#
# The shim holds no install path: every update puts the plugin in a new folder,
# so each call asks `claude plugin list --json` for the current one.

NL_SHIM_MARK='# nightlight shim, written by /nightlight:setup'

# nl_shim_text: the shim itself. Plain enough for macOS's bash 3.2.
nl_shim_text() {
  printf '#!/usr/bin/env bash\n%s\n' "$NL_SHIM_MARK"
  cat <<'SHIM'
# Runs cli/nightlight from the enabled plugin's current folder, the directory
# copy (nightlight@synced) first, then the newest install. A project or local
# install only counts from inside its project folder. readFromFolder is set
# when the plugin loads in place from a local marketplace folder; installPath isn't the live copy then.
for t in claude jq; do
  command -v "$t" >/dev/null || { echo "nightlight: $t isn't on PATH" >&2; exit 1; }
done
list="$(claude plugin list --json </dev/null)" || { echo "nightlight: 'claude plugin list --json' failed" >&2; exit 1; }
dirs="$(jq -r --arg cwd "$PWD" '
  def norm: gsub("\\\\"; "/") | sub("^(?<d>[A-Za-z]):"; "/" + (.d | ascii_downcase)) | sub("/+$"; "");
  ($cwd | norm) as $here
  | def here_ok: ((.projectPath // "") | norm) as $p
      | $p == "" or $here == $p or ($here | startswith($p + "/"));
  map(select(.enabled)
      # a project or local install only counts inside its own folder; a missing path keeps the entry
      | select(((.scope == "project" or .scope == "local") | not) or here_ok)) as $on
  | ("nightlight@synced", "nightlight@nightlight") as $id
  | ($on | map(select(.id == $id)) | sort_by(.lastUpdated // "") | reverse)[]
  | .readFromFolder // .installPath // empty
' <<< "$list" | tr -d '\r')"
while IFS= read -r dir; do
  [[ -n "$dir" && -f "$dir/cli/nightlight" ]] && exec bash "$dir/cli/nightlight" "$@" <&3 3<&-
done 3<&0 <<< "$dirs"
echo "nightlight: no enabled nightlight plugin with a terminal command. Install or update it:" >&2
echo "  claude plugin marketplace add c0d3ster/nightlight" >&2
echo "  claude plugin install nightlight@nightlight" >&2
echo "  claude plugin update nightlight@nightlight" >&2
exit 1
SHIM
}

# nl_write_shim: writes the shim and says what's left to do.
nl_write_shim() {
  local dir="$HOME/.local/bin" f tmp
  f="$dir/nightlight"
  if [[ -e "$f" || -L "$f" ]] && ! grep -qxF "$NL_SHIM_MARK" "$f" 2>/dev/null; then
    echo "error: $f exists and isn't nightlight's shim. Move it, then run this again." >&2
    return 1
  fi
  mkdir -p "$dir" && tmp="$(mktemp "$dir/.nightlight.XXXXXX")" || return 1
  # Moved into place, so a shim being read by a running shell is never half-written.
  nl_shim_text > "$tmp" && chmod 755 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
  echo "wrote $f"
  [[ ":$PATH:" != *":$dir:"* ]] || return 0
  echo "warn: $dir isn't on your PATH. Add this to your shell's startup file (~/.bashrc or ~/.zshrc), then open a new terminal:"
  echo '  export PATH="$HOME/.local/bin:$PATH"'
}

[[ "${BASH_SOURCE[0]}" != "$0" ]] || nl_write_shim
