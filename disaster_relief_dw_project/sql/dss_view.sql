SET search_path TO dw;

-- ============================================================
-- Decision Support System — District Priority Scoring
-- ============================================================
-- One row per (disaster event, district), plus disaster_key = 0 for all events combined.
-- Every score is scaled WITHIN its own event, so districts are only compared with others
-- hit by the same disaster. Weights are applied in the browser.
--
--   1. impact_score        50% deaths + 30% displaced + 20% economic loss.
--                          Each is logged (so one extreme district does not flatten the
--                          rest) and min-max scaled BEFORE weighting, so units cannot
--                          distort the weights.
--   2. aid_gap_score       aid (BDT) per displaced person, inverted: least aid = 1.
--   3. shelter_risk_score  peak shelter occupancy %, min-max scaled.
--   4. vulnerability_score dim_location.vulnerability_index / 10 (current version).
-- ============================================================

DROP VIEW IF EXISTS dw.vw_dss_district_factors;

CREATE VIEW dw.vw_dss_district_factors AS
WITH impact AS (
    SELECT CASE WHEN GROUPING(fi.disaster_key) = 1 THEN 0 ELSE fi.disaster_key END AS disaster_key,
           dl.district, dl.division,
           SUM(fi.deaths) AS total_deaths,
           SUM(fi.displaced) AS total_displaced,
           SUM(fi.economic_loss_bdt) AS total_economic_loss
    FROM fact_disaster_impact fi
    JOIN dim_location dl ON fi.location_key = dl.location_key
    GROUP BY GROUPING SETS ((fi.disaster_key, dl.district, dl.division), (dl.district, dl.division))
),
aid AS (
    SELECT CASE WHEN GROUPING(fa.disaster_key) = 1 THEN 0 ELSE fa.disaster_key END AS disaster_key,
           dl.district, SUM(fa.delivery_cost_bdt) AS total_aid_delivered
    FROM fact_aid_distribution fa
    JOIN dim_location dl ON fa.location_key = dl.location_key
    GROUP BY GROUPING SETS ((fa.disaster_key, dl.district), (dl.district))
),
shelter AS (
    SELECT CASE WHEN GROUPING(fr.disaster_key) = 1 THEN 0 ELSE fr.disaster_key END AS disaster_key,
           dl.district,
           MAX(100.0 * fr.shelter_occupancy / NULLIF(fr.shelter_capacity, 0)) AS peak_occupancy_pct
    FROM fact_resource_deployment fr
    JOIN dim_location dl ON fr.location_key = dl.location_key
    WHERE fr.shelter_occupancy IS NOT NULL
    GROUP BY GROUPING SETS ((fr.disaster_key, dl.district), (dl.district))
),
combined AS (
    SELECT i.*,
           COALESCE(a.total_aid_delivered, 0) AS total_aid_delivered,
           COALESCE(a.total_aid_delivered, 0) / NULLIF(i.total_displaced, 0) AS aid_per_displaced,
           COALESCE(s.peak_occupancy_pct, 0) AS peak_occupancy_pct,
           v.vulnerability_index,
           LN(1 + i.total_deaths) AS ln_deaths,
           LN(1 + i.total_displaced) AS ln_displaced,
           LN(1 + i.total_economic_loss) AS ln_loss
    FROM impact i
    LEFT JOIN aid a USING (disaster_key, district)
    LEFT JOIN shelter s USING (disaster_key, district)
    LEFT JOIN dim_location v ON v.district = i.district AND v.is_current
),
scaled AS (
    SELECT c.*,
        COALESCE((ln_deaths - MIN(ln_deaths) OVER w) / NULLIF(MAX(ln_deaths) OVER w - MIN(ln_deaths) OVER w, 0), 0) AS deaths_n,
        COALESCE((ln_displaced - MIN(ln_displaced) OVER w) / NULLIF(MAX(ln_displaced) OVER w - MIN(ln_displaced) OVER w, 0), 0) AS displaced_n,
        COALESCE((ln_loss - MIN(ln_loss) OVER w) / NULLIF(MAX(ln_loss) OVER w - MIN(ln_loss) OVER w, 0), 0) AS loss_n,
        COALESCE((MAX(aid_per_displaced) OVER w - aid_per_displaced) / NULLIF(MAX(aid_per_displaced) OVER w - MIN(aid_per_displaced) OVER w, 0), 0) AS aid_gap_n,
        COALESCE((peak_occupancy_pct - MIN(peak_occupancy_pct) OVER w) / NULLIF(MAX(peak_occupancy_pct) OVER w - MIN(peak_occupancy_pct) OVER w, 0), 0) AS shelter_n
    FROM combined c
    WINDOW w AS (PARTITION BY disaster_key)
)
SELECT
    s.disaster_key,
    COALESCE(de.event_name, 'All events (historical)') AS event_name,
    de.start_date,
    s.district, s.division,
    s.total_deaths, s.total_displaced,
    ROUND(s.total_economic_loss, 0) AS total_economic_loss,
    ROUND(s.total_aid_delivered, 0) AS total_aid_delivered,
    ROUND(s.aid_per_displaced, 1) AS aid_per_displaced,
    ROUND(s.peak_occupancy_pct, 1) AS peak_occupancy_pct,
    s.vulnerability_index,
    ROUND((0.5 * s.deaths_n + 0.3 * s.displaced_n + 0.2 * s.loss_n)::numeric, 3) AS impact_score,
    ROUND(s.aid_gap_n::numeric, 3) AS aid_gap_score,
    ROUND(s.shelter_n::numeric, 3) AS shelter_risk_score,
    ROUND(s.vulnerability_index / 10.0, 3) AS vulnerability_score
FROM scaled s
LEFT JOIN dim_disaster_event de ON de.disaster_key = s.disaster_key
ORDER BY s.disaster_key, impact_score DESC, s.district;

-- Preview: most recent event, using the default weights (40/30/20/10)
SELECT event_name, district,
       ROUND(0.4 * impact_score + 0.3 * aid_gap_score + 0.2 * shelter_risk_score + 0.1 * vulnerability_score, 3) AS priority
FROM dw.vw_dss_district_factors
WHERE start_date = (SELECT MAX(start_date) FROM dw.dim_disaster_event)
ORDER BY priority DESC;
