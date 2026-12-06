# Phase 0 — 로컬 검증 패키지

설계문서(상위 `docs/llm-wiki-local-design.md` §11)의 Phase 0을 한 번의 명령으로 돌리는 패키지다. MySQL 8.0 + PostgreSQL 16을 Docker로 띄우고, 원문 DDL의 실패를 직접 확인한 뒤 수정안을 검증한다.

## 실행 방법

```bash
cd phase0
./run.sh              # 기본 (파괴적 단계 제외)
./run.sh --destructive  # DROP PARTITION / DETACH / 승격까지 전부 실행
```

필요한 것: **Docker(또는 Docker Desktop) 하나뿐.** 로컬에 `mysql`/`psql` 클라이언트는 필요 없다. 모든 SQL은 컨테이너 안에서 실행한다. 메모리 여유 ~2GB를 권장한다.

다시 처음부터 돌리려면:

```bash
docker compose down -v   # 볼륨까지 지운다
./run.sh
```

## 검증 항목 (기대 결과)

| # | 항목 | 기대 결과 |
|---|------|-----------|
| 1 | MySQL 원문 DDL 실행 | **실패해야 정상.** 에러 1757 (`ER_FULLTEXT_NOT_SUPPORTED_WITH_PARTITIONING`). 이 실패가 확인되면 PASS |
| 2 | MySQL 수정안 DDL 실행 | 성공. 파티션 `wiki_docs` + 분리 검색 테이블 `wiki_search` 생성 |
| 3 | MySQL 시드 + 검증 | 문서 10건, ngram 검색 '스케줄링' → doc 1, 정방향 링크 1위 doc 2 (0.90) |
| 3d | `--destructive` 시 | `DROP PARTITION p_202611` → doc 10 사라짐. doc 8 영구 승격 성공 |
| 4 | PostgreSQL 스키마 + 시드 + 검증 | 성공. 문서 10건, 전문검색 '스케줄링' → doc 1, JSONB 태그 필터 → doc 1, 링크 1위 doc 2 |
| 4d | `--destructive` 시 | `DETACH PARTITION` → doc 10 사라짐. doc 8 영구 승격 성공 |

`run.sh`는 각 항목마다 `PASS`/`FAIL`을 찍고 마지막에 합계를 보여준다. `FAIL`이 0이 아니면 출력된 메시지를 그대로 가져오면 된다.

## 파일 구성

- `docker-compose.yml` — MySQL 8.0 (포트 13306) + PostgreSQL 16 (포트 15432). 포트를 표준에서 바꾼 이유는 로컬에 이미 떠 있는 DB와 충돌을 피하기 위해서다.
- `mysql/01_schema_original.sql` — 원문 DDL 그대로 (실패용).
- `mysql/02_schema_fixed.sql` — 수정안 A: 파티션 `wiki_docs`에서 FULLTEXT 제거 + 분리 검색 테이블 `wiki_search`.
- `mysql/03_seed.sql` — 한국어 문서 10건 + 링크 12건.
- `mysql/04_verify.sql` — 검증 쿼리 모음 (설명 포함).
- `mysql/05_triggers_optional.sql` — `wiki_docs` ↔ `wiki_search` 동기화 트리거 (선택 사항).
- `postgres/01_schema.sql` — PG 스키마. `(Bit 복원)` 표기가 있는 부분은 원문에서 읽히지 않아 MySQL 편과 대칭되게 채운 것이다.
- `postgres/02_seed.sql` — MySQL과 동일한 시드 데이터.
- `postgres/03_verify.sql` — 검증 쿼리 모음.

## 주의 사항

- 비밀번호(`wiki`/`wiki`, root `root`)는 **로컬 검증용**이다. 운영에 쓰지 않는다.
- 이 패키지의 SQL은 육안 검토만 거쳤다. 이 VM에는 Docker도 MySQL/PostgreSQL도 없어서 실행 검증은 아직 안 됐다. 실행 결과(Fail 포함)가 곧 검증 결과다.
- PostgreSQL 전문검색은 `simple` 설정으로 만들었다. 한국어 형태소 사전이 없어서 영어 스테밍을 피하기 위함이다. 한국어 검색 품질 비교가 목적이라면 이 점이 한계다 (설계문서 §8.4 참조).
