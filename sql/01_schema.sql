-- 01_schema.sql
-- Star schema for the Singapore transit ridership project.
-- Safe to re-run: drops and recreates all tables.

DROP TABLE IF EXISTS fact_bus_volume;
DROP TABLE IF EXISTS fact_train_volume;
DROP TABLE IF EXISTS bus_routes;
DROP TABLE IF EXISTS dim_bus_stop;

-- ---------- Dimension: bus stops ----------
CREATE TABLE dim_bus_stop (
    stop_code      CHAR(5)       PRIMARY KEY,   -- kept as text so leading zeros survive (01012)
    road_name      VARCHAR(100),
    description    VARCHAR(100),
    latitude       NUMERIC(9,6),
    longitude      NUMERIC(9,6)
);

-- ---------- Bus routes (service -> ordered stops) ----------
CREATE TABLE bus_routes (
    service_no     VARCHAR(10)   NOT NULL,
    operator       VARCHAR(10),
    direction      SMALLINT      NOT NULL,
    stop_sequence  SMALLINT      NOT NULL,
    stop_code      CHAR(5)       NOT NULL,
    distance_km    NUMERIC(6,1),
    wd_first_bus   VARCHAR(4),
    wd_last_bus    VARCHAR(4),
    PRIMARY KEY (service_no, direction, stop_sequence)
);

-- ---------- Fact: hourly bus stop tap-in / tap-out ----------
-- No foreign key to dim_bus_stop on purpose: ridership can include stops that
-- have since closed. We report those as a data-quality check instead.
CREATE TABLE fact_bus_volume (
    year_month     CHAR(7)       NOT NULL,      -- e.g. 2026-10
    day_type       VARCHAR(20)   NOT NULL,      -- WEEKDAY / WEEKENDS/HOLIDAY
    hour           SMALLINT      NOT NULL CHECK (hour BETWEEN 0 AND 23),
    stop_code      CHAR(5)       NOT NULL,
    tap_in         INTEGER       NOT NULL,
    tap_out        INTEGER       NOT NULL,
    PRIMARY KEY (year_month, day_type, hour, stop_code)
);

-- ---------- Fact: hourly train station tap-in / tap-out ----------
CREATE TABLE fact_train_volume (
    year_month     CHAR(7)       NOT NULL,
    day_type       VARCHAR(20)   NOT NULL,
    hour           SMALLINT      NOT NULL CHECK (hour BETWEEN 0 AND 23),
    station_code   VARCHAR(30)   NOT NULL,      -- interchanges look like NS1/EW24
    tap_in         INTEGER       NOT NULL,
    tap_out        INTEGER       NOT NULL,
    PRIMARY KEY (year_month, day_type, hour, station_code)
);

CREATE INDEX idx_bus_vol_stop     ON fact_bus_volume (stop_code);
CREATE INDEX idx_train_vol_stn    ON fact_train_volume (station_code);
