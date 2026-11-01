#!/usr/bin/env bash
# Build the simple-factory tickets with fresh agents on Berry, until the new factory replaces this script.
# Two ticket sets, one per repository, run side by side:
#   simple-factory         in this repository (.scratch/simple-factory)
#   simple-factory-viewer  in the run viewer (.scratch/simple-factory-viewer)
# Each ready ticket (ready-for-agent, all blockers done) runs these stages in its own worktree:
#   1. build:   the implementer, in poteto mode, implements the ticket.
#   2. review:  fresh reviewers use the code-review skill; a fresh implementer fixes; repeat until clean.
#   3. quality: the same loop with the thermo-nuclear-code-quality-review skill.
#   4. land, one ticket of a set at a time: merge main into the branch (the merger resolves conflicts),
#      verify on a real instance with the repository's verify skill (the implementer fixes what fails),
#      then fast-forward main.
# Run on Berry from this repository's main checkout, inside tmux so it survives an SSH drop:
#   tmux new -d -s factory-orch 'scripts/orchestrate.sh run 2>&1 | tee -a /srv/appdata/berry/work/orchestrate.log'
#   scripts/orchestrate.sh status | retry SET ID...
# Roles are cli:model[:effort]. REVIEWERS is a space-separated list; a round is clean when every reviewer is clean.
set -euo pipefail

HERE="${ORCH_MAIN:-$(cd "$(dirname "$0")/.." && pwd)}"   # ORCH_MAIN is set when the running copy re-executes
unset ORCH_MAIN
VIEWER_MAIN="${VIEWER_MAIN:-/srv/appdata/berry/projects/apps/factory-run-viewer}"
# Each set: repository main checkout, ticket set folder, verify skill folder (both relative to the repository).
SETS=(
  "$HERE .scratch/simple-factory .claude/skills/verify-software-factory"
  "$VIEWER_MAIN .scratch/simple-factory-viewer .claude/skills/verify-factory-run-viewer"
)
WORK_ROOT="${WORK_ROOT:-/srv/appdata/berry/work}"   # outside Syncthing, so worktrees never sync to the Mac
IMPLEMENTER="${IMPLEMENTER:-claude:claude-sonnet-5-5}"
REVIEWERS="${REVIEWERS:-codex:gpt-6.1-sol:high}"
MERGER="${MERGER:-claude:claude-opus-5-5}"
MAX_PARALLEL="${MAX_PARALLEL:-2}"   # per ticket set
MIN_FREE_MB="${MIN_FREE_MB:-2048}"
MAX_ROUNDS="${MAX_ROUNDS:-5}"   # review rounds per loop before the ticket fails, so a loop never runs forever
# Non-interactive shells on Berry lack the agent CLIs and Node. Appended, so earlier entries win.
export PATH="$PATH:/home/berry/.local/bin:/home/berry/.nvm/versions/node/v26.5.0/bin"
# Berry has no git identity configured; agents and landings commit as the identity Berry's history already uses.
export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-berry}" GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-berry@gl502.local}"
export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-$GIT_AUTHOR_NAME}" GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-$GIT_AUTHOR_EMAIL}"

log() { echo "$(TZ=Australia/Brisbane date '+%H:%M AEST') [$FEATURE] $*"; }
die() { echo "orchestrate: $*" >&2; exit 1; }

# use_set "MAIN SET VERIFY_SKILL": point every function below at one ticket set.
use_set() {
  local set
  read -r MAIN set VERIFY_SKILL <<<"$1"
  ISSUES="$MAIN/$set/issues"
  SPEC="$set/spec.md"
  FEATURE="${set##*/}"
  WORK="$WORK_ROOT/${MAIN##*/}/$FEATURE"
  STATE="$WORK/state"
  VERIFY="$VERIFY_SKILL/verify.sh"   # relative, so it resolves inside each worktree
}
# find_set FEATURE: select the set with that ticket set folder name.
find_set() { local s; for s in "${SETS[@]}"; do use_set "$s"; [ "$FEATURE" != "$1" ] || return 0; done; die "no ticket set $1"; }

ids() { local f; for f in "$ISSUES"/*.md; do f=${f##*/}; echo "${f%%-*}"; done; }
file_of() { local f; for f in "$ISSUES/$1"-*.md; do echo "$f"; return; done; }
rel_file() { local f; f="$(file_of "$1")"; echo "${f#"$MAIN"/}"; }
status_of() { grep -m1 -E '^\**[Ss]tatus:' "$(file_of "$1")" | sed 's/.*[Ss]tatus:\**[[:space:]]*//; s/[[:space:]]*$//'; }
deps_of() { grep -m1 -E '^\**[Bb]locked by' "$(file_of "$1")" | sed 's/.*[Bb]locked by:\**//' | grep -oE '[0-9]+[a-z]?' || true; }
is_done() { case "$(status_of "$1")" in resolved|done) return 0 ;; *) return 1 ;; esac; }
is_for_agent() { [ "$(status_of "$1")" = ready-for-agent ]; }
is_failed() { [ -f "$STATE/failed/$1" ]; }
is_running() { [ -f "$STATE/running/$1" ]; }
deps_done() { local d; for d in $(deps_of "$1"); do is_done "$d" || return 1; done; }
free_mb() { awk '/MemAvailable/ { print int($2 / 1024) }' /proc/meminfo; }

fail() { mkdir -p "$STATE/failed"; echo "$2" >"$STATE/failed/$1"; log "$1 failed: $2"; }

# A stage is passed for a ticket when its marker holds the branch's current commit.
# A rerun after an interruption skips passed stages; any new commit makes later stages run again.
head_of() { git -C "$MAIN" rev-parse "ticket/$1"; }
passed() { [ "$(cat "$STATE/passed/$1-$2" 2>/dev/null)" = "$(head_of "$1")" ]; }
mark() { mkdir -p "$STATE/passed"; head_of "$1" >"$STATE/passed/$1-$2"; }

# agent ROLE DIR LOG <<<PROMPT: one fresh agent with no sandbox or approval prompts.
# Its final message is saved as LOG.md and its full output as LOG.log. Only this function knows CLI flags.
agent() {
  local cli model effort
  IFS=: read -r cli model effort <<<"$1"
  case "$cli" in
    claude) (cd "$2" && claude -p --model "$model" ${effort:+--effort "$effort"} --dangerously-skip-permissions \
      >"$3.md" 2>"$3.log") ;;
    codex) codex exec --dangerously-bypass-approvals-and-sandbox -m "$model" \
      ${effort:+-c "model_reasoning_effort=\"$effort\""} -C "$2" -o "$3.md" - >"$3.log" 2>&1 ;;
    *) echo "unknown agent CLI in role $1" >"$3.log"; return 1 ;;
  esac
}

# settled ID STEP: after a writing step, the worktree is committed and passes the check.
settled() {
  local wt="$WORK/$1"
  [ -z "$(git -C "$wt" status --porcelain)" ] || { fail "$1" "$2: uncommitted or untracked files in $wt"; return 1; }
  (cd "$wt" && "$VERIFY" check) >"$STATE/logs/$1-$2-check.log" 2>&1 \
    || { fail "$1" "$2: check failed, see $STATE/logs/$1-$2-check.log"; return 1; }
}

# fix ID STEP TASK: a fresh poteto-mode implementer does TASK in the worktree and commits.
fix() {
  local id=$1 wt="$WORK/$1" logp="$STATE/logs/$1-$2"
  agent "$IMPLEMENTER" "$wt" "$logp" <<EOF || { fail "$id" "$2: implementer exited non-zero, see $logp.log"; return 1; }
Use poteto mode. $3
The ticket is $(rel_file "$id") and the spec is $SPEC. Work in this worktree, on branch ticket/$id.
Run tests on this host with $VERIFY test, and make $VERIFY check pass.
Commit your work on ticket/$id. Do not merge, push, touch main or other worktrees, or edit the ticket's Status line.
EOF
  settled "$id" "$2"
}

build() {
  local id=$1 wt="$WORK/$1" br="ticket/$1"
  if [ ! -d "$wt" ]; then
    if git -C "$MAIN" show-ref -q "refs/heads/$br"; then git -C "$MAIN" worktree add -q "$wt" "$br"
    else git -C "$MAIN" worktree add -q -b "$br" "$wt" main; fi
  fi
  if [ "$(git -C "$MAIN" rev-list --count "main..$br")" -gt 0 ]; then
    log "$id already has commits on $br; build skipped"; return 0
  fi
  log "$id building in $wt"
  fix "$id" build "Implement the ticket in full." || return 1
  [ "$(git -C "$MAIN" rev-list --count "main..$br")" -gt 0 ] || { fail "$id" "build: no commits on $br"; return 1; }
  log "$id built"
}

# review_loop ID NAME SKILL: fresh reviewers, then a fresh fixer, until every reviewer reports no findings.
review_loop() {
  local id=$1 name=$2 skill=$3 wt="$WORK/$1" round logp head role n rc reviews verdict findings
  if passed "$id" "$name"; then log "$id $name already clean"; return 0; fi
  for round in $(seq 1 "$MAX_ROUNDS"); do
    head="$(head_of "$id")" n=0 rc=0 reviews="" findings=0
    log "$id $name round $round"
    for role in $REVIEWERS; do
      n=$((n + 1)) logp="$STATE/logs/$id-$name-r$round-$n"
      reviews+=" $logp.md"
      agent "$role" "$wt" "$logp" <<EOF &
Use the $skill skill. Review branch ticket/$id against the fixed point main (git diff main...HEAD).
The originating spec is ticket $(rel_file "$id"), within the wider spec $SPEC.
Report every finding with its file, line and the fix you expect. Only review: do not edit files, commit or run fixes.
End your final message with exactly one line: VERDICT: CLEAN if there are no findings, or VERDICT: FINDINGS.
EOF
    done
    while [ "$n" -gt 0 ]; do wait -n || rc=1; n=$((n - 1)); done
    [ "$rc" -eq 0 ] || { fail "$id" "$name: a reviewer exited non-zero, see$reviews (and .log)"; return 1; }
    [ "$(head_of "$id")" = "$head" ] && [ -z "$(git -C "$wt" status --porcelain)" ] \
      || { fail "$id" "$name: a reviewer changed the worktree, see$reviews"; return 1; }
    for logp in $reviews; do
      verdict="$(grep -oE 'VERDICT: (CLEAN|FINDINGS)' "$logp" | tail -1 || true)"
      case "$verdict" in
        "VERDICT: CLEAN") ;;
        "VERDICT: FINDINGS") findings=1 ;;
        *) fail "$id" "$name: no verdict in $logp"; return 1 ;;
      esac
    done
    if [ "$findings" -eq 0 ]; then mark "$id" "$name"; log "$id $name clean"; return 0; fi
    fix "$id" "$name-fix-r$round" "Fix every finding in the reviews at$reviews." || return 1
  done
  fail "$id" "$name: findings remain after $MAX_ROUNDS rounds, see $STATE/logs/$id-$name-r$MAX_ROUNDS-*.md"
  return 1
}

# Bring main into the branch, so verification proves what main will hold. The merger resolves conflicts.
sync_main() {
  local id=$1 wt="$WORK/$1" logp="$STATE/logs/$1-merge"
  git -C "$MAIN" merge-base --is-ancestor main "ticket/$id" && return 0
  log "$id merging main into ticket/$id"
  if ! git -C "$wt" merge -q --no-edit main >"$logp-git.log" 2>&1; then
    log "$id merge conflicts; the merger resolves them"
    agent "$MERGER" "$wt" "$logp" <<EOF || { fail "$id" "merge: merger exited non-zero, see $logp.log"; return 1; }
The merge of main into branch ticket/$id in this worktree has conflicts. Resolve them so the code keeps the behaviour
of both sides: this ticket ($(rel_file "$id")) and the tickets already on main. The spec is $SPEC.
Run $VERIFY check on this host and make it pass. Then commit the merge.
Do not push, touch main or other worktrees, or edit any ticket's Status line.
EOF
  fi
  [ ! -f "$(git -C "$wt" rev-parse --git-path MERGE_HEAD)" ] || { fail "$id" "merge: still in progress, see $logp.log"; return 1; }
  git -C "$MAIN" merge-base --is-ancestor main "ticket/$id" || { fail "$id" "merge: main is not merged into ticket/$id"; return 1; }
  settled "$id" merge
}

land() {
  local id=$1 br="ticket/$1" logp="$STATE/logs/$1-land"
  [ ! -f "$STATE/halt" ] || { fail "$id" "land: halted after an earlier landing failed"; return 1; }
  sync_main "$id" || return 1
  if passed "$id" verify; then log "$id already verified"
  else
    log "$id verifying on a real instance"
    fix "$id" verify "Prove the ticket on a real instance with the verify skill at $VERIFY_SKILL/SKILL.md, run from this
worktree. If anything fails, fix it, then verify again until the ticket's behaviour is proved.
Update the verify skill if the ticket changes what it covers. Do not deploy, release or push." || return 1
    mark "$id" verify
  fi
  log "$id landing on main"
  git -C "$MAIN" merge -q --ff-only "$br" >"$logp-git.log" 2>&1 || { fail "$id" "land: main cannot fast-forward to $br, see $logp-git.log"; return 1; }
  (cd "$MAIN" && "$VERIFY" check) >"$logp-check.log" 2>&1 \
    || { touch "$STATE/halt"; fail "$id" "land: check failed on main, see $logp-check.log"; return 1; }
  sed -i -E 's/^(\**[Ss]tatus:\**[[:space:]]*).*/\1done/' "$(file_of "$id")"
  git -C "$MAIN" commit -q -m "Mark ticket $id done" -- "$(rel_file "$id")"
  git -C "$MAIN" worktree remove --force "$WORK/$id"   # merged and checked; only ignored files remain
  git -C "$MAIN" branch -q -d "$br"
  rm -f "$STATE/passed/$id-"*
  log "$id done"
}

ticket_job() {
  local id=$1
  # Any exit that did not record a result is a failure, so the scheduler never restarts the ticket in a loop.
  trap 'rc=$?; rm -f "$STATE/running/$id"; [ $rc -eq 0 ] || is_failed "$id" || fail "$id" "unexpected exit $rc, see $STATE/logs"' EXIT
  build "$id" || return 1
  review_loop "$id" review code-review || return 1
  review_loop "$id" quality thermo-nuclear-code-quality-review || return 1
  # One landing per ticket set at a time: main has one writer per set, and the verify skill runs one instance.
  exec 9>"$STATE/land.lock"
  flock 9
  land "$id"
}

preflight() {
  [ "$(git -C "$MAIN" rev-parse --absolute-git-dir)" = "$(git -C "$MAIN" rev-parse --path-format=absolute --git-common-dir)" ] \
    || die "$MAIN: run from the main checkout, not a worktree"
  [ "$(git -C "$MAIN" symbolic-ref --short HEAD)" = main ] || die "$MAIN: main is not checked out"
  [ -z "$(git -C "$MAIN" status --porcelain --untracked-files=no)" ] || die "$MAIN: main has uncommitted changes"
  [ -n "$(ids | head -1)" ] && git -C "$MAIN" ls-files --error-unmatch "$MAIN/$SPEC" "$ISSUES" >/dev/null 2>&1 \
    || die "$MAIN: commit the ticket set $SPEC and its issues on main first"
  [ -f "$MAIN/$VERIFY_SKILL/SKILL.md" ] && [ -x "$MAIN/$VERIFY" ] \
    || die "$MAIN: no verify skill at $VERIFY_SKILL; add one first"
  [ ! -f "$STATE/halt" ] || die "$FEATURE halted after a landing failed; fix main, then run: $0 retry $FEATURE ID..."
  mkdir -p "$STATE/logs" "$STATE/running" "$STATE/failed" "$STATE/passed"
  rm -f "$STATE/running/"*   # left by an interrupted run; their worktrees, branches and passed stages are reused
}

# run_set: build one ticket set until no ticket can start.
run_set() {
  local -A pid_of=()
  local id pid
  log "start: up to $MAX_PARALLEL tickets; implementer $IMPLEMENTER, reviewers $REVIEWERS, merger $MERGER"
  while :; do
    for id in $(ids); do
      [ "${#pid_of[@]}" -lt "$MAX_PARALLEL" ] || break
      if is_done "$id" || ! is_for_agent "$id" || is_failed "$id" || is_running "$id" || ! deps_done "$id"; then continue; fi
      if [ "${#pid_of[@]}" -gt 0 ] && [ "$(free_mb)" -lt "$MIN_FREE_MB" ]; then
        log "memory: $(free_mb) MiB free, below $MIN_FREE_MB; $id waits"; break
      fi
      touch "$STATE/running/$id"
      ( ticket_job "$id" ) &
      pid_of[$id]=$!
    done
    [ "${#pid_of[@]}" -gt 0 ] || break
    wait -n -p pid "${pid_of[@]}" || true
    for id in "${!pid_of[@]}"; do [ "${pid_of[$id]}" != "$pid" ] || unset "pid_of[$id]"; done
  done
  log "stopped"
}

cmd_run() {
  [ "$(uname -s)" = Linux ] && [ -d /srv/appdata/berry/projects ] || die "run this on Berry"
  local role s
  for role in $IMPLEMENTER $REVIEWERS $MERGER; do command -v "${role%%:*}" >/dev/null || die "${role%%:*} CLI not found"; done
  for s in "${SETS[@]}"; do use_set "$s"; preflight; done   # refuse before any set starts
  for s in "${SETS[@]}"; do ( use_set "$s"; run_set ) & done
  wait
  cmd_status
}

cmd_status() {
  local s id state
  for s in "${SETS[@]}"; do
    use_set "$s"
    echo "$FEATURE ($MAIN)"
    for id in $(ids); do
      is_done "$id" && continue
      if is_running "$id"; then state=running
      elif is_failed "$id"; then state="failed: $(cat "$STATE/failed/$id")"
      elif ! is_for_agent "$id"; then state="not for agent: $(status_of "$id")"
      elif deps_done "$id"; then state=ready
      else state="blocked by $(for d in $(deps_of "$id"); do is_done "$d" || printf '%s ' "$d"; done)"
      fi
      printf '  %-4s %s\n' "$id" "$state"
    done
    [ ! -f "$STATE/halt" ] || echo "  HALTED: a landing failed. Fix main, then: $0 retry $FEATURE ID..."
  done
}

cmd_retry() {
  [ "$#" -ge 2 ] || die "usage: $0 retry SET ID..."
  find_set "$1"; shift
  local id; for id in "$@"; do rm -f "$STATE/failed/$id"; done
  rm -f "$STATE/halt"
  echo "retry: $FEATURE $* ready again; run: $0 run"
}

case "${1:-}" in
  run)
    # Run a copy, so a ticket that lands a change to this script cannot change the running one.
    if [ -z "${ORCH_COPY:-}" ]; then
      mkdir -p "$WORK_ROOT/${HERE##*/}"; cp "$0" "$WORK_ROOT/${HERE##*/}/orchestrate.sh"
      ORCH_COPY=1 ORCH_MAIN="$HERE" exec bash "$WORK_ROOT/${HERE##*/}/orchestrate.sh" run
    fi
    unset ORCH_COPY
    cmd_run ;;
  status) cmd_status ;;
  retry) shift; cmd_retry "$@" ;;
  *) echo "usage: $0 run|status|retry SET ID..." >&2; exit 2 ;;
esac
