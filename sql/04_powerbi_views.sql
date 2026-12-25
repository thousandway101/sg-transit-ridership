-- 04_powerbi_views.sql
-- Views that shape the data for Power BI and Tableau.
-- Run the whole file once in pgAdmin (Query Tool -> open file -> F5).
-- Safe to re-run. Re-run after loading new months or re-clustering.

DROP VIEW IF EXISTS v_fact_bus_volume;
DROP VIEW IF EXISTS v_fact_train_volume;
DROP VIEW IF EXISTS v_dim_bus_stop;
DROP VIEW IF EXISTS v_day_count;


-- ---------------------------------------------------------------
-- How many weekdays / weekend days are in each month.
-- LTA gives MONTHLY totals, so we divide by this to get an
-- average day, which makes weekday and weekend comparable.
-- Limitation: public holidays are counted as weekdays here, but LTA
-- counts them under WEEKENDS/HOLIDAY, so weekday averages are very
-- slightly low in months with a public holiday.
-- ---------------------------------------------------------------
CREATE VIEW v_day_count AS
WITH months AS (
    SELECT DISTINCT year_month FROM fact_bus_volume
    UNION
    SELECT DISTINCT year_month FROM fact_train_volume
),
days AS (
    SELECT m.year_month,
           d::date AS day
    FROM months m,
         generate_series(to_date(m.year_month || '-01', 'YYYY-MM-DD'),
                         to_date(m.year_month || '-01', 'YYYY-MM-DD') + INTERVAL '1 month' - INTERVAL '1 day',
                         INTERVAL '1 day') AS d
)
SELECT year_month,
       CASE WHEN EXTRACT(ISODOW FROM day) IN (6, 7) THEN 'WEEKENDS/HOLIDAY' ELSE 'WEEKDAY' END AS day_type,
       COUNT(*) AS n_days
FROM days
GROUP BY 1, 2;


-- ---------------------------------------------------------------
-- Bus stop dimension with zone and cluster label added
-- ---------------------------------------------------------------
CREATE VIEW v_dim_bus_stop AS
SELECT s.stop_code,
       s.description,
       s.road_name,
       s.latitude,
       s.longitude,
       LEFT(s.stop_code, 2)                                      AS zone,
       CASE
           WHEN s.description ~* '\m(int|intchg|ter|terminal)\M' THEN 'Bus interchange/terminal'
           WHEN s.description ~* '\m(stn|mrt)\M'                 THEN 'MRT/LRT station stop'
           ELSE 'Other stop'
       END                                                       AS stop_type,
       COALESCE(c.cluster_label, 'Low volume (not clustered)')   AS cluster_label
FROM dim_bus_stop s
LEFT JOIN stop_cluster c ON c.stop_code = s.stop_code;


-- ---------------------------------------------------------------
-- Bus volume fact with time band, month date and per-day averages
-- ---------------------------------------------------------------
CREATE VIEW v_fact_bus_volume AS
SELECT v.year_month,
       to_date(v.year_month || '-01', 'YYYY-MM-DD')    AS month_start,
       v.day_type,
       v.hour,
       CASE
           WHEN v.hour BETWEEN 7 AND 8   THEN 'AM Peak (7-9am)'
           WHEN v.hour BETWEEN 17 AND 19 THEN 'PM Peak (5-8pm)'
           ELSE 'Off-peak'
       END                                             AS time_band,
       v.stop_code,
       v.tap_in,
       v.tap_out,
       ROUND(v.tap_in::numeric  / d.n_days, 2)         AS avg_daily_tap_in,
       ROUND(v.tap_out::numeric / d.n_days, 2)         AS avg_daily_tap_out
FROM fact_bus_volume v
JOIN v_day_count d USING (year_month, day_type);


-- ---------------------------------------------------------------
-- Train volume fact, same shape
-- ---------------------------------------------------------------
CREATE VIEW v_fact_train_volume AS
SELECT v.year_month,
       to_date(v.year_month || '-01', 'YYYY-MM-DD')    AS month_start,
       v.day_type,
       v.hour,
       CASE
           WHEN v.hour BETWEEN 7 AND 8   THEN 'AM Peak (7-9am)'
           WHEN v.hour BETWEEN 17 AND 19 THEN 'PM Peak (5-8pm)'
           ELSE 'Off-peak'
       END                                             AS time_band,
       v.station_code,
       v.tap_in,
       v.tap_out,
       ROUND(v.tap_in::numeric  / d.n_days, 2)         AS avg_daily_tap_in,
       ROUND(v.tap_out::numeric / d.n_days, 2)         AS avg_daily_tap_out
FROM fact_train_volume v
JOIN v_day_count d USING (year_month, day_type);
