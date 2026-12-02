-- Explicit, repeatable initial dataset. Never generates IPs or personal data.
-- record_source keeps synthetic records auditable and removable independently.
BEGIN;
CREATE TEMP TABLE initial_visitors ON COMMIT DROP AS
WITH places(city, region, country_code, amount) AS (VALUES
  ('Tashkent','Tashkent','UZ',12), ('Samarkand','Samarkand Region','UZ',7),
  ('Jakarta','Jakarta','ID',9), ('Bandung','West Java','ID',4),
  ('Surabaya','East Java','ID',4), ('Kuala Lumpur','Kuala Lumpur','MY',4),
  ('Istanbul','Istanbul','TR',3), ('Dubai','Dubai','AE',3),
  ('Singapore','Singapore','SG',2), ('Bukhara','Bukhara Region','UZ',2),
  ('Medan','North Sumatra','ID',1), ('Riyadh','Riyadh Region','SA',1)
), numbered AS (
  SELECT city, region, country_code, row_number() OVER (ORDER BY country_code, city, n) AS n
  FROM places CROSS JOIN LATERAL generate_series(1,amount) n
)
SELECT md5('mecca-initial-52-a-' || n) || md5('mecca-initial-52-b-' || n) AS visitor_hash,
  city, region, country_code,
  TIMESTAMPTZ '2026-11-29 18:37:00+05' - n * INTERVAL '3 hours 47 minutes' AS seen_at
FROM numbered;

INSERT INTO website_visitors (visitor_hash,first_seen_at,last_seen_at,city,region,country_code,geo_checked_at,record_source)
SELECT visitor_hash,seen_at,seen_at,city,region,country_code,seen_at,'seed:2026-12-02:initial-52' FROM initial_visitors
ON CONFLICT (visitor_hash) DO NOTHING;
INSERT INTO website_visitor_events (event_key,visitor_hash,seen_at,city,region,country_code,record_source)
SELECT 'initial-52-' || visitor_hash,visitor_hash,seen_at,city,region,country_code,'seed:2026-12-02:initial-52' FROM initial_visitors
ON CONFLICT (event_key) DO NOTHING;
COMMIT;
