#!/usr/bin/env bash
# Check and test the software factory on Berry or on the Mac. Run from any checkout or worktree of this repository.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$REPO"

die() { echo "verify: $*" >&2; exit 1; }

# test: every test/*.test.sh, each a bash script that exits non-zero on failure.
cmd_test() {
  local t n=0
  for t in test/*.test.sh; do
    [ -e "$t" ] || continue
    n=$((n + 1)); echo "test: $t"
    bash "$t" || die "test failed: $t"
  done
  echo "test: PASS ($n files)"
}

# check: syntax of every tracked shell script, shellcheck when installed, then the tests.
cmd_check() {
  local f
  while IFS= read -r f; do bash -n "$f" || die "syntax error: $f"; done < <(git ls-files '*.sh' 'bin/*')
  if command -v shellcheck >/dev/null; then git ls-files -z '*.sh' 'bin/*' | xargs -0 -r shellcheck -S warning; fi
  cmd_test
  echo "check: PASS"
}

# evidence-dir [LABEL]: a new folder for proof, outside Syncthing.
cmd_evidence_dir() {
  local root="${WORK_ROOT:-$([ -d /srv/appdata/berry ] && echo /srv/appdata/berry/work || echo "$HOME/.local/share/factory/work")}"
  local d="$root/software-factory/verify/$(date -u +%Y%m%dT%H%M%SZ)-${1:-proof}"
  mkdir -p "$d"; echo "$d"
}

case "${1:-}" in
  check) cmd_check ;;
  test) cmd_test ;;
  evidence-dir) shift; cmd_evidence_dir "$@" ;;
  *) echo "usage: verify.sh check|test|evidence-dir [LABEL]" >&2; exit 2 ;;
esac
