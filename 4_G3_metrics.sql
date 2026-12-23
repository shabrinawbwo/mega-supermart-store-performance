USE t3_mega_supermart;

SET SQL_SAFE_UPDATES = 0;

-- Re-running this file? Remove only this script's old log rows.
DELETE FROM data_quality_log WHERE script_name = '04_metrics_views';


-- 1. fact_store_hour: one row per store + date + hour
DROP TABLE IF EXISTS fact_store_hour;

CREATE TABLE fact_store_hour (
    StoreID              VARCHAR(20)       NOT NULL,
    obs_date             DATE              NOT NULL,
    hour_of_day          TINYINT UNSIGNED  NOT NULL,
    visitor_count        INT UNSIGNED      NULL,
    net_sales_cad        DECIMAL(18,4)     NOT NULL DEFAULT 0,
    purchases            INT UNSIGNED      NOT NULL DEFAULT 0,
    return_transactions  INT UNSIGNED      NOT NULL DEFAULT 0,
    data_year            SMALLINT          GENERATED ALWAYS AS (YEAR(obs_date)) STORED,
    month_label          CHAR(7)           GENERATED ALWAYS AS
                             (CONCAT(YEAR(obs_date), '-', LPAD(MONTH(obs_date), 2, '0'))) STORED,
    is_matched           TINYINT(1)        GENERATED ALWAYS AS (visitor_count IS NOT NULL) STORED,
    PRIMARY KEY (StoreID, obs_date, hour_of_day),
    KEY idx_fact_year_store (data_year, StoreID)
);

INSERT INTO fact_store_hour
    (StoreID, obs_date, hour_of_day, visitor_count,
     net_sales_cad, purchases, return_transactions)
SELECT
    k.StoreID,
    k.obs_date,
    k.hour_of_day,
    f.visitor_count,
    IFNULL(s.net_sales_cad, 0),
    IFNULL(s.purchases, 0),
    IFNULL(s.return_transactions, 0)
FROM (
    SELECT StoreID, obs_date, hour_of_day
    FROM clean_footfall
    UNION
    SELECT StoreID, txn_date, txn_hour
    FROM clean_transactions
    WHERE has_valid_datetime = 1
) AS k
LEFT JOIN clean_footfall f
       ON  f.StoreID     = k.StoreID
       AND f.obs_date    = k.obs_date
       AND f.hour_of_day = k.hour_of_day
LEFT JOIN (
    -- Sales per store-hour. n has ONE row per TransactionID, so joining it
    -- to the headers cannot repeat a transaction.
    SELECT t.StoreID, t.txn_date, t.txn_hour,
           SUM(IFNULL(n.net_sales, 0))                                AS net_sales_cad,
           COUNT(CASE WHEN t.TransactionType = 'Sale'   THEN 1 END)   AS purchases,
           COUNT(CASE WHEN t.TransactionType = 'Return' THEN 1 END)   AS return_transactions
    FROM clean_transactions t
    LEFT JOIN (SELECT TransactionID, SUM(line_net_sales_cad) AS net_sales
               FROM clean_lines
               GROUP BY TransactionID) n
           ON n.TransactionID = t.TransactionID
    WHERE t.has_valid_datetime = 1
    GROUP BY t.StoreID, t.txn_date, t.txn_hour
) AS s
       ON  s.StoreID  = k.StoreID
       AND s.txn_date = k.obs_date
       AND s.txn_hour = k.hour_of_day;

-- 2. Views
-- 2A. One row per store + date (Question 2 observation + daily metrics).
--     known_hours = hours with a known VisitorCount; has_all_12_hours = 1
--     means the day is usable for the main Question 2 analysis.
--     zero_visitor_hours lets you run the sensitivity test without
--     days that contain a 0-visitor hour.
CREATE OR REPLACE VIEW v_store_day AS
SELECT
    StoreID                                              AS store_id,
    obs_date,
    data_year,
    month_label,
    DAYOFWEEK(obs_date)                                  AS day_of_week_num,   -- 1 = Sunday ... 7 = Saturday
    CASE WHEN DAYOFWEEK(obs_date) IN (1, 7) THEN 1 ELSE 0 END AS is_weekend,
    SUM(net_sales_cad)                                   AS daily_net_sales_cad,
    SUM(purchases)                                       AS daily_purchases,
    SUM(return_transactions)                             AS daily_returns,
    SUM(visitor_count)                                   AS daily_known_visitors,
    COUNT(visitor_count)                                 AS known_hours,
    COUNT(*)                                             AS hours_in_grid,
    CASE WHEN COUNT(visitor_count) = 12 THEN 1 ELSE 0 END AS has_all_12_hours,
    SUM(CASE WHEN visitor_count = 0 THEN 1 ELSE 0 END)   AS zero_visitor_hours
FROM fact_store_hour
GROUP BY StoreID, obs_date, data_year, month_label;

-- 2B. Usable days for Question 2 (all 12 opening-hour counts known).
CREATE OR REPLACE VIEW v_q2_days AS
SELECT store_id, obs_date, data_year, month_label, day_of_week_num, is_weekend,
       daily_net_sales_cad, daily_known_visitors, daily_purchases, zero_visitor_hours
FROM v_store_day
WHERE has_all_12_hours = 1;

-- 2C. How many days are usable per store and year (the "n" to state in Question 2).
CREATE OR REPLACE VIEW v_q2_usable_day_counts AS
SELECT store_id, data_year,
       COUNT(*)                               AS days_in_data,
       SUM(has_all_12_hours)                  AS usable_days,
       SUM(CASE WHEN has_all_12_hours = 1 AND zero_visitor_hours > 0 THEN 1 ELSE 0 END)
                                              AS usable_days_with_zero_visitor_hour
FROM v_store_day
GROUP BY store_id, data_year;

-- 2D. Additive building blocks per store + year, plus a GROUP row per year.
--     GROUP values are built from the SUMS of the underlying hours
--     (not an average of store percentages).
--     expected_store_hours = days in the year x 12 opening hours (x stores for GROUP).
CREATE OR REPLACE VIEW v_year_components AS
SELECT
    StoreID                                                              AS store_id,
    data_year,
    SUM(net_sales_cad)                                                   AS net_sales_cad,
    SUM(purchases)                                                       AS purchases_all_hours,
    SUM(return_transactions)                                             AS return_transactions,
    COUNT(DISTINCT CASE WHEN purchases > 0 OR return_transactions > 0
                        THEN obs_date END)                               AS days_with_transactions,
    SUM(visitor_count)                                                   AS known_visitors,
    COUNT(visitor_count)                                                 AS observed_store_hours,
    DATEDIFF(MAKEDATE(data_year + 1, 1), MAKEDATE(data_year, 1)) * 12    AS expected_store_hours,
    SUM(CASE WHEN is_matched = 1 THEN purchases ELSE 0 END)              AS matched_purchases,
    SUM(CASE WHEN is_matched = 1 THEN visitor_count END)                 AS matched_visitors
FROM fact_store_hour
GROUP BY StoreID, data_year
UNION ALL
SELECT
    'GROUP'                                                              AS store_id,
    data_year,
    SUM(net_sales_cad),
    SUM(purchases),
    SUM(return_transactions),
    COUNT(DISTINCT CASE WHEN purchases > 0 OR return_transactions > 0
                        THEN obs_date END),
    SUM(visitor_count),
    COUNT(visitor_count),
    DATEDIFF(MAKEDATE(data_year + 1, 1), MAKEDATE(data_year, 1)) * 12
        * (SELECT COUNT(*) FROM clean_stores),
    SUM(CASE WHEN is_matched = 1 THEN purchases ELSE 0 END),
    SUM(CASE WHEN is_matched = 1 THEN visitor_count END)
FROM fact_store_hour
GROUP BY data_year;

-- 2E. Question 1 metrics per store + year (and GROUP).
--     NULLIF makes a zero denominator return NULL ("unavailable"),
--     never 0 or infinity.
--     mean_daily_net_sales_cad for GROUP = group net sales per trading day
--     (all stores together), not per store-day.
CREATE OR REPLACE VIEW v_year_summary AS
SELECT
    store_id,
    data_year,
    ROUND(net_sales_cad, 2)                                              AS net_sales_cad,
    days_with_transactions,
    ROUND(net_sales_cad / NULLIF(days_with_transactions, 0), 2)          AS mean_daily_net_sales_cad,
    purchases_all_hours,
    return_transactions,
    known_visitors                                                       AS observed_footfall,
    observed_store_hours,
    expected_store_hours,
    ROUND(100 * observed_store_hours / NULLIF(expected_store_hours, 0), 2) AS footfall_coverage_pct,
    CASE WHEN observed_store_hours = expected_store_hours
         THEN 'Complete' ELSE 'Incomplete - observed visitors only' END  AS footfall_label,
    ROUND(known_visitors / NULLIF(observed_store_hours, 0), 4)           AS visitors_per_observed_store_hour,
    matched_purchases,
    matched_visitors,
    ROUND(100 * matched_purchases / NULLIF(matched_visitors, 0), 4)      AS conversion_pct
FROM v_year_components;

-- 2F. Question 1: 2024 vs 2025 side by side, with changes.
--     Sales / footfall / daily metrics: 100 x (2025 / 2024 - 1).
--     Conversion: difference in PERCENTAGE POINTS (2025 minus 2024).
CREATE OR REPLACE VIEW v_year_change AS
SELECT
    x.*,
    ROUND(100 * (x.net_sales_2025 / NULLIF(x.net_sales_2024, 0) - 1), 2)
        AS net_sales_change_pct,
    ROUND(100 * (x.mean_daily_net_sales_2025 / NULLIF(x.mean_daily_net_sales_2024, 0) - 1), 2)
        AS mean_daily_net_sales_change_pct,
    ROUND(100 * (x.observed_footfall_2025 / NULLIF(x.observed_footfall_2024, 0) - 1), 2)
        AS observed_footfall_change_pct,
    ROUND(100 * (x.visitors_per_store_hour_2025 / NULLIF(x.visitors_per_store_hour_2024, 0) - 1), 2)
        AS visitors_per_store_hour_change_pct,
    ROUND(x.conversion_2025_pct - x.conversion_2024_pct, 4)
        AS conversion_change_pp
FROM (
    SELECT
        store_id,
        MAX(CASE WHEN data_year = 2024 THEN net_sales_cad END)                  AS net_sales_2024,
        MAX(CASE WHEN data_year = 2025 THEN net_sales_cad END)                  AS net_sales_2025,
        MAX(CASE WHEN data_year = 2024 THEN mean_daily_net_sales_cad END)       AS mean_daily_net_sales_2024,
        MAX(CASE WHEN data_year = 2025 THEN mean_daily_net_sales_cad END)       AS mean_daily_net_sales_2025,
        MAX(CASE WHEN data_year = 2024 THEN observed_footfall END)              AS observed_footfall_2024,
        MAX(CASE WHEN data_year = 2025 THEN observed_footfall END)              AS observed_footfall_2025,
        MAX(CASE WHEN data_year = 2024 THEN footfall_coverage_pct END)          AS footfall_coverage_2024_pct,
        MAX(CASE WHEN data_year = 2025 THEN footfall_coverage_pct END)          AS footfall_coverage_2025_pct,
        MAX(CASE WHEN data_year = 2024 THEN visitors_per_observed_store_hour END) AS visitors_per_store_hour_2024,
        MAX(CASE WHEN data_year = 2025 THEN visitors_per_observed_store_hour END) AS visitors_per_store_hour_2025,
        MAX(CASE WHEN data_year = 2024 THEN matched_purchases END)              AS matched_purchases_2024,
        MAX(CASE WHEN data_year = 2025 THEN matched_purchases END)              AS matched_purchases_2025,
        MAX(CASE WHEN data_year = 2024 THEN matched_visitors END)               AS matched_visitors_2024,
        MAX(CASE WHEN data_year = 2025 THEN matched_visitors END)               AS matched_visitors_2025,
        MAX(CASE WHEN data_year = 2024 THEN conversion_pct END)                 AS conversion_2024_pct,
        MAX(CASE WHEN data_year = 2025 THEN conversion_pct END)                 AS conversion_2025_pct
    FROM v_year_summary
    GROUP BY store_id
) AS x;

-- 2G. Monthly trend per store + GROUP (dashboard line chart).
CREATE OR REPLACE VIEW v_monthly_sales AS
SELECT
    StoreID                       AS store_id,
    data_year,
    month_label,
    ROUND(SUM(net_sales_cad), 2)  AS net_sales_cad,
    SUM(purchases)                AS purchases,
    SUM(visitor_count)            AS observed_footfall,
    COUNT(visitor_count)          AS observed_store_hours
FROM fact_store_hour
GROUP BY StoreID, data_year, month_label
UNION ALL
SELECT
    'GROUP',
    data_year,
    month_label,
    ROUND(SUM(net_sales_cad), 2),
    SUM(purchases),
    SUM(visitor_count),
    COUNT(visitor_count)
FROM fact_store_hour
GROUP BY data_year, month_label;


-- 3. Control totals: every metric layer must tie back to the clean tables
-- issue_count = rounded-up absolute difference; it must be 0.
-- A difference in 3a would mean transactions without a valid date.

-- 3A. Net sales: clean_lines vs fact table (by year).
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '04_metrics_views', 'fact_store_hour', CAST(c.data_year AS CHAR),
       'Net sales CAD control total: clean_lines vs fact_store_hour (difference)',
       CEIL(ABS(c.net - IFNULL(f.net, 0))), c.n,
       CONCAT('clean_lines=', ROUND(c.net, 2), ' fact_store_hour=', ROUND(IFNULL(f.net, 0), 2))
FROM (SELECT l.source_year AS data_year, COUNT(*) AS n, SUM(l.line_net_sales_cad) AS net
      FROM clean_lines l
      GROUP BY l.source_year) c
LEFT JOIN (SELECT data_year, SUM(net_sales_cad) AS net
           FROM fact_store_hour
           GROUP BY data_year) f
       ON f.data_year = c.data_year;

-- 3B. Purchases: Sale transactions in clean_transactions vs fact table.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '04_metrics_views', 'fact_store_hour', CAST(c.data_year AS CHAR),
       'Purchases control total: Sale transactions vs fact_store_hour (difference)',
       ABS(c.n - IFNULL(f.n, 0)), c.n,
       CONCAT('Sale transactions=', c.n, ' fact_store_hour=', IFNULL(f.n, 0))
FROM (SELECT YEAR(txn_date) AS data_year, COUNT(*) AS n
      FROM clean_transactions
      WHERE TransactionType = 'Sale' AND has_valid_datetime = 1
      GROUP BY YEAR(txn_date)) c
LEFT JOIN (SELECT data_year, SUM(purchases) AS n
           FROM fact_store_hour
           GROUP BY data_year) f
       ON f.data_year = c.data_year;

-- 3C. Visitors: clean_footfall vs fact table.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '04_metrics_views', 'fact_store_hour', CAST(c.data_year AS CHAR),
       'Known visitors control total: clean_footfall vs fact_store_hour (difference)',
       ABS(c.n - IFNULL(f.n, 0)), c.rows_n,
       CONCAT('clean_footfall=', c.n, ' fact_store_hour=', IFNULL(f.n, 0))
FROM (SELECT YEAR(obs_date) AS data_year, COUNT(*) AS rows_n, SUM(visitor_count) AS n
      FROM clean_footfall
      GROUP BY YEAR(obs_date)) c
LEFT JOIN (SELECT data_year, SUM(visitor_count) AS n
           FROM fact_store_hour
           GROUP BY data_year) f
       ON f.data_year = c.data_year;

-- 3D. Grid size: fact rows vs footfall rows (difference = store-hours that
--     have sales but no footfall row; they stay in net sales but are unmatched).
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '04_metrics_views', 'fact_store_hour', CAST(c.data_year AS CHAR),
       'Store-hours in fact table that are not in clean_footfall (sales-only hours)',
       IFNULL(f.n, 0) - c.n, c.n,
       CONCAT('clean_footfall rows=', c.n, ' fact rows=', IFNULL(f.n, 0))
FROM (SELECT YEAR(obs_date) AS data_year, COUNT(*) AS n
      FROM clean_footfall
      GROUP BY YEAR(obs_date)) c
LEFT JOIN (SELECT data_year, COUNT(*) AS n
           FROM fact_store_hour
           GROUP BY data_year) f
       ON f.data_year = c.data_year;

-- 3E. GROUP row must equal the sum of the store rows (net sales, matched counts).
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '04_metrics_views', 'v_year_components', CAST(g.data_year AS CHAR),
       'GROUP row vs sum of store rows (net sales, matched purchases, matched visitors)',
       CEIL(ABS(g.net_sales_cad - s.net_sales_cad))
         + ABS(g.matched_purchases - s.matched_purchases)
         + ABS(g.matched_visitors - s.matched_visitors),
       1,
       CONCAT('GROUP net=', ROUND(g.net_sales_cad, 2), ' stores net=', ROUND(s.net_sales_cad, 2),
              ' | GROUP matched purchases=', g.matched_purchases, ' stores=', s.matched_purchases,
              ' | GROUP matched visitors=', g.matched_visitors, ' stores=', s.matched_visitors)
FROM (SELECT data_year, net_sales_cad, matched_purchases, matched_visitors
      FROM v_year_components WHERE store_id = 'GROUP') g
JOIN (SELECT data_year,
             SUM(net_sales_cad)      AS net_sales_cad,
             SUM(matched_purchases)  AS matched_purchases,
             SUM(matched_visitors)   AS matched_visitors
      FROM v_year_components
      WHERE store_id <> 'GROUP'
      GROUP BY data_year) s
  ON s.data_year = g.data_year;


-- 4. Record the decisions for this script's checks
-- =====================================================================
UPDATE data_quality_log
SET decision = 'Control total difference found - review before using the dashboard'
WHERE script_name = '04_metrics_views';

UPDATE data_quality_log
SET decision = 'No issue found - control total matches'
WHERE script_name = '04_metrics_views'
  AND issue_count = 0;

-- STEP 5. Look at the results (check only, no interpretation here)
-- 5A. This script's control totals (all issue_count should be 0).
SELECT log_id, table_name, source_year, check_name, issue_count, total_rows, notes
FROM data_quality_log
WHERE script_name = '04_metrics_views'
ORDER BY log_id;

-- 5B. Question 1 metrics, one row per store + year, GROUP last.
SELECT * FROM v_year_summary
ORDER BY (store_id = 'GROUP'), store_id, data_year;

-- 5C. Question 1 changes 2024 -> 2025, GROUP last.
SELECT * FROM v_year_change
ORDER BY (store_id = 'GROUP'), store_id;

-- 5D. Question 2: usable days per store and year.
SELECT * FROM v_q2_usable_day_counts ORDER BY store_id, data_year;

-- 5E. A few rows of the Question 2 observation table.
SELECT * FROM v_q2_days ORDER BY store_id, obs_date LIMIT 10;

-- 5F. Monthly trend: row count check (3 stores + GROUP) x 24 months = 96 rows.
SELECT COUNT(*) AS monthly_rows FROM v_monthly_sales;

-- 6. Export result tables for the team 
-- 6A. year_summary.csv 
SELECT * FROM v_year_summary
ORDER BY (store_id = 'GROUP'), store_id, data_year;

-- 6B. year_change.csv  (4 rows = 3 stores + GROUP)
SELECT * FROM v_year_change
ORDER BY (store_id = 'GROUP'), store_id;

-- 6C. monthly_sales.csv  (96 rows)
SELECT * FROM v_monthly_sales
ORDER BY (store_id = 'GROUP'), store_id, month_label;

-- 6D. store_day.csv  (2,193 rows = 3 x (366 + 365); the Question 2 observations)
SELECT * FROM v_store_day
ORDER BY store_id, obs_date;

-- 6E. q2_usable_day_counts.csv  (6 rows)
SELECT * FROM v_q2_usable_day_counts
ORDER BY store_id, data_year;

-- 6F. store_year_coverage.csv  (6 rows)
SELECT * FROM v_store_year_coverage
ORDER BY StoreID, data_year;

-- 6G. fact_store_hour.csv  (26,316 rows)
SELECT StoreID, obs_date, hour_of_day, data_year, month_label,
       visitor_count, net_sales_cad, purchases, return_transactions, is_matched
FROM fact_store_hour
ORDER BY StoreID, obs_date, hour_of_day;

-- 6H. clean_stores.csv  (3 rows)
SELECT * FROM clean_stores ORDER BY StoreID;

-- 6I. Data_Quality_Log.csv  (export last)
SELECT log_id, logged_at, script_name, table_name, source_year, check_name,
       issue_count, total_rows, pct_affected, decision, notes
FROM data_quality_log
ORDER BY log_id;