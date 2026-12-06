-- 05_triggers_optional.sql — wiki_docs ↔ wiki_search 동기화 트리거 (선택 사항)
-- 수정안 A의 약점은 두 테이블의 동기화다. 애플리케이션에서 동기화한다면 이
-- 파일은 건너뛰어도 된다. 트리거로 동기화한다면 이 파일을 실행한다.
-- 주의: 트리거는 파티션 테이블에도 걸 수 있다. 단, wiki_search의 FULLTEXT
-- 인덱스는 INSERT/UPDATE 때마다 갱신되므로 쓰기 비용이 늘어난다.

DELIMITER //

CREATE TRIGGER trg_docs_insert AFTER INSERT ON wiki_docs
FOR EACH ROW
BEGIN
  INSERT INTO wiki_search (doc_id, title, content)
  VALUES (NEW.doc_id, NEW.title, NEW.content);
END //

CREATE TRIGGER trg_docs_update AFTER UPDATE ON wiki_docs
FOR EACH ROW
BEGIN
  UPDATE wiki_search SET title = NEW.title, content = NEW.content
  WHERE doc_id = NEW.doc_id;
END //

CREATE TRIGGER trg_docs_delete AFTER DELETE ON wiki_docs
FOR EACH ROW
BEGIN
  DELETE FROM wiki_search WHERE doc_id = OLD.doc_id;
END //

DELIMITER ;
