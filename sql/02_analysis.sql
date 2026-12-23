-- 02_analysis.sql
-- Business question: Where is Singapore's public transport under the most
-- peak-hour strain, and what kind of demand drives it?
--
-- Run each query on its own in pgAdmin (highlight it, then press F5).
--
-- Note on the data: volumes are MONTHLY TOTALS for each hour, summed over all
-- weekdays (or all weekend/holiday days) in that month. Weekday totals are
-- therefore much bigger than weekend totals simply because there are more
-- weekdays. Compare shares and ratios across day types, not raw totals.


-- =====================================================================
-- Q1. Overview: monthly tap-ins, bus vs train
-- Skill shown: UNION ALL, GROUP BY
-- =====================================================================
SELECT year_month, 'Bus' AS mode, SUM(tap_in) AS total_tap_in
FROM fact_bus_volume
GROUP BY year_month
UNION ALL
SELECT year_month, 'Train', SUM(tap_in)
FROM fact_train_volume
GROUP BY year_month
ORDER BY year_month, mode;


-- =====================================================================
-- Q2. Network hourly profile: share of the day's tap-ins in each hour
-- Skill shown: window function over a group (SUM() OVER PARTITION BY)
-- Shows how much sharper the weekday peaks are than weekends.
-- =====================================================================
WITH hourly AS (
    SELECT day_type, hour, SUM(tap_in) AS tap_in
    FROM fact_bus_volume
    WHERE year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
    GROUP BY day_type, hour
)
SELECT day_type,
       hour,
       tap_in,
       ROUND(100.0 * tap_in / SUM(tap_in) OVER (PARTITION BY day_type), 1) AS pct_of_day
FROM hourly
ORDER BY day_type, hour;


-- =====================================================================
-- Q3. Top 20 busiest bus stops in the weekday morning peak (7-9am)
-- Skill shown: CTE, JOIN to dimension table
-- =====================================================================
WITH latest AS (SELECT MAX(year_month) AS ym FROM fact_bus_volume)
SELECT v.stop_code,
       s.description,
       s.road_name,
       SUM(v.tap_in)  AS am_peak_tap_in,
       SUM(v.tap_out) AS am_peak_tap_out
FROM fact_bus_volume v
JOIN latest l ON v.year_month = l.ym
LEFT JOIN dim_bus_stop s ON s.stop_code = v.stop_code
WHERE v.day_type = 'WEEKDAY'
  AND v.hour IN (7, 8)
GROUP BY v.stop_code, s.description, s.road_name
ORDER BY am_peak_tap_in DESC
LIMIT 20;


-- =====================================================================
-- Q4. What role does each stop play in the morning?
-- Lots of tap-ins at 7-9am  -> people leaving home   = "Residential origin"
-- Lots of tap-outs at 7-9am -> people arriving       = "Work/school destination"
-- Skill shown: conditional aggregation, CASE, NULLIF to avoid divide-by-zero
-- =====================================================================
WITH am AS (
    SELECT stop_code,
           SUM(tap_in)  AS am_in,
           SUM(tap_out) AS am_out
    FROM fact_bus_volume
    WHERE year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
      AND day_type = 'WEEKDAY'
      AND hour IN (7, 8)
    GROUP BY stop_code
)
SELECT a.stop_code,
       s.description,
       a.am_in,
       a.am_out,
       ROUND(a.am_in::numeric / NULLIF(a.am_out, 0), 2) AS in_out_ratio,
       CASE
           WHEN a.am_in >= 2 * a.am_out THEN 'Residential origin'
           WHEN a.am_out >= 2 * a.am_in THEN 'Work/school destination'
           ELSE 'Mixed / transfer'
       END AS am_role
FROM am a
LEFT JOIN dim_bus_stop s USING (stop_code)
WHERE a.am_in + a.am_out >= 5000          -- ignore quiet stops
ORDER BY a.am_in + a.am_out DESC;


-- Q4b. How many stops fall into each role?
WITH am AS (
    SELECT stop_code, SUM(tap_in) AS am_in, SUM(tap_out) AS am_out
    FROM fact_bus_volume
    WHERE year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
      AND day_type = 'WEEKDAY' AND hour IN (7, 8)
    GROUP BY stop_code
)
SELECT CASE
           WHEN am_in >= 2 * am_out THEN 'Residential origin'
           WHEN am_out >= 2 * am_in THEN 'Work/school destination'
           ELSE 'Mixed / transfer'
       END AS am_role,
       COUNT(*)         AS stops,
       SUM(am_in)       AS am_tap_in,
       SUM(am_out)      AS am_tap_out
FROM am
WHERE am_in + am_out >= 5000
GROUP BY 1
ORDER BY stops DESC;


-- =====================================================================
-- Q5. Busiest 3 stops in each area
-- The first 2 digits of a bus stop code roughly mark its area of Singapore,
-- so we use them as a simple "zone" until planning areas are added.
-- Skill shown: RANK() OVER (PARTITION BY ...)
-- =====================================================================
WITH stop_totals AS (
    SELECT LEFT(v.stop_code, 2) AS zone,
           v.stop_code,
           s.description,
           SUM(v.tap_in) AS weekday_tap_in
    FROM fact_bus_volume v
    LEFT JOIN dim_bus_stop s USING (stop_code)
    WHERE v.year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
      AND v.day_type = 'WEEKDAY'
    GROUP BY LEFT(v.stop_code, 2), v.stop_code, s.description
),
ranked AS (
    SELECT *,
           RANK() OVER (PARTITION BY zone ORDER BY weekday_tap_in DESC) AS rank_in_zone
    FROM stop_totals
)
SELECT zone, rank_in_zone, stop_code, description, weekday_tap_in
FROM ranked
WHERE rank_in_zone <= 3
ORDER BY zone, rank_in_zone;


-- =====================================================================
-- Q6. Month-over-month change at each MRT station (latest vs previous month)
-- Skill shown: LAG() window function
-- =====================================================================
WITH monthly AS (
    SELECT station_code, year_month, SUM(tap_in) AS tap_in
    FROM fact_train_volume
    GROUP BY station_code, year_month
),
with_prev AS (
    SELECT station_code,
           year_month,
           tap_in,
           LAG(tap_in) OVER (PARTITION BY station_code ORDER BY year_month) AS prev_tap_in
    FROM monthly
)
SELECT station_code,
       year_month,
       prev_tap_in,
       tap_in,
       ROUND(100.0 * (tap_in - prev_tap_in) / NULLIF(prev_tap_in, 0), 1) AS pct_change
FROM with_prev
WHERE year_month = (SELECT MAX(year_month) FROM fact_train_volume)
  AND prev_tap_in >= 50000                 -- skip tiny stations
ORDER BY pct_change DESC;


-- =====================================================================
-- Q7. How concentrated is bus demand? (Pareto check)
-- What share of stops carries half of all tap-ins?
-- Skill shown: running total with SUM() OVER (ORDER BY ...)
-- =====================================================================
WITH stop_totals AS (
    SELECT stop_code, SUM(tap_in) AS tap_in
    FROM fact_bus_volume
    WHERE year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
    GROUP BY stop_code
),
cumulative AS (
    SELECT stop_code,
           tap_in,
           ROW_NUMBER() OVER (ORDER BY tap_in DESC)                    AS stop_rank,
           COUNT(*)     OVER ()                                         AS total_stops,
           SUM(tap_in)  OVER (ORDER BY tap_in DESC, stop_code)          AS running_tap_in,
           SUM(tap_in)  OVER ()                                         AS total_tap_in
    FROM stop_totals
)
SELECT MIN(stop_rank)                                       AS stops_needed,
       MAX(total_stops)                                     AS total_stops,
       ROUND(100.0 * MIN(stop_rank) / MAX(total_stops), 1)  AS pct_of_stops
FROM cumulative
WHERE running_tap_in >= 0.5 * total_tap_in;


-- =====================================================================
-- Q8. Which MRT stations are weekend/leisure destinations?
-- Compares each station's weekend share of tap-outs with the network average.
-- Index > 1.0 means the station is busier at weekends than a typical station.
-- Skill shown: FILTER clause, comparing to a network benchmark
-- =====================================================================
WITH station AS (
    SELECT station_code,
           SUM(tap_out) FILTER (WHERE day_type <> 'WEEKDAY') AS weekend_out,
           SUM(tap_out)                                      AS total_out
    FROM fact_train_volume
    WHERE year_month = (SELECT MAX(year_month) FROM fact_train_volume)
    GROUP BY station_code
),
network AS (
    SELECT SUM(weekend_out)::numeric / SUM(total_out) AS network_weekend_share
    FROM station
)
SELECT s.station_code,
       s.total_out,
       ROUND(100.0 * s.weekend_out / s.total_out, 1)                           AS weekend_share_pct,
       ROUND((s.weekend_out::numeric / s.total_out) / n.network_weekend_share, 2) AS leisure_index
FROM station s
CROSS JOIN network n
WHERE s.total_out >= 100000
ORDER BY leisure_index DESC
LIMIT 15;
