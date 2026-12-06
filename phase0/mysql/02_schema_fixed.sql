-- 02_schema_fixed.sql — 수정안 A (설계문서 §8.3)
-- 파티션 테이블(wiki_docs)에서는 FULLTEXT를 빼고, 검색 전용 비파티션 테이블
-- wiki_search에 ngram FULLTEXT 인덱스를 둔다. 동기화는 05_triggers_optional.sql
-- (선택) 또는 애플리케이션 책임이다.
-- 원문과 달라진 점: (1) wiki_docs에서 FULLTEXT 인덱스 제거,
-- (2) 만료 테스트용 파티션 p_202611 추가 (2026-12-01 이전 만료분을 담는다),
-- (3) wiki_search 테이블 추가.

CREATE TABLE wiki_docs (
  doc_id BIGINT NOT NULL AUTO_INCREMENT,
  title VARCHAR(255) NOT NULL,
  ai_guide TEXT,
  content MEDIUMTEXT,
  meta_json JSON,
  retention_type ENUM('PERMANENT', 'VOLATILE', 'DECAY') DEFAULT 'PERMANENT',
  expires_at DATETIME NOT NULL DEFAULT '9999-12-31 23:59:59',
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (doc_id, expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
PARTITION BY RANGE (TO_DAYS(expires_at)) (
  PARTITION p_202611 VALUES LESS THAN (TO_DAYS('2026-12-01')),
  PARTITION p_202612 VALUES LESS THAN (TO_DAYS('2027-01-01')),
  PARTITION p_202701 VALUES LESS THAN (TO_DAYS('2027-02-01')),
  PARTITION p_future VALUES LESS THAN MAXVALUE
);

CREATE TABLE wiki_search (
  doc_id BIGINT NOT NULL,
  title VARCHAR(255) NOT NULL,
  content MEDIUMTEXT,
  PRIMARY KEY (doc_id),
  FULLTEXT INDEX ft_title_content (title, content) WITH PARSER ngram
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE wiki_links (
  source_id BIGINT NOT NULL,
  target_id BIGINT NOT NULL,
  score DECIMAL(3,2) DEFAULT 0.50,
  relation_type VARCHAR(50) DEFAULT 'REFERENCE',
  context_note VARCHAR(500),
  PRIMARY KEY (source_id, target_id),
  INDEX idx_source_score (source_id, score DESC),
  INDEX idx_target_score (target_id, score DESC)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
