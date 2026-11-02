#!/usr/bin/env bash
# Tests for bin/factory with fake claude and codex on PATH. Usage: factory.test.sh [FACTORY_SCRIPT]
set -uo pipefail
SRC="$(readlink -f "${1:-$(dirname "$0")/../bin/factory}")"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/projects"
# Fakes act from the prompt on stdin and from the FAKE switch. Both log which CLI ran.
cat >"$T/bin/claude" <<'X'
#!/usr/bin/env bash
p="$(cat)"; echo "claude $*" >>"$FAKE_STATE/cli.log"
if [ -n "${NESTED:-}" ] && [[ "$p" = *"Implement the ticket"* ]]; then
  bash -c 'trap "" TERM; echo "$BASHPID" >"$FAKE_STATE/nested-pid"; while [ ! -e "$FAKE_STATE/nested-release" ]; do sleep 0.1; done; touch "$FAKE_STATE/nested-escaped"' &
  wait
fi
if [ -n "${BARRIER:-}" ] && [[ "$p" = *"Implement the ticket"* ]]; then
  touch "$FAKE_STATE/started-$(basename "$PWD")"
  for _ in $(seq 300); do [ -e "$FAKE_STATE/release" ] && break; sleep 0.1; done
fi
[ -z "${SLOW:-}" ] || for _ in $(seq 300); do [ -e "$FAKE_STATE/hbfailed" ] && break; sleep 0.1; done
case "${FAKE:-}" in nocommit) echo noop; exit 0 ;; dirty) echo x >stray; exit 0 ;; crash) exit 3 ;; esac
case "$p" in
  *"Implement the ticket"*) echo built >"built-$(basename "$PWD").txt"; [ "${FAKE:-}" = badcheck ] && touch bad; [ "${FAKE:-}" = breakverify ] && printf '#!/usr/bin/env bash\\nexit 1\\n' >"${BREAKPATH:-verify.sh}"; git add -A; git commit -qm Build ;;
  *"Fix every finding"*) printf '%s\n' "$p" | grep -oE '/[^ ]*-r[0-9]+-[0-9]+\.md' | xargs cat >>"$FAKE_STATE/fixer.in"; [ "${NO_FIX_COMMIT:-}" = 1 ] || { echo fix >>"built-$(basename "$PWD").txt"; git add -A; git commit -qm Fix; } ;;
  *"Prove the ticket"*) ;;
  *) echo "unexpected prompt" >&2; exit 1 ;;
esac
echo '{"type":"result","result":"ok"}'
X
cat >"$T/bin/codex" <<'X'
#!/usr/bin/env bash
echo "codex $*" >>"$FAKE_STATE/cli.log"
while [ $# -gt 0 ]; do case "$1" in -C) dir=$2; shift ;; -o) out=$2; shift ;; -m) model=$2; shift ;; esac; shift; done
p="$(cat)"
case "$p" in *"Implement the ticket"*) cd "$dir" && echo built >"built-$(basename "$PWD").txt" && git add -A && git commit -qm Build ;; esac
case "$p" in
  *"Use the code-review skill"*) skill=review ;;
  *"Use the thermo-nuclear-code-quality-review skill"*) skill=quality ;;
  *) echo ok >"$out"; exit 0 ;;
esac
# Review: RV is a list of KEY=ACTION, KEY = skill/model/round. Default CLEAN. Actions: CLEAN FINDINGS NOVERDICT EDIT COMMIT.
n=$(( $(cat "$FAKE_STATE/cnt-$skill-$model" 2>/dev/null || echo 0) + 1 )); echo $n >"$FAKE_STATE/cnt-$skill-$model"
act=CLEAN; for r in ${RV:-}; do [ "${r%%=*}" = "$skill/$model/$n" ] && act=${r#*=}; done
cp "$FAKE_EVID/stage.json" "$FAKE_STATE/snap-$skill-$n-$model" 2>/dev/null
case "$act" in
  EDIT) echo x >"$dir/stray" ;;
  COMMIT) (cd "$dir" && echo y >c.txt && git add -A && git commit -qm Sneaky) ;;
  SWITCH) git -C "$dir" switch -qc alternate ;;
  DETACH) git -C "$dir" switch -q --detach ;;
  CRASH) echo 'reviewer diagnostic' >&2; exit 1 ;;
esac
case "$act" in
  NOVERDICT) echo "looks fine" >"$out" ;;
  EXTRA) printf 'VERDICT: CLEAN\nmore text\n' >"$out" ;;
  DUPLICATE) printf 'VERDICT: CLEAN\nVERDICT: CLEAN\n' >"$out" ;;
  FINDINGS|EDIT|COMMIT) printf 'FINDING-%s-%s-r%s\nVERDICT: FINDINGS\n' "$model" "$skill" "$n" >"$out" ;;
  *) printf 'no findings\nVERDICT: CLEAN\n' >"$out" ;;
esac
X
cat >"$T/bin/sleep" <<'X'
#!/usr/bin/env bash
if [ -n "${MEM_ACK_FILE:-}" ] && [ "$1" = 7 ]; then touch "$MEM_ACK_FILE"; fi
exec /usr/bin/sleep "$@"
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
  rm -rf "$T/proj" "$T/work" "$T/cli.log" "$T"/cnt-* "$T"/snap-* "$T/fixer.in"; mkdir -p "$T/proj"; cd "$T/proj" || exit 1
  git init -q -b main; git config user.email t@t; git config user.name t
  mkdir -p .scratch/feat/issues .claude/skills/v
  echo spec >.scratch/feat/spec.md
  printf '# 01: t\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/01-t.md
  printf '# 02: u\n\n**Blocked by:** 01\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/02-u.md
  printf '# 03: v\n\n**Blocked by:** None\n\n**Status:** needs-triage\n' >.scratch/feat/issues/03-v.md
  printf '# verify\n' >.claude/skills/v/SKILL.md
  printf '#!/usr/bin/env bash\ncase "$1" in check) [ -z "${CHECKDIRT:-}" ] || touch late; [ -z "${MAINDIRT:-}" ] || [ ! -d .git ] || touch late; [ -z "${TRIPHB:-}" ] || [ ! -d .git ] || { touch "$FAKE_STATE/hbtrip"; for _ in $(seq 100); do [ -e "$FAKE_STATE/hbfailed" ] && break; sleep 0.1; done; }; [ ! -f bad ] ;; test) true ;; esac\n' >.claude/skills/v/verify.sh
  chmod +x .claude/skills/v/verify.sh
  [ "${1:-}" = no-env ] || echo 'VERIFY_SKILL=.claude/skills/v' >.factory.env
  [ "${1:-}" = no-skill ] && rm -r .claude
  git add -A; git commit -qm init
}
st() { grep -m1 Status "$T/proj/.scratch/feat/issues/$1-"*.md | sed 's/.*:\** *//'; }
export FAKE_EVID="$T/proj/.scratch/feat/factory"
export PATH="$T/bin:$PATH" WORK_ROOT="$T/work" FACTORY_HOST_DIR="$T/projects" FAKE_STATE="$T" HEARTBEAT_SECS=1
unset IMPLEMENTER REVIEWERS MERGER MEMINFO MEM_MIN_KIB MEM_POLL_SECS MEM_ACK_FILE
F=(bash "$SRC"); S=.scratch/feat; E="$T/proj/.scratch/feat/factory"
ok=1; check() { if eval "$2"; then echo "  ok: $1"; else echo "  FAIL: $1"; ok=0; fi; }
run() { (cd "$T/proj" && "${F[@]}" run "${1:-$S}") >"$T/run.log" 2>&1; rc=$?; }

echo "== happy path"
unset FAKE; setup; run
check "exit 0" "[ $rc -eq 0 ]"
check "01 done" "[ \"\$(st 01)\" = done ]"
check "02 runs after its blocker" "[ \"\$(st 02)\" = done ]"
check "03 untouched" "[ \"\$(st 03)\" = needs-triage ]"
check "main has both builds and a status-only commit" "[ \$(git -C $T/proj rev-list --count main) -ge 5 ] && [ \"\$(git -C $T/proj show -1 --name-only --format=)\" = \"$S/issues/\$(basename \$(ls $T/proj/$S/issues/02-*.md))\" ]"
check "main clean" "[ -z \"\$(git -C $T/proj status --porcelain)\" ]"
check "worktree and branch removed" "[ -z \"\$(git -C $T/proj branch --list 'ticket/*')\" ] && [ \$(git -C $T/proj worktree list | wc -l) = 1 ] && [ ! -d $T/work/proj/feat/01 ]"
check "evidence ignored by git" "[ -d $E ] && git -C $T/proj check-ignore -q $S/factory/run.json"
check "run stopped" "[ \"\$(jq -r .status $E/run.json)\" = stopped ]"
check "heartbeat written" "[ -s $E/heartbeat ]"
check "snapshot holds no done entry" "[ \"\$(jq -r '.\"01\" // \"none\"' $E/stage.json)\" = none ]"
check "claude log has full output, md the final message" "grep -q '\"type\":\"result\"' $E/logs/01-build.log && [ \"\$(cat $E/logs/01-build.md)\" = ok ]"
check "timeline has stage events" "jq -s -e 'map(.stage) | index(\"build\") != null and index(\"verify\") != null and index(\"land\") != null' $E/timeline.jsonl >/dev/null"
check "default role is claude sonnet" "grep -q 'claude.*claude-sonnet-5-5' $T/cli.log"

echo "== scheduling and status"
setup; sed -i 's/Blocked by:\*\* 01/Blocked by:** None/' .scratch/feat/issues/02-u.md
printf '# 04: fourth\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/04-x.md
git add -A; git commit -qm parallel
rm -f "$T"/started-* "$T/release"
printf 'MemAvailable: 8388608 kB\n' >"$T/high-meminfo"
(cd "$T/proj" && BARRIER=1 MEMINFO="$T/high-meminfo" MEM_MIN_KIB=2097152 "${F[@]}" run "$S") >"$T/parallel.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/started-01" ] && [ -e "$T/started-02" ] && break; sleep 0.1; done
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "two tickets run and a third waits" "[ -e $T/started-01 ] && [ -e $T/started-02 ] && [ ! -e $T/started-04 ]"
check "status shows running, ready and not for agent" "[ $status_rc -eq 3 ] && grep -q '01 .*running:' $T/status.log && grep -q '04 .*ready' $T/status.log && grep -q '03 .*not for agent' $T/status.log"
touch "$T/release"; wait "$runner" || true

setup; rm -f "$T"/started-* "$T/release"; printf 'MemAvailable: 0 kB\n' >"$T/meminfo"; rm -f "$T/mem-checked"
sed -i 's/Blocked by:\*\* 01/Blocked by:** None/' .scratch/feat/issues/02-u.md
git add -A; git commit -qm memory
(cd "$T/proj" && BARRIER=1 MEMINFO="$T/meminfo" MEM_MIN_KIB=2097152 MEM_ACK_FILE="$T/mem-checked" MEM_POLL_SECS=7 "${F[@]}" run "$S") >"$T/memory.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/started-01" ] && break; sleep 0.1; done
for _ in $(seq 100); do [ -e "$T/mem-checked" ] && break; sleep 0.1; done
check "low memory permits one ticket and delays the next" "[ -e $T/mem-checked ] && [ -e $T/started-01 ] && [ ! -e $T/started-02 ]"
touch "$T/release"; wait "$runner" || true
check "delayed ticket starts once no ticket runs" "[ -e $T/started-02 ]"

setup; FAKE=crash run; unset FAKE
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "failed ticket blocks its dependent in status" "[ $status_rc -eq 1 ] && grep -q '01 .*failed' $T/status.log && grep -q '02 .*blocked by 01' $T/status.log"
run
check "failed ticket does not restart on a later run" "[ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(st 02)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"

setup; mkdir -p "$E"; echo '*' >"$E/.gitignore"; printf '{"01":{"state":"running","stage":"build","round":0}}\n' >"$E/stage.json"
run
check "an unrecorded earlier exit fails without restarting" "[ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ] && [ \"\$(st 02)\" = ready-for-agent ]"

echo "== interrupted ticket cleanup"
setup; rm -f "$T/nested-pid" "$T/nested-release" "$T/nested-escaped"
(cd "$T/proj" && NESTED=1 exec "${F[@]}" run "$S") >"$T/interrupted.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -s "$T/nested-pid" ] && break; sleep 0.1; done
nested_pid="$(cat "$T/nested-pid" 2>/dev/null)"
kill -TERM "$runner"; wait "$runner" || true
nested_state="$(ps -o stat= -p "${nested_pid:-0}" 2>/dev/null || true)"
touch "$T/nested-release"
check "stopping the factory terminates nested implementers before recording stopped" "[ -n '$nested_pid' ] && { [ -z '$nested_state' ] || [[ '$nested_state' = Z* ]]; } && [ \"\$(jq -r .status $E/run.json)\" = stopped ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"
[ -z "$nested_pid" ] || kill -KILL "$nested_pid" 2>/dev/null || true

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
check "heartbeat failure during landing halts the set" "[ $rc -ne 0 ] && [ \"\$(jq -r .halted $E/run.json)\" = true ] && [ -f $E/halt ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"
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

echo "== review loops"
M=gpt-6.1-sol
setup; RV="review/$M/1=FINDINGS quality/$M/1=FINDINGS" run
check "both loops pass after a fix, in order, then the ticket lands" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Fix$') = 2 ]"
check "timeline: 01 review rounds 1-2 before quality rounds 1-2 before verify" "[ \"\$(jq -rs 'map(select(.ticket == \"01\" and .outcome != \"started\") | .stage + \":\" + (.round|tostring) + \":\" + .outcome) | join(\" \")' $E/timeline.jsonl)\" = 'build:0:passed review:1:findings review:2:clean quality:1:findings quality:2:clean verify:0:passed land:0:passed' ]"
check "snapshot showed the loop and round while reviewing" "[ \"\$(jq -r '.\"01\" | .state + .stage + (.round|tostring)' $T/snap-review-1-$M)\" = runningreview1 ] && [ \"\$(jq -r '.\"01\" | .stage + (.round|tostring)' $T/snap-review-2-$M)\" = review2 ] && [ \"\$(jq -r '.\"01\" | .stage + (.round|tostring)' $T/snap-quality-2-$M)\" = quality2 ]"
setup; RV="review/$M/1=EDIT" run
check "reviewer that edits the worktree fails the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\" | .state + .stage + (.round|tostring)' $E/stage.json)\" = failedreview1 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q 'changed HEAD or the worktree'"
setup; RV="quality/$M/1=COMMIT" run
check "reviewer that changes HEAD fails the ticket in the quality loop" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\" | .state + .stage' $E/stage.json)\" = failedquality ]"
for action in SWITCH DETACH; do
  setup; RV="review/$M/1=$action" run
  check "reviewer $action at the same commit fails before landing" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && jq -r '.\"01\".reason' $E/stage.json | grep -q 'changed HEAD or the worktree'"
done
setup; REVIEWERS="codex:m1 codex:m2" RV="review/m2/1=CRASH" run
check "second reviewer's crash names its diagnostic log" "[ $rc -ne 0 ] && [ \"\$(jq -r '.\"01\".log' $E/stage.json)\" = $E/logs/01-review-r1-2.log ] && grep -q 'reviewer diagnostic' \"\$(jq -r '.\"01\".log' $E/stage.json)\""
setup; RV="review/$M/1=NOVERDICT" run
check "missing verdict fails the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && jq -r '.\"01\".reason' $E/stage.json | grep -q VERDICT && [ -s \"\$(jq -r '.\"01\".log' $E/stage.json)\" ]"
for action in EXTRA DUPLICATE; do
  setup; RV="review/$M/1=$action" run
  check "$action verdict fails the ticket" "[ $rc -ne 0 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q VERDICT"
done
setup; RV="review/$M/1=FINDINGS" NO_FIX_COMMIT=1 run
check "fixer must commit its changes" "[ $rc -ne 0 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q 'fixer made no commit'"
setup; RV="review/$M/1=FINDINGS review/$M/2=FINDINGS review/$M/3=FINDINGS review/$M/4=FINDINGS review/$M/5=FINDINGS" run
check "findings after 5 rounds fail the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\" | .state + (.round|tostring)' $E/stage.json)\" = failed5 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q '5 rounds' && [ \$(git -C $T/proj log --all --format=%s | grep -c '^Fix$') = 4 ]"
setup; REVIEWERS="codex:m1 codex:m2" RV="review/m2/1=FINDINGS" run
check "several reviewers: one with findings makes the round not clean; fixer gets both reviews" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && grep -q FINDING-m2-review-r1 $T/fixer.in && grep -q 'no findings' $T/fixer.in && [ \"\$(grep -c '^codex.* -C [^ ]*/01 ' $T/cli.log)\" = 6 ]"

setup; REVIEWERS="codex:m1 codex:m2" RV="review/m1/1=FINDINGS review/m2/1=FINDINGS" run
check "several reviewers: fixer receives findings from each reviewer" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && grep -q FINDING-m1-review-r1 $T/fixer.in && grep -q FINDING-m2-review-r1 $T/fixer.in"

echo "== role override uses codex"
setup; IMPLEMENTER=codex:gpt-x:low run
check "codex ran with model and effort" "grep -q 'codex.*-m gpt-x.*model_reasoning_effort=\"low\"' $T/cli.log && [ \"\$(st 01)\" = done ]"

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
check "dirty main after landing check fails and halts" "[ $rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"

echo "== landing failure is reported"; setup
printf '#!/bin/sh\ngit diff --cached --name-only | grep -q "^.scratch/feat/issues/01-" && exit 1\nexit 0\n' >.git/hooks/pre-commit; chmod +x .git/hooks/pre-commit; run
check "rejected status commit fails the run and halts" "[ $rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(jq -r '.\"01\".state' $E/stage.json)\" = failed ]"

echo "== worktree creation fails"; setup; git branch ticket/feat-01; run
check "failure keeps git's output in a log named by the snapshot" "[ $rc -ne 0 ] && [ -s \"\$(jq -r '.\"01\".log' $E/stage.json)\" ]"

echo "== two ticket sets at once"; setup
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
git add -A; git commit -qm other; git branch ticket/feat-01
run .scratch/other
check "another set's ticket 01 does not collide" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md"

echo "== no commits message"; export FAKE=nocommit; setup; run; unset FAKE
check "reason names the missing commits" "jq -r '.\"01\".reason' $E/stage.json | grep -q 'no commits'"
unset FAKE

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
setup; sed -i "2i [ -z \"\${BGCHECK:-}\" ] || { $BGLOOP; }" .claude/skills/v/verify.sh; git add -A; git commit -qm bg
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
setup; FACTORY_HOST_DIR=$T/nope run; check "wrong host refused" "[ $rc -ne 0 ] && grep -q 'on Berry' $T/run.log"
check "preflight leaves no evidence" "[ ! -e $E/run.json ]"

[ "$ok" = 1 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
