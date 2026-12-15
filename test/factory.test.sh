#!/usr/bin/env bash
# Tests for bin/factory with fake claude and codex on PATH. Usage: factory.test.sh [FACTORY_SCRIPT]
set -uo pipefail
SRC="$(readlink -f "${1:-$(dirname "$0")/../bin/factory}")"
T="$(cd "$(mktemp -d)" && pwd -P)"   # physical, as git reports it (macOS /var is a symlink)
p1= p2=
cleanup_children() {
  local pid
  for pid in "$p1" "$p2"; do
    [ -z "$pid" ] || kill -TERM -- "-$pid" 2>/dev/null || :
  done
  for pid in "$p1" "$p2"; do
    [ -z "$pid" ] || kill -KILL -- "-$pid" 2>/dev/null || :
    [ -z "$pid" ] || wait "$pid" 2>/dev/null || :
  done
  p1= p2=
}
trap 'cleanup_children; rm -rf "$T"' EXIT
trap 'exit 1' INT TERM
mkdir -p "$T/bin" "$T/projects"
# sed_in FILE SED-ARGS...: edit FILE in place and keep its mode. GNU and BSD sed disagree on in-place flags.
sed_in() { local f=$1 tmp; shift; tmp="$(mktemp)"; sed "$@" "$f" >"$tmp" && cat "$tmp" >"$f"; rm -f "$tmp"; }
# insert_at FILE LINE TEXT: put TEXT before line LINE, taken literally.
insert_at() { local tmp; tmp="$(mktemp)"; TEXT=$3 awk -v n="$2" 'NR == n { print ENVIRON["TEXT"] } { print }' "$1" >"$tmp" && cat "$tmp" >"$1"; rm -f "$tmp"; }
export REAL_SLEEP; REAL_SLEEP="$(command -v sleep)"
# Both fake CLIs act on stdin and record their arguments.
cat >"$T/bin/agent-fake" <<'X'
#!/usr/bin/env bash
cli=${0##*/}; dir=$PWD; out=
if [ "$1" = app-server ]; then
  read -r init
  echo '{"id":1,"result":{}}'
  read -r ready
  read -r resume
  sid=$(jq -er 'select(.method=="thread/resume" and .params.model != null) | .params.threadId' <<<"$resume") || exit 1
  echo '{"id":2,"result":{"thread":{"id":"'"$sid"'"}}}'
  read -r request
  jq -e --arg id "$sid" '.method=="thread/compact/start" and .params.threadId==$id' <<<"$request" >/dev/null || exit 1
  echo "$sid ${PWD##*/}" >>"$FAKE_STATE/checkpoints"
  echo '{"id":3,"result":{}}'
  [ -z "${NO_COMPACT:-}" ] || exit 0
  echo '{"method":"item/completed","params":{"threadId":"'"$sid"'","item":{"type":"contextCompaction"}}}'
  echo '{"method":"turn/completed","params":{"threadId":"'"$sid"'","turn":{"status":"completed"}}}'
  exit 0
fi
if [ "$cli" = claude ] && [ "${!#}" = /compact ]; then
  [ "$2" = --resume ] || exit 1
  echo "$3 ${PWD##*/}" >>"$FAKE_STATE/checkpoints"
  echo '{"type":"system","subtype":"compact_boundary","session_id":"'"$3"'"}'
  echo '{"type":"result","session_id":"'"$3"'","is_error":false}'
  exit 0
fi
echo "$cli $*" >>"$FAKE_STATE/cli.log"
while [ $# -gt 0 ]; do
  case "$1" in
    -C) dir=$2; shift ;;
    -o) out=$2; shift ;;
    -m|--model) model=$2; shift ;;
    codex-*) sid=$1; printf -- "--resume %s %s\n" "$sid" "${PWD##*/}" >>"$FAKE_STATE/sessions.log" ;;
    --session-id|--resume) printf '%s %s %s\n' "$1" "$2" "${PWD##*/}" >>"$FAKE_STATE/sessions.log"; sid=$2; shift ;;
  esac
  shift
done
# A fake Codex session writes its rollout as the real CLI does. CODEX_CHILD=1 adds a subagent and its own subagent.
if [ "$cli" = codex ]; then
  sid=${sid:-codex-$RANDOM$RANDOM}; echo "session id: $sid"
  rdir="$HOME/.codex/sessions/2026/12/07"; mkdir -p "$rdir"
  jq -nc --arg id "$sid" '{type: "session_meta", payload: {id: $id, source: "exec"}}' >"$rdir/rollout-2026-12-07T00-00-00-$sid.jsonl"
  if [ "${CODEX_CHILD:-}" = 1 ]; then
    parent=$sid
    for depth in 1 2; do
      child="$parent-child"
      jq -nc --arg id "$child" --arg p "$parent" --argjson d "$depth" \
        '{type: "session_meta", payload: {id: $id, source: {subagent: {thread_spawn: {parent_thread_id: $p, depth: $d}}}}}' \
        >"$rdir/rollout-2026-12-07T00-00-01-$child.jsonl"
      parent=$child
    done
  fi
fi
[ "$cli" != claude ] || echo "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-unset}" >>"$FAKE_STATE/compact.log"
if [ "${REQUIRE_SCOPE:-}" = 1 ]; then
  [ "${SCOPED_PID:-}" = "$BASHPID" ] || { echo "$cli started without its own scope" >&2; exit 1; }
fi
p="$(cat)"
# FAKE_LIMIT=N: the first N Claude calls in worktree 01 stop on the usage limit, which resets LIMIT_IN (default 1) s later.
# The prompt that resumes the session after the reset continues the prompt that stopped.
if [ "$cli" = claude ] && [ -n "${FAKE_LIMIT:-}" ] && [ "${PWD##*/}" = "${LIMIT_TARGET:-01}" ]; then
  if [ "$p" = "The usage limit has reset. Continue the task from where you stopped." ]; then
    p="$(cat "$FAKE_STATE/limit-prompt")"; echo continued >>"$FAKE_STATE/limit.log"
  fi
  n=$(( $(cat "$FAKE_STATE/limit-count" 2>/dev/null || echo 0) + 1 ))
  if [ "$n" -le "$FAKE_LIMIT" ]; then
    echo "$n" >"$FAKE_STATE/limit-count"; printf '%s\n' "$p" >"$FAKE_STATE/limit-prompt"; echo limited >>"$FAKE_STATE/limit.log"
    jq -nc --arg s "${sid:-}" '{type: "system", subtype: "init", session_id: $s}'
    jq -nc --argjson t "$(( $(date +%s) + ${LIMIT_IN:-1} ))" \
      '{type: "rate_limit_event", rate_limit_info: {status: "rejected", resetsAt: $t, rateLimitType: "five_hour"}}'
    jq -nc '{type: "result", is_error: true, result: "You have hit your limit"}'
    exit 1
  fi
fi
if [ "${FAKE_SEAT:-}" = 1 ]; then
  echo "$cli $model" >"$FAKE_STATE/model-${dir##*/}"
  [ "$p" = "Review this seat" ] && [ "$(git -C "$dir" rev-parse --show-toplevel)" = "$dir" ] || exit 1
  if [ "$cli" = codex ]; then printf 'seat report\n' >"$out"; else echo '{"type":"result","result":"seat report"}'; fi
  [ "${REQUIRE_SCOPE:-}" != 1 ] || printf 'seat\n' >>"$FAKE_STATE/scoped-agents"
  exit 0
fi
cd "$dir" || exit 1
case "$p" in
  "Read "*"/retro/SKILL.md and follow it."*) kind=retro ;;
  "Read "*"/correct/SKILL.md and follow it."*) kind=correct ;;
  "Read "*"/interrogate/SKILL.md and follow it."*) kind=interrogate ;;
  *"VERDICT:"*) kind=lens ;;
  *"Fix every "*"finding"*) kind=fix ;;
  *"Prove the ticket"*) kind=proof ;;
  *"Resolve the merge conflicts"*) kind=merge ;;
  *) kind=build ;;
esac
[ "${REQUIRE_SCOPE:-}" != 1 ] || printf '%s\n' "$kind" >>"$FAKE_STATE/scoped-agents"
[ "$kind" = lens ] || printf '%s\n' "$p" >>"$FAKE_STATE/prompt-${PWD##*/}-$kind"
result="$(run_fake() {
  if [ "$kind" = interrogate ]; then
    proof_dir="$(sed -n 's/^.*detached worktree under \(.*\), runs the reviewer.*/\1/p' <<<"$p")"
    seat_logs="$(sed -n 's/^.*prompt.md in \(.*\)\. The command creates.*/\1/p' <<<"$p")"
    [ -d "$seat_logs" ] || exit 1
    report="$(sed -n 's/^.*Write the output to \(.*\)\.$/\1/p' <<<"$p")"
    [ -n "$proof_dir" ] && [ -n "$report" ] || exit 1
    case "$proof_dir" in "$WORK_ROOT"/*/seats/??????) ;; *) exit 1 ;; esac
    seat="$(sed -n 's/^Reviewers: .*The command for one seat is: //p' <<<"$p")"
    [ -n "$seat" ] || exit 1
    for name in "seat-1" "seat-2"; do
      if [ "${INTERROGATE:-}" = incomplete ] && [ "$name" = seat-2 ]; then break; fi
      printf 'Review this seat\n' >"$seat_logs/$name.prompt.md"
      FAKE_SEAT=1 bash -c "${seat//<number>/${name#seat-}}" || exit 1
      grep -qx 'seat report' "$seat_logs/$name.md" || exit 1
    done
    if [ "${INTERROGATE:-}" = fail ] || { [ "${INTERROGATE:-}" = findings ] && [ ! -e "$FAKE_STATE/proof-fixed" ]; }; then
      printf '%s\n' "$proof_dir" >>"$FAKE_STATE/proof-seats"
      [ "$INTERROGATE" != fail ] || exit 1
      printf '## Findings\n\nVerified defect: missing output.\n\n## Dropped\n\nThe second seat could not reproduce the issue.\n' >"$report" || exit 1
      printf 'VERDICT: FINDINGS\n'
      return
    fi
    git rev-parse HEAD >>"$FAKE_STATE/interrogate.log"
    [ "${INTERROGATE:-}" != missing ] || { printf 'VERDICT: CLEAN\n'; return; }
    printf '## Findings\n\nNo verified findings.\n\n## Dropped\n\nThe second seat could not reproduce the issue.\n' >"$report" || exit 1
    printf 'VERDICT: CLEAN\n'
    return
  fi
  # RETRO picks the issues that the fake retro writes: none (default), two, duplicate, edit, missing or crash.
  if [ "$kind" = retro ]; then
    echo retro >>"$FAKE_STATE/retro.log"
    out="$(sed -n 's/^.*Write the issues that you present to \(.*\) as JSON: .*$/\1/p' <<<"$p")"
    [ -n "$out" ] || exit 1
    two='{"verification":"current","issues": [{"id": "R1", "owner": "project", "category": "Automated checks", "summary": "Tests sleep to wait for the server"}, {"id": "R2", "owner": "shared-skills", "category": "Global AGENTS.md", "summary": "The global AGENTS.md repeats a skill rule"}]}'
    case "${RETRO:-none}" in
      none) echo '{"verification":"current","issues": []}' >"$out" ;;
      unchecked) echo '{"issues":[]}' >"$out" ;;
      drift) jq '.verification="targeted" | .issues[0].owner="verification"' <<<"$two" >"$out" ;;
      outside) jq '.issues[0].owner="factory"' <<<"$two" >"$out" ;;
      external) jq '.issues[1].owner = "factory"' <<<"$two" >"$out" ;;
      two) printf '%s\n' "$two" >"$out" ;;
      duplicate) jq '.issues[1].id = "R1"' <<<"$two" >"$out" ;;
      edit) echo x >stray; echo '{"verification":"current","issues": []}' >"$out" ;;
      missing) ;;
      crash) exit 1 ;;
    esac
    return
  fi
  # CORRECT picks what the fake correct does with issues R1 and R2: fix (default), none, badcommit, missing or crash.
  if [ "$kind" = correct ]; then
    echo correct >>"$FAKE_STATE/correct.log"
    out="$(sed -n 's/^Write the outcome of each issue to \(.*\) as JSON: .*$/\1/p' <<<"$p")"
    [ -n "$out" ] || exit 1
    if [ "${CORRECT:-fix}" = none ]; then
      jq -n '{fixes: [], not_applied: [{issues: ["R1", "R2"], reason: "Needs a design change"}]}' >"$out"; return
    fi
    echo rule >lint-rule.txt && git add lint-rule.txt && git commit -qm 'Ban sleep in tests' || exit 1
    commit="$(git rev-parse HEAD)"
    [ "${CORRECT:-fix}" != badcommit ] || commit="$(git rev-parse HEAD~1)"
    [ "${CORRECT:-fix}" != crash ] || exit 1
    jq -n --arg c "$commit" '{fixes: [{issues: ["R1"], level: "lint", summary: "Lint rule bans sleep in tests", commit: $c}],
      not_applied: [{issues: ["R2"], reason: "In the global AGENTS.md, outside this repo"}]}' >"$out"
    [ "${CORRECT:-fix}" != missing ] || { jq '.not_applied = []' "$out" >"$out.tmp" && mv "$out.tmp" "$out"; }
    return
  fi
  if [ "$kind" = lens ]; then
    # Only the part before the diff names the skill: the rest of the prompt can name the earlier reports of other lenses.
    case "$kind:${p%%git diff*}" in
      lens:*"code-review"*) skill=scope ;;
      lens:*"thermo-nuclear-review"*) skill=defects ;;
      lens:*"thermo-nuclear-code-quality-review"*) skill=quality ;;
      lens:*"performance-optimization"*) skill=performance ;;
      lens:*"principle-test-behavior-not-implementation"*) skill=tests ;;
      *) echo "unexpected lens prompt" >&2; exit 1 ;;
    esac
    if [ "$kind" = lens ]; then
      printf '%s\n' "$p" >>"$FAKE_STATE/prompt-${SET_NAME:-feat}-$skill"
      git rev-parse HEAD >>"$FAKE_STATE/head-${SET_NAME:-feat}-$skill"
      if [ "${LENS_BARRIER:-}" = 1 ]; then
        touch "$FAKE_STATE/lens-started-$skill"
        while [ ! -e "$FAKE_STATE/lens-release" ]; do sleep 0.05; done
      fi
    fi
    # Review: RV is a list of KEY=ACTION, KEY = skill/model/round. Default CLEAN. Actions: CLEAN FINDINGS NOVERDICT EDIT COMMIT.
    skill="${SET_NAME:-feat}-$skill"
    n=$(( $(cat "$FAKE_STATE/cnt-$skill-$model" 2>/dev/null || echo 0) + 1 )); echo $n >"$FAKE_STATE/cnt-$skill-$model"
    # REVIEW_BARRIER=1 holds the first lens.
    if [ "${REVIEW_BARRIER:-}" = 1 ]; then
      touch "$FAKE_STATE/review-started"
      while [ ! -e "$FAKE_STATE/review-release" ]; do sleep 0.1; done
    fi
    act=CLEAN; for r in ${RV:-}; do [ "${r%%=*}" = "$skill/$model/$n" ] && act=${r#*=}; done
    cp "$FAKE_EVID/stage.json" "$FAKE_STATE/snap-$skill-$n-$model" 2>/dev/null
    case "$act" in
      EDIT) echo x >stray ;;
      COMMIT) echo y >c.txt && git add -A && git commit -qm Sneaky ;;
      SWITCH) git switch -qc alternate ;;
      DETACH) git switch -q --detach ;;
      CRASH) echo 'reviewer diagnostic' >&2; exit 1 ;;
    esac
    case "$act" in
      NOVERDICT) echo "looks fine" ;;
      EXTRA) printf 'VERDICT: CLEAN\nmore text\n' ;;
      DUPLICATE) printf 'VERDICT: CLEAN\nVERDICT: CLEAN\n' ;;
      SAME) printf 'Same defect\nVERDICT: FINDINGS\n' ;;
      FINDINGS|EDIT|COMMIT) printf 'FINDING-%s-%s-r%s\nVERDICT: FINDINGS\n' "$model" "$skill" "$n" ;;
      NITS) printf 'optional idea\nVERDICT: NITS\n' ;;
      *) printf 'no findings\nVERDICT: CLEAN\n' ;;
    esac
    return
  fi
  if [ -n "${NESTED:-}" ] && [ "$kind" = build ]; then
    bash -c 'trap "" TERM; echo "$BASHPID" >"$FAKE_STATE/nested-pid"; while [ ! -e "$FAKE_STATE/nested-release" ]; do sleep 0.1; done; touch "$FAKE_STATE/nested-escaped"' &
    wait
  fi
  if [ -n "${BARRIER:-}" ] && [ "$kind" = build ]; then
    touch "$FAKE_STATE/started-${PWD##*/}"
    for _ in $(seq 300); do [ -e "$FAKE_STATE/release" ] && break; sleep 0.1; done
  fi
  [ -z "${SLOW:-}" ] || for _ in $(seq 300); do [ -e "$FAKE_STATE/hbfailed" ] && break; sleep 0.1; done
  case "${FAKE:-}" in nocommit) echo noop; return 0 ;; dirty) echo x >stray; return 0 ;; crash) return 3 ;; esac
  case "$p" in
  *"Implement the ticket"*)
    [ "${CRASH_TICKET:-}" != "${PWD##*/}" ] || exit 3
    if [ "${FAKE:-}" = partial ]; then
      touch partial && git add partial && git commit -qm Partial || exit 1
      echo "BLOCKED: missing decision"; return
    fi
    ls built-*.txt >"$FAKE_STATE/seen-${PWD##*/}" 2>/dev/null
    [ "${FAKE:-}" != pairconflict ] || { echo "${PWD##*/}" >shared.txt; }
    if [ "${FAKE:-}" = combo ]; then case "${PWD##*/}" in 01) touch half-a ;; 02) touch half-b ;; esac; fi
    if [ "${FAKE:-}" = conflict ] && [ "${PWD##*/}" = 01 ]; then echo branch >shared.txt; git add shared.txt; git commit -qm Branch; fi
    if { [ "${FAKE:-}" = conflict ] || [ "${FAKE:-}" = advance ]; } && [ "${PWD##*/}" = 01 ]; then
      (cd "$FAKE_MAIN" && echo main >main-change && if [ "$FAKE" = conflict ]; then echo main >shared.txt; fi && git add -A && git commit -qm Main)
    fi
    [ "${REPAIR_BASE:-}" != 1 ] || rm -f base-bad
    echo built >"built-${PWD##*/}${SET_NAME:+-$SET_NAME}.txt"; [ "${FAKE:-}" = badcheck ] && touch bad; [ "${FAKE:-}" = breakverify ] && printf '#!/usr/bin/env bash\nexit 1\n' >"${BREAKPATH:-verify.sh}"; git add -A; git commit -qm Build ;;
  *"Fix every required finding in "*"/interrogate.md."*)
    [ -e "$FAKE_STATE/proof-seats" ] && seats="$(tail -n 1 "$FAKE_STATE/proof-seats")" &&
      [ -d "$seats/seat-1" ] && [ -d "$seats/seat-2" ] || exit 1
    echo fixed >proof-output.txt && git add proof-output.txt && git commit -qm 'Fix proved finding' || exit 1
    touch "$FAKE_STATE/proof-fixed" ;;
  *"Fix every required finding"*)
    # The run viewer draws a ticket fix from the findings event before it, so record the last event at each fix.
    tail -n 1 "$FAKE_EVID/timeline.jsonl" >>"$FAKE_STATE/timeline-at-fix-${PWD##*/}" 2>/dev/null
    [ "${NO_FIX_COMMIT:-}" = 1 ] || { echo fix >>"built-${PWD##*/}${SET_NAME:+-$SET_NAME}.txt"; git add -A; git commit -qm Fix; }
    [ -z "${FIX_REPLY:-}" ] || printf '%s\n' "$FIX_REPLY" ;;
  *"Prove the ticket"*)
    echo "$PWD" >>"$FAKE_STATE/prove.log"
    grep -h 'Status' .scratch/*/issues/*.md >"$FAKE_STATE/status-at-prove"
    if [ "${FAKE:-}" = twosets ]; then
      touch "$FAKE_STATE/verified-$SET_NAME"
      for _ in $(seq 200); do [ -f "$FAKE_STATE/verified-feat" ] && [ -f "$FAKE_STATE/verified-other" ] && break; sleep 0.05; done
      [ -f "$FAKE_STATE/verified-feat" ] && [ -f "$FAKE_STATE/verified-other" ] || exit 1
    fi
    [ "${FAKE:-}" != verifyfail ] || exit 1
    [ -z "${PROOF_FAIL_AFTER_CORRECT:-}" ] || [ ! -f lint-rule.txt ] || exit 1
    verify="$(sed -n 's/^.* Run \(.*\) test in full\..*$/\1/p' <<<"$p")"
    # A blocked verify skill is reported as the prompt asks: its last line on a BLOCKED line.
    verify_out="$("$verify" test)"; verify_rc=$?
    if [ "$verify_rc" -eq 75 ] && grep -q 'exits 75' <<<"$p"; then printf 'BLOCKED: %s\n' "$(tail -n 1 <<<"$verify_out")"; return; fi
    [ "$verify_rc" -eq 0 ] || exit 1
    if [ "${VERIFY_FIX:-}" = scope ]; then
      echo extra >>.scratch/feat/scope.md; git commit -qam 'Change approval'
    fi
    if [ "${VERIFY_FIX:-}" = detached ]; then
      git switch -q --detach && echo detached >proof-worker.txt &&
        git add proof-worker.txt && git commit -qm 'Detached proof' || exit 1
      "$verify" test || exit 1
    fi
    if [ "${VERIFY_FIX:-}" = scratch ] && [ ! -f .scratch/feat/evidence/proof.txt ]; then
      mkdir -p .scratch/feat/evidence && echo proved >.scratch/feat/evidence/proof.txt &&
        git add .scratch/feat/evidence && git commit -qm 'Proof evidence' || exit 1
    fi
    if [ "${VERIFY_FIX:-}" = 1 ] && [ ! -f proof-worker.txt ]; then
      echo verified >proof-worker.txt && git add proof-worker.txt && git commit -qm 'Fix during verification' || exit 1
      "$verify" test || exit 1
    fi
    if [ "${FAKE:-}" = race ] && [ ! -e "$FAKE_STATE/raced" ]; then touch "$FAKE_STATE/raced"; (cd "$FAKE_MAIN" && echo race >race.txt && git add race.txt && git commit -qm Race); fi
    if [ "${FAKE:-}" = switchmain ]; then git -C "$FAKE_MAIN" switch -qc side || exit 1; fi
    [ "${REQUIRE_MAIN:-}" != 1 ] || [ -f main-change ] || exit 1 ;;
  *"Resolve the merge conflicts"*)
    git checkout --theirs shared.txt && git add shared.txt && git commit -qm Merge || exit 1
    if [ "${BLOCK_MERGE:-}" = 1 ]; then echo "BLOCKED: conflicting defaults"; return; fi ;;
  *) echo "unexpected prompt" >&2; exit 1 ;;
esac
  if [ "$kind" = proof ] && [ -z "${NO_PERF:-}" ]; then echo "${PERF_RESULT:-PERFORMANCE: unaffected fixture has no workload}"; else echo ok; fi
}; run_fake)" || exit $?
case "$cli" in
  claude)
    [ "${CLAUDE_EARLY_RESULT:-}" != 1 ] || jq -nc '{type: "result", result: "Waiting on a background task.\nVERDICT: FINDINGS"}'
    jq -nc --arg result "$result" '{type: "result", result: $result}' ;;
  codex) printf '%s\n' "$result" >"$out" ;;
esac
X
ln -s agent-fake "$T/bin/claude"
ln -s agent-fake "$T/bin/codex"
cat >"$T/bin/sleep" <<'X'
#!/usr/bin/env bash
if [ -n "${HB_CAPTURE:-}" ] && [ "$1" = 1 ]; then
  echo "$PPID" >"$FAKE_STATE/heartbeat-pid"
  if [ "$HB_CAPTURE" = barrier ]; then
    while [ ! -e "$FAKE_STATE/heartbeat-release" ]; do "$REAL_SLEEP" 0.05; done
    exit 0
  fi
fi
exec "$REAL_SLEEP" "$@"
X
# mv shim: HBFAIL=always fails every heartbeat write; trip fails after hbtrip exists and touches hbfailed; HBFAIL=later fails every one after the first.
cat >"$T/bin/mv" <<'X'
#!/usr/bin/env bash
for a; do last=$a; done
if [ "${last##*/}" = heartbeat ]; then
  case "${HBFAIL:-}" in
    always) exit 1 ;;
    trip) [ ! -e "$FAKE_STATE/hbtrip" ] || { touch "$FAKE_STATE/hbfailed"; exit 1; } ;;
    later) if [ -e "$FAKE_STATE/hb1" ]; then touch "$FAKE_STATE/hbfailed"; exit 1; else touch "$FAKE_STATE/hb1"; fi ;;
  esac
fi
exec /usr/bin/env -S PATH=/usr/bin:/bin mv "$@"
X
chmod +x "$T/bin/"*

# setup [no-env|no-skill]: a main checkout with a ticket set and a fake verify skill.
setup() {
  rm -f "$T/checkpoints" "$T"/model-seat-*
  rm -rf "$T/proj" "$T/work" "$T/cli.log" "$T/sessions.log" "$T/compact.log" "$T"/prompt-* "$T"/cnt-* "$T"/snap-* "$T"/seen-* "$T"/head-* "$T"/lens-started-* "$T/lens-release" "$T"/ticket-lens-started-* "$T/ticket-lens-release" "$T"/timeline-at-fix-* "$T/prove.log" "$T/status-at-prove" "$T/raced" "$T/full-test.log" "$T/interrogate.log" "$T/proof-seats" "$T/proof-fixed" "$T/retro.log" "$T/correct.log" "$T/limit.log" "$T/limit-count" "$T/limit-prompt" "$HOME/.codex"; mkdir -p "$T/proj"; cd "$T/proj" || exit 1
  git init -q -b main; git config user.email t@t; git config user.name t
  mkdir -p .scratch/feat/issues .claude/skills/v
  echo spec >.scratch/feat/spec.md
  echo "Approved fixture" >.scratch/feat/scope.md
  bash "$SRC" approve .scratch/feat || exit 1
  printf '# 01: t\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/01-t.md
  printf '# 02: u\n\n**Blocked by:** 01\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/02-u.md
  printf '# 03: v\n\n**Blocked by:** None\n\n**Status:** needs-triage\n' >.scratch/feat/issues/03-v.md
  printf '# verify\n' >.claude/skills/v/SKILL.md
  printf '#!/usr/bin/env bash\nlanded=; [ "$(git rev-parse --abbrev-ref HEAD)" = main ] && landed=1\ncase "$1" in check) [ -z "$landed" ] || touch "$FAKE_STATE/main-checked"; [ -z "${CHECKDIRT:-}" ] || touch late; [ -z "${MAINDIRT:-}" ] || [ -z "$landed" ] || touch late; [ -z "${TRIPHB:-}" ] || [ -z "$landed" ] || { touch "$FAKE_STATE/hbtrip"; for _ in $(seq 100); do [ -e "$FAKE_STATE/hbfailed" ] && break; sleep 0.1; done; }; [ ! -f bad ] && { [ -z "${FAIL_MERGE_CHECK:-}" ] || [[ "$(git branch --show-current)" != integration/* ]]; } ;; test) git rev-parse HEAD >>"$FAKE_STATE/full-test.log" ;; esac\n' >.claude/skills/v/verify.sh
  chmod +x .claude/skills/v/verify.sh
  [ "${1:-}" = no-env ] || echo 'VERIFY_SKILL=.claude/skills/v' >.factory.env
  [ "${1:-}" = no-skill ] && rm -r .claude
  git add -A; git commit -qm init
}
st() { grep -m1 Status "$T/proj/.scratch/feat/issues/$1-"*.md | sed 's/.*:\** *//'; }
export FAKE_EVID="$T/proj/.scratch/feat/factory"
export PATH="$T/bin:$PATH" WORK_ROOT="$T/work" FACTORY_HOST_DIR="$T" FAKE_STATE="$T" FAKE_MAIN="$T/proj" HEARTBEAT_SECS=1
export HOME="$T/home"
unset CODEX_HOME BUILDER FIXER REVIEWER DESIGN_REVIEWER JUDGE IMPLEMENTER REVIEWERS MERGER MEM_POLL_SECS
for skill in maintain-verification-skill code-review thermo-nuclear-review thermo-nuclear-code-quality-review performance-optimization principle-test-behavior-not-implementation interrogate arena poteto-mode retro correct writing-for-agents; do
  for skilldir in "$HOME/.agents/skills" "$HOME/.claude/skills"; do
    mkdir -p "$skilldir/$skill"
    touch "$skilldir/$skill/worker.md"
    printf '# fake skill\n' >"$skilldir/$skill/SKILL.md"
  done
done
F=(bash "$SRC"); S=.scratch/feat; E="$T/proj/.scratch/feat/factory"
ok=1; check() { if eval "$2"; then echo "  ok: $1"; else echo "  FAIL: $1"; ok=0; fi; }
run() { (cd "$T/proj" && "${F[@]}" run "${1:-$S}") >"$T/run.log" 2>&1; rc=$?; }

echo "== scope and prompt boundaries"
setup
mkdir -p "$T/fixture with spaces/bin"
cp "$SRC" "$T/fixture with spaces/bin/factory"
cp -R "$(dirname "$SRC")/../prompts" "$T/fixture with spaces/"
rm "$T/fixture with spaces/prompts/proof.md"
bash "$T/fixture with spaces/bin/factory" run "$S" >"$T/run.log" 2>&1; rc=$?
check "a missing prompt stops before the first agent" '[ "$rc" -ne 0 ] && grep -q "missing prompt .*proof.md" "$T/run.log" && [ ! -e "$T/cli.log" ]'
setup
echo changed >>"$S/scope.md"; git add -A; git commit -qm changed; run
check "changing the approved brief stops before the first agent" '[ "$rc" -ne 0 ] && grep -q "needs approval" "$T/run.log" && [ ! -e "$T/cli.log" ]'
printf '%s\n' 'Keep {{task}} and $(touch unexpected) literal' >"$S/scope.md"
"${F[@]}" approve "$S"; git add -A; git commit -qm approved; run
check "approved text stays literal across rendering and review" '
  [ "$rc" -eq 0 ] && [ ! -e unexpected ] &&
  grep -Fq "{{task}} and \$(touch unexpected)" "$T/prompt-01-build" &&
  grep -Fq "{{task}} and \$(touch unexpected)" "$T/prompt-set-interrogate"
'
setup; seq 25 >"$S/scope.md"
"${F[@]}" approve "$S" >"$T/run.log" 2>&1; rc=$?
check "approval refuses a brief longer than one screen" '[ "$rc" -ne 0 ] && grep -q "24 lines" "$T/run.log"'
setup; git rm -q "$S/scope.md"; git commit -qm missing; run
check "a missing scope cannot launch an agent" '[ "$rc" -ne 0 ] && [ ! -e "$T/cli.log" ]'
setup; VERIFY_FIX=scope run
check "proof cannot expand the approved brief" '[ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] && grep -q "approved scope changed" "$E/stage.json"'
setup; RETRO=unchecked run
check "retro must assess verification coverage" '[ "$rc" -ne 0 ] && grep -q "verification assessment" "$E/stage.json"'
setup; RETRO=drift run
check "verified drift goes to the builder for maintenance" '[ "$rc" -eq 0 ] && grep -q "maintain-verification-skill" "$T/prompt-set-correct" && grep -q targeted "$E/improvements.json"'
setup; RETRO=drift CORRECT=none run
check "unresolved verification drift prevents landing" '[ "$rc" -ne 0 ] && grep -q "verification drift remains" "$E/stage.json"'
setup; RETRO=outside run
check "external findings need no correction session" '[ "$rc" -eq 0 ] && [ ! -d "$E/logs/set-correct" ] && [ "$("${F[@]}" followups "$T/proj" | wc -l)" = 2 ]'
setup; PERF_RESULT="PERFORMANCE: measured fixture baseline 8ms candidate 6ms" run
check "proof requires comparable evidence and keeps the full test run" '
  grep -Fq "Rerun missing, changed or uncertain measurements" "$T/prompt-set-proof" &&
  grep -Fq "test in full" "$T/prompt-set-proof" &&
  grep -Fq "long bounded waits" "$T/prompt-01-build"
'
check "proof preserves measured evidence for the judge" '[ "$rc" -eq 0 ] && grep -q "baseline 8ms candidate 6ms" "$E/logs/set-proof.md" && grep -q "performance evidence" "$T/prompt-set-interrogate"'
setup; PERF_RESULT="BLOCKED: missing representative workload" run
check "a blocked measurement stops before judgment" '[ "$rc" -ne 0 ] && grep -q "missing representative workload" "$E/stage.json" && [ ! -e "$T/interrogate.log" ]'
setup; NO_PERF=1 run
check "incomplete proof keeps the builder context for recovery" '[ ! -e "$E/logs/set-proof.compact" ]'
check "a missing performance decision records a failed proof and prevents landing" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
  jq -e ".set.stage == \"proof\" and .set.state == \"failed\" and (.set.reason | contains(\"performance\"))" "$E/stage.json" >/dev/null &&
  jq -se "last | .ticket == \"set\" and .stage == \"proof\" and .outcome == \"failed\"" "$E/timeline.jsonl" >/dev/null
'
setup; RETRO=external run
check "factory findings stay separate and one builder corrects the project" '
  [ "$rc" -eq 0 ] && id="$(cat "$E/sessions/set")" &&
  grep -qx "session id: $id" "$E/logs/01-build.log" &&
  [ "$(cut -d" " -f2 "$T/sessions.log" | sort -u)" = "$id" ] &&
  "${F[@]}" followups "$T/proj" >"$T/followups" &&
  grep -q "^factory.*R2" "$T/followups" && [ "$(wc -l <"$T/followups")" -eq 1 ] &&
  "${F[@]}" followups "$T/proj" | cmp - "$T/followups"
'

echo "== agent memory cap"
cat >"$T/bin/systemd-run" <<'X'
#!/usr/bin/env bash
user= scope= limit= swap=
while [ "$#" -gt 0 ]; do
  case "$1" in
    --user) user=1 ;;
    --scope) scope=1 ;;
    --quiet) ;;
    --property=MemoryMax=*) limit=${1##*=} ;;
    --property=MemorySwapMax=*) swap=${1##*=} ;;
    --) shift; break ;;
    *) exit 1 ;;
  esac
  shift
done
[ "$user:$scope:$limit:$swap" = '1:1:8G:0' ] || exit 1
export SCOPED_PID=$BASHPID
exec "$@"
X
chmod +x "$T/bin/systemd-run"
setup
echo 'AGENT_MEMORY_MAX="8G"' >>.factory.env
echo base >shared.txt; git add -A; git commit -qm config
REQUIRE_SCOPE=1 FAKE=conflict RV='feat-performance/claude-opus-5-5/1=FINDINGS' run
check "a builder conflict resolution adds a checkpoint" 'grep -qx compacted "$E/logs/set-merge.compact"'
check "the capped run lands after scoped worker, judge and seat launches" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(sort -u "$T/scoped-agents")" = "$(printf "%s\n" build fix interrogate lens merge proof retro seat)" ] &&
  [ "$(grep -cx seat "$T/scoped-agents")" -eq 2 ]
'
setup; run
check "omitting the cap starts agents directly even if systemd-run exists" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && ! grep -q "without a memory cap" "$T/run.log"
'
rm "$T/bin/systemd-run"

mkdir "$T/path-without-systemd"
for utility in python3 readlink wc head tr uuidgen awk bash cat cp date dirname flock git grep jq ls mkdir ps rm sed seq tail touch; do
  ln -s "$(command -v "$utility")" "$T/path-without-systemd/$utility"
done
setup
echo "AGENT_MEMORY_MAX='8589934592'" >>.factory.env
git add .factory.env && git commit -qm config
PATH="$T/bin:$T/path-without-systemd" run
check "a host without systemd-run logs one fallback and still lands the set" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ "$(grep -c "systemd-run .*without a memory cap" "$T/run.log")" -eq 1 ]
'

for size in '' 0 0G broken 18446744073709551615 16777216T '"8G' '$(touch unexpected)'; do
  setup
  printf 'AGENT_MEMORY_MAX=%s\n' "$size" >>.factory.env
  git add .factory.env && git commit -qm config
  run
  check "invalid memory size '$size' fails preflight before agent work" '
    [ "$rc" -ne 0 ] && grep -Fq "AGENT_MEMORY_MAX must be a positive size" "$T/run.log" &&
    [ ! -e "$T/cli.log" ] && [ ! -e "$T/proj/unexpected" ] && [ ! -e "$E" ]
  '
done

echo "== happy path"
unset FAKE; setup; rm -f "$T/main-checked" "$T/heartbeat-pid"; HB_CAPTURE=1 run
check "exit 0" "[ $rc -eq 0 ]"
check "01 done" "[ \"\$(st 01)\" = done ]"
check "02 runs after its blocker" "[ \"\$(st 02)\" = done ]"
check "03 untouched" "[ \"\$(st 03)\" = needs-triage ]"
check "main has both builds and one commit with the report and both ticket statuses" "[ \$(git -C $T/proj rev-list --count main) -ge 5 ] && [ \"\$(git -C $T/proj show -1 --name-only --format= | tr '\n' ' ')\" = '$S/interrogate/000001.md $S/issues/01-t.md $S/issues/02-u.md ' ]"
check "post-landing check runs in main checkout" "[ -f $T/main-checked ]"
check "main clean" "[ -z \"\$(git -C $T/proj status --porcelain)\" ]"
check "worktrees and branches removed" "[ -z \"\$(git -C $T/proj branch --list 'ticket/*' 'integration/*')\" ] && [ \$(git -C $T/proj worktree list | wc -l) = 1 ] && [ ! -d $T/work/proj/feat/01 ] && [ ! -d $T/work/proj/feat/set ]"
check "evidence ignored by git" "[ -d $E ] && git -C $T/proj check-ignore -q $S/factory/run.json"
check "run stopped" "[ \"\$(jq -r .status $E/run.json)\" = stopped ]"
check "heartbeat written" "[ -s $E/heartbeat ]"
heartbeat_before="$(cat "$E/heartbeat")"; heartbeat_pid="$(cat "$T/heartbeat-pid" 2>/dev/null)"
heartbeat_state="$(ps -o stat= -p "${heartbeat_pid:-0}" 2>/dev/null || true)"
check "heartbeat writer has stopped after the run" "[ -n '$heartbeat_pid' ] && { [ -z '$heartbeat_state' ] || [[ '$heartbeat_state' = Z* ]]; } && [ \"\$(cat $E/heartbeat)\" = '$heartbeat_before' ]"
check "snapshot holds no done or set entry" "[ \"\$(jq -r 'keys | length' $E/stage.json)\" = 0 ]"
check "build evidence has the final message" "[ \"\$(cat $E/logs/01-build.md)\" = ok ]"
check "timeline has stage events" "jq -s -e 'map(.stage) | index(\"build\") != null and index(\"proof\") != null and index(\"land\") != null' $E/timeline.jsonl >/dev/null"
check "the reviewer defaults to Claude Opus at medium effort" "grep -q 'claude.*--model claude-opus-5-5 --effort medium' $T/cli.log"
check "the builder defaults to Codex Astra at medium effort" "grep -q 'codex.*-m gpt-6.3-astra.*model_reasoning_effort=\"medium\"' $T/cli.log"
check "the design reviewer runs the code quality lens on Claude Opus at medium effort" "grep -qF '$HOME/.claude/skills/thermo-nuclear-code-quality-review/SKILL.md' $T/prompt-feat-quality && ! grep ^claude $T/cli.log | grep -vFq -- '--effort medium' && grep -qF 'thermo-nuclear-review/SKILL.md' $T/prompt-feat-defects"

echo "== integration branch"
setup; sed_in .scratch/feat/issues/02-u.md 's/Blocked by:\*\* 01/Blocked by:** None/'
printf '# 04: fourth\n\n**Blocked by:** 01\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/04-x.md
git add -A; git commit -qm integration; run
check "two independent tickets and a dependent one land on main in one fast-forward" "[ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\$(st 04)\" = donedonedone ] && [ \$(git -C $T/proj reflog show main | grep -c 'Fast-forward') = 1 ] && [ \$(git -C $T/proj log --format=%s main | grep -c '^Build$') = 3 ]"
check "the dependent ticket's worktree contains its blocker's commits" "grep -q built-01.txt $T/seen-04"
check "the verification runs one time, on the integration branch, before any ticket is done" "[ \$(wc -l <$T/prove.log) = 1 ] && [ \"\$(cat $T/prove.log)\" = $T/work/proj/feat/set ] && ! grep -q done $T/status-at-prove"

setup; sed_in .scratch/feat/issues/02-u.md 's/Blocked by:\*\* 01/Blocked by:** None/'
echo base >shared.txt; git add -A; git commit -qm base
FAKE=pairconflict run
check "serial tickets share a session and start from integration" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
  grep -qx -- "--resume $(cat "$E/sessions/set") 02" "$T/sessions.log" && grep -q built-01 "$T/seen-02"
'

setup; sed_in .scratch/feat/issues/02-u.md 's/Blocked by:\*\* 01/Blocked by:** None/'
sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& ! { [ -f half-a ] \&\& [ -f half-b ] \&\& [[ "$(git branch --show-current)" = integration\/* ]]; }/'
git add -A; git commit -qm combo
FAKE=combo run
check "a merge that fails the fast check on the integration branch fails its ticket and lands nothing" "[ $rc -ne 0 ] && [ \$(git -C $T/proj rev-list --count main) = 2 ] && [ \"\$(st 01)\$(st 02)\" = ready-for-agentready-for-agent ] && [ \"\$(jq '[.[] | select(.state == \"failed\" and .stage == \"merge\")] | length' $E/stage.json)\" = 1 ] && [ \"\$(jq -r '.set // \"none\"' $E/stage.json)\" = none ] && [ \$(git -C $T/proj ls-tree --name-only integration/feat half-a half-b | wc -l) = 1 ]"

setup; printf '# 04: fourth\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/04-x.md
git add -A; git commit -qm crash
CRASH_TICKET=01 run
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "a failed ticket lands nothing and its dependent never starts" "[ $rc -ne 0 ] && [ \$(git -C $T/proj rev-list --count main) = 2 ] && [ \"\$(jq -r '.\"04\".state' $E/stage.json)\" = merged ] && [ \"\$(jq -r '.\"02\" // \"none\"' $E/stage.json)\" = none ] && [ ! -e $T/seen-02 ] && [ \"\$(st 04)\" = ready-for-agent ]"
check "status shows the merged ticket, the blocked one and the set" "[ $status_rc -eq 1 ] && grep -q '04 .*merged into integration/feat' $T/status.log && grep -q '02 .*blocked by 01 (failed)' $T/status.log && grep -q '^set: not started' $T/status.log"
(cd "$T/proj" && "${F[@]}" retry "$S" 01); retry_rc=$?; run
check "retry of the failed ticket lands all three without repeating the merged one" "[ $retry_rc -eq 0 ] && [ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\$(st 04)\" = donedonedone ] && [ \$(jq -s '[.[] | select(.ticket == \"04\" and .stage == \"merge\" and .outcome == \"passed\")] | length' $E/timeline.jsonl) = 1 ]"

echo "== scheduling and status"
setup; sed_in .scratch/feat/issues/02-u.md 's/Blocked by:\*\* 01/Blocked by:** None/'
printf '# 04: fourth\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/04-x.md
git add -A; git commit -qm parallel
rm -f "$T"/started-* "$T/release"
(cd "$T/proj" && BARRIER=1 "${F[@]}" run "$S") >"$T/parallel.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/started-01" ] && break; sleep 0.1; done
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "one builder serialises independent tickets" "[ -e $T/started-01 ] && [ ! -e $T/started-02 ] && [ ! -e $T/started-04 ]"
check "status shows running, ready and not for agent" "[ $status_rc -eq 3 ] && grep -q '01 .*running:' $T/status.log && grep -q '04 .*ready' $T/status.log && grep -q '03 .*not for agent' $T/status.log"
touch "$T/release"; wait "$runner" || true

check "the same session handles all three tickets and proof" '
  [ "$(cut -d" " -f2 "$T/sessions.log" | sort -u | wc -l)" -eq 1 ] &&
  [ "$(grep -c ^--resume "$T/sessions.log")" -eq 3 ] && [ "$(st 04)" = done ]
'

setup; FAKE=crash run; unset FAKE
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "failed ticket blocks its dependent in status" "[ $status_rc -eq 1 ] && grep -q '01 .*failed' $T/status.log && grep -q '02 .*blocked by 01' $T/status.log"
run
check "failed ticket does not restart on a later run" "[ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(st 02)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"

setup; mkdir -p "$E"; echo '*' >"$E/.gitignore"; printf '{"01":{"state":"running","stage":"build","round":0}}\n' >"$E/stage.json"
run
check "an unrecorded earlier exit fails without restarting" "[ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ] && [ \"\$(st 02)\" = ready-for-agent ]"

echo "== Claude usage limit"
setup; BUILDER=claude:builder-test:medium LIMIT_MARGIN_SECS=0 FAKE_LIMIT=1 run
check "a builder that hits the usage limit resumes its session after the reset and the set lands" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] && [ "$(tr "\n" " " <"$T/limit.log")" = "limited continued " ] &&
    id="$(cat "$E/sessions/set")" && [ "$(grep " 01$" "$T/sessions.log" | head -n 2)" = "$(printf -- "--session-id %s 01\n--resume %s 01" "$id" "$id")" ]
'
check "the build log keeps both attempts and the run log names the reset time" '
  [ "$(grep -c "\"subtype\":\"init\"" "$E/logs/01-build.log")" = 1 ] && grep -q rate_limit_event "$E/logs/01-build.log" &&
    [ "$(cat "$E/logs/01-build.md")" = ok ] && grep -q "hit the Claude usage limit; it resumes after .* A[E][SD]T" "$T/run.log"
'
setup; BUILDER=claude:builder-test:medium LIMIT_MARGIN_SECS=0 LIMIT_MAX_WAITS=2 FAKE_LIMIT=9 run
check "a limit that does not reset fails the ticket after the last wait" '
  [ "$rc" -ne 0 ] && [ "$(grep -c limited "$T/limit.log")" = 3 ] && [ "$(jq -r ".\"01\" | .state + \" \" + .stage" "$E/stage.json")" = "failed build" ]
'
setup; mkdir -p "$E"; echo '*' >"$E/.gitignore"; echo "$(( $(date +%s) + 3 ))" >"$E/limited"
(cd "$T/proj" && LIMIT_MARGIN_SECS=0 MEM_POLL_SECS=1 "${F[@]}" run "$S") >"$T/run.log" 2>&1 & runner=$!
sleep 1
(cd "$T/proj" && LIMIT_MARGIN_SECS=0 "${F[@]}" status "$S") >"$T/status.log" 2>&1
check "no job starts while the usage limit lasts, and status shows the wait" "[ ! -e $E/logs/01-build.log ] && grep -q 'waiting for the Claude usage limit to reset at .* A[E][SD]T' $T/status.log"
wait "$runner"; rc=$?
check "the run starts the work after the reset" "[ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ]"

echo "== interrupted ticket cleanup"
setup; rm -f "$T/nested-pid" "$T/nested-release" "$T/nested-escaped"
(cd "$T/proj" && NESTED=1 exec "${F[@]}" run "$S") >"$T/interrupted.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -s "$T/nested-pid" ] && break; sleep 0.1; done
nested_pid="$(cat "$T/nested-pid" 2>/dev/null)"
kill -TERM "$runner"; wait "$runner" || true
nested_state="$(ps -o stat= -p "${nested_pid:-0}" 2>/dev/null || true)"
touch "$T/nested-release"
check "stopping the factory terminates nested implementers before recording stopped" "[ -n '$nested_pid' ] && { [ -z '$nested_state' ] || [[ '$nested_state' = Z* ]]; } && [ \"\$(jq -r .status $E/run.json)\" = stopped ] && [ \"\$(jq -r '.\"01\".state // \"none\"' $E/stage.json)\" = none ]"
[ -z "$nested_pid" ] || kill -KILL "$nested_pid" 2>/dev/null || true

echo "== resume after interruption"
setup; rm -f "$T/review-started" "$T/review-release"
(cd "$T/proj" && REVIEW_BARRIER=1 exec "${F[@]}" run "$S") >"$T/interrupted-review.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/review-started" ] && break; sleep 0.1; done
kill -TERM "$runner"; wait "$runner" || true
run
check "interrupted review resumes without rebuilding" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \"\$(cat $T/cnt-feat-scope-claude-opus-5-5)\" = 2 ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Build$') = 2 ]"

echo "== Git killed after fast-forward"
setup; rm -f "$T/main-checked"
cat >.git/hooks/post-merge <<'X'
#!/usr/bin/env bash
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || exit 0
kill -KILL "$PPID"
X
chmod +x .git/hooks/post-merge
run
check "Git failure after moving main retains recovery and halts" "[ $rc -ne 0 ] && [ -f $T/proj/built-01.txt ] && [ \"\$(cat $E/landing | tr '\n' ' ')\" = '01 02 ' ] && [ -f $E/halt ] && [ ! -e $T/main-checked ] && [ \"\$(jq -r '.set.reason' $E/stage.json)\" = 'Git stopped during landing; main may have changed' ] && [ \"\$(st 01)\$(st 02)\" = ready-for-agentready-for-agent ]"

echo "== interruption during landing"
setup; rm -f "$T/landing-check" "$T/landing-release"
insert_at .claude/skills/v/verify.sh 3 'if [ -n "${LAND_BARRIER:-}" ] && [ -n "$landed" ]; then touch "$FAKE_STATE/landing-check"; while [ ! -e "$FAKE_STATE/landing-release" ]; do sleep 0.1; done; fi'
git add -A; git commit -qm barrier
(cd "$T/proj" && LAND_BARRIER=1 exec "${F[@]}" run "$S") >"$T/landing-interrupt.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/landing-check" ] && break; sleep 0.1; done
kill -TERM "$runner"; wait "$runner" || true
check "interruption during main check halts and records the set failure" "[ -f $E/halt ] && [ \"\$(jq -r '.set.state' $E/stage.json)\" = failed ] && [ \"\$(jq -r .halted $E/run.json)\" = true ]"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
check "retry of the set retires the unfinished landing record" "[ $retry_rc -eq 0 ] && [ ! -e $E/landing ] && [ ! -e $E/halt ]"
run
check "retry completes an interrupted landing without rebuilding" "[ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Build$') = 2 ]"
setup; rm -f "$T/landing-check" "$T/landing-release" "$T/landing-pid"
insert_at .claude/skills/v/verify.sh 3 'if [ -n "${LAND_BARRIER:-}" ] && [ -n "$landed" ]; then echo "$BASHPID" >"$FAKE_STATE/landing-pid"; touch "$FAKE_STATE/landing-check"; while [ ! -e "$FAKE_STATE/landing-release" ]; do sleep 0.1; done; fi'
git add -A; git commit -qm barrier
(cd "$T/proj" && LAND_BARRIER=1 exec "${F[@]}" run "$S") >"$T/landing-killed.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -s "$T/landing-pid" ] && break; sleep 0.1; done
landing_pid="$(cat "$T/landing-pid" 2>/dev/null)"
landing_group="$(ps -o pgid= -p "${landing_pid:-0}" | tr -d ' ')"
[ -z "$landing_group" ] || kill -KILL -- "-$landing_group" 2>/dev/null || true
wait "$runner"; runner_rc=$?
check "unexpected set job exit during main check halts the set" "[ -n '$landing_group' ] && [ $runner_rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(jq -r '.set.state' $E/stage.json)\" = failed ] && [ \"\$(st 02)\" = ready-for-agent ] && [ \"\$(jq -r .halted $E/run.json)\" = true ]"
setup; rm -f "$T/status-committed" "$T/status-release"
printf '#!/usr/bin/env bash\nif [ "$(git log -1 --format=%%s)" = "Mark tickets 01 02 done" ]; then touch "$FAKE_STATE/status-committed"; while [ ! -e "$FAKE_STATE/status-release" ]; do sleep 0.1; done; fi\n' >.git/hooks/post-commit
chmod +x .git/hooks/post-commit
(cd "$T/proj" && exec "${F[@]}" run "$S") >"$T/status-interrupt.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/status-committed" ] && break; sleep 0.1; done
kill -TERM "$runner"; wait "$runner" || true
check "interruption after status commit halts with worktrees retained" "[ -f $E/halt ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && [ -d $T/work/proj/feat/01 ] && [ -d $T/work/proj/feat/set ]"
(cd "$T/proj" && "${F[@]}" retry "$S" set); run
check "retry cleans up the completed landing" "[ $rc -eq 0 ] && [ ! -d $T/work/proj/feat/01 ] && [ ! -d $T/work/proj/feat/set ] && [ -z \"\$(git -C $T/proj branch --list 'ticket/*' 'integration/*')\" ] && [ \"\$(jq -r 'keys | length' $E/stage.json)\" = 0 ]"
git -C "$T/proj" worktree add -q -b ticket/feat-01 "$T/work/proj/feat/01" main
echo 01 >"$E/landing"
run
check "startup finishes cleanup of a completed landing" "[ $rc -eq 0 ] && [ ! -d $T/work/proj/feat/01 ] && [ ! -e $E/landing ] && ! git -C $T/proj show-ref --verify --quiet refs/heads/ticket/feat-01"
run
check "completed landing cleanup can be repeated" "[ $rc -eq 0 ] && [ ! -e $E/landing ] && [ \"\$(st 01)\" = done ]"

echo "== worktree cleanup"
# The main check after the fast-forward leaves work in ticket 01's worktree, so cleanup finds it dirty.
setup
insert_at .claude/skills/v/verify.sh 3 '[ -z "${DIRTY_WT:-}" ] || [ -z "$landed" ] || echo wip >"$DIRTY_WT/wip.txt"'
git add -A; git commit -qm dirty
DIRTY_WT="$T/work/proj/feat/01" run
check "landing keeps a ticket worktree with uncommitted changes and names it" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
  [ -f "$T/work/proj/feat/01/wip.txt" ] && git -C "$T/proj" show-ref --verify --quiet refs/heads/ticket/feat-01 &&
  grep -qF "kept $T/work/proj/feat/01: it has uncommitted changes" "$T/run.log"
'
check "landing removes the clean worktrees and merged branches beside the kept one" '
  [ ! -d "$T/work/proj/feat/02" ] && [ ! -d "$T/work/proj/feat/set" ] &&
  [ "$(git -C "$T/proj" branch --format="%(refname:short)" --list "ticket/*" "integration/*")" = ticket/feat-01 ]
'
run
check "a repeated cleanup still keeps the dirty worktree" '
  [ "$rc" -eq 0 ] && [ -f "$T/work/proj/feat/01/wip.txt" ] && git -C "$T/proj" show-ref --verify --quiet refs/heads/ticket/feat-01
'
setup; FAKE=verifyfail run
check "a failed set keeps every ticket worktree and branch" '
  [ "$rc" -ne 0 ] && [ "$(jq -r .set.state "$E/stage.json")" = failed ] &&
  [ -d "$T/work/proj/feat/01" ] && [ -d "$T/work/proj/feat/02" ] && [ -d "$T/work/proj/feat/set" ] &&
  [ "$(git -C "$T/proj" branch --list "ticket/*" "integration/*" | wc -l)" -eq 3 ]
'

echo "== heartbeat after a killed factory"
setup; rm -f "$T/nested-pid" "$T/nested-release" "$T/heartbeat-pid" "$T/heartbeat-release"
(cd "$T/proj" && NESTED=1 HB_CAPTURE=barrier exec "${F[@]}" run "$S") >"$T/killed-factory.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -s "$T/nested-pid" ] && [ -s "$T/heartbeat-pid" ] && break; sleep 0.1; done
nested_pid="$(cat "$T/nested-pid" 2>/dev/null)"
ticket_group="$(ps -o pgid= -p "${nested_pid:-0}" | tr -d ' ')"
kill -KILL "$runner"; wait "$runner" 2>/dev/null || true
touch "$T/heartbeat-release"
heartbeat_pid="$(cat "$T/heartbeat-pid" 2>/dev/null)"
for _ in $(seq 100); do heartbeat_state="$(ps -o stat= -p "${heartbeat_pid:-0}" 2>/dev/null || true)"; { [ -z "$heartbeat_state" ] || [[ "$heartbeat_state" = Z* ]]; } && break; sleep 0.1; done
heartbeat_after_kill="$(cat "$E/heartbeat")"
check "heartbeat writer stops after the factory is killed" "[ -n '$heartbeat_pid' ] && { [ -z '$heartbeat_state' ] || [[ '$heartbeat_state' = Z* ]]; } && [ \"\$(cat $E/heartbeat)\" = '$heartbeat_after_kill' ]"
[ -z "$ticket_group" ] || kill -KILL -- "-$ticket_group" 2>/dev/null || true

echo "== unexpected ticket shell exit"
setup; rm -f "$T/nested-pid" "$T/nested-release" "$T/nested-escaped"
(cd "$T/proj" && NESTED=1 exec "${F[@]}" run "$S") >"$T/unexpected.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -s "$T/nested-pid" ] && break; sleep 0.1; done
nested_pid="$(cat "$T/nested-pid" 2>/dev/null)"
ticket_pid="$(ps -o pgid= -p "${nested_pid:-0}" | tr -d ' ')"
[ -z "$ticket_pid" ] || kill -KILL "$ticket_pid" 2>/dev/null || true
wait "$runner"; runner_rc=$?
nested_state="$(ps -o stat= -p "${nested_pid:-0}" 2>/dev/null || true)"
check "unexpected ticket exit terminates nested implementers before stopping" "[ -n '$nested_pid' ] && [ -n '$ticket_pid' ] && [ $runner_rc -ne 0 ] && { [ -z '$nested_state' ] || [[ '$nested_state' = Z* ]]; } && [ \"\$(jq -r .status $E/run.json)\" = stopped ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"
[ -z "$nested_pid" ] || kill -KILL "$nested_pid" 2>/dev/null || true

echo "== heartbeat failures"
unset FAKE
setup; HBFAIL=always run
check "initial heartbeat failure refuses the run" "[ $rc -ne 0 ] && grep -q 'cannot write the heartbeat' $T/run.log && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r .status $E/run.json)\" = stopped ]"
rm -f "$T/hb1" "$T/hbfailed"; setup; HBFAIL=later SLOW=1 run
check "later heartbeat failure fails the run before landing" "[ $rc -ne 0 ] && [ \"\$(st 01)\" != done ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"
rm -f "$T/hb1" "$T/hbfailed" "$T/hbtrip"
setup; HBFAIL=trip TRIPHB=1 run
check "heartbeat failure during landing halts the set" "[ $rc -ne 0 ] && [ \"\$(jq -r .halted $E/run.json)\" = true ] && [ -f $E/halt ] && [ \"\$(jq -r '.set.state' $E/stage.json)\" = failed ]"
rm -f "$T/hbtrip"

echo "== verify skill at the repository root"
setup; git rm -q -r --cached .claude >/dev/null; mv .claude/skills/v/verify.sh verify.sh; mv .claude/skills/v/SKILL.md SKILL.md; rm -rf .claude
echo "VERIFY_SKILL=$T/proj" >.factory.env; git add -A; git commit -qm rootskill
run
check "root skill runs the worktree's own verify.sh" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"
setup; git rm -q -r --cached .claude >/dev/null; mv .claude/skills/v/verify.sh verify.sh; mv .claude/skills/v/SKILL.md SKILL.md; rm -rf .claude
echo "VERIFY_SKILL=$T/proj" >.factory.env; git add -A; git commit -qm rootskill
FAKE=breakverify run; unset FAKE
check "root skill: a branch that breaks verify.sh never reaches main" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \$(git -C $T/proj rev-list --count main) = 2 ]"

M=claude-opus-5-5
CHECK_RULES="For each required finding in your report, say if it is fixed or if the fixer's reason holds. A defect that the fix made is a required finding. Any other new finding is optional."
setup; CLAUDE_EARLY_RESULT=1 run
check "a Claude agent resumed by a late background task is judged by its last result" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] && [ "$(grep -c "^VERDICT:" "$E/logs/set-lenses/000001/r1-thermo-nuclear-code-quality-review.md")" -eq 1 ]
'

echo "== lens rounds"
setup
(cd "$T/proj" && LENS_BARRIER=1 exec "${F[@]}" run "$S") >"$T/run.log" 2>&1 & runner=$!
for _ in $(seq 100); do
  [ -f "$T/lens-started-scope" ] && [ -f "$T/lens-started-defects" ] && [ -f "$T/lens-started-quality" ] && [ -f "$T/lens-started-performance" ] && [ -f "$T/lens-started-tests" ] && break
  kill -0 "$runner" 2>/dev/null || break
  sleep 0.05
done
status="$(cd "$T/proj" && "${F[@]}" status "$S")"; status_rc=$?
check "all five set lenses start on the same commit before verification" "[ -f $T/lens-started-tests ] && [ -f $T/lens-started-scope ] && [ -f $T/lens-started-defects ] && [ -f $T/lens-started-quality ] && [ -f $T/lens-started-performance ] && [ \$(sort -u $T/head-feat-* | wc -l) = 1 ] && [ ! -e $T/prove.log ]"
check "running set status shows the lens round" "[ $status_rc = 3 ] && grep -qFx 'set: running: lenses, round 1' <<<'$status'"
touch "$T/lens-release"; wait "$runner"; rc=$?
check "clean lenses allow verification and landing" "[ $rc = 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && jq -se 'map(select(.ticket == \"set\" and .outcome != \"started\")) | .[0] | .stage == \"lenses\" and .round == 1 and .outcome == \"clean\"' $E/timeline.jsonl >/dev/null"

check "each lens gets the specified skill and the full-set prompt" '
  (for pair in scope:code-review defects:thermo-nuclear-review quality:thermo-nuclear-code-quality-review performance:performance-optimization tests:principle-test-behavior-not-implementation; do
    ref="$HOME/.claude/skills/${pair#*:}/SKILL.md"
    grep -qFx "Use $ref to review git diff main...HEAD." "$T/prompt-feat-${pair%:*}" || exit 1
    grep -qF "Approved fixture" "$T/prompt-feat-${pair%:*}" || exit 1
  done) &&
    grep -qF "representative workloads" "$T/prompt-feat-performance" &&
    grep -qFx "Review the tests in the diff. No tautological test." "$T/prompt-feat-tests" &&
    grep -qF "VERDICT: NITS" "$T/prompt-feat-scope"
'

echo "== set fixes"
setup; NO_COMPACT=1 run
check "an unconfirmed checkpoint warns without repeating work or losing the builder" '
  [ "$rc" -eq 0 ] && grep -q "compaction unconfirmed" "$T/run.log" &&
  grep -q "^provider=codex elapsed_ms=" "$E/logs/01-build.compact" &&
  [ "$(cut -d" " -f1 "$T/checkpoints" | sort -u)" = "$(cat "$E/sessions/set")" ] &&
  [ "$(wc -l <"$T/checkpoints")" -eq 3 ]
'
setup; BUILDER=claude:claude-opus-5-5:medium run
check "the factory keeps nested agent tools out of its workers" '
  ! grep "^claude " "$T/cli.log" | grep -vq -- "--disallowedTools Agent Task"
'
check "Claude compacts the same builder after each build and proof" '
  [ "$rc" -eq 0 ] && id="$(cat "$E/sessions/set")" &&
  [ "$(cat "$T/checkpoints")" = "$(printf "%s 01\n%s 02\n%s set" "$id" "$id" "$id")" ] &&
  grep -qx compacted "$E/logs/set-proof.compact"
'
setup; RV="feat-scope/$M/1=SAME feat-scope/$M/2=SAME" run
check "a repeated report sends the previous evidence back for diagnosis" '
  [ "$rc" -eq 0 ] && grep -Fq "Compare $E/logs/set-lenses/000001/r1-code-review.md and the builder" "$T/prompt-set-fix"
'
setup; RV="feat-scope/$M/1=FINDINGS feat-performance/$M/1=FINDINGS feat-scope/$M/2=FINDINGS" run
d="$E/logs/set-lenses"
check "one set session fixes the reports with findings and runs the proof, and only the lenses with a finding check each fix" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(grep -c "^Fix every required finding" "$T/prompt-set-fix")" -eq 2 ] && [ ! -e "$T/prompt-set-ruling" ] &&
    grep -qFx "Fix every required finding in $d/000001/r1-code-review.md, $d/000001/r1-performance-optimization.md." "$T/prompt-set-fix" &&
    grep -qFx "Fix every required finding in $d/000002/r2-code-review.md." "$T/prompt-set-fix" &&
    id="$(cat "$E/sessions/set")" && [ "$(grep " set$" "$T/sessions.log")" = "$(printf -- "--resume %s set\n--resume %s set\n--resume %s set" "$id" "$id" "$id")" ] &&
    [ "$(sort -u "$T/head-feat-scope" | wc -l)" -eq 3 ] && [ "$(wc -l <"$T/head-feat-performance")" -eq 2 ] &&
    [ "$(wc -l <"$T/head-feat-defects")" -eq 1 ] && [ "$(wc -l <"$T/head-feat-quality")" -eq 1 ] &&
    grep -qF "Your last report is $d/000001/r1-performance-optimization.md." "$T/prompt-feat-performance" &&
    grep -qF "Compare $(sed -n 1p "$T/head-feat-scope") with HEAD" "$T/prompt-feat-performance"
'

check "builds and fixes use Poteto workers with approved scope" '
  (for p in "$T/prompt-set-fix" "$T/prompt-01-build"; do
    grep -qF "$HOME/.agents/skills/poteto-mode/worker.md" "$p" &&
    grep -qF "$HOME/.agents/skills/poteto-mode/SKILL.md" "$p" &&
    ! grep -qi "tdd" "$p" &&
    grep -qF "Approved fixture" "$p" || exit 1
  done)
'
check "Codex compacts each build, fix and proof once without compacting reviewers or clean merges" '
  [ "$(cut -d" " -f1 "$T/checkpoints" | sort -u)" = "$(cat "$E/sessions/set")" ] &&
  [ "$(wc -l <"$T/checkpoints")" -eq 5 ] &&
  (for f in "$E/logs/"{01-build,02-build,set-proof} "$d/"{000001,000002}/fix; do
    grep -qx compacted "$f.compact" || exit 1
  done)
'
check "long stages have a 100k auto-compaction fallback" '
  [ "$(sort -u "$T/compact.log")" = 100000 ] && ! grep "^codex " "$T/cli.log" | grep -vq "model_auto_compact_token_limit=100000"
'
check "fixes resume on the builder model by default" "[ \"\$(grep -c 'codex exec resume .* -m gpt-6.3-astra ' $T/cli.log)\" -ge 2 ]"

setup; FIX_REPLY="Finding 1 is wrong: the spec allows it." RV="feat-scope/$M/1=FINDINGS" run
check "the reason that a fixer gives for a finding it does not fix reaches the next round" '
  [ "$rc" -eq 0 ] && grep -qFx "Finding 1 is wrong: the spec allows it." "$E/logs/set-lenses/000001/fix.md" &&
    grep -qF "The fixer'"'"'s answer is $E/logs/set-lenses/000001/fix.md." "$T/prompt-feat-scope"
'
setup; RV="feat-scope/$M/1=FINDINGS" NO_FIX_COMMIT=1 run
check "a fixer must commit its changes" "[ $rc -ne 0 ] && jq -r '.set.reason' $E/stage.json | grep -q 'fixer made no commit'"
setup; RV="feat-scope/$M/1=FINDINGS feat-scope/$M/2=CRASH" run
rm -f "$E/sessions/set"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
RV="feat-scope/$M/3=FINDINGS" run
check "a retry with no saved set session gives the new fix session the earlier rounds" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] &&
    grep -qF "Compare the reports and replies in $E/logs" "$T/prompt-set-fix"
'

for change in unchanged missing advanced; do
  setup; RV="feat-scope/$M/1=FINDINGS feat-scope/$M/2=CRASH" run
  # Simulate a stop between a checked fix and the next lens round.
  rm -rf "$E/logs/set-lenses/000002"
  expected=5
  case "$change" in
    unchanged) expected=1 ;;
    missing) rm "$E/logs/set-lenses/000001/r1-performance-optimization."{log,md} ;;
    advanced) echo advance >advanced; git add advanced; git commit -qm advance ;;
  esac
  "${F[@]}" retry "$S" set; run
  check "retry with $change evidence schedules $expected lenses" '
    [ "$rc" -eq 0 ] && [ "$(find "$E/logs/set-lenses/000002" -name "r2-*.md" | wc -l)" -eq "$expected" ]
  '
done
setup; FAKE=verifyfail RV="feat-performance/$M/1=FINDINGS" run
(cd "$T/proj" && "${F[@]}" retry "$S" set)
(cd "$T/proj" && echo retry >retry.txt && git add retry.txt && git commit -qm "Advance main before retry")
run
check "a retry on a different commit gives the reviewers the earlier reports with findings, and lands no ruling" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    grep -qF "Earlier rounds: $E/logs/set-lenses/000001/r1-performance-optimization.md, $E/logs/set-lenses/000001/fix.md." "$T/prompt-feat-performance" &&
    [ ! -e "$T/proj/$S/rulings" ]
'


for action in NOVERDICT EXTRA DUPLICATE EDIT COMMIT SWITCH DETACH CRASH; do
  setup; RV="feat-performance/$M/1=$action" run
  status="$(cd "$T/proj" && "${F[@]}" status "$S")"; status_rc=$?
  check "lens $action fails the set before verification or landing" '
    [ "$rc" -ne 0 ] && [ "$status_rc" -eq 1 ] && [ "$(st 01)$(st 02)" = ready-for-agentready-for-agent ] &&
      [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] && [ ! -e "$T/prove.log" ] &&
      grep -q "^set: failed at lenses, round 1:" <<<"$status"
  '
done
setup; RV="$(for r in $(seq 1 15); do printf 'feat-quality/claude-opus-5-5/%s=FINDINGS ' "$r"; done)" run
check "15 lens rounds without agreement leave main and tickets untouched" '
  [ "$rc" -ne 0 ] && [ "$(st 01)$(st 02)" = ready-for-agentready-for-agent ] &&
    [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] && [ ! -e "$T/prove.log" ] &&
    jq -e ".set | .stage == \"lenses\" and .state == \"failed\" and .round == 15" "$E/stage.json" >/dev/null &&
    [ "$(grep -c "^Fix every required finding" "$T/prompt-set-fix")" -eq 14 ]
'

setup
mv "$HOME/.claude/skills/performance-optimization/SKILL.md" "$T/performance-skill"
run
check "preflight reports the missing reviewer lens skill before any work starts" '
  [ "$rc" -ne 0 ] && grep -q "lens skill.*performance-optimization.*claude" "$T/run.log" &&
    [ ! -e "$E" ] && [ ! -e "$T/cli.log" ]
'
mv "$T/performance-skill" "$HOME/.claude/skills/performance-optimization/SKILL.md"
setup
mv "$HOME/.claude/skills/principle-test-behavior-not-implementation/SKILL.md" "$T/tests-skill"
run
check "preflight reports the missing tests lens skill before any work starts" '
  [ "$rc" -ne 0 ] && grep -q "lens skill.*principle-test-behavior-not-implementation.*claude" "$T/run.log" &&
    [ ! -e "$E" ] && [ ! -e "$T/cli.log" ]
'
mv "$T/tests-skill" "$HOME/.claude/skills/principle-test-behavior-not-implementation/SKILL.md"

echo "== roles"
setup; BUILDER=claude:builder-test:low REVIEWER=claude:reviewer-test:high DESIGN_REVIEWER=codex:design-test:medium JUDGE=codex:judge-test:high FAKE=conflict run
check "role overrides choose the CLI, model and effort" "grep -q 'codex.*-m judge-test.*model_reasoning_effort=\"high\"' $T/cli.log && grep -q 'codex.*-m design-test.*model_reasoning_effort=\"medium\"' $T/cli.log && grep -q 'claude.*--model builder-test --effort low' $T/cli.log && grep -q 'claude.*--model reviewer-test --effort high' $T/cli.log && [ \"\$(st 01)\" = done ]"
check "the builder resolves the merge conflict and tests only the conflicted files" "grep -q 'claude.*--model builder-test --effort low' $T/cli.log && grep -qF 'Run only the tests for the files that had conflicts.' $T/prompt-set-merge"
check "the set session starts at a conflict with main and runs the proof" '
  id="$(cat "$E/sessions/set")" && [ "$(grep " set$" "$T/sessions.log")" = "$(printf -- "--resume %s set\n--resume %s set" "$id" "$id")" ]
'
check "a Claude reviewer gets skill file paths" "grep -qF '$HOME/.claude/skills/code-review/SKILL.md' $T/prompt-feat-scope && grep -qF 'thermo-nuclear-code-quality-review/SKILL.md' $T/prompt-feat-quality"
setup; BUILDER=codex:builder-test:low RV="feat-scope/$M/1=FINDINGS feat-scope/$M/2=FINDINGS" run
check "a Codex builder session is resumed for a fix" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && id="$(cat "$E/sessions/set")" && [ "${id#codex-}" != "$id" ] &&
    grep -q "^codex exec resume .*-m builder-test .* $id -o $E/logs/set-lenses/000002/fix.md -$" "$T/cli.log"
'

echo "== fresh build repairs a failing base check"
setup; touch base-bad; sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& [ ! -f base-bad ]/'
git add -A; git commit -qm broken-base
REPAIR_BASE=1 run
check "fresh implementer can repair a failing base check" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"
for reuse in branch worktree; do
  setup; touch base-bad; sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& [ ! -f base-bad ]/'
  git add -A; git commit -qm broken-base
  git branch ticket/feat-01
  if [ "$reuse" = worktree ]; then mkdir -p "$T/work/proj/feat"; git worktree add -q "$T/work/proj/feat/01" ticket/feat-01; fi
  REPAIR_BASE=1 run
  check "unbuilt reused $reuse can repair a failing base check" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"
done
setup; mkdir -p "$T/work/proj/feat"; git worktree add -q -b ticket/feat-01 "$T/work/proj/feat/01"
touch "$T/work/proj/feat/01/stray"; run
check "unbuilt reused worktree must be clean before implementation" "[ $rc -ne 0 ] && [ \"\$(jq -r '.\"01\".reason' $E/stage.json)\" != 'check failed' ] && [ ! -f $T/cli.log ]"
setup; mkdir -p "$T/work/proj/feat"; git worktree add -q -b ticket/feat-01 "$T/work/proj/feat/01"
(cd "$T/work/proj/feat/01" && touch bad && git add bad && git commit -qm broken-build)
run
check "reused branch with commits must pass the check before review" "[ $rc -ne 0 ] && [ \"\$(jq -r '.\"01\".reason' $E/stage.json)\" = 'check failed' ] && [ ! -f $T/cli.log ]"

echo "== failures"
for FAKE in nocommit dirty badcheck crash; do
  export FAKE; setup; run
  check "$FAKE: fails, ticket not done, main untouched" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \$(git -C $T/proj rev-list --count main) = 1 ]"
  check "$FAKE: snapshot says failed with a reason" "[ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ] && [ -n \"\$(jq -r '.\"01\".reason // empty' $E/stage.json)\" ]"
  check "$FAKE: snapshot names a log file" "[ -n \"\$(jq -r '.\"01\".log // empty' $E/stage.json)\" ]"
done
unset FAKE
echo "== check that dirties the worktree"; setup; CHECKDIRT=1 run
check "late untracked file fails the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"

echo "== check that dirties main"; setup; MAINDIRT=1 run
check "dirty main after landing check fails and halts" "[ $rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.set.state' $E/stage.json)\" = failed ]"

echo "== landing failure is reported"; setup
printf '#!/bin/sh\ngit diff --cached --name-only | grep -q "^.scratch/feat/issues/01-" && exit 1\nexit 0\n' >.git/hooks/pre-commit; chmod +x .git/hooks/pre-commit; run
check "rejected status commit fails the run and halts" "[ $rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(jq -r '.set.state' $E/stage.json)\" = failed ]"

check "a rejected landing commit leaves ticket statuses consistent with main" '
  [ "$(st 01)$(st 02)" = ready-for-agentready-for-agent ] &&
  [ -z "$(git -C "$T/proj" status --porcelain)" ] &&
  [ -d "$T/work/proj/feat/set" ]
'
rm "$T/proj/.git/hooks/pre-commit"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "retry finishes the rejected status commit without rebuilding or repeating verification" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] &&
  [ "$(st 01)$(st 02)" = donedone ] &&
  [ "$(wc -l <"$T/full-test.log")" -eq 1 ] &&
  [ "$(git -C "$T/proj" log --format=%s | grep -c "^Build$")" -eq 2 ]
'

setup; FAKE=switchmain run
check "landing refuses a checkout that leaves main during proof" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
  [ "$(git -C "$T/proj" rev-parse main)" = "$(git -C "$T/proj" rev-parse side)" ] &&
  [ "$(jq -r .set.reason "$E/stage.json")" = "main is no longer checked out" ]
'

echo "== worktree creation fails"; setup; git worktree add -q -b ticket/feat-01 "$T/occupied"; run; git worktree remove --force "$T/occupied"
check "failure keeps git's output in a log named by the snapshot" "[ $rc -ne 0 ] && [ -s \"\$(jq -r '.\"01\".log' $E/stage.json)\" ]"

echo "== two ticket sets at once"; setup
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md; cp .scratch/feat/{scope.md,approved-scope} .scratch/other/
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
git add -A; git commit -qm other; git branch ticket/feat-01
run .scratch/other
check "another set's ticket 01 does not collide" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md"

echo "== no commits message"; export FAKE=nocommit; setup; run; unset FAKE
check "reason names the missing commits" "jq -r '.\"01\".reason' $E/stage.json | grep -q 'no commits'"
unset FAKE

echo "== final proof"
setup; run
check "Opus and Astra interrogate in separate sessions" '
  [ "$(cat "$T/model-seat-1")" = "claude claude-opus-5-5" ] &&
  [ "$(cat "$T/model-seat-2")" = "codex gpt-6.3-astra" ] &&
  grep -q "^codex exec .*seat-2.md" "$T/cli.log" && ! grep -q "^codex exec resume .*seat-2.md" "$T/cli.log"
'
check "a clean proof lands the judge's report verbatim with the ticket status" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  report="$(git -C "$T/proj" diff-tree --no-commit-id --name-only -r main -- "$S/interrogate/")" &&
  [ -n "$report" ] &&
  [ "$(git -C "$T/proj" show "main:$report")" = "$(printf "## Findings\n\nNo verified findings.\n\n## Dropped\n\nThe second seat could not reproduce the issue.")" ]
'
check "the proof worker tests before the judge receives the two-worker foreground prompt" '
  [ "$(wc -l <"$T/prove.log")" -eq 1 ] &&
  [ "$(wc -l <"$T/full-test.log")" -eq 1 ] &&
  cmp -s "$T/full-test.log" "$T/interrogate.log" &&
  grep -qF ".claude/skills/v/verify.sh test in full" "$T/prompt-set-proof" &&
  grep -qF "performance-optimization/SKILL.md" "$T/prompt-set-proof" &&
  grep -qFx "Read $HOME/.claude/skills/interrogate/SKILL.md and follow it. It uses $HOME/.claude/skills/arena/SKILL.md." "$T/prompt-set-interrogate" &&
  grep -qF "git diff main...HEAD" "$T/prompt-set-interrogate" &&
  grep -qF "_seat " "$T/prompt-set-interrogate" &&
  grep -qF "$E/logs/set-proof/*/interrogate.md" "$T/prompt-set-interrogate" &&
  grep -q "^claude .*--model claude-opus-5-5 --effort medium" "$T/cli.log" &&
  [ "$(tail -n 1 "$T/prompt-set-interrogate")" = "Change no file in this worktree. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS." ]
'

setup; INTERROGATE=findings run
check "a kept finding reaches the fixer directly and its report lands with the clean report" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  grep -qF "Review your diff against each finding" "$T/prompt-set-fix" &&
  grep -qFx "Fix every required finding in $E/logs/set-proof/000001/interrogate.md." "$T/prompt-set-fix" &&
  [ "$(cat "$T/proj/proof-output.txt")" = fixed ] &&
  grep -qFx "Verified defect: missing output." "$T/proj/$S/interrogate/000001.md" &&
  grep -qFx "The second seat could not reproduce the issue." "$T/proj/$S/interrogate/000001.md" &&
  [ -f "$T/proj/$S/interrogate/000002.md" ] &&
  [ "$(git -C "$T/proj" worktree list | wc -l)" -eq 1 ] &&
  [ "$(cat "$T/proof-seats")" = "$T/work/proj/feat/seats/000001" ] && [ ! -e "$T/work/proj/feat/seats" ]
'
check "a proof fix sends the changed commit through every lens and full test before it lands" '
  [ "$(wc -l <"$T/full-test.log")" -eq 2 ] &&
  [ "$(sort -u "$T/full-test.log" | wc -l)" -eq 2 ] &&
  for skill in scope defects quality performance; do
    cmp -s "$T/full-test.log" "$T/head-feat-$skill" || exit 1
  done
'
setup; VERIFY_FIX=1 run
check "a verification commit returns to every lens before interrogate, and the lenses review only its diff" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(wc -l <"$T/prove.log")" -eq 1 ] &&
  [ "$(wc -l <"$T/full-test.log")" -eq 2 ] &&
  [ "$(wc -l <"$T/interrogate.log")" -eq 1 ] &&
  [ "$(cat "$T/interrogate.log")" = "$(git -C "$T/proj" rev-parse main^)" ] &&
  for skill in scope defects quality performance; do
    cmp -s "$T/full-test.log" "$T/head-feat-$skill" || exit 1
  done &&
  ls "$E"/logs/set-lenses/000002/r2-code-review.* >/dev/null 2>&1 && ! ls "$E"/logs/set-lenses/000002/r1-* >/dev/null 2>&1 &&
  passed="$(sed -n 1p "$T/head-feat-scope")" &&
  for skill in scope defects quality performance; do
    [ "$(grep -c "to review git diff main\.\.\.HEAD\." "$T/prompt-feat-$skill")" -eq 1 ] &&
    grep -qF "to review git diff $passed..HEAD." "$T/prompt-feat-$skill" || exit 1
  done &&
  [ "$(jq -rs "map(select(.ticket == \"set\" and .stage == \"lenses\" and .outcome == \"clean\") | .round) | join(\" \")" "$E/timeline.jsonl")" = "1 2" ]
'
setup; VERIFY_FIX=scratch run
check "a proof commit that changes only .scratch lands without another lens round" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(wc -l <"$T/head-feat-scope")" -eq 1 ] && [ "$(wc -l <"$T/full-test.log")" -eq 1 ] &&
  [ ! -e "$E/logs/set-lenses/000002" ] &&
  git -C "$T/proj" cat-file -e main:.scratch/feat/evidence/proof.txt
'
setup; VERIFY_FIX=detached run
check "a verification commit outside the integration branch stops proof" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
  [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] &&
  [ ! -e "$T/prompt-set-interrogate" ] &&
  [ "$(jq -r .set.reason "$E/stage.json")" = "agent left branch integration/feat" ]
'
setup; INTERROGATE=fail run
check "a failed parent leaves main alone and records failure at proof" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
  [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] &&
  [ "$(jq -r .set.stage "$E/stage.json")" = proof ] &&
  [ -d "$(cat "$T/proof-seats")/seat-1" ]
'
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "retry removes stranded seats and reuses verification of the same commit" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(wc -l <"$T/full-test.log")" -eq 1 ] &&
  [ "$(git -C "$T/proj" worktree list | wc -l)" -eq 1 ] &&
  [ "$(cat "$T/proof-seats")" = "$T/work/proj/feat/seats/000001" ] && [ ! -e "$T/work/proj/feat/seats" ]
'
setup; INTERROGATE=incomplete run
check "a clean judge cannot land without both completed seats" '
  [ "$rc" -ne 0 ] && grep -q "seat 2 did not complete" "$E/stage.json" && [ "$(st 01)" != done ]
'
setup; FAKE_LIMIT=1 LIMIT_TARGET=seat-1 LIMIT_MARGIN_SECS=0 LIMIT_IN=1 run
check "a proof seat waits out Claude limits through the shared runner" '
  [ "$rc" -eq 0 ] && grep -q limited "$T/limit.log" && [ -s "$E/logs/set-proof/000001/seats/seat-1.passed" ]
'
setup; INTERROGATE=missing run
check "a clean verdict with no report leaves main unchanged" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
  [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] &&
  [ "$(jq -r .set.reason "$E/stage.json")" = "interrogate did not write a report" ]
'
setup
mv "$HOME/.agents/skills/poteto-mode/SKILL.md" "$T/fix-skill"
run
mv "$T/fix-skill" "$HOME/.agents/skills/poteto-mode/SKILL.md"
check "preflight rejects a missing poteto-mode skill on the builder host" '
  [ "$rc" -ne 0 ] && grep -q "missing poteto-mode skill for codex" "$T/run.log" && [ ! -e "$T/cli.log" ]
'
for skill in interrogate arena; do
  setup
  skill_file="$HOME/.claude/skills/$skill/SKILL.md"
  mv "$skill_file" "$skill_file.disabled"
  run
  mv "$skill_file.disabled" "$skill_file"
  check "preflight rejects a missing $skill skill on the judge host" '
    [ "$rc" -ne 0 ] && grep -q "missing $skill skill .*claude" "$T/run.log" && [ ! -e "$T/cli.log" ]
  '
done

echo "== every session stays findable"
setup; FAKE=crash run; unset FAKE
check "first nonzero exit retains the confirmed builder ID" '
  [ "$rc" -ne 0 ] && grep -qx "session id: $(cat "$E/sessions/set")" "$E/logs/01-build.log"
'
rm -f "$E/sessions/set"
echo "$E/logs/01-build.log" >"$E/sessions/set.pending"
(cd "$T/proj" && "${F[@]}" retry "$S" 01); run
check "a killed first turn recovers the session from its pending log" '
  grep -qx -- "--resume $(sed -n "s/^session id: //p" "$E/logs/01-build.log") 01" "$T/sessions.log"
'
check "a retried build keeps the log of the first attempt" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ -f "$E/logs/01-build.log" ] && [ -f "$E/logs/01-build-2.log" ] &&
  [ "$(cat "$E/logs/01-build-2.md")" = ok ]
'
setup; BUILDER=claude:builder-test:medium REVIEWER=codex:reviewer-test:medium CODEX_CHILD=1 INTERROGATE=findings run
lens_log="$E/logs/set-lenses/000001/r1-code-review"
lens_id="$(sed -n "s/^session id: //p" "$lens_log.log")"
check "a Codex agent gets a .sessions file with its rollout and its subagents, and no other session" '
  [ "$rc" -eq 0 ] && [ -n "$lens_id" ] && [ "$(wc -l <"$lens_log.sessions")" -eq 3 ] &&
  [ "$(xargs -I{} head -n 1 {} <"$lens_log.sessions" | jq -r .payload.id | sort | tr "\n" " ")" = "$lens_id $lens_id-child $lens_id-child-child " ] &&
  [ ! -e "$E/logs/01-build.sessions" ]
'
seats_dir="$E/logs/set-proof/000001/seats"
check "each interrogate seat keeps its prompt, log, report and any Codex sessions after the proof removes its worktree" '
  (for name in "seat-1" "seat-2"; do
    [ -f "$seats_dir/$name.prompt.md" ] && [ -f "$seats_dir/$name.log" ] && grep -qx "seat report" "$seats_dir/$name.md" || exit 1
  done) &&
  [ "$(wc -l <"$seats_dir/seat-1.sessions")" -eq 3 ] && [ ! -e "$seats_dir/seat-2.sessions" ] &&
  [ "$(cat "$T/model-seat-2")" = "claude builder-test" ] &&
  [ ! -e "$T/work/proj/feat/seats" ] && [ -f "$E/logs/set-proof/000002/seats/seat-1.log" ]
'
check "a second proof keeps the verify log of the first" '[ -f "$E/logs/set-proof.log" ] && [ -f "$E/logs/set-proof-2.log" ]'

echo "== retro and correct"
setup; run
check "retro with no issues skips correct and writes an empty report" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ "$(wc -l <"$T/retro.log")" -eq 1 ] && [ ! -e "$T/correct.log" ] &&
  [ "$(jq -c . "$E/improvements.json")" = "{\"verification\":\"current\",\"issues\":[],\"fixes\":[],\"not_applied\":[]}" ] &&
  [ "$(jq -rs "map(select(.ticket == \"set\" and .outcome != \"started\") | .stage + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "lenses:clean proof:passed retro:passed correct:skipped land:passed" ]
'
check "the retro prompt names the skill, every session of the set and the output file" '
  grep -qF "$HOME/.agents/skills/retro/SKILL.md" "$T/prompt-set-retro" && grep -qF "$E/logs" "$T/prompt-set-retro" &&
  grep -qF "Write the issues that you present to $E/logs/set-retro/issues.json as JSON:" "$T/prompt-set-retro"
'

setup; RETRO=two CORRECT=fix run
check "verified corrections compact before the next proof" 'grep -qx compacted "$E/logs/set-correct/correct.compact"'
fix_commit="$(git -C "$T/proj" log --format=%H --grep="^Ban sleep in tests$" main)"
passed="$(sed -n 1p "$T/head-feat-scope")"
check "correct fixes the in-repo issue, and the fix lands with the set" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] && [ -n "$fix_commit" ] && git -C "$T/proj" cat-file -e main:lint-rule.txt &&
  [ "$(wc -l <"$T/retro.log")" -eq 1 ] && [ "$(wc -l <"$T/correct.log")" -eq 1 ]
'
check "the report lists the issues, the fix with its commit and level, and the issue outside the repo" '
  jq -e --arg c "$fix_commit" "(.issues | map(.id)) == [\"R1\", \"R2\"] and .fixes == [{issues: [\"R1\"], level: \"lint\", summary: \"Lint rule bans sleep in tests\", commit: \$c}] and .not_applied == [{issues: [\"R2\"], reason: \"In the global AGENTS.md, outside this repo\"}]" "$E/improvements.json" >/dev/null
'
check "the correct commit gets a lens check and a new proof with the report as its intent before the landing" '
  intent="The commits named under fixes in $E/improvements.json"
  grep -qF "to review git diff $passed..HEAD." "$T/prompt-feat-scope" && grep -qF "$intent" "$T/prompt-feat-scope" &&
  [ "$(wc -l <"$T/interrogate.log")" -eq 2 ] && [ "$(tail -n 1 "$T/interrogate.log")" = "$(git -C "$T/proj" rev-parse main^)" ] &&
  [ "$(grep -cF "$intent" "$T/prompt-set-interrogate")" -eq 1 ] &&
  [ "$(jq -rs "map(select(.ticket == \"set\" and .outcome != \"started\") | .stage + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "lenses:clean proof:passed retro:passed correct:passed lenses:clean proof:passed land:passed" ]
'
check "the correct prompt names the skill, the issues, the limits and the output file" '
  grep -qF "$HOME/.agents/skills/correct/SKILL.md" "$T/prompt-set-correct" && grep -qF "maintain-verification-skill" "$T/prompt-set-correct" &&
  grep -qF "Write the outcome of each issue to $E/logs/set-correct/outcomes.json as JSON:" "$T/prompt-set-correct"
'

setup; RETRO=two CORRECT=none run
check "correct that fixes nothing lands the set at once with every issue not applied" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ "$(wc -l <"$T/interrogate.log")" -eq 1 ] &&
  [ "$(jq -c ".fixes, (.not_applied | length)" "$E/improvements.json" | tr "\n" " ")" = "[] 1 " ]
'

for case in "RETRO=duplicate:retro:two issues have the same id in $E/logs/set-retro/issues.json" \
  "RETRO=missing:retro:retro did not write $E/logs/set-retro/issues.json" \
  "RETRO=edit:retro:retro changed HEAD or the worktree" \
  "RETRO=crash:retro:retro exited non-zero" \
  "CORRECT=badcommit:correct:a fix commit is not a full hash of a commit that correct made in $E/logs/set-correct/outcomes.json" \
  "CORRECT=missing:correct:an issue is not in exactly one entry in $E/logs/set-correct/outcomes.json" \
  "CORRECT=crash:correct:correct exited non-zero"; do
  setting=${case%%:*}; rest=${case#*:}; stage=${rest%%:*}; reason=${rest#*:}
  setup; (cd "$T/proj" && env RETRO=two "$setting" "${F[@]}" run "$S") >"$T/run.log" 2>&1; rc=$?
  check "$setting fails the set at $stage with the rule, and lands nothing" '
    [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] && [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] &&
    [ "$(jq -r ".set.stage + \": \" + .set.reason" "$E/stage.json")" = "$stage: $reason" ] &&
    [ ! -e "$T/work/proj/feat/set/lint-rule.txt" ] &&
    { [ "$stage" = retro ] || [ -z "$(git -C "$T/work/proj/feat/set" status --porcelain)" ]; }
  '
done
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
RETRO=two run
check "a retry after a failed correct runs correct again and lands" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ "$(wc -l <"$T/correct.log")" -eq 2 ] && [ "$(wc -l <"$T/retro.log")" -eq 1 ] &&
  [ -f "$E/logs/set-correct/correct.log" ] && [ -f "$E/logs/set-correct/correct-2.log" ]
'

setup; RETRO=two PROOF_FAIL_AFTER_CORRECT=1 run
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
RETRO=two run
check "a restart after correct passed runs neither retro nor correct again" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && git -C "$T/proj" cat-file -e main:lint-rule.txt &&
  [ "$(wc -l <"$T/retro.log")" -eq 1 ] && [ "$(wc -l <"$T/correct.log")" -eq 1 ]
'

for skill in retro correct writing-for-agents; do
  setup
  skill_file="$HOME/.agents/skills/$skill/SKILL.md"
  mv "$skill_file" "$skill_file.disabled"
  run
  mv "$skill_file.disabled" "$skill_file"
  check "preflight rejects a missing $skill skill on the builder host" '
    [ "$rc" -ne 0 ] && grep -q "missing $skill skill .*codex" "$T/run.log" && [ ! -e "$T/cli.log" ]
  '
done

echo "== safe landing"
setup; git config merge.ff only; FAKE=advance REQUIRE_MAIN=1 run
check "main is merged before verification with merge.ff=only" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ -f $T/proj/main-change ]"
setup; echo base >shared.txt; git add shared.txt; git commit -qm base; FAKE=conflict REQUIRE_MAIN=1 run
check "merger resolves and commits a conflict before verification" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \"\$(cat $T/proj/shared.txt)\" = main ] && grep -q 'codex.*-m gpt-6.3-astra.*model_reasoning_effort=\"medium\"' $T/cli.log"
setup; FAKE=verifyfail run
check "failed verification leaves main and ticket untouched" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.set.stage' $E/stage.json)\" = proof ] && [ ! -f $E/halt ]"
setup; FAKE=race run; unset FAKE
check "main that moves after the proof is merged and proved again before landing" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ -f $T/proj/race.txt ] && [ \$(wc -l <$T/prove.log) = 2 ] && jq -se 'any(.[]; .ticket == \"set\" and .outcome == \"main moved\")' $E/timeline.jsonl >/dev/null"
setup; sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& { [ -z "${MAINFAIL:-}" ] || [ -z "$landed" ]; }/'; git add -A; git commit -qm mainfail
MAINFAIL=1 run
check "failed check on main halts subsequent runs" "[ $rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(st 01)\" = ready-for-agent ]"
check "failed main check keeps its specific failure reason" "[ \"\$(jq -r '.set.reason' $E/stage.json)\" = 'check failed on main' ]"
run
check "halt prevents later landing" "[ $rc -ne 0 ] && grep -q halted $T/run.log && [ \"\$(st 02)\" = ready-for-agent ]"
echo "== resume and retry"
setup; FAKE=partial run
check "a partial commit leaves the build blocked" '[ "$rc" -ne 0 ] && grep -q "missing decision" "$E/stage.json" && [ ! -f partial ]'
"${F[@]}" retry "$S" 01; run
check "retry returns partial work to the same builder before landing" '
  [ "$rc" -eq 0 ] && [ -f partial ] && [ -f built-01.txt ] &&
  grep -qx -- "--resume $(cat "$E/sessions/set") 01" "$T/sessions.log"
'
setup; FAKE=conflict BLOCK_MERGE=1 run
check "a blocked merge commit is rolled back before proof" '
  [ "$rc" -ne 0 ] && grep -q "conflicting defaults" "$E/stage.json" &&
  ! git merge-base --is-ancestor main integration/feat && [ ! -e "$T/prove.log" ]
'
"${F[@]}" retry "$S" set; run
check "the resumed builder resolves the conflict before landing" '[ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ -f main-change ]'
setup; FAIL_MERGE_CHECK=1 run
(cd "$T/proj" && "${F[@]}" retry "$S" 01); retry_rc=$?
run
check "retry skips the passed build" "[ \$(jq -s '[.[] | select(.ticket == \"01\" and .stage == \"build\" and .outcome == \"passed\")] | length' $E/timeline.jsonl) = 1 ]"
check "retry after a failed merge lands" "[ $retry_rc -eq 0 ] && [ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"
setup; FAIL_MERGE_CHECK=1 run
(cd "$T/work/proj/feat/01" && echo extra >extra && git add extra && git commit -qm Extra)
(cd "$T/proj" && "${F[@]}" retry "$S" 01); run
check "a new branch commit lands on retry" "[ $rc -eq 0 ] && git -C $T/proj cat-file -e main:extra"
setup; FAKE=verifyfail run; unset FAKE
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "retry of a failed verification proves again without repeating the tickets" "[ $retry_rc -eq 0 ] && [ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && [ \$(wc -l <$T/prove.log) = 2 ] && [ \$(jq -s '[.[] | select(.ticket == \"01\" and .stage == \"merge\" and .outcome == \"passed\")] | length' $E/timeline.jsonl) = 1 ]"
check "retry of a failed verification reuses the clean lens round on the same commit" '[ "$(wc -l <"$T/head-feat-scope")" -eq 1 ]'
# An older factory had a judge write a ruling and stopped in round 1.
setup; RV="feat-scope/$M/1=NOVERDICT" run
old_round="$E/logs/set-lenses/000001"
printf 'FINDING old tests lens\nVERDICT: FINDINGS\n' >"$old_round/r1-principle-test-behavior-not-implementation.md"
printf '## Fix\n\nFix the reported issue.\n\n## Not fixed\n\nVERDICT: FINDINGS\n' >"$old_round/ruling.md"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "a set stopped in the lens stage by an older factory resumes with every lens in the next round" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(jq -rs "map(select(.ticket == \"set\" and .stage == \"lenses\" and .outcome != \"started\") | (.round|tostring) + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "1:failed 2:clean" ] &&
    [ "$(ls "$E/logs/set-lenses/000002" | grep -c "^r2-.*\.md$")" -eq 5 ] &&
    grep -qFx "Earlier rounds: $old_round/r1-principle-test-behavior-not-implementation.md." "$T/prompt-feat-scope"
'
setup; sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& { [ -z "${MAINFAIL:-}" ] || [ -z "$landed" ]; }/'; git add -A; git commit -qm mainfail
MAINFAIL=1 run
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
check "retry clears the halt and updates the stopped run state" "[ $retry_rc -eq 0 ] && [ ! -f $E/halt ] && [ \"\$(jq -r .halted $E/run.json)\" = false ]"
run
check "retry after fast-forward does not rebuild" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Build$') = 2 ]"
setup; mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md; cp .scratch/feat/{scope.md,approved-scope} .scratch/other/
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
git add -A; git commit -qm other; mkdir -p "$E"; printf "*\n" >"$E/.gitignore"; exec 7>"$E/merge.lock"; flock -x 7
run .scratch/other
check "another ticket set lands while this set's merge lock is held" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md"
flock -u 7; exec 7>&-

echo "== blocked environment and the pinned backend commit"
# blocked_setup [SPEC_LINE]: a verify skill that records the backend commit it gets and exits blocked until env-ready exists.
blocked_setup() {
  setup; rm -f "$T/backend-commits" "$T/env-ready"
  insert_at .claude/skills/v/verify.sh 2 'if [ "$1" = test ]; then echo "${BACKEND_COMMIT:-none}" >>"$FAKE_STATE/backend-commits"; [ -e "$FAKE_STATE/env-ready" ] || { echo "starting the backend instance"; echo "backend instance did not start: health timeout"; exit 75; }; fi'
  [ -z "${1:-}" ] || printf '%s\n' "$1" >>.scratch/feat/spec.md
  git add -A; git commit -qm blocked
}
blocked_setup
run
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "a blocked verify step leaves the set blocked with the exact reason" '
  [ "$rc" -ne 0 ] && [ "$(jq -r ".set | .state + \": \" + .stage + \": \" + .reason" "$E/stage.json")" = "blocked: proof: backend instance did not start: health timeout" ] &&
  [ "$(st 01)$(st 02)" = ready-for-agentready-for-agent ] && [ ! -f "$E/halt" ]
'
check "a blocked verify step adds no lens round and starts no fixer" '
  [ "$(jq -rs "map(select(.ticket == \"set\" and .outcome != \"started\") | .stage + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "lenses:clean proof:blocked" ] &&
  [ ! -e "$T/prompt-set-fix" ] && [ "$(wc -l <"$T/head-feat-scope")" -eq 1 ]
'
check "status shows the blocked reason" "[ $status_rc -eq 1 ] && grep -qx 'set: blocked at proof: backend instance did not start: health timeout' $T/status.log"
check "a project with no backend gives the verify skill no backend commit" "[ \"\$(sort -u $T/backend-commits)\" = none ] && ! grep -q 'backend commit' $T/status.log"
touch "$T/env-ready"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "retry resumes a blocked set at the proof without a new lens round" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
  [ "$(wc -l <"$T/prove.log")" -eq 2 ] && [ "$(wc -l <"$T/head-feat-scope")" -eq 1 ]
'

blocked_setup '**Backend commit:** `dbb9a47`'
run
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1
check "the backend commit that the spec names goes to the verify skill and status" "[ \"\$(cat $T/backend-commits)\" = dbb9a47 ] && grep -qx 'backend commit: dbb9a47' $T/status.log && [ \"\$(jq -r .backend_commit $E/run.json)\" = dbb9a47 ]"

blocked_setup 'Backend commit: dbb9a47'
touch "$T/env-ready"
INTERROGATE=fail run
echo 'Backend commit: a123456' >"$S/spec.md"
git commit -qam 'Update backend pin'
"${F[@]}" retry "$S" set; run
check "a changed backend pin invalidates the earlier verification on retry" '
  [ "$rc" -eq 0 ] && [ "$(cat "$T/backend-commits")" = "$(printf "dbb9a47\na123456")" ]
'
blocked_setup
git init -q -b main "$T/backend" && git -C "$T/backend" config user.email fixture@example.invalid && git -C "$T/backend" config user.name Fixture && git -C "$T/backend" commit -q --allow-empty -m one
pinned="$(git -C "$T/backend" rev-parse main)"
echo "BACKEND_REPO=$T/backend" >>.factory.env; git add -A; git commit -qm backend
run
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1
check "a spec with no backend commit pins backend main when the run starts" "[ \"\$(cat $T/backend-commits)\" = $pinned ] && grep -qx 'backend commit: $pinned' $T/status.log"
git -C "$T/backend" commit -q --allow-empty -m two
touch "$T/env-ready"
(cd "$T/proj" && "${F[@]}" retry "$S" set); run
check "a retry verifies against the recorded commit, not the newer backend main" "[ $rc -eq 0 ] && [ \"\$(sort -u $T/backend-commits)\" = $pinned ] && [ \$(wc -l <$T/backend-commits) = 2 ]"
rm -rf "$T/backend"

echo "== concurrent ticket sets protect main"
setup; rm -f "$T/verified-feat" "$T/verified-other" "$T/main-check" "$T/release-main" "$T/feat.rc" "$T/other.rc"
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md; cp .scratch/feat/{scope.md,approved-scope} .scratch/other/
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
insert_at .claude/skills/v/verify.sh 3 'if [ -n "${TWOSETS:-}" ] && [ -n "$landed" ]; then touch "$FAKE_STATE/main-check"; while [ ! -e "$FAKE_STATE/release-main" ]; do sleep 0.05; done; fi'
git add -A; git commit -qm other
SET_NAME=feat FAKE=twosets TWOSETS=1 perl -e 'use POSIX; setsid(); alarm shift; exec @ARGV' 45 bash -c 'bash "$1" run .scratch/feat >"$2/feat.log" 2>&1; echo $? >"$2/feat.rc"' _ "$SRC" "$T" & p1=$!
SET_NAME=other FAKE=twosets TWOSETS=1 perl -e 'use POSIX; setsid(); alarm shift; exec @ARGV' 45 bash -c 'bash "$1" run .scratch/other >"$2/other.log" 2>&1; echo $? >"$2/other.rc"' _ "$SRC" "$T" & p2=$!
for _ in $(seq 400); do [ -e "$T/main-check" ] && break; sleep 0.05; done
checked_head="$(git -C "$T/proj" rev-parse main)"
for _ in $(seq 100); do [ -e "$T/feat.rc" ] || [ -e "$T/other.rc" ] && break; sleep 0.05; done
check "contender fails while the other set's main check is still running" "[ -e $T/main-check ] && [ -e $T/verified-feat ] && [ -e $T/verified-other ] && { [ -e $T/feat.rc ] || [ -e $T/other.rc ]; } && [ ! -e $T/release-main ] && [ \"\$(git -C $T/proj rev-parse main)\" = $checked_head ]"
touch "$T/release-main"
concurrent_rc=0
wait "$p1" || concurrent_rc=1
wait "$p2" || concurrent_rc=1
cleanup_children
check "concurrent runs finish before their deadline" "[ $concurrent_rc = 0 ]"
[ -e "$T/feat.rc" ] || echo timeout >"$T/feat.rc"
[ -e "$T/other.rc" ] || echo timeout >"$T/other.rc"
check "one set lands and the other fails safely" "{ [ \"\$(cat $T/feat.rc)\" = 0 ] && [ \"\$(cat $T/other.rc)\" != 0 ]; } || { [ \"\$(cat $T/other.rc)\" = 0 ] && [ \"\$(cat $T/feat.rc)\" != 0 ]; }"
check "winner is done and loser keeps its branch" "{ [ \"\$(cat $T/feat.rc)\" = 0 ] && [ \"\$(st 01)\" = done ] && grep -q 'Status:\*\* ready-for-agent' $T/proj/.scratch/other/issues/01-o.md && git -C $T/proj show-ref --verify --quiet refs/heads/ticket/other-01; } || { [ \"\$(cat $T/other.rc)\" = 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md && [ \"\$(st 01)\" = ready-for-agent ] && git -C $T/proj show-ref --verify --quiet refs/heads/ticket/feat-01; }"
check "loser reports the shared checkout race" "{ [ \"\$(cat $T/feat.rc)\" != 0 ] && [ \"\$(jq -r '.set.reason' $E/stage.json)\" = 'main checkout is busy' ]; } || { [ \"\$(cat $T/other.rc)\" != 0 ] && [ \"\$(jq -r '.set.reason' $T/proj/.scratch/other/factory/stage.json)\" = 'main checkout is busy' ]; }"
check "main stays clean and neither set halts" "[ -z \"\$(git -C $T/proj status --porcelain)\" ] && [ ! -e $E/halt ] && [ ! -e $T/proj/.scratch/other/factory/halt ]"

echo "== preflight"
setup no-env; run; check "no .factory.env refused" "[ $rc -ne 0 ] && grep -q create-verification-skill $T/run.log"
setup no-skill; run; check "no verify skill refused" "[ $rc -ne 0 ] && grep -q create-verification-skill $T/run.log"
setup; echo dirt >>.scratch/feat/spec.md; run; check "dirty main refused" "[ $rc -ne 0 ] && grep -q 'uncommitted' $T/run.log"
setup; git worktree add -q "$T/wt" -b other; (cd "$T/wt" && "${F[@]}" run $S) >"$T/run.log" 2>&1; rc=$?
check "worktree refused" "[ $rc -ne 0 ] && grep -q worktree $T/run.log"; git -C "$T/proj" worktree remove --force "$T/wt"
setup; git checkout -q -b side; run; check "main not checked out refused" "[ $rc -ne 0 ] && grep -q 'main is not checked out' $T/run.log"
setup; echo x >untracked.txt; run; check "untracked file in main refused" "[ $rc -ne 0 ] && grep -q 'uncommitted' $T/run.log"
setup; rm .scratch/feat/issues/*.md; git add -A; git commit -qm none; run; check "empty ticket set refused" "[ $rc -ne 0 ] && grep -q 'no spec.md or no issues' $T/run.log"
setup; echo "VERIFY_SKILL=$T/proj/.claude/skills/v" >.factory.env; git add -A; git commit -qm abs; run
check "absolute verify skill path inside main works" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"
setup; ln -s "$T/proj/.claude/skills/v" "$T/vlink"; echo "VERIFY_SKILL=$T/vlink" >.factory.env; git add -A; git commit -qm alias
BREAKPATH=.claude/skills/v/verify.sh FAKE=breakverify run; unset FAKE
check "aliased in-repo verify skill runs the worktree's own verify.sh" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \$(git -C $T/proj rev-list --count main) = 2 ]"
rm -f "$T/vlink"
setup; run; (cd "$T/proj" && "${F[@]}" run $S) >"$T/run2.log" 2>&1
check "lock released right after a run" "! grep -q 'already has a run' $T/run2.log"
setup; echo '.claude/skills/v' >.gitignore; git rm -rq --cached .claude/skills/v; git add -A; git commit -qm ign; run
check "verify skill not committed on main refused" "[ $rc -ne 0 ] && grep -q 'not committed' $T/run.log"
# Background children wait on a release file (a barrier, not a timer). Each test checks the child is alive during the probe run.
lockprobe() {   # NAME: run once, then probe a second run while the background child is still alive
  export BGPID="$T/bgpid" BGREL="$T/bgrel"; rm -f "$BGPID" "$BGREL"
  run; local pid; pid="$(cat "$BGPID" 2>/dev/null)"
  alive=0; [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && alive=1
  (cd "$T/proj" && "${F[@]}" run $S) >"$T/run2.log" 2>&1
  touch "$BGREL"; [ -z "$pid" ] || { for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done; kill "$pid" 2>/dev/null; }
  unset BGPID BGREL
}
BGLOOP='{ for _ in $(seq 600); do [ -e "$BGREL" ] && break; sleep 0.1; done; } </dev/null >/dev/null 2>&1 & echo $! >"$BGPID"'
setup; insert_at .claude/skills/v/verify.sh 2 "[ -z \"\${BGCHECK:-}\" ] || { $BGLOOP; }"; git add -A; git commit -qm bg
BGCHECK=1 lockprobe; unset BGCHECK
check "background process from a check does not hold the run lock" "[ $alive -eq 1 ] && ! grep -q 'already has a run' $T/run2.log"
setup; printf '#!/bin/sh\n[ -z "$BGHOOK" ] || { %s; }\n' "$BGLOOP" >.git/hooks/post-commit; chmod +x .git/hooks/post-commit
BGHOOK=1 lockprobe; unset BGHOOK
check "background process from a git hook does not hold the run lock" "[ $alive -eq 1 ] && [ $rc -eq 0 ] && ! grep -q 'already has a run' $T/run2.log"
setup; printf '# 01: f\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n\n```\n**Status:** example\n```\n' >.scratch/feat/issues/01-t.md; git add -A; git commit -qm ex; run
check "landing changes only the first status line" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/feat/issues/01-t.md && grep -q 'Status:\*\* example' $T/proj/.scratch/feat/issues/01-t.md"
setup; echo '.scratch/' >.gitignore; git rm -rq --cached .scratch; git add -A; git commit -qm ign; run
check "spec and tickets not committed on main refused before any worktree" "[ $rc -ne 0 ] && grep -q 'not committed on main' $T/run.log && [ -z \"\$(git -C $T/proj branch --list 'ticket/*')\" ]"
setup; printf '.scratch/feat/issues/04-x.md\n' >.gitignore; git add -A; git commit -qm ign2; printf '# 04: x\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/04-x.md
(cd "$T/proj/.scratch/feat" && "${F[@]}" run .) >"$T/run.log" 2>&1; rc=$?
check "untracked ticket refused when run from the set folder" "[ $rc -ne 0 ] && grep -q '04-x.md is not committed' $T/run.log && [ -z \"\$(git -C $T/proj branch --list 'ticket/*')\" ]"
setup; mkdir -p $E; echo 'not json' >$E/stage.json; run
check "failed snapshot write fails the run, keeps the old snapshot, lands nothing" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(cat $E/stage.json)\" = 'not json' ]"
setup; mkdir .stfolder; FACTORY_HOST_DIR=$T/projects run
check "Syncthing copy outside the host project root refused, no evidence" "[ $rc -ne 0 ] && grep -q 'Syncthing copy' $T/run.log && [ ! -e $E ]"
setup; mkdir .stfolder; FACTORY_HOST_DIR=$T run
check "Syncthing folder inside the host project root runs" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"

setup; FACTORY_HOST_DIR=$T/projects run
check "checkout outside the host project root refused, so no run hides from the viewer" "[ $rc -ne 0 ] && grep -q \"outside $T/projects, so the run viewer cannot list this run\" $T/run.log && [ ! -e $E ]"
setup; FACTORY_HOST_DIR=$T/no-such-root run
check "host without a project root runs a Mac-only repository" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"

[ "$ok" = 1 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
