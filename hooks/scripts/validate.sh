#!/usr/bin/env bash
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib-resolve-dir.sh"
# 인자 없이 실행되면 PostToolUse 훅이다. 훅이 실패했을 때 Claude Code가 보여 주는 것은
# stderr뿐이라, 훅에서는 경고를 stderr로 보낸다.
hook=0
[ -n "${1:-}" ] || { hook=1; exec 1>&2; }
DIR=$(resolve_wiki_dir "${1:-}")
[ -z "$DIR" ] && exit 0
[ -e "$DIR" ] || { echo "검증할 경로가 없음: $DIR" >&2; exit 1; }
fail=0
while IFS= read -r -d '' f; do
  # 훅에서는 update-index.sh가 동시에 돈다. 갱신 전 목차를 읽으면 없는 경고가 나온다.
  [ "$hook" -eq 1 ] && [ "$(basename "$f")" = "_INDEX.md" ] && continue
  # /wiki-ingest가 쓰는 변경 이력(log.md)은 frontmatter가 없고 노드가 아니다.
  [ "$(basename "$f")" = "log.md" ] && ! head -1 "$f" | grep -q '^---' && continue
  head -1 "$f" | grep -q '^---' || { echo "WARN $f: frontmatter 없음"; fail=1; continue; }
  awk '/^---/{n++; next} n==1 && /^type:/{found=1} END{exit !found}' "$f" \
    || { echo "WARN $f: type 누락"; fail=1; }
  # 상대 링크 대상 존재 확인
  while read -r t; do
    [ -f "$(dirname "$f")/$t" ] || { echo "WARN $f: 깨진 링크 $t"; fail=1; }
  done < <(grep -oE '\]\(\./[^)]+\.md\)' "$f" 2>/dev/null | sed -E 's/\]\(\.\/(.*)\)/\1/')
done < <(find -L "$DIR" -name '*.md' -print0)
[ "$fail" -eq 0 ] && echo "OKF validate: OK" || echo "OKF validate: 경고 있음"
exit "$fail"
