# Local LLM Wiki — Design Document

A local (no-cloud, zero-cost) LLM Wiki on MySQL or PostgreSQL: RDBMS schema, partition-based TTL, and model-tier routing. Design doc based on the @bear_dba Threads thread of Dec 5, 2026 — the follow-up to the DynamoDB LLM Wiki post.

- **Source thread:** https://www.threads.com/@bear_dba/post/Dglj_qhE-5e (10 posts, Dec 5, 2026 ~18:25 CST)
- **Full design doc (Korean):** [docs/llm-wiki-local-design.md](docs/llm-wiki-local-design.md)
- **Sibling repo (cloud version):** [jeonck/llm-wiki-dynamodb](https://github.com/jeonck/llm-wiki-dynamodb) — the same series, part 1 (DynamoDB).

## The idea in 30 seconds

Obsidian + local Markdown is fine for one person, but breaks when several agents concurrently read, edit, and follow links. The DynamoDB version moved the backend to the cloud. This version keeps it local: a MySQL or PostgreSQL instance on your own PC or a local Docker container, cost 0, data never leaves your machine.

- **Two tables:** `wiki_docs` (documents + AI guide + metadata + expiry) and `wiki_links` (document graph with a `score` weight per link).
- **TTL by partition, not DELETE:** documents carry `expires_at`; MySQL `PARTITION BY RANGE (TO_DAYS(expires_at))` or PostgreSQL declarative range partitioning splits rows by expiry month, and an expired month is dropped as a whole partition (`DROP PARTITION` / `DETACH PARTITION`) instead of row-by-row `DELETE`.
- **Search built in, no vector DB:** MySQL ngram full-text index, PostgreSQL `tsvector` + JSONB GIN index.
- **Model tiering (same as the DynamoDB version):** cheap models (Haiku / Sonnet) explore links with `score >= 0.70` and summarize; only the dense, filtered context goes to a flagship model for final reasoning.

## ⚠️ Headline finding (verified against the MySQL manual)

**The author's MySQL DDL as written will not run.** MySQL does not allow `FULLTEXT` indexes on partitioned tables (manual §26.6: "Partitioned tables do not support FULLTEXT indexes or searches", error 1757 `ER_FULLTEXT_NOT_SUPPORTED_WITH_PARTITIONING`). The two headline MySQL features — partition TTL *and* ngram full-text search on the same table — are mutually exclusive. The design doc (§8) gives three fixes: a separate unpartitioned search table, dropping partitioning, or using PostgreSQL (where `tsvector`/GIN and partitioning coexist). Two other author claims checked out: no foreign keys on partitioned InnoDB tables (correct), and `PRIMARY KEY (doc_id, expires_at)` satisfies the rule that every unique key must include the partitioning column (correct).

## Cost

**0.** Local Docker or a personal machine; no cloud bill. (Compare: the DynamoDB version is ~$0.56/month at wiki scale.)

## Quick start (Korean)

1. 설계문서 읽기: [docs/llm-wiki-local-design.md](docs/llm-wiki-local-design.md) — 원문 DDL 그대로 + 검증 결과 + 열린 질문 포함.
2. DB 선택: 기본 추천은 **PostgreSQL** (선언적 파티셔닝이 깔끔하고, `tsvector`/GIN과 파티션이 공존하고, 나중에 pgvector 확장 가능). 한국어 전문검색 품질이 최우선이면 MySQL ngram이 유리 — 단 검색 테이블을 따로 나눠야 함.
3. Phase 0 (검증): `phase0/` 패키지가 준비돼 있다. Docker만 있으면 `./run.sh` 한 번으로 MySQL 원문 DDL 실패(에러 1757) 확인 → 수정안 검증 → 두 DB 검증 쿼리까지 돌릴 수 있다. 자세한 내용은 [phase0/README.md](phase0/README.md) 참조. 이 VM에는 Docker도 MySQL/PostgreSQL도 없어서 실행은 CK 머신(맥북 Docker Desktop 등)에서 해야 한다.
4. 구현 Phase 0–4는 설계문서 §11 참조.

## Verified vs not verified

- **Verified:** author's FK claim and PK rule (MySQL manual); FULLTEXT + partition conflict (MySQL manual §26.6 + error 1757); thread text read live from Threads (some SQL line-endings unreadable behind the login overlay — listed in the doc §13).
- **Not verified:** nothing in this repo has been executed — no DDL has been run against a real MySQL/PostgreSQL yet (that is Phase 0); benchmark/latency numbers are the author's claims, not measurements; the reconstructed PostgreSQL fragments marked "(Bit 복원)" are my symmetry-based completions, not the author's text.

## Structure

- `README.md` — this file
- `docs/llm-wiki-local-design.md` — full design doc (Korean)
