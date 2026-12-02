-- Execute after 003 with ON_ERROR_STOP. All test writes are rolled back.
BEGIN;
SET LOCAL ROLE visitor_counter;
DO $$
DECLARE
  before_visits JSONB := visitor_overview_v2();
  before_downloads JSONB := download_overview_v2();
  hash TEXT := md5(gen_random_uuid()::text) || md5(gen_random_uuid()::text);
  value JSONB;
BEGIN
  PERFORM register_website_visit(hash,'Jakarta','Jakarta','ID');
  value := register_website_visit(hash,'Tashkent','Tashkent','UZ');
  IF (value->>'uniqueVisitors')::BIGINT <> (before_visits->>'uniqueVisitors')::BIGINT + 1
    OR (value->>'viewEvents')::BIGINT <> (before_visits->>'viewEvents')::BIGINT + 2 THEN
    RAISE EXCEPTION 'repeat visits must add events, not unique visitors';
  END IF;
  IF (SELECT count(DISTINCT country_code) FROM website_visitor_events WHERE visitor_hash=hash) <> 2 THEN
    RAISE EXCEPTION 'each event must keep its own location';
  END IF;
  PERFORM register_profile_download_v2(hash,'Jakarta','Jakarta','ID');
  value := register_profile_download_v2(hash,'Tashkent','Tashkent','UZ');
  IF (value->>'uniqueDownloaders')::BIGINT <> (before_downloads->>'uniqueDownloaders')::BIGINT + 1
    OR (value->>'downloadEvents')::BIGINT <> (before_downloads->>'downloadEvents')::BIGINT + 2 THEN
    RAISE EXCEPTION 'repeat downloads must add events, not unique downloaders';
  END IF;
  value := metrics_geography('visitors');
  IF (value->>'totalRecorded')::BIGINT <> (before_visits->>'viewEvents')::BIGINT + 2
    OR (value->>'locatedRecords')::BIGINT + (value->>'unclassified')::BIGINT <> (value->>'totalRecorded')::BIGINT THEN
    RAISE EXCEPTION 'geography and homepage totals must agree';
  END IF;
  BEGIN
    PERFORM register_website_visit('bad-hash');
    RAISE EXCEPTION 'invalid hash was accepted' USING ERRCODE = 'check_violation';
  EXCEPTION WHEN raise_exception THEN NULL;
  END;
  RAISE NOTICE 'PASS: repeat visits, repeat downloads, unique counts, event geography, totals and invalid identity';
END
$$;
ROLLBACK;
