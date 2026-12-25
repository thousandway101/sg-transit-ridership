-- 05_interchange_analysis.sql
-- Hypothesis: commuters ride feeder buses TO interchanges / MRT stations in the
-- morning (tap OUT of the bus there) and ride buses HOME from them in the
-- evening (tap IN to the bus there).
--
-- If true, interchange and MRT-station stops should show:
--   AM peak: tap-out much higher than tap-in
--   PM peak: tap-in much higher than tap-out
-- and ordinary stops should show the opposite or no strong pattern.
--
-- Run each query on its own in pgAdmin (highlight it, press F5).


-- =====================================================================
-- Q9. Classify every bus stop by its name
-- 'Int' / 'Intchg' / 'Ter' = bus interchange or terminal
-- 'Stn' / 'MRT'            = stop at an MRT or LRT station
-- \m and \M mean "whole word", so 'Intl' (international) is not matched.
-- =====================================================================
SELECT CASE
           WHEN description ~* '\m(int|intchg|ter|terminal)\M' THEN 'Bus interchange/terminal'
           WHEN description ~* '\m(stn|mrt)\M'                 THEN 'MRT/LRT station stop'
           ELSE 'Other stop'
       END AS stop_type,
       COUNT(*) AS stops,
       ARRAY_TO_STRING((ARRAY_AGG(description ORDER BY random()))[1:15], ', ') AS random_examples
FROM dim_bus_stop
GROUP BY 1
ORDER BY stops;
-- Check the 'random_examples' column (re-run for a new sample): are stops wrongly classified?
-- If so, adjust the patterns above AND in the stop_type CASE in 04_powerbi_views.sql.


-- =====================================================================
-- Q10. Test the hypothesis: AM and PM tap-in vs tap-out by stop type
-- Uses average weekday, latest month.
-- am_out_to_in > 1  -> more people getting OFF than ON in the morning
-- pm_in_to_out > 1  -> more people getting ON than OFF in the evening
-- =====================================================================
WITH typed AS (
    SELECT stop_code,
           CASE
               WHEN description ~* '\m(int|intchg|ter|terminal)\M' THEN 'Bus interchange/terminal'
               WHEN description ~* '\m(stn|mrt)\M'                 THEN 'MRT/LRT station stop'
               ELSE 'Other stop'
           END AS stop_type
    FROM dim_bus_stop
),
peaks AS (
    SELECT t.stop_type,
           SUM(v.avg_daily_tap_in)  FILTER (WHERE v.time_band = 'AM Peak (7-9am)') AS am_in,
           SUM(v.avg_daily_tap_out) FILTER (WHERE v.time_band = 'AM Peak (7-9am)') AS am_out,
           SUM(v.avg_daily_tap_in)  FILTER (WHERE v.time_band = 'PM Peak (5-8pm)') AS pm_in,
           SUM(v.avg_daily_tap_out) FILTER (WHERE v.time_band = 'PM Peak (5-8pm)') AS pm_out
    FROM v_fact_bus_volume v
    JOIN typed t USING (stop_code)
    WHERE v.day_type = 'WEEKDAY'
      AND v.year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
    GROUP BY t.stop_type
)
SELECT stop_type,
       ROUND(am_in)  AS am_tap_in,
       ROUND(am_out) AS am_tap_out,
       ROUND(am_out / NULLIF(am_in, 0), 2)  AS am_out_to_in,
       ROUND(pm_in)  AS pm_tap_in,
       ROUND(pm_out) AS pm_tap_out,
       ROUND(pm_in / NULLIF(pm_out, 0), 2)  AS pm_in_to_out
FROM peaks
ORDER BY stop_type;


-- =====================================================================
-- Q11. Same test, stop by stop, for the 20 busiest interchanges / station stops
-- Shows whether the pattern holds for each one or only on average.
-- =====================================================================
WITH typed AS (
    SELECT stop_code, description,
           CASE
               WHEN description ~* '\m(int|intchg|ter|terminal)\M' THEN 'Bus interchange/terminal'
               WHEN description ~* '\m(stn|mrt)\M'                 THEN 'MRT/LRT station stop'
           END AS stop_type
    FROM dim_bus_stop
),
peaks AS (
    SELECT t.stop_code, t.description, t.stop_type,
           SUM(v.avg_daily_tap_in)  FILTER (WHERE v.time_band = 'AM Peak (7-9am)') AS am_in,
           SUM(v.avg_daily_tap_out) FILTER (WHERE v.time_band = 'AM Peak (7-9am)') AS am_out,
           SUM(v.avg_daily_tap_in)  FILTER (WHERE v.time_band = 'PM Peak (5-8pm)') AS pm_in,
           SUM(v.avg_daily_tap_out) FILTER (WHERE v.time_band = 'PM Peak (5-8pm)') AS pm_out
    FROM v_fact_bus_volume v
    JOIN typed t USING (stop_code)
    WHERE t.stop_type IS NOT NULL
      AND v.day_type = 'WEEKDAY'
      AND v.year_month = (SELECT MAX(year_month) FROM fact_bus_volume)
    GROUP BY t.stop_code, t.description, t.stop_type
)
SELECT stop_code, description, stop_type,
       ROUND(am_out / NULLIF(am_in, 0), 2) AS am_out_to_in,
       ROUND(pm_in / NULLIF(pm_out, 0), 2) AS pm_in_to_out,
       CASE WHEN am_out > am_in AND pm_in > pm_out THEN 'Fits hypothesis'
            ELSE 'Does not fit' END        AS verdict
FROM peaks
ORDER BY am_in + am_out + pm_in + pm_out DESC
LIMIT 20;


-- =====================================================================
-- Q12. Link buses to trains: do bus tap-outs at an interchange rise and
-- fall with MRT tap-ins at the station next door, hour by hour?
-- A correlation close to 1.0 means the two move together, which supports
-- "people get off the bus and go into the MRT".
--
-- The station codes below are matched with LIKE, so 'NS9' also matches the
-- combined code 'NS9/TE2'. Check the codes against:
--   SELECT DISTINCT station_code FROM fact_train_volume ORDER BY 1;
-- =====================================================================
WITH pairs (interchange, bus_stop_code, station_pattern) AS (
    VALUES ('Boon Lay',     '22009', '%EW27%'),
           ('Woodlands',    '46009', '%NS9%'),
           ('Tampines',     '75009', '%EW2/%'),     -- EW2 alone would also match EW20-EW29
           ('Toa Payoh',    '52009', '%NS19%'),
           ('Bedok',        '84009', '%EW5%'),
           ('Yishun',       '59009', '%NS13%'),
           ('Bukit Panjang','45009', '%BP6%')      -- coded BP6/DT1 in LTA data
),
latest AS (SELECT MAX(year_month) AS ym FROM fact_bus_volume),
bus AS (
    SELECT p.interchange, v.hour, SUM(v.avg_daily_tap_out) AS bus_tap_out, SUM(v.avg_daily_tap_in) AS bus_tap_in
    FROM pairs p
    JOIN v_fact_bus_volume v ON v.stop_code = p.bus_stop_code
    JOIN latest l ON v.year_month = l.ym
    WHERE v.day_type = 'WEEKDAY'
    GROUP BY p.interchange, v.hour
),
train AS (
    SELECT p.interchange, t.hour, SUM(t.avg_daily_tap_in) AS mrt_tap_in, SUM(t.avg_daily_tap_out) AS mrt_tap_out
    FROM pairs p
    JOIN v_fact_train_volume t ON t.station_code LIKE p.station_pattern
    JOIN latest l ON t.year_month = l.ym
    WHERE t.day_type = 'WEEKDAY'
    GROUP BY p.interchange, t.hour
)
SELECT b.interchange,
       ROUND(CORR(b.bus_tap_out, t.mrt_tap_in)::numeric, 2)  AS corr_bus_out_vs_mrt_in,   -- morning: bus -> MRT
       ROUND(CORR(b.bus_tap_in,  t.mrt_tap_out)::numeric, 2) AS corr_mrt_out_vs_bus_in    -- evening: MRT -> bus
FROM bus b
JOIN train t USING (interchange, hour)
GROUP BY b.interchange
ORDER BY b.interchange;


-- Q12b. Hour-by-hour detail for one interchange, for a chart.
-- Change 'Boon Lay' to any name in the list above.
WITH pairs (interchange, bus_stop_code, station_pattern) AS (
    VALUES ('Boon Lay', '22009', '%EW27%')
),
latest AS (SELECT MAX(year_month) AS ym FROM fact_bus_volume)
SELECT v.hour,
       ROUND(SUM(v.avg_daily_tap_out)) AS bus_tap_out,
       ROUND(SUM(v.avg_daily_tap_in))  AS bus_tap_in,
       (SELECT ROUND(SUM(t.avg_daily_tap_in))  FROM v_fact_train_volume t, latest l2
         WHERE t.station_code LIKE p.station_pattern AND t.hour = v.hour
           AND t.day_type = 'WEEKDAY' AND t.year_month = l2.ym) AS mrt_tap_in,
       (SELECT ROUND(SUM(t.avg_daily_tap_out)) FROM v_fact_train_volume t, latest l2
         WHERE t.station_code LIKE p.station_pattern AND t.hour = v.hour
           AND t.day_type = 'WEEKDAY' AND t.year_month = l2.ym) AS mrt_tap_out
FROM pairs p
JOIN v_fact_bus_volume v ON v.stop_code = p.bus_stop_code
JOIN latest l ON v.year_month = l.ym
WHERE v.day_type = 'WEEKDAY'
GROUP BY v.hour, p.station_pattern
ORDER BY v.hour;
