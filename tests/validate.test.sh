#!/usr/bin/env bash
# validate.sh 회귀 테스트
#
# 목적: 링크 검사가 한글 파일명을 포함한 모든 상대 링크를 대상으로 삼는지
#   보장한다. ASCII만 매칭하는 패턴은 한글 노드의 깨진 링크를 놓친다.
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT="$ROOT/hooks/scripts/validate.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

ok()   { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
nope() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

printf 'validate.sh 회귀 테스트\n'

# --- 한글 파일명의 깨진 링크를 잡아낸다 ---
dir="$WORK/case1/docs/knowledge"
mkdir -p "$dir"
printf -- '---\ntype: Concept\n---\n\n# 노드\n\n[없는-노드](./없는-노드.md)\n' > "$dir/노드.md"

out=$(bash "$SCRIPT" "$dir" 2>&1)
case "$out" in
  *"깨진 링크"*) ok "한글 파일명 깨진 링크를 감지" ;;
  *)             nope "한글 파일명 깨진 링크를 놓침 (출력: $out)" ;;
esac

# --- 링크 대상이 실재하면 통과시킨다 ---
dir2="$WORK/case2/docs/knowledge"
mkdir -p "$dir2"
printf -- '---\ntype: Concept\n---\n\n# 노드\n\n[있는-노드](./있는-노드.md)\n' > "$dir2/노드.md"
printf -- '---\ntype: Concept\n---\n\n# 있는-노드\n' > "$dir2/있는-노드.md"

out2=$(bash "$SCRIPT" "$dir2" 2>&1)
case "$out2" in
  *"깨진 링크"*) nope "실재하는 한글 링크를 깨졌다고 오탐 (출력: $out2)" ;;
  *)             ok "실재하는 한글 링크는 통과" ;;
esac

# --- 훅으로 실행되면 경고를 stderr로 낸다 (stdout은 훅이 실패했을 때 보이지 않는다) ---
dir3="$WORK/case3/docs/knowledge"
mkdir -p "$dir3"
printf '# frontmatter 없는 노드\n' > "$dir3/a.md"
printf '{"tool_input":{"file_path":"%s"}}' "$dir3/a.md" > "$WORK/payload.json"

err3=$(bash "$SCRIPT" < "$WORK/payload.json" 2>&1 >/dev/null)
rc3=$?
case "$rc3:$err3" in
  1:*"frontmatter 없음"*) ok "훅 실행: 경고가 stderr로 나감" ;;
  *)                      nope "훅 실행: 경고가 stderr에 없음 (rc=$rc3, stderr: $err3)" ;;
esac

# --- 파일 하나만 지정해도 검증한다 ---
out4=$(bash "$SCRIPT" "$dir3/a.md" 2>&1)
rc4=$?
case "$rc4:$out4" in
  1:*"frontmatter 없음"*) ok "파일 하나를 지정해 검증" ;;
  *)                      nope "파일 하나를 지정하면 검증하지 않음 (rc=$rc4, 출력: $out4)" ;;
esac

# --- 없는 경로를 통과로 처리하지 않는다 ---
if bash "$SCRIPT" "$WORK/no-such-dir" >/dev/null 2>&1; then
  nope "없는 경로: 검증 통과로 끝남"
else
  ok "없는 경로: 실패로 끝남"
fi

# --- /wiki-ingest가 만드는 log.md(frontmatter 없음)는 노드가 아니다 ---
dir5="$WORK/case5/docs/knowledge"
mkdir -p "$dir5"
printf -- '---\ntype: Concept\n---\n\n# 노드\n' > "$dir5/노드.md"
printf '## [2026-01-05] 노드 추가\n' > "$dir5/log.md"
if out5=$(bash "$SCRIPT" "$dir5" 2>&1); then
  ok "log.md: frontmatter가 없어도 통과"
else
  nope "log.md: 변경 이력 파일을 노드로 검증함 (출력: $out5)"
fi

# --- 훅에서는 동시에 다시 만들어지는 _INDEX.md를 검사하지 않는다 ---
dir6="$WORK/case6/docs/knowledge"
mkdir -p "$dir6"
printf -- '---\ntype: Concept\n---\n\n# 노드\n' > "$dir6/a.md"
printf -- '---\ntype: Index\n---\n\n| [gone](./gone.md) | - | - |\n' > "$dir6/_INDEX.md"
printf '{"tool_input":{"file_path":"%s"}}' "$dir6/a.md" > "$WORK/payload6.json"
if out6=$(bash "$SCRIPT" < "$WORK/payload6.json" 2>&1); then
  ok "훅 실행: 갱신 전 목차 때문에 경고하지 않음"
else
  nope "훅 실행: 갱신 전 목차를 검사함 (출력: $out6)"
fi
if bash "$SCRIPT" "$dir6" >/dev/null 2>&1; then
  nope "수동 실행: 목차의 깨진 링크를 놓침"
else
  ok "수동 실행: 목차의 깨진 링크를 감지"
fi

# --- update-index.sh가 만든 목차는 파일명에 |가 있어도 검증을 통과한다 ---
dir7="$WORK/case7/docs/knowledge"
mkdir -p "$dir7"
printf -- '---\ntype: Concept\n---\n\n# 노드\n' > "$dir7/a|b.md"
bash "$ROOT/hooks/scripts/update-index.sh" "$dir7" >/dev/null 2>&1
if out7=$(bash "$SCRIPT" "$dir7" 2>&1); then
  ok "파일명의 |: 생성된 목차가 검증을 통과"
else
  nope "파일명의 |: 생성된 목차를 깨진 링크로 봄 (출력: $out7)"
fi

# --- 위키 디렉토리가 심볼릭 링크여도 안을 검사한다 ---
ln -s "$dir3" "$WORK/linked-knowledge"
if bash "$SCRIPT" "$WORK/linked-knowledge" >/dev/null 2>&1; then
  nope "심볼릭 링크 디렉토리: 검사하지 않고 통과함"
else
  ok "심볼릭 링크 디렉토리: 안의 노드를 검사"
fi

printf '\n통과 %d · 실패 %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
