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
echo "$cli $*" >>"$FAKE_STATE/cli.log"
while [ $# -gt 0 ]; do
  case "$1" in
    -C) dir=$2; shift ;;
    -o) out=$2; shift ;;
    -m|--model) model=$2; shift ;;
  esac
  shift
done
if [ "${REQUIRE_SCOPE:-}" = 1 ]; then
  [ "${SCOPED_PID:-}" = "$BASHPID" ] || { echo "$cli started without its own scope" >&2; exit 1; }
fi
p="$(cat)"
if [ "${FAKE_SEAT:-}" = 1 ]; then
  [ "$p" = "Review this seat" ] && [ "$(git -C "$dir" rev-parse --show-toplevel)" = "$dir" ] || exit 1
  if [ "$cli" = codex ]; then printf 'seat report\n' >"$out"; else printf 'seat report\n'; fi
  [ "${REQUIRE_SCOPE:-}" != 1 ] || printf 'seat\n' >>"$FAKE_STATE/scoped-agents"
  exit 0
fi
cd "$dir" || exit 1
case "$p" in
  "Rule on every finding"*) kind=ruling ;;
  "Read "*"/interrogate/SKILL.md and follow it."*) kind=interrogate ;;
  *"to review git diff "*) kind=lens ;;
  *"VERDICT:"*) kind=review ;;
  *"Fix every finding"*) kind=fix ;;
  *"Prove the ticket"*) kind=proof ;;
  *"Resolve the merge conflicts"*) kind=merge ;;
  *) kind=build ;;
esac
[ "${REQUIRE_SCOPE:-}" != 1 ] || printf '%s\n' "$kind" >>"$FAKE_STATE/scoped-agents"
[ "$kind" = lens ] || printf '%s\n' "$p" >>"$FAKE_STATE/prompt-${PWD##*/}-$kind"
result="$(run_fake() {
  if [ "$kind" = interrogate ]; then
    proof_dir="$(sed -n "s/^Put each seat's worktree, prompt and report under \(.*\)\. Write the output to .*$/\1/p" <<<"$p")"
    report="$(sed -n 's/^.*Write the output to \(.*\)\.$/\1/p' <<<"$p")"
    [ -n "$proof_dir" ] && [ -n "$report" ] || exit 1
    case "$proof_dir" in "$WORK_ROOT"/*/seats/??????) ;; *) exit 1 ;; esac
    seat="$(sed -n 's/^Reviewers: .*The command for one seat is: //p' <<<"$p")"
    [ -n "$seat" ] || exit 1
    for name in "seat one" "seat two"; do
      worktree="$proof_dir/$name"
      git worktree add --quiet --detach "$worktree" HEAD || exit 1
      printf 'Review this seat\n' >"$worktree.prompt"
      printf -v quoted_worktree '%q' "$worktree"
      printf -v quoted_report '%q' "$worktree.report"
      printf -v quoted_prompt '%q' "$worktree.prompt"
      command_line="${seat//<seat worktree>/$quoted_worktree}"
      command_line="${command_line//<seat report>/$quoted_report}"
      command_line="${command_line//<seat log>/$quoted_report}"
      command_line="${command_line//<seat prompt>/$quoted_prompt}"
      (cd "$worktree" && FAKE_SEAT=1 bash -c "$command_line") || exit 1
      grep -qx 'seat report' "$worktree.report" || exit 1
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
  if [ "$kind" = ruling ]; then
    case "${RULING:-FINDINGS}" in
      CLEAN) printf '## Fix\n\n## Not fixed\n\nFinding disproved by the spec.\nVERDICT: CLEAN\n' ;;
      FINDINGS) printf '## Fix\n\nFix the reported issue.\n\n## Not fixed\n\nVERDICT: FINDINGS\n' ;;
      NOVERDICT) printf '## Fix\n\n## Not fixed\n\nMissing verdict.\n' ;;
      EDIT) touch stray; printf '## Fix\n\n## Not fixed\n\nVERDICT: CLEAN\n' ;;
    esac
    return
  fi
  if [ "$kind" = review ] || [ "$kind" = lens ]; then
    case "$kind:$p" in
      lens:*"code-review"*) skill=scope ;;
      lens:*"thermo-nuclear-review"*) skill=defects ;;
      lens:*"thermo-nuclear-code-quality-review"*) skill=quality ;;
      lens:*"performance-optimization"*) skill=performance ;;
      lens:*"principle-test-behavior-not-implementation"*) skill=tests ;;
      review:*"thermo-nuclear-code-quality-review"*) skill=review-quality ;;
      review:*"principle-test-behavior-not-implementation"*) skill=review-tests ;;
      review:*"code-review"*) skill=review-scope ;;
      *) echo "unexpected lens prompt" >&2; exit 1 ;;
    esac
    if [ "$kind" = review ]; then
      printf '%s\n' "$p" >>"$FAKE_STATE/prompt-${dir##*/}-$skill"
      git rev-parse HEAD >>"$FAKE_STATE/head-${dir##*/}-$skill"
      # TICKET_LENS_BARRIER=1 holds each ticket lens until all of them have started.
      if [ "${TICKET_LENS_BARRIER:-}" = 1 ]; then
        touch "$FAKE_STATE/ticket-lens-started-$skill"
        while [ ! -e "$FAKE_STATE/ticket-lens-release" ]; do sleep 0.05; done
      fi
      # TICKET_LENS_HOLD=<skill> holds that one ticket lens until the test releases it.
      if [ "${TICKET_LENS_HOLD:-}" = "$skill" ]; then
        touch "$FAKE_STATE/ticket-lens-held"
        while [ ! -e "$FAKE_STATE/ticket-lens-hold-release" ]; do sleep 0.05; done
      fi
    fi
    if [ "$kind" = lens ]; then
      printf '%s\n' "$p" >>"$FAKE_STATE/prompt-${SET_NAME:-feat}-$skill"
      git rev-parse HEAD >>"$FAKE_STATE/head-${SET_NAME:-feat}-$skill"
      if [ "${LENS_BARRIER:-}" = 1 ]; then
        touch "$FAKE_STATE/lens-started-$skill"
        while [ ! -e "$FAKE_STATE/lens-release" ]; do sleep 0.05; done
      fi
    fi
    # Review: RV is a list of KEY=ACTION, KEY = skill/model/round. Default CLEAN. Actions: CLEAN FINDINGS NOVERDICT EDIT COMMIT.
    if [ "$kind" = lens ]; then skill="${SET_NAME:-feat}-$skill"; fi
    n=$(( $(cat "$FAKE_STATE/cnt-$skill-$model" 2>/dev/null || echo 0) + 1 )); echo $n >"$FAKE_STATE/cnt-$skill-$model"
    # REVIEW_BARRIER=1 holds the first review; REVIEW_BARRIER=<ticket> holds only that ticket's review.
    if [ -n "${REVIEW_BARRIER:-}" ] && { [ "$REVIEW_BARRIER" = 1 ] || [ "$REVIEW_BARRIER" = "${dir##*/}" ]; }; then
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
  *"Implement the ticket"*|*"to build the ticket"*)
    [ "${CRASH_TICKET:-}" != "${PWD##*/}" ] || exit 3
    ls built-*.txt >"$FAKE_STATE/seen-${PWD##*/}" 2>/dev/null
    [ "${FAKE:-}" != pairconflict ] || { echo "${PWD##*/}" >shared.txt; }
    if [ "${FAKE:-}" = combo ]; then case "${PWD##*/}" in 01) touch half-a ;; 02) touch half-b ;; esac; fi
    if [ "${FAKE:-}" = conflict ] && [ "${PWD##*/}" = 01 ]; then echo branch >shared.txt; git add shared.txt; git commit -qm Branch; fi
    if { [ "${FAKE:-}" = conflict ] || [ "${FAKE:-}" = advance ]; } && [ "${PWD##*/}" = 01 ]; then
      (cd "$FAKE_MAIN" && echo main >main-change && if [ "$FAKE" = conflict ]; then echo main >shared.txt; fi && git add -A && git commit -qm Main)
    fi
    [ "${REPAIR_BASE:-}" != 1 ] || rm -f base-bad
    echo built >"built-${PWD##*/}${SET_NAME:+-$SET_NAME}.txt"; [ "${FAKE:-}" = badcheck ] && touch bad; [ "${FAKE:-}" = breakverify ] && printf '#!/usr/bin/env bash\nexit 1\n' >"${BREAKPATH:-verify.sh}"; git add -A; git commit -qm Build ;;
  *"Fix every finding in "*"/interrogate.md."*)
    [ -e "$FAKE_STATE/proof-seats" ] && seats="$(tail -n 1 "$FAKE_STATE/proof-seats")" &&
      [ -d "$seats/seat one" ] && [ -d "$seats/seat two" ] || exit 1
    echo fixed >proof-output.txt && git add proof-output.txt && git commit -qm 'Fix proved finding' || exit 1
    touch "$FAKE_STATE/proof-fixed" ;;
  *"Fix every finding"*)
    # The run viewer draws a ticket fix from the findings event before it, so record the last event at each fix.
    tail -n 1 "$FAKE_EVID/timeline.jsonl" >>"$FAKE_STATE/timeline-at-fix-${PWD##*/}" 2>/dev/null
    [ "${NO_FIX_COMMIT:-}" = 1 ] || { echo fix >>"built-${PWD##*/}${SET_NAME:+-$SET_NAME}.txt"; git add -A; git commit -qm Fix; } ;;
  *"Prove the ticket"*)
    echo "$PWD" >>"$FAKE_STATE/prove.log"
    grep -h 'Status' .scratch/*/issues/*.md >"$FAKE_STATE/status-at-prove"
    if [ "${FAKE:-}" = twosets ]; then
      touch "$FAKE_STATE/verified-$SET_NAME"
      for _ in $(seq 200); do [ -f "$FAKE_STATE/verified-feat" ] && [ -f "$FAKE_STATE/verified-other" ] && break; sleep 0.05; done
      [ -f "$FAKE_STATE/verified-feat" ] && [ -f "$FAKE_STATE/verified-other" ] || exit 1
    fi
    [ "${FAKE:-}" != verifyfail ] || exit 1
    verify="$(sed -n 's/^.* Run \(.*\) test one time, in full\..*$/\1/p' <<<"$p")"
    "$verify" test || exit 1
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
    git checkout --theirs shared.txt && git add shared.txt && git commit -qm Merge ;;
  *) echo "unexpected prompt" >&2; exit 1 ;;
esac
  echo ok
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
if [ -n "${MEM_ACK_FILE:-}" ] && [ "$1" = 7 ]; then touch "$MEM_ACK_FILE"; fi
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
  rm -rf "$T/proj" "$T/work" "$T/cli.log" "$T"/prompt-* "$T"/cnt-* "$T"/snap-* "$T"/seen-* "$T"/head-* "$T"/lens-started-* "$T/lens-release" "$T"/ticket-lens-started-* "$T/ticket-lens-release" "$T"/timeline-at-fix-* "$T/prove.log" "$T/status-at-prove" "$T/raced" "$T/full-test.log" "$T/interrogate.log" "$T/proof-seats" "$T/proof-fixed"; mkdir -p "$T/proj"; cd "$T/proj" || exit 1
  git init -q -b main; git config user.email t@t; git config user.name t
  mkdir -p .scratch/feat/issues .claude/skills/v
  echo spec >.scratch/feat/spec.md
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
export PATH="$T/bin:$PATH" WORK_ROOT="$T/work" FACTORY_HOST_DIR="$T/projects" FAKE_STATE="$T" FAKE_MAIN="$T/proj" HEARTBEAT_SECS=1
export HOME="$T/home"
unset CODEX_HOME BUILDER FIXER REVIEWER DESIGN_REVIEWER JUDGE IMPLEMENTER REVIEWERS MERGER MEMINFO MEM_MIN_KIB MEM_POLL_SECS MEM_ACK_FILE
for skill in code-review thermo-nuclear-review thermo-nuclear-code-quality-review performance-optimization principle-test-behavior-not-implementation interrogate arena; do
  for skilldir in "$HOME/.agents/skills" "$HOME/.claude/skills"; do
    mkdir -p "$skilldir/$skill"
    printf '# fake skill\n' >"$skilldir/$skill/SKILL.md"
  done
done
F=(bash "$SRC"); S=.scratch/feat; E="$T/proj/.scratch/feat/factory"
ok=1; check() { if eval "$2"; then echo "  ok: $1"; else echo "  FAIL: $1"; ok=0; fi; }
run() { (cd "$T/proj" && "${F[@]}" run "${1:-$S}") >"$T/run.log" 2>&1; rc=$?; }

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
REQUIRE_SCOPE=1 FAKE=conflict RV='feat-performance/gpt-6.2-sol/1=FINDINGS' run
check "the capped run lands after scoped worker, judge and seat launches" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(sort -u "$T/scoped-agents")" = "$(printf "%s\n" build fix interrogate lens merge proof review ruling seat)" ] &&
  [ "$(grep -cx seat "$T/scoped-agents")" -eq 2 ]
'
setup; run
check "omitting the cap starts agents directly even if systemd-run exists" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && ! grep -q "without a memory cap" "$T/run.log"
'
rm "$T/bin/systemd-run"

mkdir "$T/path-without-systemd"
for utility in awk bash cat cp date dirname flock git grep jq ls mkdir ps rm sed seq tail touch; do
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
check "the reviewer defaults to Codex sol at high effort" "grep -q 'codex.*-m gpt-6.2-sol.*model_reasoning_effort=\"high\"' $T/cli.log"
check "the builder defaults to Claude Opus at medium effort" "grep -qF '$HOME/.claude/skills/tdd/SKILL.md' $T/prompt-01-build && grep -q 'claude.*--model claude-opus-5-5 --effort medium' $T/cli.log"
check "the design reviewer runs the code quality lens on Claude Opus at high effort" "grep -qF '$HOME/.claude/skills/thermo-nuclear-code-quality-review/SKILL.md' $T/prompt-feat-quality && grep -q 'claude.*--model claude-opus-5-5 --effort high' $T/cli.log && grep -qF 'the thermo-nuclear-review skill' $T/prompt-feat-defects"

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
check "the judge resolves a conflict between two tickets" "[ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && ls $E/logs/0[12]-merge.log >/dev/null 2>&1 && grep -q 'claude.*--model claude-opus-5-5 --effort medium' $T/cli.log"

setup; sed_in .scratch/feat/issues/02-u.md 's/Blocked by:\*\* 01/Blocked by:** None/'
sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& ! { [ -f half-a ] \&\& [ -f half-b ]; }/'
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
printf 'MemAvailable: 8388608 kB\n' >"$T/high-meminfo"
(cd "$T/proj" && BARRIER=1 MEMINFO="$T/high-meminfo" MEM_MIN_KIB=2097152 "${F[@]}" run "$S") >"$T/parallel.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/started-01" ] && [ -e "$T/started-02" ] && break; sleep 0.1; done
(cd "$T/proj" && "${F[@]}" status "$S") >"$T/status.log" 2>&1; status_rc=$?
check "two tickets run and a third waits" "[ -e $T/started-01 ] && [ -e $T/started-02 ] && [ ! -e $T/started-04 ]"
check "status shows running, ready and not for agent" "[ $status_rc -eq 3 ] && grep -q '01 .*running:' $T/status.log && grep -q '04 .*ready' $T/status.log && grep -q '03 .*not for agent' $T/status.log"
touch "$T/release"; wait "$runner" || true

setup; rm -f "$T"/started-* "$T/release"; printf 'MemAvailable: 0 kB\n' >"$T/meminfo"; rm -f "$T/mem-checked"
sed_in .scratch/feat/issues/02-u.md 's/Blocked by:\*\* 01/Blocked by:** None/'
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
check "stopping the factory terminates nested implementers before recording stopped" "[ -n '$nested_pid' ] && { [ -z '$nested_state' ] || [[ '$nested_state' = Z* ]]; } && [ \"\$(jq -r .status $E/run.json)\" = stopped ] && [ \"\$(jq -r '.\"01\".state // \"none\"' $E/stage.json)\" = none ]"
[ -z "$nested_pid" ] || kill -KILL "$nested_pid" 2>/dev/null || true

echo "== resume after interruption"
setup; rm -f "$T/review-started" "$T/review-release"
(cd "$T/proj" && REVIEW_BARRIER=1 exec "${F[@]}" run "$S") >"$T/interrupted-review.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/review-started" ] && break; sleep 0.1; done
kill -TERM "$runner"; wait "$runner" || true
run
check "interrupted review resumes without rebuilding" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \"\$(cat $T/cnt-review-scope-gpt-6.2-sol)\" = 3 ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Build$') = 2 ]"
setup; rm -f "$T/review-started" "$T/review-release"
(cd "$T/proj" && REVIEW_BARRIER=02 exec "${F[@]}" run "$S") >"$T/interrupted-review.log" 2>&1 & runner=$!
for _ in $(seq 100); do [ -e "$T/review-started" ] && break; sleep 0.1; done
kill -TERM "$runner"; wait "$runner" || true
tip_before="$(git -C "$T/proj" rev-parse integration/feat)"
run
check "a rerun uses the same integration branch and does not repeat the merged ticket" "[ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && git -C $T/proj merge-base --is-ancestor $tip_before main && [ \"\$(cat $T/cnt-review-scope-gpt-6.2-sol)\" = 3 ] && [ \$(jq -s '[.[] | select(.ticket == \"01\" and .stage == \"merge\" and .outcome == \"passed\")] | length' $E/timeline.jsonl) = 1 ]"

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

echo "== ticket lenses"
M=gpt-6.2-sol O=claude-opus-5-5
setup
(cd "$T/proj" && TICKET_LENS_BARRIER=1 exec "${F[@]}" run "$S") >"$T/run.log" 2>&1 & runner=$!
for _ in $(seq 100); do
  [ -f "$T/ticket-lens-started-review-scope" ] && [ -f "$T/ticket-lens-started-review-quality" ] && [ -f "$T/ticket-lens-started-review-tests" ] && break
  kill -0 "$runner" 2>/dev/null || break
  sleep 0.05
done
check "all three ticket lenses start on the same commit" '
  [ -f "$T/ticket-lens-started-review-scope" ] && [ -f "$T/ticket-lens-started-review-quality" ] && [ -f "$T/ticket-lens-started-review-tests" ] &&
    [ "$(cat "$T"/head-01-review-* | sort -u | wc -l)" -eq 1 ]
'
touch "$T/ticket-lens-release"; wait "$runner"; rc=$?
check "three clean lenses on the same commit merge the ticket in one round" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(jq -rs "map(select(.ticket == \"01\" and .stage == \"review\") | (.round|tostring) + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "1:started 1:clean" ]
'
check "each ticket lens gets the spec prompt, its skill and its role" '
  ticket="$S/issues/01-t.md" &&
    [ "$(cat "$T/prompt-01-review-scope")" = "$(printf "Use the code-review skill on git diff integration/feat...HEAD. The spec source is the ticket %s. Earlier rulings: none.\nChange no file. Approve a change that meets its spec and improves the code, even if it is not perfect. When a finding is one case of a wider defect in the change, name the wider defect. End your final message with exactly one line: VERDICT: FINDINGS if something must change before merge, VERDICT: NITS if you have only optional improvements, or VERDICT: CLEAN." "$ticket")" ] &&
    [ "$(cat "$T/prompt-01-review-quality")" = "$(printf "Use the skill at %s on git diff integration/feat...HEAD. The spec source is the ticket %s. Earlier rulings: none.\nChange no file. Approve a change that meets its spec and improves the code, even if it is not perfect. When a finding is one case of a wider defect in the change, name the wider defect. End your final message with exactly one line: VERDICT: FINDINGS if something must change before merge, VERDICT: NITS if you have only optional improvements, or VERDICT: CLEAN." "$HOME/.claude/skills/thermo-nuclear-code-quality-review/SKILL.md" "$ticket")" ] &&
    [ "$(cat "$T/prompt-01-review-tests")" = "$(printf "Use the principle-test-behavior-not-implementation skill on git diff integration/feat...HEAD. The spec source is the ticket %s. Earlier rulings: none.\nReview the tests in the diff. No tautological test.\nChange no file. Approve a change that meets its spec and improves the code, even if it is not perfect. When a finding is one case of a wider defect in the change, name the wider defect. End your final message with exactly one line: VERDICT: FINDINGS if something must change before merge, VERDICT: NITS if you have only optional improvements, or VERDICT: CLEAN." "$ticket")" ] &&
    [ "$(cat "$T/cnt-review-scope-$M") $(cat "$T/cnt-review-quality-$O") $(cat "$T/cnt-review-tests-$M")" = "2 2 2" ]
'
check "each ticket lens writes its own log and report named by ticket, round and skill" '
  (for skill in code-review thermo-nuclear-code-quality-review principle-test-behavior-not-implementation; do
    [ -f "$E/logs/01-review-r1-$skill.log" ] && [ "$(tail -n 1 "$E/logs/01-review-r1-$skill.md")" = "VERDICT: CLEAN" ] || exit 1
  done)
'

setup; CLAUDE_EARLY_RESULT=1 run
check "a Claude agent resumed by a late background task is judged by its last result" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] && [ "$(grep -c "^VERDICT:" "$E/logs/01-review-r1-thermo-nuclear-code-quality-review.md")" -eq 1 ]
'

setup; RV="review-scope/$M/1=FINDINGS review-quality/$O/1=FINDINGS review-tests/$M/2=FINDINGS" run
r="$E/logs/01-review-r"
check "one fixer gets the reports with findings of each round and the earlier rounds" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(sed -n 1p "$T/prompt-01-fix")" = "Fix every finding in the ## Fix section of ${r}1-ruling.md. Where a finding names a wider defect, fix every case of it in the change. The findings are in ${r}1-code-review.md, ${r}1-thermo-nuclear-code-quality-review.md. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rounds: none. A finding that came back was not fixed at its cause: fix the cause." ] &&
    grep -qFx "Fix every finding in the ## Fix section of ${r}2-ruling.md. Where a finding names a wider defect, fix every case of it in the change. The findings are in ${r}2-principle-test-behavior-not-implementation.md. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rounds: ${r}1-code-review.md, ${r}1-thermo-nuclear-code-quality-review.md, ${r}1-ruling.md. A finding that came back was not fixed at its cause: fix the cause." "$T/prompt-01-fix" &&
    [ "$(grep -c "^Fix every finding" "$T/prompt-01-fix")" -eq 2 ]
'
check "after each fix all three lenses review the new commit, also the clean ones" '
  [ "$(sort -u "$T/head-01-review-scope" | wc -l)" -eq 3 ] && [ "$(wc -l <"$T/head-01-review-scope")" -eq 3 ] &&
    cmp -s "$T/head-01-review-scope" "$T/head-01-review-quality" && cmp -s "$T/head-01-review-scope" "$T/head-01-review-tests"
'
check "the timeline has one started and one result event for each review round" '
  [ "$(jq -rs "map(select(.ticket == \"01\" and .stage == \"review\") | (.round|tostring) + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "1:started 1:findings 2:started 2:findings 3:started 3:clean" ]
'
check "each ticket fix starts after its round recorded findings, so the run viewer can show the fix" '
  [ "$(jq -rs "map(.stage + \":\" + (.round|tostring) + \":\" + .outcome) | join(\" \")" "$T/timeline-at-fix-01")" = "review:1:findings review:2:findings" ]
'

# The factory waits for the spec lens first. It crashes, while the tests lens is held until the test releases it.
setup
(cd "$T/proj" && RV="review-scope/$M/1=CRASH" TICKET_LENS_HOLD=review-tests exec "${F[@]}" run "$S") >"$T/run.log" 2>&1 & runner=$!
for _ in $(seq 200); do
  [ -f "$T/ticket-lens-held" ] && grep -qs 'reviewer diagnostic' "$E/logs/01-review-r1-code-review.log" && break
  kill -0 "$runner" 2>/dev/null || break
  sleep 0.05
done
# A factory that stops waiting at the first crash records the failure now. Give it time to do so.
for _ in $(seq 20); do [ "$(jq -r '."01".state' "$E/stage.json")" = failed ] && break; sleep 0.1; done
check "a crashed lens records no failure while another lens still runs" '
  [ -f "$T/ticket-lens-held" ] && grep -qs "reviewer diagnostic" "$E/logs/01-review-r1-code-review.log" &&
    [ "$(jq -r ".\"01\".state" "$E/stage.json")" = running ]
'
touch "$T/ticket-lens-hold-release"; wait "$runner"; rc=$?
check "a crashed lens fails the ticket after the other two lenses have ended" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
    [ "$(jq -r ".\"01\".state" "$T/snap-review-tests-1-$M")" = running ] &&
    jq -e ".\"01\" | .state == \"failed\" and .stage == \"review\" and .round == 1 and .reason == \"a reviewer exited non-zero\" and .log == \"$E/logs/01-review-r1-code-review.log\"" "$E/stage.json" >/dev/null &&
    [ "$(tail -n 1 "$E/logs/01-review-r1-thermo-nuclear-code-quality-review.md")" = "VERDICT: CLEAN" ] &&
    [ "$(tail -n 1 "$E/logs/01-review-r1-principle-test-behavior-not-implementation.md")" = "VERDICT: CLEAN" ] &&
    [ ! -e "$T/prompt-01-fix" ]
'
for action in NOVERDICT EDIT; do
  setup; RV="review-tests/$M/1=$action" run
  check "a tests lens that returns $action fails the ticket before a fix" '
    [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] && [ ! -e "$T/prompt-01-fix" ] &&
      jq -e ".\"01\" | .state == \"failed\" and .stage == \"review\" and .round == 1" "$E/stage.json" >/dev/null
  '
done

echo "== ticket review loop"
M=gpt-6.2-sol
setup; RV="review-scope/$M/1=FINDINGS review-scope/$M/2=FINDINGS" run
check "one loop passes after two fixes and the ticket lands" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Fix$') = 2 ]"
check "fixes run on Codex sol at medium effort by default, builds stay on the builder" "[ \"\$(grep -c 'codex.*-m gpt-6.2-sol.*model_reasoning_effort=\"medium\"' $T/cli.log)\" = 2 ] && grep -q 'claude.*--model claude-opus-5-5 --effort medium' $T/cli.log"
check "the judge rules on the ticket findings of each round, and later rounds get the earlier rulings" '
  [ "$(grep -c "^Rule on every finding" "$T/prompt-01-ruling")" -eq 2 ] && [ ! -e "$T/prompt-02-ruling" ] &&
    grep -qFx "Rule on every finding in $E/logs/01-review-r1-code-review.md for the change git diff integration/feat...HEAD. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rulings: none. Read the code before you rule." "$T/prompt-01-ruling" &&
    grep -qFx "Rule on every finding in $E/logs/01-review-r2-code-review.md for the change git diff integration/feat...HEAD. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rulings: $E/logs/01-review-r1-ruling.md. Read the code before you rule." "$T/prompt-01-ruling" &&
    grep -qFx "Use the code-review skill on git diff integration/feat...HEAD. The spec source is the ticket $S/issues/01-t.md. Earlier rulings: $E/logs/01-review-r1-ruling.md, $E/logs/01-review-r2-ruling.md." "$T/prompt-01-review-scope"
'
check "timeline shows only the code review before merge" "[ \"\$(jq -rs 'map(select(.ticket == \"01\" and .outcome != \"started\") | .stage + \":\" + (.round|tostring) + \":\" + .outcome) | join(\" \")' $E/timeline.jsonl)\" = 'build:0:passed review:1:findings review:2:findings review:3:clean merge:0:passed' ] && [ \"\$(jq -rs 'map(select(.ticket == \"set\" and .outcome != \"started\") | .stage + \":\" + .outcome) | join(\" \")' $E/timeline.jsonl)\" = 'lenses:clean proof:passed land:passed' ]"
check "snapshot showed the loop and round while reviewing" "[ \"\$(jq -r '.\"01\" | .state + .stage + (.round|tostring)' $T/snap-review-scope-1-$M)\" = runningreview1 ] && [ \"\$(jq -r '.\"01\" | .stage + (.round|tostring)' $T/snap-review-scope-2-$M)\" = review2 ]"
check "the fixer gets the current review and each earlier round" "grep -qF 'Fix every finding in the ## Fix section of $E/logs/01-review-r1-ruling.md. Where a finding names a wider defect, fix every case of it in the change. The findings are in $E/logs/01-review-r1-code-review.md.' $T/prompt-01-fix && grep -qF 'The findings are in $E/logs/01-review-r2-code-review.md. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rounds: $E/logs/01-review-r1-code-review.md, $E/logs/01-review-r1-ruling.md.' $T/prompt-01-fix"
check "ticket review uses the integration diff and the ticket as its spec" "grep -qFx 'Use the code-review skill on git diff integration/feat...HEAD. The spec source is the ticket $S/issues/01-t.md. Earlier rulings: none.' $T/prompt-01-review"
check "the builder builds with the tdd skill and the agreed inputs" "grep -qFx 'Use the skill at $HOME/.claude/skills/tdd/SKILL.md to build the ticket $S/issues/01-t.md. The spec is $S/spec.md. The agreed seams are in the spec'\"'\"'s testing decisions. Ask no question.' $T/prompt-01-build"
check "build and fix limit tests to their changes" "grep -qFx 'Run only the tests that you add or change. The full test suite runs in a later stage.' $T/prompt-01-build && [ \"\$(grep -Fxc 'Run only the tests that you add or change. The full test suite runs in a later stage.' $T/prompt-01-fix)\" = 2 ] && ! grep -Eq 'poteto mode|verify.sh test|tautological' $T/prompt-01-build $T/prompt-01-fix"
setup; RULING=CLEAN RV="review-scope/$M/1=FINDINGS" run
check "a ruling with an empty fix list passes the ticket without a fix and keeps its reason" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] && [ ! -e "$T/prompt-01-fix" ] &&
    grep -qFx "Finding disproved by the spec." "$E/logs/01-review-r1-ruling.md" &&
    [ "$(jq -rs "map(select(.ticket == \"01\" and .stage == \"review\") | (.round|tostring) + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "1:started 1:clean" ]
'
setup; RULING=NOVERDICT RV="review-scope/$M/1=FINDINGS" run
check "a judge without a verdict fails the ticket before a fix" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] && [ ! -e "$T/prompt-01-fix" ] &&
    jq -e ".\"01\" | .state == \"failed\" and .stage == \"review\" and .round == 1 and .log == \"$E/logs/01-review-r1-ruling.md\"" "$E/stage.json" >/dev/null
'

# full_scope / fix_scope N: the first line of the Nth prompt of the spec lens, for a full round and for a fix-only round.
whole="The whole change is git diff"
setup; RV="$(for r in $(seq 1 5); do printf "review-scope/%s/%s=FINDINGS " "$M" "$r"; done) review-scope/$M/6=CRASH" run
grep '^Use ' "$T/prompt-01-review-scope" >"$T/scopes"
check "the first four ticket rounds review the whole change, and a later round only the fix before it" '
  [ "$rc" -ne 0 ] && [ "$(wc -l <"$T/scopes")" -eq 6 ] &&
    [ "$(grep -c "^Use the code-review skill on git diff integration/feat\.\.\.HEAD\. The spec source" "$T/scopes")" -eq 4 ] &&
    grep -qF "Use the code-review skill on git diff $(sed -n 4p "$T/head-01-review-scope")..HEAD, the fix for $E/logs/01-review-r4-ruling.md. $whole integration/feat...HEAD. " <(sed -n 5p "$T/scopes") &&
    grep -qF "Use the code-review skill on git diff $(sed -n 5p "$T/head-01-review-scope")..HEAD, the fix for $E/logs/01-review-r5-ruling.md. $whole integration/feat...HEAD. " <(sed -n 6p "$T/scopes")
'
(cd "$T/proj" && "${F[@]}" retry "$S" 01) >/dev/null 2>&1
run
check "a retry starts with a review of the whole change" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
    grep "^Use " "$T/prompt-01-review-scope" | sed -n 7p | grep -q "^Use the code-review skill on git diff integration/feat\.\.\.HEAD\. The spec source"
'
setup; RV="$(for r in $(seq 1 5); do printf "feat-scope/%s/%s=FINDINGS " "$M" "$r"; done)" run
grep '^Use ' "$T/prompt-feat-scope" >"$T/scopes"
check "the first four set rounds review the whole change, and a later round only the fix before it" '
  [ "$rc" -eq 0 ] && [ "$(wc -l <"$T/scopes")" -eq 6 ] &&
    [ "$(grep -c "^Use the code-review skill to review git diff main\.\.\.HEAD\. Report on" "$T/scopes")" -eq 4 ] &&
    grep -qF "Use the code-review skill to review git diff $(sed -n 4p "$T/head-feat-scope")..HEAD, the fix for $E/logs/set-lenses/000004/ruling.md. $whole main...HEAD. " <(sed -n 5p "$T/scopes") &&
    grep -qF "Use the code-review skill to review git diff $(sed -n 5p "$T/head-feat-scope")..HEAD, the fix for $E/logs/set-lenses/000005/ruling.md. $whole main...HEAD. " <(sed -n 6p "$T/scopes")
'

setup; RV="review-scope/$M/1=EDIT" run
check "reviewer that edits the worktree fails the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\" | .state + .stage + (.round|tostring)' $E/stage.json)\" = failedreview1 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q 'changed HEAD or the worktree'"
setup; RV="review-scope/$M/1=COMMIT" run
check "reviewer that changes HEAD fails before merge" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\" | .state + .stage' $E/stage.json)\" = failedreview ]"
for action in SWITCH DETACH; do
  setup; RV="review-scope/$M/1=$action" run
  check "reviewer $action at the same commit fails before landing" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && jq -r '.\"01\".reason' $E/stage.json | grep -q 'changed HEAD or the worktree'"
done

setup; RV="review-scope/$M/1=CRASH" run
check "reviewer's crash names its diagnostic log" "[ $rc -ne 0 ] && [ \"\$(jq -r '.\"01\".log' $E/stage.json)\" = $E/logs/01-review-r1-code-review.log ] && grep -q 'reviewer diagnostic' \"\$(jq -r '.\"01\".log' $E/stage.json)\""
setup; RV="review-scope/$M/1=NOVERDICT" run
check "missing verdict fails the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && jq -r '.\"01\".reason' $E/stage.json | grep -q VERDICT && [ -s \"\$(jq -r '.\"01\".log' $E/stage.json)\" ]"
for action in EXTRA DUPLICATE; do
  setup; RV="review-scope/$M/1=$action" run
  check "$action verdict fails the ticket" "[ $rc -ne 0 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q VERDICT"
done
setup; RV="review-scope/$M/1=FINDINGS" NO_FIX_COMMIT=1 run
check "fixer must commit its changes, and its failure adds no second result to the round" "[ $rc -ne 0 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q 'fixer made no commit' && [ \"\$(jq -rs 'map(select(.ticket == \"01\" and .stage == \"review\") | (.round|tostring) + \":\" + .outcome) | join(\" \")' $E/timeline.jsonl)\" = '1:started 1:findings' ]"
setup; RV="$(for r in $(seq 1 15); do printf "review-scope/%s/%s=FINDINGS " "$M" "$r"; done)" run
check "findings after 15 rounds fail the ticket" "[ $rc -ne 0 ] && [ \"\$(st 01)\" = ready-for-agent ] && [ \"\$(jq -r '.\"01\" | .state + (.round|tostring)' $E/stage.json)\" = failed15 ] && jq -r '.\"01\".reason' $E/stage.json | grep -q '15 rounds' && [ \$(git -C $T/proj log --all --format=%s | grep -c '^Fix$') = 14 ] && [ \"\$(cat $T/cnt-review-quality-claude-opus-5-5) \$(cat $T/cnt-review-tests-$M)\" = '15 15' ] && [ \"\$(jq -rs 'map(select(.ticket == \"01\" and .stage == \"review\" and .round >= 14) | (.round|tostring) + \":\" + .outcome) | join(\" \")' $E/timeline.jsonl)\" = '14:started 14:findings 15:started 15:failed' ]"

(cd "$T/proj" && "${F[@]}" retry "$S" 01) >/dev/null 2>&1
RV="review-scope/$M/16=FINDINGS" run
check "the round limit holds across a retry: one more review, no new fix" "[ $rc -ne 0 ] && [ \"\$(jq -r '.\"01\" | .state + (.round|tostring)' $E/stage.json)\" = failed16 ] && [ \$(git -C $T/proj log --all --format=%s | grep -c '^Fix$') = 14 ]"

setup; RV="review-quality/$O/1=NITS" run
check "a report with only optional improvements passes the ticket without a fix" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ ! -e $T/prompt-01-fix ] && [ \"\$(jq -rs 'map(select(.ticket == \"01\" and .stage == \"review\") | (.round|tostring) + \":\" + .outcome) | join(\" \")' $E/timeline.jsonl)\" = '1:started 1:clean' ]"
check "the run log names the report that holds optional improvements" "grep -qF 'optional improvements in $E/logs/01-review-r1-thermo-nuclear-code-quality-review.md' $T/run.log"
setup; RV="feat-quality/$O/1=NITS" run
check "set lenses with only optional improvements need no ruling" "[ $rc -eq 0 ] && [ ! -e $T/prompt-set-ruling ] && [ \"\$(st 01)\" = done ]"

setup; RV="review-scope/$M/1=FINDINGS review-scope/$M/2=CRASH" run
first_report="$E/logs/01-review-r1-code-review.md"
(cd "$T/proj" && "${F[@]}" retry "$S" 01); retry_rc=$?
RV="review-scope/$M/3=FINDINGS" run
check "retry keeps earlier ticket findings and shares them with the fixer" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] &&
  grep -qF "FINDING-$M-review-scope-r1" "$first_report" &&
  grep -qFx "Fix every finding in the ## Fix section of $E/logs/01-review-r3-ruling.md. Where a finding names a wider defect, fix every case of it in the change. The findings are in $E/logs/01-review-r3-code-review.md. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rounds: $first_report, $E/logs/01-review-r1-ruling.md. A finding that came back was not fixed at its cause: fix the cause." "$T/prompt-01-fix" &&
  grep -qFx "Use the code-review skill on git diff integration/feat...HEAD. The spec source is the ticket $S/issues/01-t.md. Earlier rulings: $E/logs/01-review-r1-ruling.md." "$T/prompt-01-review-scope" &&
  [ "$(jq -rs "map(select(.ticket == \"01\" and .stage == \"review\") | (.round|tostring) + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "1:started 1:findings 2:started 2:failed 3:started 3:findings 4:started 4:clean" ]
'

setup; RV="review-scope/$M/1=FINDINGS review-scope/$M/2=CRASH" run
# An older factory named its one review report 01-review-rN-1. Retry must keep it in the history.
for ext in log md; do
  mv "$E/logs/01-review-r1-code-review.$ext" "$E/logs/01-review-r1-1.$ext"
  rm -f "$E/logs/01-review-r1-thermo-nuclear-code-quality-review.$ext" "$E/logs/01-review-r1-principle-test-behavior-not-implementation.$ext"
done
(cd "$T/proj" && "${F[@]}" retry "$S" 01); retry_rc=$?
RV="review-scope/$M/3=FINDINGS" run
check "retry keeps earlier findings in the report names of an older factory" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] &&
  grep -qFx "Fix every finding in the ## Fix section of $E/logs/01-review-r3-ruling.md. Where a finding names a wider defect, fix every case of it in the change. The findings are in $E/logs/01-review-r3-code-review.md. The ticket is $S/issues/01-t.md and the spec is $S/spec.md. Earlier rounds: $E/logs/01-review-r1-1.md, $E/logs/01-review-r1-ruling.md. A finding that came back was not fixed at its cause: fix the cause." "$T/prompt-01-fix"
'

setup; RV="review-quality/$O/1=CRASH" run
# The older one-reviewer factory wrote this marker when its spec review passed.
git -C "$T/work/proj/feat/01" rev-parse HEAD >"$E/markers/01-review"
(cd "$T/proj" && "${F[@]}" retry "$S" 01); retry_rc=$?
run
check "a review marker of the older factory does not skip the three lenses" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
    [ "$(cat "$T/head-01-review-scope" "$T/head-01-review-quality" "$T/head-01-review-tests" | wc -l)" -eq 6 ] &&
    [ -f "$E/logs/01-review-r2-thermo-nuclear-code-quality-review.md" ] && [ -f "$E/logs/01-review-r2-principle-test-behavior-not-implementation.md" ]
'

echo "== lens rounds"
setup
(cd "$T/proj" && LENS_BARRIER=1 exec "${F[@]}" run "$S") >"$T/run.log" 2>&1 & runner=$!
for _ in $(seq 100); do
  [ -f "$T/lens-started-scope" ] && [ -f "$T/lens-started-defects" ] && [ -f "$T/lens-started-quality" ] && [ -f "$T/lens-started-performance" ] && break
  kill -0 "$runner" 2>/dev/null || break
  sleep 0.05
done
status="$(cd "$T/proj" && "${F[@]}" status "$S")"; status_rc=$?
check "all four set lenses start on the same commit before verification" "[ -f $T/lens-started-scope ] && [ -f $T/lens-started-defects ] && [ -f $T/lens-started-quality ] && [ -f $T/lens-started-performance ] && [ \$(sort -u $T/head-feat-* | wc -l) = 1 ] && [ ! -e $T/prove.log ]"
check "running set status shows the lens round" "[ $status_rc = 3 ] && grep -qFx 'set: running: lenses, round 1' <<<'$status'"
touch "$T/lens-release"; wait "$runner"; rc=$?
check "clean lenses allow verification and landing" "[ $rc = 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && jq -se 'map(select(.ticket == \"set\" and .outcome != \"started\")) | .[0] | .stage == \"lenses\" and .round == 1 and .outcome == \"clean\"' $E/timeline.jsonl >/dev/null"

check "no set lens round starts the tests lens" '[ ! -e "$T/lens-started-tests" ] && [ ! -e "$T/prompt-feat-tests" ] && ! ls "$E"/logs/set-lenses/*/r*-principle-test-behavior-not-implementation.* >/dev/null 2>&1'
check "each lens gets the specified skill and the full-set prompt" '
  (for pair in scope:code-review defects:thermo-nuclear-review quality:thermo-nuclear-code-quality-review performance:performance-optimization; do
    ref="the ${pair#*:} skill"; [ "${pair%:*}" != quality ] || ref="the skill at $HOME/.claude/skills/${pair#*:}/SKILL.md"
    grep -qFx "Use $ref to review git diff main...HEAD. Report on the code that the diff changes and on behaviour that the spec requires. The spec is $S/spec.md and the tickets are in $S/issues. Earlier rulings: none." "$T/prompt-feat-${pair%:*}" || exit 1
  done) &&
    grep -qFx "Do not measure or optimise. Check the diff against the patterns that the skill lists." "$T/prompt-feat-performance"
'

echo "== set rulings"
setup; RULING=CLEAN RV="feat-scope/$M/1=FINDINGS feat-performance/$M/1=FINDINGS" run
check "one judge can rule a finding round clean and record it in the landing commit" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(grep -c "^Rule on every finding" "$T/prompt-set-ruling")" -eq 1 ] &&
    grep -q "^claude .*--model claude-opus-5-5.*--effort medium" "$T/cli.log" &&
    [ ! -e "$T/prompt-set-fix" ] && [ "$(wc -l <"$T/head-feat-scope")" -eq 1 ] &&
    [ -s "$T/prove.log" ] &&
    git -C "$T/proj" diff-tree --no-commit-id --name-only -r main | grep -q "$S/rulings/.*\.md$" &&
    git -C "$T/proj" diff-tree --no-commit-id --name-only -r main | grep -qx "$S/issues/01-t.md" &&
    grep -rFxq "Finding disproved by the spec." "$T/proj/$S/rulings"
'
check "the ruling prompt gives the judge every finding and the exact ruling instructions" '
  prompt="$T/prompt-set-ruling" &&
    grep -qE "^Rule on every finding in .*/r1-code-review.md, .*/r1-performance-optimization.md for the change git diff main\.\.\.HEAD\. The spec is $S/spec.md and the tickets are in $S/issues\. Earlier rulings: none\. Read the code before you rule\.$" "$prompt" &&
    grep -qFx "The default is to fix. Leave a finding out of the fix list only for one of these reasons, and give the reason:" "$prompt" &&
    grep -qFx -- "- Wrong: quote the code line or the spec line that disproves it." "$prompt" &&
    grep -qFx -- "- Out of scope: it asks for behaviour that the spec and the tickets do not name." "$prompt" &&
    grep -qFx "A defect in changed code is always in scope. So is behaviour that the spec requires and the diff does not deliver." "$prompt" &&
    grep -qFx "A finding that an earlier ruling left out and that a reviewer reports again goes on the fix list." "$prompt" &&
    grep -qFx "Write \"## Fix\" with the findings to fix, then \"## Not fixed\" with each other finding and its reason." "$prompt" &&
    grep -qFx "VERDICT: CLEAN means that the fix list is empty." "$prompt" &&
    grep -qFx "Change no file. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS." "$prompt"
'

for action in NOVERDICT EDIT; do
  setup; RULING="$action" RV="feat-performance/$M/1=FINDINGS" run
  status="$(cd "$T/proj" && "${F[@]}" status "$S")"; status_rc=$?
  check "a judge that returns $action stops the set before a fix or landing" '
    [ "$rc" -ne 0 ] && [ "$status_rc" -eq 1 ] &&
      [ "$(st 01)$(st 02)" = ready-for-agentready-for-agent ] &&
      [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] &&
      [ ! -e "$T/prompt-set-fix" ] && [ ! -e "$T/prove.log" ] &&
      grep -q "^set: failed at lenses, round 1:" <<<"$status"
  '
done

setup; RV="feat-scope/$M/1=FINDINGS feat-performance/$M/1=FINDINGS feat-defects/$M/2=FINDINGS" run
check "the fixer receives the ruling and earlier rounds, and every lens reviews each fix" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(grep -c "^Fix every finding" "$T/prompt-set-fix")" -eq 2 ] &&
    [ "$(grep -c "^Rule on every finding" "$T/prompt-set-ruling")" -eq 2 ] &&
    first="$(sed -n "1s/^Fix every finding in the ## Fix section of \(.*\/ruling\.md\)\. Where a finding names a wider defect, fix every case of it in the change\. The findings are in .*\. The spec is .* Earlier rounds: none\..*/\1/p" "$T/prompt-set-fix")" &&
    [ -f "$first" ] &&
    grep -qF "The findings are in ${first%/*}/r1-code-review.md, ${first%/*}/r1-performance-optimization.md. The spec is $S/spec.md and the tickets are in $S/issues. Earlier rounds: none." "$T/prompt-set-fix" &&
    grep -qE "^Fix every finding in the ## Fix section of .*/ruling.md.*Earlier rounds: .*/r1-code-review.md, .*/r1-performance-optimization.md, .*" "$T/prompt-set-fix" &&
    grep -qF "Earlier rulings: $first." "$T/prompt-set-ruling" &&
    [ "$(sort -u "$T/head-feat-scope" | wc -l)" -eq 3 ] &&
    (for skill in scope defects quality performance; do
      cmp -s "$T/head-feat-scope" "$T/head-feat-$skill" &&
        grep -qF "Earlier rulings: $first." "$T/prompt-feat-$skill" || exit 1
    done)
'

setup; FAKE=verifyfail RULING=CLEAN RV="feat-performance/$M/1=FINDINGS" run
check "proof failure holds rulings off main" '
  [ "$rc" -ne 0 ] && [ ! -e "$T/proj/$S/rulings" ] && [ "$(st 01)$(st 02)" = ready-for-agentready-for-agent ]
'
(cd "$T/proj" && "${F[@]}" retry "$S" set)
(cd "$T/proj" && echo retry >retry.txt && git add retry.txt && git commit -qm "Advance main before retry")
RULING=CLEAN RV="feat-performance/$M/2=FINDINGS" run
check "a retry on a different commit preserves earlier ruling text for reviewers and landing" '
  [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(grep -c "^Rule on every finding" "$T/prompt-set-ruling")" -eq 2 ] &&
    grep -qE "Earlier rulings: .*/ruling.md\." "$T/prompt-feat-performance" &&
    [ "$(git -C "$T/proj" diff-tree --no-commit-id --name-only -r main | grep -c "^$S/rulings/.*\.md$")" -eq 2 ]
'

for action in NOVERDICT EDIT SWITCH; do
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
    [ "$(grep -c "^Fix every finding" "$T/prompt-set-fix")" -eq 14 ]
'

setup
mv "$HOME/.agents/skills/performance-optimization/SKILL.md" "$T/performance-skill"
run
check "preflight reports the missing reviewer lens skill before any work starts" '
  [ "$rc" -ne 0 ] && grep -q "lens skill.*performance-optimization.*codex" "$T/run.log" &&
    [ ! -e "$E" ] && [ ! -e "$T/cli.log" ]
'
mv "$T/performance-skill" "$HOME/.agents/skills/performance-optimization/SKILL.md"
setup
mv "$HOME/.agents/skills/principle-test-behavior-not-implementation/SKILL.md" "$T/tests-skill"
run
check "preflight reports the missing tests lens skill, which only tickets run, before any work starts" '
  [ "$rc" -ne 0 ] && grep -q "lens skill.*principle-test-behavior-not-implementation.*codex" "$T/run.log" &&
    [ ! -e "$E" ] && [ ! -e "$T/cli.log" ]
'
mv "$T/tests-skill" "$HOME/.agents/skills/principle-test-behavior-not-implementation/SKILL.md"

echo "== roles"
setup; BUILDER=claude:builder-test:low FIXER=claude:fixer-test:low REVIEWER=claude:reviewer-test:high DESIGN_REVIEWER=codex:design-test:medium JUDGE=codex:judge-test:high FAKE=conflict run
check "role overrides choose the CLI, model and effort" "grep -q 'codex.*-m judge-test.*model_reasoning_effort=\"high\"' $T/cli.log && grep -q 'codex.*-m design-test.*model_reasoning_effort=\"medium\"' $T/cli.log && grep -q 'claude.*--model builder-test --effort low' $T/cli.log && grep -q 'claude.*--model reviewer-test --effort high' $T/cli.log && [ \"\$(st 01)\" = done ]"
check "the builder resolves the merge conflict and tests only the conflicted files" "grep -q 'claude.*--model builder-test --effort low' $T/cli.log && grep -qF 'Run only the tests for the files that had conflicts.' $T/prompt-set-merge"
check "a Claude reviewer gets skill file paths" "grep -qF '$HOME/.claude/skills/code-review/SKILL.md' $T/prompt-01-review && grep -qF 'the thermo-nuclear-code-quality-review skill' $T/prompt-feat-quality"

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
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
git add -A; git commit -qm other; git branch ticket/feat-01
run .scratch/other
check "another set's ticket 01 does not collide" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md"

echo "== no commits message"; export FAKE=nocommit; setup; run; unset FAKE
check "reason names the missing commits" "jq -r '.\"01\".reason' $E/stage.json | grep -q 'no commits'"
unset FAKE

echo "== final proof"
setup; run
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
  grep -qFx "Prove the ticket set on a real instance with the verify skill at .claude/skills/v/SKILL.md, run from this worktree. Run .claude/skills/v/verify.sh test one time, in full. If anything fails, fix it, then prove it again. The spec is $S/spec.md and the tickets are in $S/issues. Do not deploy, release or push." "$T/prompt-set-proof" &&
  grep -qFx "Read $HOME/.claude/skills/interrogate/SKILL.md and follow it. It uses $HOME/.claude/skills/arena/SKILL.md." "$T/prompt-set-interrogate" &&
  grep -qFx "Scope: git diff main...HEAD. Intent: the spec $S/spec.md and the tickets in $S/issues. Ask no question." "$T/prompt-set-interrogate" &&
  [ "$(sed -n 3p "$T/prompt-set-interrogate")" = "Reviewers: two seats. Ignore every pstack models rule file. Start both seats in one foreground command and wait for them. The command for one seat is: codex exec --dangerously-bypass-approvals-and-sandbox -m gpt-6.2-sol -c model_reasoning_effort=\\\"high\\\" -C <seat worktree> -o <seat report> - < <seat prompt>" ] &&
  grep -qFx "VERDICT: CLEAN means that you keep no finding." "$T/prompt-set-interrogate" &&
  grep -q "^claude .*--model claude-opus-5-5 --effort medium" "$T/cli.log" &&
  [ "$(wc -l <"$T/prompt-set-interrogate")" -eq 6 ] &&
  [ "$(tail -n 1 "$T/prompt-set-interrogate")" = "Change no file in this worktree. End your final message with exactly one line: VERDICT: CLEAN or VERDICT: FINDINGS." ]
'

setup; INTERROGATE=findings run
check "a kept finding reaches the fixer directly and its report lands with the clean report" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ ! -e "$T/prompt-set-ruling" ] &&
  grep -qFx "Fix every finding in the Findings section of $E/logs/set-proof/000001/interrogate.md. The tickets are in $S/issues and the spec is $S/spec.md. Earlier rounds: none. A finding that came back was not fixed at its cause: fix the cause." "$T/prompt-set-fix" &&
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
check "a verification commit returns to every lens before interrogate" '
  [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(wc -l <"$T/prove.log")" -eq 1 ] &&
  [ "$(wc -l <"$T/full-test.log")" -eq 2 ] &&
  [ "$(wc -l <"$T/interrogate.log")" -eq 1 ] &&
  [ "$(cat "$T/interrogate.log")" = "$(git -C "$T/proj" rev-parse main^)" ] &&
  for skill in scope defects quality performance; do
    cmp -s "$T/full-test.log" "$T/head-feat-$skill" || exit 1
  done &&
  ls "$E"/logs/set-lenses/000002/r2-code-review.* >/dev/null 2>&1 && ! ls "$E"/logs/set-lenses/000002/r1-* >/dev/null 2>&1 &&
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
  [ -d "$(cat "$T/proof-seats")/seat one" ]
'
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "retry removes stranded seats and reuses verification of the same commit" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)" = done ] &&
  [ "$(wc -l <"$T/full-test.log")" -eq 1 ] &&
  [ "$(git -C "$T/proj" worktree list | wc -l)" -eq 1 ] &&
  [ "$(cat "$T/proof-seats")" = "$T/work/proj/feat/seats/000001" ] && [ ! -e "$T/work/proj/feat/seats" ]
'
setup; INTERROGATE=missing run
check "a clean verdict with no report leaves main unchanged" '
  [ "$rc" -ne 0 ] && [ "$(st 01)" = ready-for-agent ] &&
  [ "$(git -C "$T/proj" rev-list --count main)" -eq 1 ] &&
  [ "$(jq -r .set.reason "$E/stage.json")" = "interrogate did not write a report" ]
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

echo "== safe landing"
setup; git config merge.ff only; FAKE=advance REQUIRE_MAIN=1 run
check "main is merged before verification with merge.ff=only" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ -f $T/proj/main-change ]"
setup; echo base >shared.txt; git add shared.txt; git commit -qm base; FAKE=conflict REQUIRE_MAIN=1 run
check "merger resolves and commits a conflict before verification" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \"\$(cat $T/proj/shared.txt)\" = main ] && grep -q 'claude.*--model claude-opus-5-5 --effort medium' $T/cli.log"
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
setup; FAIL_MERGE_CHECK=1 run
(cd "$T/proj" && "${F[@]}" retry "$S" 01); retry_rc=$?
run
check "retry skips the passed build" "[ \$(jq -s '[.[] | select(.ticket == \"01\" and .stage == \"build\" and .outcome == \"passed\")] | length' $E/timeline.jsonl) = 1 ]"
check "retry skips the passed review and lands" "[ $retry_rc -eq 0 ] && [ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \"\$(cat $T/cnt-review-scope-$M)\" = 2 ]"
setup; FAIL_MERGE_CHECK=1 run
(cd "$T/work/proj/feat/01" && echo extra >extra && git add extra && git commit -qm Extra)
(cd "$T/proj" && "${F[@]}" retry "$S" 01); run
check "a new branch commit reruns the review before landing" "[ $rc -eq 0 ] && [ \"\$(cat $T/cnt-review-scope-$M)\" = 3 ]"
setup; FAKE=verifyfail run; unset FAKE
first_review="$(cat "$T/cnt-review-scope-$M")"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "retry of a failed verification proves again without repeating the tickets" "[ $retry_rc -eq 0 ] && [ $rc -eq 0 ] && [ \"\$(st 01)\$(st 02)\" = donedone ] && [ \"\$(cat $T/cnt-review-scope-$M)\" = $first_review ] && [ \$(wc -l <$T/prove.log) = 2 ] && [ \$(jq -s '[.[] | select(.ticket == \"01\" and .stage == \"merge\" and .outcome == \"passed\")] | length' $E/timeline.jsonl) = 1 ]"
check "retry of a failed verification reuses the clean lens round on the same commit" '[ "$(wc -l <"$T/head-feat-scope")" -eq 1 ]'
# An older factory ran a tests lens in the set and stopped after its round 1 ruling.
setup; RULING=NOVERDICT RV="feat-scope/$M/1=FINDINGS" run
old_round="$E/logs/set-lenses/000001"
printf 'FINDING old tests lens\nVERDICT: FINDINGS\n' >"$old_round/r1-principle-test-behavior-not-implementation.md"
printf '## Fix\n\nFix the reported issue.\n\n## Not fixed\n\nVERDICT: FINDINGS\n' >"$old_round/ruling.md"
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
run
check "a set stopped in the lens stage by an older factory resumes with four lenses in the next round" '
  [ "$retry_rc" -eq 0 ] && [ "$rc" -eq 0 ] && [ "$(st 01)$(st 02)" = donedone ] &&
    [ "$(jq -rs "map(select(.ticket == \"set\" and .stage == \"lenses\" and .outcome != \"started\") | (.round|tostring) + \":\" + .outcome) | join(\" \")" "$E/timeline.jsonl")" = "1:failed 2:clean" ] &&
    [ "$(ls "$E/logs/set-lenses/000002" | grep -c "^r2-.*\.md$")" -eq 4 ] &&
    [ ! -e "$E/logs/set-lenses/000002/r2-principle-test-behavior-not-implementation.md" ] && [ ! -e "$T/prompt-feat-tests" ] &&
    grep -qFx "Use the code-review skill to review git diff main...HEAD. Report on the code that the diff changes and on behaviour that the spec requires. The spec is $S/spec.md and the tickets are in $S/issues. Earlier rulings: $old_round/ruling.md." "$T/prompt-feat-scope"
'
setup; sed_in .claude/skills/v/verify.sh 's/\[ ! -f bad \]/[ ! -f bad ] \&\& { [ -z "${MAINFAIL:-}" ] || [ -z "$landed" ]; }/'; git add -A; git commit -qm mainfail
MAINFAIL=1 run
(cd "$T/proj" && "${F[@]}" retry "$S" set); retry_rc=$?
check "retry clears the halt and updates the stopped run state" "[ $retry_rc -eq 0 ] && [ ! -f $E/halt ] && [ \"\$(jq -r .halted $E/run.json)\" = false ]"
run
check "retry after fast-forward does not rebuild" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ] && [ \$(git -C $T/proj log --format=%s | grep -c '^Build$') = 2 ]"
setup; mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
printf '# 01: o\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' >.scratch/other/issues/01-o.md
git add -A; git commit -qm other; mkdir -p "$E"; printf "*\n" >"$E/.gitignore"; exec 7>"$E/merge.lock"; flock -x 7
run .scratch/other
check "another ticket set lands while this set's merge lock is held" "[ $rc -eq 0 ] && grep -q 'Status:\*\* done' $T/proj/.scratch/other/issues/01-o.md"
flock -u 7; exec 7>&-

echo "== concurrent ticket sets protect main"
setup; rm -f "$T/verified-feat" "$T/verified-other" "$T/main-check" "$T/release-main" "$T/feat.rc" "$T/other.rc"
mkdir -p .scratch/other/issues; echo spec >.scratch/other/spec.md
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
setup; mkdir .stfolder; run
check "Syncthing copy outside the host project root refused, no evidence" "[ $rc -ne 0 ] && grep -q 'Syncthing copy' $T/run.log && [ ! -e $E ]"
setup; mkdir .stfolder; FACTORY_HOST_DIR=$T run
check "Syncthing folder inside the host project root runs" "[ $rc -eq 0 ] && [ \"\$(st 01)\" = done ]"

[ "$ok" = 1 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
