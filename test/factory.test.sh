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
[ -z "${SLOW:-}" ] || for _ in $(seq 300); do [ -e "$FAKE_STATE/hbfailed" ] && break; sleep 0.1; done
case "${FAKE:-}" in nocommit) echo noop; exit 0 ;; dirty) echo x >stray; exit 0 ;; crash) exit 3 ;; esac
case "$p" in
  *"Implement the ticket"*)
    if [ "${FAKE:-}" = conflict ]; then echo branch >shared.txt; git add shared.txt; git commit -qm Branch; fi
    if [ "${FAKE:-}" = conflict ] || [ "${FAKE:-}" = advance ]; then
      (cd "$FAKE_MAIN" && echo main >main-change && if [ "$FAKE" = conflict ]; then echo main >shared.txt; fi && git add -A && git commit -qm Main)
    fi
    if [ -n "${SET_NAME:-}" ]; then echo built >"${PWD##*/}-${SET_NAME}.txt"; else echo built >built.txt; fi; [ "${FAKE:-}" = badcheck ] && touch bad; [ "${FAKE:-}" = breakverify ] && printf '#!/usr/bin/env bash\\nexit 1\\n' >"${BREAKPATH:-verify.sh}"; git add -A; git commit -qm Build ;;
  *"Prove the ticket"*)
    if [ "${FAKE:-}" = twosets ]; then
      touch "$FAKE_STATE/verified-$SET_NAME"
      for _ in $(seq 200); do [ -f "$FAKE_STATE/verified-feat" ] && [ -f "$FAKE_STATE/verified-other" ] && break; sleep 0.05; done
      [ -f "$FAKE_STATE/verified-feat" ] && [ -f "$FAKE_STATE/verified-other" ] || exit 1
    fi
    [ "${FAKE:-}" != verifyfail ] || exit 1
    if [ "${FAKE:-}" = race ]; then (cd "$FAKE_MAIN" && echo race >race.txt && git add race.txt && git commit -qm Race); fi
    [ "${REQUIRE_MAIN:-}" != 1 ] || [ -f main-change ] || exit 1 ;;
  *"Resolve the merge conflicts"*)
    git checkout --theirs shared.txt && git add shared.txt && git commit -qm Merge ;;
  *) echo "unexpected prompt" >&2; exit 1 ;;
esac
echo '{"type":"result","result":"ok"}'
X
cat >"$T/bin/codex" <<'X'
#!/usr/bin/env bash
echo "codex $*" >>"$FAKE_STATE/cli.log"
while [ $# -gt 0 ]; do case "$1" in -C) dir=$2; shift ;; -o) out=$2; shift ;; esac; shift; done
p="$(cat)"
case "$p" in *"Implement the ticket"*) cd "$dir" && echo built >built.txt && git add -A && git commit -qm Build ;; esac
echo ok >"$out"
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
  rm -rf "$T/proj" "$T/work" "$T/cli.log"; mkdir -p "$T/proj"; cd "$T/proj" || exit 1
  git init -q -b main; git config user.email t@t; git config user.name t
  mkdir -p .scratch/feat/issues .claude/skills/v
  echo spec >.scratch/feat/spec.md
  printf '# 01: t\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/01-t.md
  printf '# 02: u\n\n**Blocked by:** 01\n\n**Status:** ready-for-agent\n' >.scratch/feat/issues/02-u.md
  printf '# 03: v\n\n**Blocked by:** None\n\n**Status:** needs-triage\n' >.scratch/feat/issues/03-v.md
  printf '# verify\n' >.claude/skills/v/SKILL.md
  printf '#!/usr/bin/env bash\nlanded=; git merge-base --is-ancestor HEAD main 2>/dev/null && [ "$(git rev-parse --abbrev-ref HEAD)" != main ] && landed=1\ncase "$1" in check) [ -z "${CHECKDIRT:-}" ] || touch late; [ -z "${MAINDIRT:-}" ] || [ -z "$landed" ] || touch late; [ -z "${TRIPHB:-}" ] || [ -z "$landed" ] || { touch "$FAKE_STATE/hbtrip"; for _ in $(seq 100); do [ -e "$FAKE_STATE/hbfailed" ] && break; sleep 0.1; done; }; [ ! -f bad ] ;; test) true ;; esac\n' >.claude/skills/v/verify.sh
  chmod +x .claude/skills/v/verify.sh
  [ "${1:-}" = no-env ] || echo 'VERIFY_SKILL=.claude/skills/v' >.factory.env
  [ "${1:-}" = no-skill ] && rm -r .claude
  git add -A; git commit -qm init
}
st() { grep -m1 Status "$T/proj/.scratch/feat/issues/$1-"*.md | sed 's/.*:\** *//'; }
export PATH="$T/bin:$PATH" WORK_ROOT="$T/work" FACTORY_HOST_DIR="$T/projects" FAKE_STATE="$T" FAKE_MAIN="$T/proj" HEARTBEAT_SECS=1
unset IMPLEMENTER REVIEWERS MERGER
F=(bash "$SRC"); S=.scratch/feat; E="$T/proj/.scratch/feat/factory"
ok=1; check() { if eval "$2"; then echo "  ok: $1"; else echo "  FAIL: $1"; ok=0; fi; }
run() { (cd "$T/proj" && "${F[@]}" run "${1:-$S}") >"$T/run.log" 2>&1; rc=$?; }

echo "== happy path"
unset FAKE; setup; run
check "exit 0" "[ $rc -eq 0 ]"
check "01 done" "[ \"\$(st 01)\" = done ]"
check "02 left (one ticket per run)" "[ \"\$(st 02)\" = ready-for-agent ]"
check "03 untouched" "[ \"\$(st 03)\" = needs-triage ]"
check "main has the build commit, then a commit that only changes the ticket status" "[ \$(git -C $T/proj rev-list --count main) -ge 3 ] && [ \"\$(git -C $T/proj show -1 --name-only --format=)\" = \"$S/issues/\$(basename \$(ls $T/proj/$S/issues/01-*.md))\" ]"
check "main clean" "[ -z \"\$(git -C $T/proj status --porcelain)\" ]"
check "worktree and branch removed" "[ -z \"\$(git -C $T/proj branch --list 'ticket/*')\" ] && [ \$(git -C $T/proj worktree list | wc -l) = 1 ] && [ ! -d $T/work/proj/feat/01 ]"
check "evidence ignored by git" "[ -d $E ] && git -C $T/proj check-ignore -q $S/factory/run.json"
check "run stopped" "[ \"\$(jq -r .status $E/run.json)\" = stopped ]"
check "heartbeat written" "[ -s $E/heartbeat ]"
check "snapshot holds no done entry" "[ \"\$(jq -r '.\"01\" // \"none\"' $E/stage.json)\" = none ]"
check "claude log has full output, md the final message" "grep -q '\"type\":\"result\"' $E/logs/01-build.log && [ \"\$(cat $E/logs/01-build.md)\" = ok ]"
check "timeline has stage events" "jq -s -e 'map(.stage) | index(\"build\") != null and index(\"verify\") != null and index(\"land\") != null' $E/timeline.jsonl >/dev/null"
check "default role is claude sonnet" "grep -q 'claude.*claude-sonnet-5-5' $T/cli.log"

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

echo "== safe landing"
setup; FAKE=advance REQUIRE_MAIN=1 run
check "main is merged before verification" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ -f $T/proj/main-change ]"
setup; echo base >shared.txt; git add shared.txt; git commit -qm base; FAKE=conflict REQUIRE_MAIN=1 run
check "merger resolves and commits a conflict before verification" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \"\$(cat $T/proj/shared.txt)\" = main ] && [ \"\$(git -C $T/proj rev-list --merges --count main)\" = 1 ] && grep -q 'claude.*claude-opus-5-5' $T/cli.log"
setup; FAKE=verifyfail run
check "failed verification leaves main and ticket untouched" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\".stage' $E/stage.json)\" = verify ] && [ ! -f $E/halt ]"
setup; FAKE=race run
check "lost fast-forward race retains branch without halting set" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ -f $T/proj/race.txt ] && git -C $T/proj show-ref --verify --quiet refs/heads/ticket/feat-01 && [ ! -f $E/halt ]"
setup; sed -i 's/\[ ! -f bad \]/[ ! -f bad ] \&\& { [ -z "${MAINFAIL:-}" ] || [ -z "$landed" ]; }/' .claude/skills/v/verify.sh; git add -A; git commit -qm mainfail
MAINFAIL=1 run
check "failed check on main halts subsequent runs" "[ $rc -ne 0 ] && [ -f $E/halt ] && [ \"\$(st 01)\" = ready-for-agent ]"
run
check "halt prevents later landing" "[ $rc -ne 0 ] && grep -q halted $T/run.log && [ \"\$(st 02)\" = ready-for-agent ]"
setup; mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
git add -A; git commit -qm other; mkdir -p "$E"; printf "*\n" >"$E/.gitignore"; exec 7>"$E/landing.lock"; flock -x 7
run .scratch/other
check "another ticket set lands while this set's landing lock is held" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md"
flock -u 7; exec 7>&-

echo "== concurrent ticket sets protect main"
setup; rm -f "$T/verified-feat" "$T/verified-other" "$T/main-check" "$T/release-main" "$T/feat.rc" "$T/other.rc"
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
sed -i '3i if [ -n "${TWOSETS:-}" ] && [ -n "$landed" ]; then touch "$FAKE_STATE/main-check"; while [ ! -e "$FAKE_STATE/release-main" ]; do sleep 0.05; done; fi' .claude/skills/v/verify.sh
git add -A; git commit -qm other
(SET_NAME=feat FAKE=twosets TWOSETS=1 "${F[@]}" run .scratch/feat >"$T/feat.log" 2>&1; echo $? >"$T/feat.rc") & p1=$!
(SET_NAME=other FAKE=twosets TWOSETS=1 "${F[@]}" run .scratch/other >"$T/other.log" 2>&1; echo $? >"$T/other.rc") & p2=$!
for _ in $(seq 400); do [ -e "$T/main-check" ] && { [ -e "$T/feat.rc" ] || [ -e "$T/other.rc" ]; } && break; sleep 0.05; done
check "the competing verified landing finishes while the winner checks" "[ -e $T/main-check ] && [ -e $T/verified-feat ] && [ -e $T/verified-other ] && { [ -e $T/feat.rc ] || [ -e $T/other.rc ]; }"
touch "$T/release-main"; wait "$p1"; wait "$p2"
check "one set lands and the other fails safely" "{ [ \"\$(cat $T/feat.rc)\" = 0 ] && [ \"\$(cat $T/other.rc)\" != 0 ]; } || { [ \"\$(cat $T/other.rc)\" = 0 ] && [ \"\$(cat $T/feat.rc)\" != 0 ]; }"
check "winner is done and loser keeps its branch" "{ [ \"\$(cat $T/feat.rc)\" = 0 ] && [ \"\$(st 01)\" = done ] && grep -q 'Status:\*\* ready-for-agent' $T/proj/.scratch/other/issues/01-o.md && git -C $T/proj show-ref --verify --quiet refs/heads/ticket/other-01; } || { [ \"\$(cat $T/other.rc)\" = 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md && [ \"\$(st 01)\" = ready-for-agent ] && git -C $T/proj show-ref --verify --quiet refs/heads/ticket/feat-01; }"
check "loser reports the changed main race" "{ [ \"\$(cat $T/feat.rc)\" != 0 ] && [ \"\$(jq -r '.\"01\".reason' $E/stage.json)\" = 'main changed after verification' ]; } || { [ \"\$(cat $T/other.rc)\" != 0 ] && [ \"\$(jq -r '.\"01\".reason' $T/proj/.scratch/other/factory/stage.json)\" = 'main changed after verification' ]; }"
check "main stays clean and neither set halts" "[ -z \"\$(git -C $T/proj status --porcelain)\" ] && [ ! -e $E/halt ] && [ ! -e $T/proj/.scratch/other/factory/halt ]"

echo "== independent landing during a check"
setup; rm -f "$T/main-check" "$T/release-main" "$T/feat.rc" "$T/other.rc"
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
sed -i '3i if [ "${HOLD_CHECK:-}" = 1 ] && [ -n "$landed" ]; then touch "$FAKE_STATE/main-check"; while [ ! -e "$FAKE_STATE/release-main" ]; do sleep 0.05; done; fi' .claude/skills/v/verify.sh
git add -A; git commit -qm other
(SET_NAME=feat HOLD_CHECK=1 "${F[@]}" run .scratch/feat >"$T/feat.log" 2>&1; echo $? >"$T/feat.rc") & p1=$!
for _ in $(seq 400); do [ -e "$T/main-check" ] && break; sleep 0.05; done
(SET_NAME=other "${F[@]}" run .scratch/other >"$T/other.log" 2>&1; echo $? >"$T/other.rc") & p2=$!
for _ in $(seq 400); do [ -e "$T/other.rc" ] && break; sleep 0.05; done
check "another set completes while the first check is held" "[ -e $T/main-check ] && [ -e $T/other.rc ] && [ \"\$(cat $T/other.rc)\" = 0 ] && [ ! -e $T/feat.rc ]"
touch "$T/release-main"; wait "$p1"; wait "$p2"
check "both ticket statuses are committed on clean main" "[ \"\$(cat $T/feat.rc)\" = 0 ] && [ \"\$(st 01)\" = done ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md && [ -z \"\$(git -C $T/proj status --porcelain)\" ]"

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
