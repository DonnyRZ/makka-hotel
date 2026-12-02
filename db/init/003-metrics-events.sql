BEGIN;

ALTER TABLE website_visitors ADD COLUMN IF NOT EXISTS view_count BIGINT NOT NULL DEFAULT 1;
ALTER TABLE website_visitors ADD COLUMN IF NOT EXISTS record_source TEXT NOT NULL DEFAULT 'live';

CREATE TABLE IF NOT EXISTS website_visitor_events (
  event_key TEXT PRIMARY KEY DEFAULT gen_random_uuid()::text,
  visitor_hash CHAR(64) NOT NULL,
  seen_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  city VARCHAR(80), region VARCHAR(80), country_code CHAR(2),
  record_source TEXT NOT NULL DEFAULT 'live'
);
CREATE TABLE IF NOT EXISTS profile_download_events (
  event_key TEXT PRIMARY KEY DEFAULT gen_random_uuid()::text,
  visitor_hash CHAR(64) NOT NULL,
  downloaded_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  city VARCHAR(80), region VARCHAR(80), country_code CHAR(2),
  record_source TEXT NOT NULL DEFAULT 'live'
);
CREATE INDEX IF NOT EXISTS visitor_events_seen_idx ON website_visitor_events (seen_at DESC);
CREATE INDEX IF NOT EXISTS visitor_events_geo_idx ON website_visitor_events (country_code, region, city);
CREATE INDEX IF NOT EXISTS download_events_geo_idx ON profile_download_events (country_code, region, city);
CREATE TABLE IF NOT EXISTS metrics_migrations (name TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP);

-- Old storage retained only one sighting per IP. Import that known baseline
-- once; do not invent missing historic page views or locations.
INSERT INTO website_visitor_events (event_key, visitor_hash, seen_at, city, region, country_code, record_source)
SELECT 'legacy-visit-' || visitor_hash, visitor_hash, first_seen_at, city, region, country_code, 'legacy'
FROM website_visitors
WHERE NOT EXISTS (SELECT 1 FROM metrics_migrations WHERE name = '003-legacy-import')
ON CONFLICT (event_key) DO NOTHING;

INSERT INTO profile_download_events (event_key, visitor_hash, downloaded_at, city, region, country_code, record_source)
SELECT 'legacy-download-' || d.visitor_hash || '-' || n, d.visitor_hash,
  d.first_downloaded_at, v.city, v.region, v.country_code, 'legacy'
FROM profile_downloads d
LEFT JOIN website_visitors v ON v.visitor_hash = d.visitor_hash
CROSS JOIN LATERAL generate_series(1, d.download_count) n
WHERE NOT EXISTS (SELECT 1 FROM metrics_migrations WHERE name = '003-legacy-import')
ON CONFLICT (event_key) DO NOTHING;
INSERT INTO metrics_migrations(name) VALUES ('003-legacy-import') ON CONFLICT DO NOTHING;

GRANT SELECT, INSERT, UPDATE ON website_visitor_events, profile_download_events TO visitor_counter;

CREATE OR REPLACE FUNCTION visitor_overview_v2() RETURNS JSONB LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'count', (SELECT COUNT(*) FROM website_visitors),
    'uniqueVisitors', (SELECT COUNT(*) FROM website_visitors),
    'viewEvents', (SELECT COUNT(*) FROM website_visitor_events),
    'activeVisitors', (SELECT COUNT(*) FROM website_visitors WHERE last_seen_at >= CURRENT_TIMESTAMP - INTERVAL '7 days'),
    'cities', (SELECT COUNT(DISTINCT city) FROM website_visitor_events WHERE city IS NOT NULL),
    'topCities', COALESCE((SELECT jsonb_agg(t ORDER BY t.count DESC, t.city ASC) FROM (
      SELECT city, region, COUNT(*)::INTEGER AS count FROM website_visitor_events
      WHERE city IS NOT NULL GROUP BY city, region ORDER BY count DESC, city ASC LIMIT 8
    ) t), '[]'::jsonb)
  )
$$;

CREATE OR REPLACE FUNCTION download_overview_v2() RETURNS JSONB LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'totalDownloads', (SELECT COUNT(*) FROM profile_downloads),
    'uniqueDownloaders', (SELECT COUNT(*) FROM profile_downloads),
    'downloadEvents', (SELECT COUNT(*) FROM profile_download_events)
  )
$$;

CREATE OR REPLACE FUNCTION register_website_visit(
  p_visitor_hash TEXT, p_city TEXT DEFAULT NULL, p_region TEXT DEFAULT NULL, p_country_code TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql AS $$
BEGIN
  IF p_visitor_hash IS NULL OR p_visitor_hash !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid visitor hash'; END IF;
  INSERT INTO website_visitors (visitor_hash, last_seen_at, city, region, country_code, geo_checked_at)
  VALUES (p_visitor_hash, CURRENT_TIMESTAMP, NULLIF(left(p_city,80),''), NULLIF(left(p_region,80),''), NULLIF(left(p_country_code,2),''), CURRENT_TIMESTAMP)
  ON CONFLICT (visitor_hash) DO UPDATE SET
    last_seen_at = CURRENT_TIMESTAMP, view_count = website_visitors.view_count + 1,
    city = COALESCE(website_visitors.city, EXCLUDED.city),
    region = COALESCE(website_visitors.region, EXCLUDED.region),
    country_code = COALESCE(website_visitors.country_code, EXCLUDED.country_code);
  INSERT INTO website_visitor_events (visitor_hash, city, region, country_code)
  VALUES (p_visitor_hash, NULLIF(left(p_city,80),''), NULLIF(left(p_region,80),''), NULLIF(left(p_country_code,2),''));
  RETURN visitor_overview_v2();
END
$$;

CREATE OR REPLACE FUNCTION register_profile_download_v2(
  p_visitor_hash TEXT, p_city TEXT DEFAULT NULL, p_region TEXT DEFAULT NULL, p_country_code TEXT DEFAULT NULL
) RETURNS JSONB LANGUAGE plpgsql AS $$
DECLARE is_new_visitor BOOLEAN;
BEGIN
  IF p_visitor_hash IS NULL OR p_visitor_hash !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid visitor hash'; END IF;
  INSERT INTO website_visitors (visitor_hash, city, region, country_code, geo_checked_at)
  VALUES (p_visitor_hash, NULLIF(left(p_city,80),''), NULLIF(left(p_region,80),''), NULLIF(left(p_country_code,2),''), CURRENT_TIMESTAMP)
  ON CONFLICT (visitor_hash) DO NOTHING;
  is_new_visitor := FOUND;
  IF is_new_visitor THEN
    INSERT INTO website_visitor_events (visitor_hash, city, region, country_code)
    VALUES (p_visitor_hash, NULLIF(left(p_city,80),''), NULLIF(left(p_region,80),''), NULLIF(left(p_country_code,2),''));
  END IF;
  INSERT INTO profile_downloads (visitor_hash) VALUES (p_visitor_hash)
  ON CONFLICT (visitor_hash) DO UPDATE SET
    download_count = profile_downloads.download_count + 1, last_downloaded_at = CURRENT_TIMESTAMP;
  INSERT INTO profile_download_events (visitor_hash, city, region, country_code)
  VALUES (p_visitor_hash, NULLIF(left(p_city,80),''), NULLIF(left(p_region,80),''), NULLIF(left(p_country_code,2),''));
  RETURN download_overview_v2();
END
$$;

CREATE OR REPLACE FUNCTION metrics_geography(p_metric TEXT) RETURNS JSONB LANGUAGE plpgsql STABLE AS $$
DECLARE result JSONB;
BEGIN
  IF p_metric NOT IN ('visitors', 'downloads') OR p_metric IS NULL THEN RAISE EXCEPTION 'invalid metric'; END IF;
  WITH events AS (
    SELECT city, region, country_code FROM website_visitor_events WHERE p_metric = 'visitors'
    UNION ALL
    SELECT city, region, country_code FROM profile_download_events WHERE p_metric = 'downloads'
  ), totals AS (
    SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE city IS NOT NULL OR region IS NOT NULL OR country_code IS NOT NULL) AS located FROM events
  )
  SELECT jsonb_build_object(
    'totalRecorded', total, 'locatedRecords', located, 'unclassified', total - located,
    'topCities', COALESCE((SELECT jsonb_agg(t ORDER BY t.count DESC,t.name ASC) FROM (
      SELECT city AS name, country_code AS context, COUNT(*)::INTEGER AS count FROM events
      WHERE city IS NOT NULL GROUP BY city, country_code ORDER BY count DESC, name ASC LIMIT 8
    ) t), '[]'::jsonb),
    'topRegions', COALESCE((SELECT jsonb_agg(t ORDER BY t.count DESC,t.name ASC) FROM (
      SELECT region AS name, country_code AS context, COUNT(*)::INTEGER AS count FROM events
      WHERE region IS NOT NULL GROUP BY region, country_code ORDER BY count DESC, name ASC LIMIT 8
    ) t), '[]'::jsonb),
    'topCountries', COALESCE((SELECT jsonb_agg(t ORDER BY t.count DESC,t.name ASC) FROM (
      SELECT country_code AS name, country_code AS context, COUNT(*)::INTEGER AS count FROM events
      WHERE country_code IS NOT NULL GROUP BY country_code ORDER BY count DESC, name ASC LIMIT 8
    ) t), '[]'::jsonb)
  ) INTO result FROM totals;
  RETURN result;
END
$$;

REVOKE ALL ON FUNCTION visitor_overview_v2(), download_overview_v2(),
  register_website_visit(TEXT,TEXT,TEXT,TEXT), register_profile_download_v2(TEXT,TEXT,TEXT,TEXT), metrics_geography(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION visitor_overview_v2(), download_overview_v2(),
  register_website_visit(TEXT,TEXT,TEXT,TEXT), register_profile_download_v2(TEXT,TEXT,TEXT,TEXT), metrics_geography(TEXT) TO visitor_counter;

NOTIFY pgrst, 'reload schema';
COMMIT;
