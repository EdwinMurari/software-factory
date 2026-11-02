#!/usr/bin/env bash
# Tests for scripts/orchestrate.sh with fake claude and codex. Usage: orchestrate.test.sh [ORCHESTRATE_SCRIPT]. Needs Berry.
set -uo pipefail
SRC="$(readlink -f "${1:-$(dirname "$0")/../scripts/orchestrate.sh}")"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
cat >"$T/bin/claude" <<'X'
#!/usr/bin/env bash
p="$(cat)"; id="$(git rev-parse --abbrev-ref HEAD)"; id="${id#ticket/}"
case "$p" in
  *"has conflicts"*) printf 'merged\n' >shared.txt; git add -A; git commit -qm "Merge main" --no-edit ;;
  *"Implement the ticket"*)
    echo "$id" >"t$id.txt"
    { [ "$id" = 01 ] || [ "$id" = 04 ]; } && echo "$id" >shared.txt
    [ "${FAKE:-}" = halt ] && touch broken-on-main-only
    git add -A; git commit -qm "Build $id" ;;
  *"Fix every finding"*) echo fixed >>"t$id.txt"; git add -A; git commit -qm "Fix $id" ;;
  *"Prove the ticket"*) ;;
  *) echo "unexpected prompt" >&2; exit 1 ;;
esac
echo ok
X
cat >"$T/bin/codex" <<'X'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do case "$1" in -C) dir=$2; shift ;; -o) out=$2; shift ;; esac; shift; done
cat >/dev/null
seen="$FAKE_STATE/reviewed-$(echo "$dir" | tr / _)"
case "${FAKE:-}" in
  noverdict) echo "looks fine" >"$out" ;;
  edit) echo x >"$dir/stray"; echo "VERDICT: CLEAN" >"$out" ;;
  *) if [ -f "$seen" ]; then echo "VERDICT: CLEAN" >"$out"; else touch "$seen"; printf 'x.txt:1 nit\nVERDICT: FINDINGS\n' >"$out"; fi ;;
esac
X
chmod +x "$T/bin/"*

# repo DIR SET SKILL ID:BLOCKERS:STATUS...: a main checkout with one ticket set and a fake verify skill.
repo() {
  local dir=$1 set=$2 skill=$3 t id b s; shift 3
  mkdir -p "$dir/$set/issues" "$dir/$skill"; cd "$dir"
  git init -q -b main; git config user.email t@t; git config user.name t
  printf '# verify\n' >"$skill/SKILL.md"
  # check fails on a main checkout (.git is a folder there, a file in worktrees) when the marker is present
  printf '#!/usr/bin/env bash\ncase "$1" in check) ! { [ -f broken-on-main-only ] && [ -d .git ]; } ;; test) true ;; esac\n' >"$skill/verify.sh"
  chmod +x "$skill/verify.sh"; echo base >shared.txt; echo spec >"$set/spec.md"
  for t in "$@"; do IFS=: read -r id b s <<<"$t"
    printf '# %s: t\n\n**Blocked by:** %s\n\n**Status:** %s\n' "$id" "$b" "$s" >"$set/issues/$id-t.md"; done
  git add -A; git commit -qm init
}
setup() {
  rm -rf "$T/sf" "$T/viewer" "$T/work" "$T"/reviewed-*
  repo "$T/viewer" .scratch/simple-factory-viewer .claude/skills/verify-factory-run-viewer 01:None:ready-for-agent
  repo "$T/sf" .scratch/simple-factory .claude/skills/verify-software-factory "$@"
  mkdir -p scripts; cp "$SRC" scripts/orchestrate.sh; git add -A; git commit -qm script
}
st() { /usr/bin/grep -m1 Status "$1" | sed 's/.*:\** *//'; }
export PATH="$T/bin:$PATH" WORK_ROOT="$T/work" VIEWER_MAIN="$T/viewer" FAKE_STATE="$T"
unset IMPLEMENTER REVIEWERS MERGER
O="$T/sf/scripts/orchestrate.sh"
ok=1; check() { if eval "$2"; then echo "  ok: $1"; else echo "  FAIL: $1"; ok=0; fi; }

echo "== happy path"
unset FAKE; setup 01:None:ready-for-agent 02:01:ready-for-agent 03:None:needs-triage 04:None:ready-for-agent
"$O" run >"$T/run.log" 2>&1; echo "  exit $?"
I=$T/sf/.scratch/simple-factory/issues
for id in 01 02 04; do check "sf $id done" "[ \"\$(st $I/$id-t.md)\" = done ]"; done
check "sf 03 untouched" "[ \"\$(st $I/03-t.md)\" = needs-triage ]"
check "viewer 01 done" "[ \"\$(st $T/viewer/.scratch/simple-factory-viewer/issues/01-t.md)\" = done ]"
check "merger resolved conflict" "[ \"\$(cat $T/sf/shared.txt)\" = merged ]"
check "no branches or worktrees" "[ -z \"\$(git -C $T/sf branch --list 'ticket/*')\$(git -C $T/viewer branch --list 'ticket/*')\" ] && [ \$(git -C $T/sf worktree list | wc -l) = 1 ]"
check "fix rounds ran" "ls $T/work/sf/simple-factory/state/logs | /usr/bin/grep -q review-fix-r1"
check "work under WORK_ROOT per repo" "[ -d $T/work/viewer/simple-factory-viewer/state ]"
check "running copy used" "[ -f $T/work/sf/orchestrate.sh ]"
check "AEST log lines" "/usr/bin/grep -q 'AEST \[simple-factory-viewer\] 01 done' $T/run.log"
"$O" status

for FAKE in noverdict edit halt; do
  export FAKE; echo "== $FAKE"; setup 01:None:ready-for-agent 02:01:ready-for-agent
  "$O" run >"$T/run.log" 2>&1; "$O" status | sed 's/^/  /'
done
check "halt stops later landings" "[ -f $T/work/sf/simple-factory/state/halt ]"
echo "== retry clears halt"; "$O" retry simple-factory 01; check "halt cleared" "[ ! -f $T/work/sf/simple-factory/state/halt ]"
echo "== missing viewer verify skill refuses before any set starts"
unset FAKE; setup 01:None:ready-for-agent
git -C "$T/viewer" rm -rq .claude; git -C "$T/viewer" commit -qm drop
"$O" run >"$T/run.log" 2>&1; rc=$?; sed 's/^/  /' "$T/run.log"
check "refused" "[ $rc -ne 0 ] && [ ! -d $T/work/sf/simple-factory/state/logs ] || [ -z \"\$(ls $T/work/sf/simple-factory/state/logs 2>/dev/null)\" ]"
[ "$ok" = 1 ] && echo "ALL PASS" || { echo "SOME FAILED"; exit 1; }
