-- 01_schema_original.sql — 원문 DDL 그대로 (MySQL 편 §4.2 + §4.3)
-- 기대 결과: 이 파일은 실패해야 한다. FULLTEXT 인덱스와 파티션을 같은 테이블에
-- 두면 MySQL 에러 1757 (ER_FULLTEXT_NOT_SUPPORTED_WITH_PARTITIONING)이 난다.
-- run.sh가 이 실패를 확인하고, 실패가 맞는지(에러 1757인지) 검증한다.
-- 원문과 달라진 점은 없다. 단, 만료 테스트용 파티션 p_202611도 원문에 없다 —
-- 원문 DDL에는 p_202612/p_202701/p_future만 있다. 여기서는 원문을 그대로 둔다.

CREATE TABLE wiki_docs (
  doc_id BIGINT NOT NULL AUTO_INCREMENT,
  title VARCHAR(255) NOT NULL,
  ai_guide TEXT,
  content MEDIUMTEXT,
  meta_json JSON,
  retention_type ENUM('PERMANENT', 'VOLATILE', 'DECAY') DEFAULT 'PERMANENT',
  expires_at DATETIME NOT NULL DEFAULT '9999-12-31 23:59:59',
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (doc_id, expires_at),
  FULLTEXT INDEX ft_title_content (title, content) WITH PARSER ngram
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
PARTITION BY RANGE (TO_DAYS(expires_at)) (
  PARTITION p_202612 VALUES LESS THAN (TO_DAYS('2027-01-01')),
  PARTITION p_202701 VALUES LESS THAN (TO_DAYS('2027-02-01')),
  PARTITION p_future VALUES LESS THAN MAXVALUE
);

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
