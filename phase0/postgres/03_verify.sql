-- 03_verify.sql — 검증 쿼리 (PostgreSQL 편)
-- run.sh가 순서대로 실행한다. 각 쿼리 아래에 기대 결과를 적었다.
-- 주의: 6번(DETACH)은 파괴적이다. 실행 후 doc 10은 부모 테이블 조회에서 사라진다.
-- 다시 돌리려면 컨테이너를 내리고 볼륨을 지운 뒤 처음부터 다시 실행한다.

-- 1. 파티션 목록 — p_202611/p_202612/p_202701/p_future 4개가 보여야 한다
SELECT relname AS partition, pg_get_expr(relpartbound, oid) AS bounds
FROM pg_class WHERE relname LIKE 'wiki_docs_p_%' ORDER BY relname;

-- 2. 파티션 프루닝 — 영구 문서 조회는 p_future만 읽어야 한다
-- EXPLAIN 결과에 wiki_docs_p_future만 나와야 한다
EXPLAIN SELECT * FROM wiki_docs WHERE expires_at = '9999-12-31 23:59:59+00';

-- 3. 전문검색 — '스케줄링'으로 doc 1이 나와야 한다
-- ('simple' 설정이라 형태소 분석 없이 토큰 매칭이다. 한국어 품질 비교용이다.)
SELECT doc_id, title FROM wiki_docs
WHERE search_tsv @@ plainto_tsquery('simple', '스케줄링');

-- 4. 태그/메타 필터 — kubernetes 태그 문서는 doc 1이어야 한다
SELECT doc_id, title FROM wiki_docs WHERE meta_json @> '{"tags": ["kubernetes"]}';

-- 5. 정방향 링크 강한 순 — doc 1의 링크는 0.90(doc 2), 0.75(doc 3) 순이어야 한다
SELECT target_id, score FROM wiki_links WHERE source_id = 1 ORDER BY score DESC;

-- 6. 만료 정리 — p_202611을 떼어낸다. doc 10이 부모 조회에서 사라져야 한다
-- ALTER TABLE wiki_docs DETACH PARTITION wiki_docs_p_202611;
-- SELECT COUNT(*) FROM wiki_docs WHERE doc_id = 10;  -- 기대값: 0

-- 7. 수명 승격 — doc 8을 영구 문서로 승격한다. 행이 p_202612에서 p_future로 이동해야 한다
-- UPDATE wiki_docs SET expires_at = '9999-12-31 23:59:59+00', retention_type = 'PERMANENT' WHERE doc_id = 8;
-- SELECT doc_id, retention_type FROM wiki_docs WHERE doc_id = 8;  -- 기대값: PERMANENT
