#!/usr/bin/env bash
# Phase 0 runner — 로컬 LLM Wiki DDL 검증 (MySQL 8.0 + PostgreSQL 16)
# 사용법: 이 디렉토리(phase0)에서 ./run.sh
# 필요한 것: Docker (또는 Docker Desktop)만. 로컬에 mysql/psql 클라이언트는 필요 없다.
#   모든 SQL은 컨테이너 안에서 실행한다.
# 기대 결과:
#   [1] MySQL 원문 DDL → 실패해야 한다 (에러 1757). 실패가 확인되면 PASS.
#   [2] MySQL 수정안 DDL → 성공해야 한다.
#   [3] MySQL 시드 + 검증 쿼리 → 기대 결과와 일치해야 한다.
#   [4] PostgreSQL 스키마 + 시드 + 검증 쿼리 → 성공해야 한다.
# 파괴적인 단계(DROP PARTITION / DETACH)는 기본으로 실행하지 않는다.
#   끝까지 보고 싶으면 ./run.sh --destructive 로 실행한다.
set -u
cd "$(dirname "$0")"

DESTRUCTIVE=0
[ "${1:-}" = "--destructive" ] && DESTRUCTIVE=1

DC="docker compose"
$DC version >/dev/null 2>&1 || DC="docker-compose"

pass=0; fail=0
ok()   { echo "  PASS: $1"; pass=$((pass+1)); }
bad()  { echo "  FAIL: $1"; fail=$((fail+1)); }

echo "== 컨테이너 시작 =="
$DC up -d || { echo "docker compose 실행 실패. Docker가 켜져 있는지 확인하세요."; exit 1; }

echo "== 헬스체크 대기 (최대 2분) =="
for i in $(seq 1 24); do
  if $DC exec -T mysql mysqladmin ping -h localhost -u root -proot --silent 2>/dev/null \
     && $DC exec -T postgres pg_isready -U wiki -d llm_wiki >/dev/null 2>&1; then
    echo "  mysql + postgres 준비 완료."
    break
  fi
  sleep 5
done

MYSQL="$DC exec -T mysql mysql -u wiki -pwiki -D llm_wiki"
MYSQL_ROOT="$DC exec -T mysql mysql -u root -proot -D llm_wiki"
PG="$DC exec -T postgres psql -U wiki -d llm_wiki -v ON_ERROR_STOP=1"

echo ""
echo "== [1] MySQL 원문 DDL (실패가 정상) =="
if out=$($MYSQL < mysql/01_schema_original.sql 2>&1); then
  bad "원문 DDL이 성공했다. 예상과 다르다 (에러 1757이 나야 한다)."
else
  if echo "$out" | grep -q "1757"; then
    ok "원문 DDL이 에러 1757로 실패했다 (FULLTEXT + 파티션 불가 확인)."
  else
    bad "원문 DDL이 실패했지만 에러 1757이 아니다. 출력: $(echo "$out" | head -2 | tr '\n' ' ')"
  fi
fi

echo ""
echo "== [2] MySQL 수정안 DDL =="
if $MYSQL < mysql/02_schema_fixed.sql >/dev/null 2>&1; then
  ok "수정안 DDL 생성 성공 (파티션 wiki_docs + 분리 검색 테이블 wiki_search)."
else
  bad "수정안 DDL 생성 실패."
fi

echo ""
echo "== [3] MySQL 시드 + 검증 =="
if $MYSQL < mysql/03_seed.sql >/dev/null 2>&1; then
  ok "시드 10건 + 링크 12건 입력 성공."
else
  bad "시드 입력 실패."
fi
n=$($MYSQL -N -e "SELECT COUNT(*) FROM wiki_docs;" 2>/dev/null | tr -d ' ')
[ "$n" = "10" ] && ok "wiki_docs 10건 확인." || bad "wiki_docs 건수: ${n:-?} (기대 10)."
n=$($MYSQL -N -e "SELECT doc_id FROM wiki_search WHERE MATCH(title, content) AGAINST('스케줄링' IN NATURAL LANGUAGE MODE);" 2>/dev/null | tr -d ' ')
[ "$n" = "1" ] && ok "ngram 검색 '스케줄링' → doc 1." || bad "ngram 검색 결과: ${n:-?} (기대 1)."
n=$($MYSQL -N -e "SELECT target_id FROM wiki_links WHERE source_id = 1 ORDER BY score DESC LIMIT 1;" 2>/dev/null | tr -d ' ')
[ "$n" = "2" ] && ok "정방향 링크 강한 순: doc 1 → doc 2 (0.90)." || bad "정방향 링크 1위: ${n:-?} (기대 2)."

if [ "$DESTRUCTIVE" = "1" ]; then
  $MYSQL -e "ALTER TABLE wiki_docs DROP PARTITION p_202611;" >/dev/null 2>&1
  n=$($MYSQL -N -e "SELECT COUNT(*) FROM wiki_docs WHERE doc_id = 10;" 2>/dev/null | tr -d ' ')
  [ "$n" = "0" ] && ok "DROP PARTITION p_202611 → doc 10 사라짐." || bad "DROP 후 doc 10 건수: ${n:-?} (기대 0)."
  $MYSQL -e "UPDATE wiki_docs SET expires_at = '9999-12-31 23:59:59', retention_type = 'PERMANENT' WHERE doc_id = 8;" >/dev/null 2>&1
  n=$($MYSQL -N -e "SELECT retention_type FROM wiki_docs WHERE doc_id = 8;" 2>/dev/null | tr -d ' ')
  [ "$n" = "PERMANENT" ] && ok "doc 8 영구 승격 성공." || bad "doc 8 승격 결과: ${n:-?} (기대 PERMANENT)."
else
  echo "  (파괴적 단계는 건너뜀. 실행하려면 ./run.sh --destructive)"
fi

echo ""
echo "== [4] PostgreSQL 스키마 + 시드 + 검증 =="
if $PG -f postgres/01_schema.sql >/dev/null 2>&1; then
  ok "PG 스키마 생성 성공 (파티션 + GIN + tsvector generated column)."
else
  bad "PG 스키마 생성 실패."
fi
if $PG -f postgres/02_seed.sql >/dev/null 2>&1; then
  ok "PG 시드 10건 + 링크 12건 입력 성공."
else
  bad "PG 시드 입력 실패."
fi
n=$($PG -t -A -c "SELECT COUNT(*) FROM wiki_docs;" 2>/dev/null | tr -d ' ')
[ "$n" = "10" ] && ok "PG wiki_docs 10건 확인." || bad "PG wiki_docs 건수: ${n:-?} (기대 10)."
n=$($PG -t -A -c "SELECT doc_id FROM wiki_docs WHERE search_tsv @@ plainto_tsquery('simple', '스케줄링');" 2>/dev/null | tr -d ' ')
[ "$n" = "1" ] && ok "PG 전문검색 '스케줄링' → doc 1." || bad "PG 전문검색 결과: ${n:-?} (기대 1)."
n=$($PG -t -A -c "SELECT doc_id FROM wiki_docs WHERE meta_json @> '{\"tags\": [\"kubernetes\"]}';" 2>/dev/null | tr -d ' ')
[ "$n" = "1" ] && ok "PG JSONB 태그 필터 → doc 1." || bad "PG JSONB 필터 결과: ${n:-?} (기대 1)."
n=$($PG -t -A -c "SELECT target_id FROM wiki_links WHERE source_id = 1 ORDER BY score DESC LIMIT 1;" 2>/dev/null | tr -d ' ')
[ "$n" = "2" ] && ok "PG 정방향 링크 강한 순: doc 1 → doc 2 (0.90)." || bad "PG 정방향 링크 1위: ${n:-?} (기대 2)."

if [ "$DESTRUCTIVE" = "1" ]; then
  $PG -c "ALTER TABLE wiki_docs DETACH PARTITION wiki_docs_p_202611;" >/dev/null 2>&1
  n=$($PG -t -A -c "SELECT COUNT(*) FROM wiki_docs WHERE doc_id = 10;" 2>/dev/null | tr -d ' ')
  [ "$n" = "0" ] && ok "DETACH p_202611 → doc 10 사라짐." || bad "DETACH 후 doc 10 건수: ${n:-?} (기대 0)."
  $PG -c "UPDATE wiki_docs SET expires_at = '9999-12-31 23:59:59+00', retention_type = 'PERMANENT' WHERE doc_id = 8;" >/dev/null 2>&1
  n=$($PG -t -A -c "SELECT retention_type FROM wiki_docs WHERE doc_id = 8;" 2>/dev/null | tr -d ' ')
  [ "$n" = "PERMANENT" ] && ok "PG doc 8 영구 승격 성공." || bad "PG doc 8 승격 결과: ${n:-?} (기대 PERMANENT)."
fi

echo ""
echo "== 결과: PASS $pass / FAIL $fail =="
echo "정리하려면: docker compose down -v   (볼륨까지 지우고 처음부터 다시 돌릴 때)"
[ "$fail" = "0" ] && exit 0 || exit 1
