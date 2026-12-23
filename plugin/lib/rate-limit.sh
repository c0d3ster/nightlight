#!/usr/bin/env bash
# The five-hour usage window, shared by every claude -p call nightlight makes:
# task and housekeeping sessions (overnight.sh) and the short Linear ones
# (lib/linear-mcp.sh).

# Scans a dispatch attempt's raw NDJSON for the most recent rate_limit_event
# and decides whether it reflects a hard block on the rolling five-hour usage
# window -- every session emits this event, blocked or not, so presence alone
# means nothing. rate_limit_info.status is one of "allowed", "allowed_warning"
# (approaching the limit, still succeeding), or "rejected" (the actual 429);
# only "rejected" counts. Scoped to rateLimitType == "five_hour" on purpose --
# a seven_day/weekly block isn't something an unattended run should sleep
# through, so that's left to the caller's normal failure handling instead.
# Sets RATE_LIMIT_RESETS_AT (plain, non-local -- this function's return value)
# to the reported resetsAt (unix seconds) when blocked, or "" otherwise.
check_rate_limit_block() {
  local raw_log="$1"
  RATE_LIMIT_RESETS_AT=""

  local info
  info="$(jq -c 'select(.type == "rate_limit_event") | .rate_limit_info' 2>/dev/null < "$raw_log" | tail -n1)"
  [[ -z "$info" || "$info" == "null" ]] && return 0

  local status rate_type resets_at
  status="$(jq -r '.status // ""' <<< "$info")"
  rate_type="$(jq -r '.rateLimitType // ""' <<< "$info")"
  resets_at="$(jq -r '.resetsAt // empty' <<< "$info")"

  [[ "$status" == "rejected" && "$rate_type" == "five_hour" && -n "$resets_at" ]] && RATE_LIMIT_RESETS_AT="$resets_at"
  return 0
}

# Sleeps until a minute after RATE_LIMIT_RESETS_AT. $1 is the pause-retry count.
rate_limit_sleep() {
  local resume_at wait_s human_time
  resume_at=$((RATE_LIMIT_RESETS_AT + 60))
  wait_s=$((resume_at - $(date +%s)))
  human_time="$(date -d "@$resume_at" 2>/dev/null || date -r "$resume_at" 2>/dev/null || echo "unix:$resume_at")"
  echo "pausing: five-hour usage window exhausted (pause-retry $1/3), resuming ~$human_time"
  [[ "$wait_s" -le 0 ]] || sleep "$wait_s"
}
