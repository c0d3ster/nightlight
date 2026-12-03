#!/usr/bin/env bash
# Sourced for its jq shim: a native Windows jq (Git Bash) ends every output line
# with CRLF. Git Bash's $(...) drops the \r, but mapfile, read and pipes keep it,
# so values read that way break comparisons and globs (the guard matched no deny
# rule at all). -b keeps LF; it is added only where jq writes CRLF, since older
# jq builds elsewhere may not know the flag. The probe checks the raw bytes.
if [[ "$(printf '"x"' | command jq -r . 2>/dev/null | od -An -c)" == *'\r'* ]]; then
  jq() { command jq -b "$@"; }
fi
