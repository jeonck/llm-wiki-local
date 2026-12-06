-- 01_schema.sql — PostgreSQL 스키마 (설계문서 §5)
-- 원문에서 읽힌 부분은 그대로, 읽히지 않은 부분은 (Bit 복원)으로 표기했다.
-- tsvector 컬럼은 Generated Column으로 만든다. text search 설정은 'simple'로
-- 두었다. 한국어 형태소 사전이 아직 없어서 영어 스테밍을 피하기 위함이다.
-- 한국어 검색 품질을 높이려면 나중에 한국어 사전을 붙이는 것이 과제다 (§8.4).

CREATE TABLE wiki_docs (
  doc_id BIGSERIAL,
  title TEXT NOT NULL,
  ai_guide TEXT,
  content TEXT NOT NULL,
  -- 아래 4개 컬럼은 (Bit 복원): 원문에서 읽히지 않았고 MySQL 편과 대칭되게 채웠다.
  meta_json JSONB,
  retention_type TEXT DEFAULT 'PERMANENT'
    CHECK (retention_type IN ('PERMANENT', 'VOLATILE', 'DECAY')),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT '9999-12-31 23:59:59+00',
  updated_at TIMESTAMPTZ DEFAULT now(),
  search_tsv TSVECTOR GENERATED ALWAYS AS (
    to_tsvector('simple', coalesce(title, '') || ' ' || coalesce(content, ''))
  ) STORED,
  PRIMARY KEY (doc_id, expires_at)
) PARTITION BY RANGE (expires_at);

-- 만료 테스트용 파티션 (Bit 추가): 2026-12-01 이전 만료분을 담는다.
CREATE TABLE wiki_docs_p_202611 PARTITION OF wiki_docs
  FOR VALUES FROM (MINVALUE) TO ('2026-12-01 00:00:00+00');
CREATE TABLE wiki_docs_p_202612 PARTITION OF wiki_docs
  FOR VALUES FROM ('2026-12-01 00:00:00+00') TO ('2027-01-01 00:00:00+00');
CREATE TABLE wiki_docs_p_202701 PARTITION OF wiki_docs
  FOR VALUES FROM ('2027-01-01 00:00:00+00') TO ('2027-02-01 00:00:00+00');
-- p_future의 TO (MAXVALUE)는 (Bit 복원): 원문에서 끝부분이 가려졌다.
CREATE TABLE wiki_docs_p_future PARTITION OF wiki_docs
  FOR VALUES FROM ('2027-02-01 00:00:00+00') TO (MAXVALUE);

CREATE INDEX idx_wiki_docs_meta_gin ON wiki_docs USING GIN (meta_json);
CREATE INDEX idx_wiki_docs_search_gin ON wiki_docs USING GIN (search_tsv);

CREATE TABLE wiki_links (
  source_id BIGINT NOT NULL,
  target_id BIGINT NOT NULL,
  -- score의 DEFAULT 0.50은 (Bit 복원): 원문에서 읽히지 않았고 MySQL 편과 동일하게 두었다.
  score NUMERIC(3,2) DEFAULT 0.50,
  relation_type VARCHAR(50) DEFAULT 'REFERENCE',
  context_note VARCHAR(500),
  PRIMARY KEY (source_id, target_id)
);

CREATE INDEX idx_wiki_links_source_score ON wiki_links (source_id, score DESC);
-- 두 번째 인덱스 이름은 (Bit 복원): 원문에서 idx_wik[...]까지만 보였다.
CREATE INDEX idx_wiki_links_target_score ON wiki_links (target_id, score DESC);
