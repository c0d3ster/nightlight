# Reads what a short Linear session (lib/linear-mcp.sh) got back from the MCP
# server, from the session's stream-json (slurped). Only the server's own tool
# results are used, never the model's words, so a session can fail to fetch a
# task but can't reword, drop or invent one unnoticed. Every check that fails
# ends in error(), which fails the repo.

# The server answers in an indented text format: "key: value", "key: |" with the
# text one space deeper, and lists as "-" lines with their fields one deeper.
# Newlines always go into a "|" block, so issue text can't pass for a field.
def parse_text:
  def value: if . == "null" then null elif . == "[]" then [] elif . == "{}" then {} else . end;
  def flush: if .blk == null then . else .blk.p as $p | (.lines | join("\n")) as $t | .out |= setpath($p; $t) | .blk = null | .lines = [] end;
  def line($l):
    ($l | capture("^(?<s> *)").s | length) as $n | $l[$n:] as $t
    | .st |= map(select(.n < $n)) | (if .st == [] then [] else .st[-1].p end) as $p
    | if $t == "-" or ($t | startswith("- ")) then
        (.out | getpath($p)) as $cur
        | if $p == [] or (($cur | type) as $k | $k != "null" and $k != "array") or $t == "- |" then error("unreadable Linear result") else . end
        | ($p + [$cur | length]) as $ip
        | if $t == "-" then .out |= setpath($ip; {}) | .st += [{n: $n, p: $ip}] else .out |= setpath($ip; $t[2:] | value) end
      elif $t | test("^[A-Za-z_][A-Za-z0-9_]*:( |$)") then
        ($t | index(":")) as $i | $t[:$i] as $k | $t[$i + 2:] as $v | ($p + [$k]) as $kp
        | if $v == "" then .out |= setpath($kp; null) | .st += [{n: $n, p: $kp}]
          elif $v == "|" then .blk = {n: ($n + 1), p: $kp}
          else .out |= setpath($kp; $v | value) end
      else error("unreadable Linear result") end;
  (try fromjson catch null) as $json
  | if ($json | type) == "object" then $json else
      reduce (split("\n")[] | rtrimstr("\r")) as $l ({out: {}, st: [], blk: null, lines: []};
        if $l | test("^ *$") then (if .blk then .lines += [$l[.blk.n:] // ""] else . end)
        elif .blk and (.blk.n as $n | $l | startswith(" " * $n)) then .lines += [$l[.blk.n:]]
        else flush | line($l) end)
      | flush | .out
    end;

# Arguments sometimes arrive as JSON text instead of an object.
def plain: if type == "string" then (. as $s | try fromjson catch $s) else . end;

# Every finished MCP call: {name, input, ok, text}.
def calls:
  (map(select(.type == "user") | .message.content | arrays[] | select(.type == "tool_result")
    | {key: .tool_use_id, value: {ok: (.is_error != true),
        text: (.content | if type == "array" then map(.text? // "") | join("\n") else tostring end)}}) | from_entries) as $res
  | [.[] | select(.type == "assistant") | .message.content | arrays[] | select(.type == "tool_use")
      | select(.name | startswith("mcp__linear__")) | . as $u | ($res[$u.id] // empty)
      | {name: ($u.name | ltrimstr("mcp__linear__")), input: ($u.input | map_values(plain)), ok, text}];

# The parsed results of the good calls to $tool whose input passes f.
def results($tool; f): map(select(.ok and .name == $tool and (.input | f)) | .text | (try parse_text catch null) | select(. != null));

# All of a paged list under key $k, or an error unless every item is there: the
# pages must join up from 0 to one that says nothing follows it (the server
# gives no total). A page that was cut off doesn't match its own count and is
# ignored, so its items count as missing unless another call got them.
def paged($tool; f; $k; $what):
  [results($tool; f)[] | {off: (.page.offset | tonumber?), count: (.page.count | tonumber?), more: (.page.hasMore | tostring),
      items: (.[$k] | if . == null then [] else . end)}
    | select((.items | type) == "array" and (.items | length) == .count)] as $pages
  | (reduce ($pages | sort_by(.off))[] as $p (0; if $p.off <= . then ([., $p.off + $p.count] | max) else . end)) as $reach
  | ([$pages[] | select(.more == "false") | .off + .count] | unique) as $ends
  | ([$pages[].items[]] | unique_by(.id)) as $all
  | if $pages == [] then error("couldn't read \($what)")
    elif ($ends | length) > 1 then error("\($what) changed while they were being read, run it again")
    elif $ends == [] or $ends[0] > $reach then error("read only the first \($reach) \($what)")
    elif ($all | length) != $ends[0] then error("\($what) changed while they were being read, run it again")
    else $all end;

def signed_in: any(results("GetCurrentUser"; true)[]; (.user.id? // .id?) != null);

def is_team($t): (.id == $t) or ((.key // "" | ascii_downcase) == ($t | ascii_downcase));

def team($t):
  [results("RetrieveEntities"; true)[] | .entities[]? | select(.type == "Team" and is_team($t) and (.issueStates | type) == "array")][0]
  // error("couldn't read team \($t)");

# A field that was selected but is missing means the result was cut off there.
def list_of($k): if has($k) then .[$k] else error("\(.identifier // "an issue") came back without its \($k)") end | if . == null then [] elif type == "array" then . elif type == "object" and (.items | type) == "array" then .items else error("unreadable \($k)") end;

# The snapshot lib/task-source-linear.sh reads. $want is the ListIssues call the
# session was told to make, without the team id.
def issues_snapshot($t; $want):
  calls | if signed_in | not then error("not signed in") else . end
  | team($t) as $team
  | paged("ListIssues"; .view.type == "Team" and .view.teamId == $team.id and .view.facet == $want.view.facet
      and .view.includeSubTeams == false and .filter == $want.filter and .select == $want.select
      and ((.archiveMode // "active") == "active"); "issues"; "tasks") as $issues
  | {complete: true, states: ($team.issueStates | map({id, name})),
     issues: ($issues | map({id, identifier, title, description, createdAt,
       priority: ({"No priority": 0, Urgent: 1, High: 2, Medium: 3, Low: 4}[.priority // "No priority"]),
       state: {name: .status, type: .statusType},
       labels: (list_of("labels") | map((.name | strings | split(" › ")[-1]) // error("a label came back without its name"))),
       comments: (list_of("comments") | map({author: .author.name, body: (.body // "")}))}))};

# [{stack, id, title, content}] for team $t's stack-notes documents, or just $only's.
def notes($t; $only; $select):
  calls | if signed_in | not then error("not signed in") else . end | . as $c
  | [paged("ListDocuments"; .parent == null and .personal == null and .workspace == null and .filters == null and .select == $select; "documents"; "documents")[]
      | select(.title // "" | test("^([[]done[]] )?stack-notes: "))
      | select(.parent == null or (.parent | is_team($t)) or any(.parent.teams[]?; is_team($t)))
      | {id, title, stack: (.title | sub("^[[]done[]] "; "") | sub("^stack-notes: "; ""))}
      | select($only == "" or .stack == $only)]
  | ([$c | results("RetrieveEntities"; .selectByType.Document.body == true)[] | .entities[]? | select(has("body")) | {key: .id, value: .body}] | from_entries) as $bodies
  | map(.id as $id | if $bodies | has($id) then . + {content: ($bodies[$id] // "")} else error("couldn't read document \(.title)") end);

# How many issues match exactly filter $f on team $t.
def count($t; $f):
  team($t).id as $id
  | paged("ListIssues"; .view.type == "Team" and .view.teamId == $id and .view.facet == "all" and .view.includeSubTeams == false and .filter == $f; "issues"; "counted issues")
  | length;
