# 로컬 LLM Wiki 설계 — MySQL / PostgreSQL

> 출처: Bear_DBA(@bear_dba) Threads 스레드 10개 포스트, 2026-12-05 ~18:25 CST
> 원문: https://www.threads.com/@bear_dba/post/Dglj_qhE-5e
> 성격: 설계 문서. 이 문서는 원문 내용을 정리한 것이며, Bit가 추가한 판단·복원·검증은 "(Bit 추가)" / "(Bit 복원)" / "(Bit 검증)"으로 구분해 표기했다. 원문에 없는 내용을 저자의 말처럼 적지 않았다.
> 관련: 같은 시리즈 1편(클라우드 버전)은 [jeonck/llm-wiki-dynamodb](https://github.com/jeonck/llm-wiki-dynamodb) — DynamoDB 기반 설계.

## §1. 개요 — 한 문장 요약

클라우드 없이 내 PC에서 바로 굴리는 로컬 LLM Wiki. Obsidian + 로컬 마크다운으로 시작한 지식 베이스를, 이미 익숙한 로컬 MySQL이나 PostgreSQL만으로 여러 에이전트가 동시에 읽고·고치고·링크를 따라갈 수 있는 지식 그래프로 만든다. 비용 0원, 데이터는 내 장비 안에.

## §2. 문제 정의

LLM Wiki(에이전트용 지식 베이스)는 Obsidian + 로컬 마크다운으로 시작하기 좋다. 혼자 쓸 때는. 하지만 여러 에이전트가 동시에 읽고·고치고·링크를 따라가기 시작하면 무너진다. 동시성 제어와 검색 속도가 문제다. 1편(DynamoDB)은 백엔드를 클라우드로 옮기는 답이었다. 이 편(로컬)은 반대 방향의 답이다. 개인 환경이나 민감한 사내 데이터를 다룰 때는 클라우드에 올리지 않고 로컬 RDBMS만으로 충분히 빠르고 정교한 지식 그래프를 만들 수 있다는 것이다.

## §3. 왜 로컬 RDB인가 (저자 주장)

1. **비용 0원 & 데이터 통제** — 외부 클라우드에 올리지 않고 로컬 Docker나 개인 장비에 띄운 인스턴스에 데이터를 안전하게 보관할 수 있다.
2. **내장 검색 및 확장 기능** — 별도 벡터 DB 없이도 MySQL은 ngram Full-Text 인덱스를, PostgreSQL은 tsvector 기반 전문 검색과 JSONB 인덱스를 바로 활용할 수 있다.

## §4. MySQL 설계 (원문 그대로)

### §4.1 수명 관리 — DELETE가 아니라 파티션

테이블을 만들기 전에 데이터를 어떻게 정리해야 하나부터 고민한다. 대량 만료 데이터를 DELETE로 지우면 Undo 로그 부하와 단편화가 생긴다. MySQL에서는 만료 시점(`expires_at`) 기준 RANGE 파티션으로 나누고, 만료 구간이 지난 파티션을 `DROP PARTITION`으로 덜어내는 방식이 운영상 훨씬 깔끔하다. 단, 파티션 테이블은 FK 제약이 불가하므로 링크 정리는 배치에서 함께 수행한다.

### §4.2 `wiki_docs` — 원문 DDL

```sql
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
```

- 영구 문서는 `expires_at`을 `'9999-12-31 23:59:59'`로 두어 `p_future` 파티션에 안전하게 격리한다.
- `retention_type`: `PERMANENT`(영구) / `VOLATILE`(임시) / `DECAY`(감쇠) — 세 가지 수명 정책. (Bit 추가: `DECAY`의 구체 동작 — 점수가 서서히 떨어지는지, 만료만 빨라지는지 — 은 원문에 정의가 없다. §8 열린 질문 참조.)

### §4.3 `wiki_links` — 원문 DDL

문서 간 연결과 가중치(score)를 담는 테이블이다.

```sql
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
```

정방향 링크와 역방향 백링크 모두 score 내림차순 복합 인덱스를 타므로 별도 정렬 부하 없이 상위 연결 문맥을 바로 가져온다.

## §5. PostgreSQL 설계 (원문 그대로 + 복원 부분 표기)

PostgreSQL을 쓴다면 선언적 범위 파티셔닝(`PARTITION BY RANGE (expires_at)`)과 GIN 인덱스를 조합해 훨씬 깔끔하게 구성할 수 있다.

### §5.1 `wiki_docs` — 원문 (일부 읽지 못함)

```sql
CREATE TABLE wiki_docs (
  doc_id BIGSERIAL,
  title TEXT NOT NULL,
  ai_guide TEXT,
  content TEXT NOT NULL,
  [... 원문에서 읽지 못함 — 로그인 오버레이 아래에 가려짐 ...]
) PARTITION BY RANGE (expires_at);
```

```sql
CREATE TABLE wiki_docs_p_202612 PARTITION OF wiki_docs
  FOR VALUES FROM (MINVALUE) TO ('2027-01-01 00:00:00+00');
CREATE TABLE wiki_docs_p_future PARTITION OF wiki_docs
  FOR VALUES FROM ('2027-01-01 00:00:00+00') TO (MAXVALUE);
CREATE INDEX idx_wiki_docs_meta_gin ON wiki_docs USING GIN (meta_json);
```

- 위 파티션 `TO (...)` 끝부분은 원문에서 일부만 보였다. `TO ('2027-01-01 00:00:00+00')`와 `TO (MAXVALUE)`는 (Bit 복원)이다. `p_future`의 시작점이 `'2027-01-01'`인 것은 원문에 보인다.
- PostgreSQL은 `DETACH PARTITION` 또는 `DROP TABLE`로 만료 파티션을 즉시 정리할 수 있고, JSONB 태그/속성 필터링도 GIN 인덱스로 빠르게 처리한다.

**(Bit 복원) 원문에서 읽지 못한 `wiki_docs` 나머지 컬럼 — MySQL 편과 대칭되게 채운 것이며 저자 원문이 아니다:**

```sql
  meta_json JSONB,
  retention_type TEXT DEFAULT 'PERMANENT'
    CHECK (retention_type IN ('PERMANENT', 'VOLATILE', 'DECAY')),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT '9999-12-31 23:59:59+00',
  updated_at TIMESTAMPTZ DEFAULT now()
```

### §5.2 `wiki_links` — 원문 (일부 읽지 못함)

연결 그래프 테이블은 PostgreSQL에서도 동일하게 score 기반 탐색에 최적화한다.

```sql
CREATE TABLE wiki_links (
  source_id BIGINT NOT NULL,
  target_id BIGINT NOT NULL,
  score NUMERIC(3,2) [...]
  [... 원문에서 읽지 못함 ...]
);
CREATE INDEX idx_wiki_links_source_score ON wiki_links (source_id, score DESC);
CREATE INDEX idx_wiki_links_target_score ON wiki_links (target_id, score DESC);
```

- 두 번째 인덱스 이름은 원문에서 `idx_wik[...]`까지만 보였다. `idx_wiki_links_target_score (target_id, score DESC)`는 (Bit 복원)이다.
- `score`의 `DEFAULT 0.50`도 원문에서 읽지 못했다. MySQL 편과 동일하다는 가정하에 복원했으며, 원문 확인이 필요하다.

### §5.3 접근 기반 수명 승격 (원문)

자주 참조되는 문서는 조회 시 `expires_at`을 연장(또는 `PERMANENT`로 승격)해 핵심 지식으로 남기고, 방치된 임시 노트는 파티션 단위로 정리해 컨텍스트 오염을 막는다.

## §6. 접근 패턴 (원문 + Bit 추가)

원문에 명시된 패턴과, 스키마에서 직접 따라나오는 패턴을 함께 적는다. (Bit 추가) 표시가 없는 것은 원문 내용이다.

| # | 접근 | 쿼리 형태 |
|---|------|-----------|
| 1 | 문서 단건 조회 | `wiki_docs WHERE doc_id = ?` |
| 2 | 정방향 링크 탐색 (강한 순) | `wiki_links WHERE source_id = ? ORDER BY score DESC` — 인덱스 `idx_source_score`가 정렬을 대신한다 |
| 3 | 역방향 백링크 (강한 순) | `wiki_links WHERE target_id = ? ORDER BY score DESC` — 인덱스 `idx_target_score` |
| 4 | 키워드 검색 | MySQL: `MATCH(title, content) AGAINST (? IN NATURAL LANGUAGE MODE)` (ngram 파서) / PG: `to_tsvector` + `@@` |
| 5 | 태그/메타 필터 | MySQL: `meta_json` JSON 경로 조회 / PG: `meta_json @> ...` (GIN 인덱스) |
| 6 | 만료 정리 | MySQL: `ALTER TABLE wiki_docs DROP PARTITION p_202612` / PG: `DETACH PARTITION` 또는 `DROP TABLE wiki_docs_p_202612` |
| 7 | 수명 승격 (Bit 추가) | 자주 조회되는 문서: `UPDATE wiki_docs SET expires_at = ... / retention_type = 'PERMANENT' WHERE doc_id = ?` — 단, 파티션 키(`expires_at`)를 바꾸면 행이 다른 파티션으로 이동한다. MySQL에서는 파티션 간 행 이동이 `UPDATE`로 동작하지만, 이동 비용과 잠금을 감안해야 한다 |

## §7. 모델 라우팅 — 실전 에이전트 파이프라인 (원문)

모델 역할 분리로 비용과 속도를 잡는다.

1. **위키 탐색 및 1차 요약 (Haiku / Sonnet):** 키워드/메타 검색으로 후보 문서를 찾고, `score >= 0.70` 링크를 따라가며 핵심 문맥만 경량 모델로 빠르게 요약한다.
2. **최종 분석 및 추론 (상위 플래그십 모델):** 선별된 고밀도 컨텍스트만 최종 모델에 넘겨 깊이 있는 분석과 의사결정을 수행한다.

로컬 RDB 파티셔닝으로 저장소 노이즈를 걷어내고 모델 티어링으로 토큰 비용까지 통제하면, 거창한 인프라 없이도 실무형 AI 지식 체계를 충분히 돌릴 수 있다.

(DynamoDB 편과 동일한 라우팅이다. 차이점은 탐색 대상이 DynamoDB 아이템이 아니라 로컬 RDB 행이라는 것뿐이다.)

## §8. 검증 결과 — 원문 주장 대조 (Bit 검증, 2026-12-05)

원문의 핵심 주장 세 가지를 MySQL 공식 매뉴얼로 대조했다.

### §8.1 확인됨 — "파티션 테이블은 FK 제약이 불가"

MySQL 매뉴얼(§26.6 Restrictions and Limitations on Partitioning): "Partitioned tables using the InnoDB storage engine do not support foreign keys." 양방향 모두 불가다. 저자의 말대로 링크 정리(고아 링크 제거)는 DB 제약이 아니라 배치(애플리케이션) 책임이 된다. 배치 설계 시: 문서 삭제 시 해당 문서가 source/target인 `wiki_links` 행을 함께 지워야 하고, 파티션 DROP 시 그 파티션에 있던 문서들의 링크 행도 함께 정리해야 한다.

### §8.2 확인됨 — `PRIMARY KEY (doc_id, expires_at)`는 파티션 규칙을 만족한다

MySQL 규칙: 파티셔닝 식에 쓰인 모든 컬럼은 그 테이블의 모든 유니크 키(기본 키 포함)에 들어가야 한다. 원문의 PK는 `expires_at`을 포함하므로 규칙을 만족한다. (Bit 추가: 대신 `doc_id` 단독 유니크는 DB 차원에서 더는 강제되지 않는다. `AUTO_INCREMENT`라 실무상 문제는 없지만, 애플리케이션이 `doc_id` 단독 유니크를 전제하고 있었다면 그 전제는 깨진다.)

### §8.3 ⚠️ 결함 — MySQL DDL 원문 그대로는 생성되지 않는다 (가장 중요)

**MySQL은 파티션 테이블에 FULLTEXT 인덱스를 허용하지 않는다.** 공식 매뉴얼 §26.6, 같은 문단: "FULLTEXT indexes. Partitioned tables do not support FULLTEXT indexes or searches." 위반 시 에러 1757 `ER_FULLTEXT_NOT_SUPPORTED_WITH_PARTITIONING`이 난다. 즉 원문 §4.2의 DDL — `PARTITION BY RANGE`와 `FULLTEXT INDEX ... WITH PARSER ngram`을 같은 테이블에 두는 것 — 은 그대로 실행하면 실패한다. 저자가 내세운 MySQL의 두 가지 장점(파티션 TTL + ngram 전문 검색)이 한 테이블에서는 양립하지 않는 것이다.

**수정안 세 가지 (Bit 추가 — 원문에 없음):**

| 안 | 내용 | 트레이드오프 |
|---|------|-------------|
| A. 분리 검색 테이블 (권장) | `wiki_docs`는 파티션 유지, 검색 전용 비파티션 테이블 `wiki_search(doc_id, title, content)`에 ngram FULLTEXT 인덱스. 앱 또는 트리거로 동기화 | 검색이 한 테이블 더 거침. 동기화 지연·불일치 관리 필요. TTL 정리 시 검색 테이블 행도 함께 지워야 함 |
| B. 파티션 포기 | `wiki_docs`에서 파티션 제거, FULLTEXT 유지. TTL은 배치 DELETE로 처리 | 저자가 피하려던 DELETE의 Undo 로그 부하·단편화로 되돌아감. 소규모 위키(수만 건 이하)에서는 사실상 문제되지 않을 수 있음 |
| C. PostgreSQL로 가기 | PG에서는 `tsvector`/GIN 인덱스와 선언적 파티셔닝이 공존한다 | 한국어 전문검색은 별도 과제 (§8.4 참조) |

### §8.4 PostgreSQL 쪽 확인 사항 (Bit 추가)

- **선언적 파티셔닝 + GIN 공존:** PG에서 파티션 테이블에 GIN 인덱스(`meta_json`용)를 거는 것은 정상 동작한다. `tsvector` 컬럼도 파티션 테이블에 둘 수 있다. MySQL의 §8.3 문제는 PG에 없다.
- **tsvector 컬럼 생성 방식 원문 누락:** 원문은 `tsvector 기반 전문 검색`이라고만 하고, tsvector 컬럼을 어떻게 만드는지(Generated Column인지, 트리거로 유지하는지)는 보여주지 않았다. 구현 시 결정이 필요하다.
- **한국어 전문검색:** PG 기본 text search 설정은 영어권이다. 한국어에는 별도 사전/확장이 필요하다(예: bigram 계열 확장). 원문은 이 점을 다루지 않았다. 위키 본문이 한국어 중심이라면 Phase 0에서 한국어 검색 품질을 직접 확인해야 한다. 반면 MySQL ngram은 한국어·중국어·일본어 토큰화를 기본 제공한다 — 이 점이 MySQL안의 실질적 강점이다. 단, §8.3의 분리 테이블 전제가 붙는다.
- **PG 파티션 테이블의 FK:** MySQL과 달리, PostgreSQL 11+에서는 파티션 테이블도 외래 키를 가질 수 있다(제약 있음). 링크 무결성을 DB 차원에서 강제하고 싶다면 PG가 유리한 지점이다.

### §8.5 열린 질문 (원문에 답이 없음)

1. **Score 부여 방법이 없다.** DynamoDB 편과 동일한 최대 열린 질문. 임베딩 유사도인지, LLM 판정인지, 수동인지 — 점수가 설계의 중심인데 원문에 방법이 없다.
2. **`DECAY`의 구체 동작이 없다.** 점수가 시간에 따라 감쇠하는 것인지, 만료만 빨라지는 것인지, 감쇠 곡선은 무엇인지.
3. **파티션 유지보수 자동화 주체가 없다.** 월별 파티션을 누가 미리 만드는지, 만료 DROP을 누가 실행하는지 — MySQL Event Scheduler, pg_cron, 외부 cron 중 선택이 필요하다.
4. **링크 정리 배치의 구체 설계가 없다.** 고아 링크 판정 기준, 배치 주기, 파티션 DROP과 링크 정리의 순서·원자성.
5. **수명 승격의 트리거가 없다.** "자주 참조"의 기준(조회 수? 최근 조회 시점?)과 승격 시점(조회 시 즉시 UPDATE인지, 배치인지)이 없다. 조회 시 즉시 UPDATE는 쓰기 증폭을 만든다.
6. **PostgreSQL `wiki_docs` 나머지 컬럼·`wiki_links` 나머지 정의가 원문에서 읽히지 않았다** (§5의 (Bit 복원) 참조, §13 목록 참조).

## §9. MySQL vs PostgreSQL — 선택 (Bit 판단)

CK의 원칙(최적안을 먼저 정하고 확인받기)에 따라 기본 추천을 정한다.

- **기본 추천: PostgreSQL.** 선언적 파티셔닝이 깔끔하고(`DETACH PARTITION`), JSONB + GIN, `tsvector`와 파티션이 공존하고, FK도 쓸 수 있으며, 나중에 pgvector로 의미검색까지 같은 DB 안에서 확장할 수 있다.
- **예외 — 한국어 전문검색 품질이 최우선이면 MySQL.** ngram 파서가 한국어 토큰화를 기본 제공한다. 단, §8.3의 분리 검색 테이블(안 A)이 전제다.
- **결정은 CK 몫이다.** 두 DB 모두 Phase 0에서 같은 DDL·같은 시드로 돌려보고, 한국어 검색 품질과 운영 편의성을 직접 비교하는 것이 가장 확실하다.

## §10. CK 스택 접목 (Bit 추가)

- **Qdrant는 의미검색을 유지한다.** 로컬 RDB가 맡는 것은 링크 그래프·메타데이터·버전 관리·수명 관리다. 의미검색을 RDB로 옮기는 것이 아니라 역할 분담이다. (DynamoDB 편과 같은 구도 — DynamoDB 자리만 로컬 RDB로 바뀐다.)
- **로컬 실행은 Docker Compose가 길이다.** MySQL 8.0 / PostgreSQL 16 이미지를 Compose로 띄우면 된다. terraform-onboard는 클라우드 프로비저닝용이라 로컬 Docker에는 해당하지 않는다.
- **모델 티어링은 이미 CK 손에 있다.** 탐색 티어 Haiku 5.5는 CK의 기본 모델이고, 플래그십 티어는 API 키 모델 또는 랩의 vLLM Qwen3-32B로 대체할 수 있다. 원문이 나열한 Ollama / vLLM / llama.cpp / LangChain / LlamaIndex / OpenAI 호환 API는 모두 CK 랩 스택과 맞는 이름들이다.
- **sdlc-runner 공유 메모리 계층 가능성** (DynamoDB 편과 동일): 에이전트 간 공유 컨텍스트 저장소로 쓸 수 있다. 단, 이 편은 로컬이라 멀티 머신 공유가 필요하면 별도 고려가 필요하다.

## §11. 구현 계획 Phase 0–4 (Bit 추가)

| Phase | 내용 | 완료 기준 |
|-------|------|-----------|
| 0. 로컬 검증 (무료) | Docker Compose로 MySQL 8.0 + PG 16 실행. 원문 DDL 그대로 실행 → MySQL §8.3 실패를 직접 확인 → 수정안 A(분리 검색 테이블) 적용 후 재생성. 파티션 DROP/DETACH, 프루닝(`EXPLAIN` 파티션 확인), score DESC 탐색, 승격 UPDATE까지 손으로 검증. **실행 패키지 준비됨 (2026-12-05): `phase0/` — `docker-compose.yml` + 양쪽 DDL/시드/검증 SQL + `./run.sh` (PASS/FAIL 자동 판정). 이 VM에는 Docker·DB가 없어 실행은 CK 머신에서.** | 두 DB 모두에서 DDL이 에러 없이 생성되고, 접근 패턴 7개가 동작함 |
| 1. 테이블 + 시드 | 실제 테이블 생성, 샘플 문서·링크 수십 건 시드, 한국어 검색 품질 비교 (MySQL ngram vs PG tsvector) | 한국어 질의 10개에 대해 두 DB의 상위 결과가 말이 되는지 육안 판정 |
| 2. API | FastAPI 또는 MCP API: 문서 조회·링크 탐색·키워드 검색·백링크·수명 승격 엔드포인트 | 에이전트가 API만으로 §7의 1단계 탐색을 수행할 수 있음 |
| 3. 라우팅 + 스코어 튜닝 + 평가 | Haiku 탐색 → 플래그십 최종 분석 파이프라인 연결. Score 부여 방법 결정(§8.5 Q1) 후 평가 세트로 검증 | 평가 질의에 대해 score ≥ 0.70 링크만으로 답이 되는지 측정 |
| 4. 운영 | 백업(논리 백업 + 볼륨 스냅샷), 파티션 사전 생성·만료 DROP 자동화(cron/pg_cron/Event Scheduler), 링크 정리 배치, 모니터링 | 한 달 무인 운영 시 파티션이 자동으로 굴러감 |

## §12. 비용 (Bit 추가)

**0원.** 로컬 Docker 또는 개인 장비에서 돌리고, 클라우드 요금은 없다. 전기·기존 하드웨어 외의 추가 비용이 없다. 비교를 위해 DynamoDB 편(같은 규모 가정, 월 ~$0.56)보다도 싸다. 다만 "0원"은 금전 비용 기준이다. 운영 비용(백업, 파티션 유지보수, 장애 대응)은 CK 본인이 진다 — 클라우드에 맡겼다면 돈으로 샀을 부분이다.

## §13. DynamoDB 편과의 관계 (Bit 추가)

같은 시리즈의 1편(DynamoDB)과 2편(로컬 RDB)이다. 스키마 대응은 아래와 같다.

| 개념 | DynamoDB 편 | 로컬 RDB 편 |
|------|-------------|-------------|
| 문서 | `DOC#<id>` + SK `META` | `wiki_docs` 행 |
| 링크 + 가중치 | SK `LINK#<Score>#<target>` (score를 SK에 넣어 강한 순 정렬) | `wiki_links` 행 + `(source_id, score DESC)` 인덱스 |
| 백링크 | GSI1 (`TARGET#<id>`) | `(target_id, score DESC)` 인덱스 |
| 태그 | SK `TAG#<tag>` | `meta_json` JSON/JSONB 필터 (GIN) |
| TTL | (DynamoDB TTL, 원문에서 다루지 않음) | `expires_at` + 파티션 DROP/DETACH |
| 비용 | 월 ~$0.56 (위키 규모) | 0원 |
| 선택 가이드 | 팀 공유, 서버리스, 클라우드 운영을 맡기고 싶을 때 | 개인, 민감 데이터, 0원, 데이터 통제 |

## §14. 읽지 못한 부분 — 원문 스레드에서 가려진 내용

Threads 로그인 오버레이("Say more with Threads")가 페이지 중간을 가려서, 아래는 읽지 못했다. 로그인 없이 읽을 수 있는 범위에서만 확인했다.

- PG `wiki_docs` CREATE TABLE의 `content TEXT NOT NULL,` 이후 나머지 (포스트 6)
- PG 파티션 `TO (...)` 끝부분 두 곳 (포스트 7) — `TO ('2027-01-01 00:00:00+00')` / `TO (MAXVALUE)`는 (Bit 복원)
- PG `wiki_links`의 `score NUMERIC(3,2)` 이후 나머지 (포스트 8)
- PG `wiki_links` 두 번째 인덱스 이름 `idx_wik[...]` 이후 (포스트 9) — `idx_wiki_links_target_score`는 (Bit 복원)
- 포스트 10 단계 1의 마지막 단어 ("빠르게 수[...]" 뒤 한 단어)
- MySQL `wiki_docs`의 `content MEDIUMTEXT,` 줄 끝부분 — 보이는 앞부분은 `content MEDIUMT`까지이며, `MEDIUMTEXT`로 표기한 것은 문맥상 복원이다

## 출처

- 원문 스레드: https://www.threads.com/@bear_dba/post/Dglj_qhE-5e (Bear_DBA, 2026-12-05, 10개 포스트; 조회 89, 좋아요 3, 댓글 9(저자 본인 후속 포스트), 리포스트 2, 공유 2 — 2026-12-05 19:04 CST 기준)
- MySQL 매뉴얼 §26.6 Restrictions and Limitations on Partitioning — "FULLTEXT indexes. Partitioned tables do not support FULLTEXT indexes or searches." / "Foreign keys not supported for partitioned InnoDB tables." / "All columns used in the table's partitioning expression must be part of every unique key that the table may have, including any primary key."
- MySQL 매뉴얼 §14.9.5 Full-Text Restrictions — "Full-text searches are not supported for partitioned tables."
- 관련 1편: https://github.com/jeonck/llm-wiki-dynamodb
