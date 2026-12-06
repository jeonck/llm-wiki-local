-- 02_seed.sql — 시드 데이터 (MySQL 편 03_seed.sql과 동일한 문서 10건 + 링크 12건)
-- doc 1~7: 영구 문서 (p_future). doc 8~9: 2026-12 만료 (p_202612).
-- doc 10: 2026-11-15 만료 — DETACH/DROP 테스트용.

INSERT INTO wiki_docs (doc_id, title, ai_guide, content, meta_json, retention_type, expires_at) VALUES
(1, '쿠버네티스 파드 스케줄링', '스케줄링 실패 시 노드 자원·테인트·어피니티 순으로 확인할 것', '파드가 Pending 상태에 머무는 원인은 자원 부족, 노드 셀렉터 불일치, 테인트와 톨러레이션 누락이 대부분이다. kubectl describe pod로 Events를 먼저 본다.', '{"tags": ["kubernetes", "scheduling"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(2, 'Argo CD GitOps 배포', 'Git이 유일한 진실의 원천이다. 수동 kubectl apply는 금지.', 'Argo CD는 Git 저장소의 선언 상태와 클러스터 실제 상태를 비교해 자동으로 동기화한다. Application 리소스가 단위이며, sync-policy와 health check가 핵심이다.', '{"tags": ["gitops", "argocd"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(3, 'Prometheus 알림 규칙', '알림은 증상 기반으로, 원인 기반으로 쓰지 말 것', 'Prometheus 알림 규칙은 PromQL 식과 for 지속 시간으로 구성한다. 알림이 울린 뒤 5분 안에 원인을 찾으려면 runbook 링크를 annotation에 넣는다.', '{"tags": ["observability", "prometheus"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(4, 'Qdrant 벡터 검색', '임베딩 모델과 차원을 바꾸면 컬렉션을 처음부터 다시 만들어야 한다', 'Qdrant는 벡터 유사도 검색 전용 스토어다. dense 벡터와 sparse 벡터를 함께 쓰는 하이브리드 검색이 가능하고, 페이로드 필터로 메타데이터 조건을 먼저 거른다.', '{"tags": ["rag", "qdrant"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(5, '온톨로지 드리프트', 'MITRE ATT&CK 버전이 바뀌면 매핑 테이블을 먼저 갱신할 것', 'CTI 분석에서 온톨로지 버전이 달라지면 같은 위협도 다른 이름으로 분류된다. 버전 드리프트는 분석 결과의 타당도를 위협하는 요인이다.', '{"tags": ["cti", "ontology"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(6, 'Terraform 온보딩 가이드', 'apply 전에 plan을 보고, state는 원격에 둘 것', 'Terraform은 인프라를 코드로 관리한다. 모듈로 반복 구조를 묶고, 변수는 tfvars로 분리하며, 상태 파일은 잠금과 함께 원격 백엔드에 둔다.', '{"tags": ["terraform", "iac"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(7, '인시던트 대응 런북', '인시던트 중에는 추측이 아니라 관측된 사실만 기록한다', '인시던트 대응은 탐지, 전파, 완화, 복구, 회고 순서로 진행한다. 완화와 근본 원인 해결을 분리하는 것이 MTTR을 줄이는 핵심이다.', '{"tags": ["sre", "incident"]}', 'PERMANENT', '9999-12-31 23:59:59+00'),
(8, '임시 메모: 12월 마이그레이션 일정', '마이그레이션 당일 아침에 다시 확인할 것', '12월 마이그레이션은 12월 20일 새벽 2시부터 5시까지 진행한다. 롤백 절차는 별도 문서에 있다.', '{"tags": ["migration"]}', 'VOLATILE', '2026-12-31 23:59:59+00'),
(9, '임시 메모: 연말 재고 점검', '재고 점검은 12월 28일에 마감한다', '연말 재고 점검 대상은 GPU 서버 4대와 네트워크 장비 일체다. 점검 결과는 12월 29일에 공유한다.', '{"tags": ["ops"]}', 'VOLATILE', '2026-12-31 23:59:59+00'),
(10, '지난 분기 회의록 요약', '지난 분기 자료. 만료 후 정리 대상.', '지난 분기 회의에서 논의한 내용은 이미 다음 분기 계획에 반영되었다. 보관 기한이 지나면 파티션 단위로 정리한다.', '{"tags": ["archive"]}', 'VOLATILE', '2026-11-15 00:00:00+00');

INSERT INTO wiki_links (source_id, target_id, score, relation_type, context_note) VALUES
(1, 2, 0.90, 'REFERENCE', '파드 스케줄링 문제는 GitOps 배포 파이프라인과 함께 봐야 한다'),
(1, 3, 0.75, 'REFERENCE', '스케줄링 실패는 Prometheus 알림으로 먼저 감지된다'),
(2, 6, 0.85, 'REFERENCE', 'GitOps와 IaC는 같은 배포 파이프라인의 양면이다'),
(2, 1, 0.80, 'REFERENCE', '배포가 안 되면 스케줄링부터 확인한다'),
(3, 7, 0.95, 'REFERENCE', '알림 규칙은 인시던트 런북과 한 세트다'),
(3, 1, 0.70, 'REFERENCE', '알림 원인의 절반은 스케줄링이다'),
(4, 5, 0.65, 'REFERENCE', '벡터 검색 품질은 온톨로지 일관성에 영향을 받는다'),
(5, 4, 0.60, 'REFERENCE', '드리프트 측정은 검색 인덱스 재구축을 유발한다'),
(6, 2, 0.88, 'REFERENCE', 'Terraform으로 Argo CD 자체를 설치한다'),
(7, 3, 0.92, 'REFERENCE', '런북 첫 단계는 알림 확인이다'),
(7, 1, 0.55, 'REFERENCE', '인시던트 중 파드 상태를 본다'),
(8, 6, 0.50, 'REFERENCE', '마이그레이션은 Terraform plan부터 시작한다');
