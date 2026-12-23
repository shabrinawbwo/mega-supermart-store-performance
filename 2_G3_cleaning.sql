
USE t3_mega_supermart;
SET SQL_SAFE_UPDATES = 0;

-- Make sure the log columns are wide enough for long decision/note texts
ALTER TABLE data_quality_log
    MODIFY decision VARCHAR(500) DEFAULT 'Pending - decide in 02_cleaning.sql',
    MODIFY notes    VARCHAR(500);
    
-- Re-running this file? Remove only this script's old log rows.
DELETE FROM data_quality_log WHERE script_name = '02_cleaning';

-- 1. clean_stores
-- Small table: trim text, convert numbers. StoreID is the key.
DROP TABLE IF EXISTS clean_stores;

CREATE TABLE clean_stores (
    StoreID        VARCHAR(20)  NOT NULL,
    StoreName      VARCHAR(100),
    City           VARCHAR(100),
    Province       VARCHAR(100),
    BusinessUnit   VARCHAR(100),
    Division       VARCHAR(100),
    FloorAreaSqFt  DECIMAL(12,2),
    OpeningHour    TINYINT UNSIGNED,
    ClosingHour    TINYINT UNSIGNED,
    PRIMARY KEY (StoreID)
);

INSERT INTO clean_stores
    (StoreID, StoreName, City, Province, BusinessUnit, Division,
     FloorAreaSqFt, OpeningHour, ClosingHour)
SELECT
    TRIM(StoreID),
    TRIM(StoreName),
    TRIM(City),
    TRIM(Province),
    TRIM(BusinessUnit),
    TRIM(Division),
    CAST(NULLIF(TRIM(FloorAreaSqFt), '') AS DECIMAL(12,2)),
    CAST(NULLIF(TRIM(OpeningHour), '')   AS UNSIGNED),
    CAST(NULLIF(TRIM(ClosingHour), '')   AS UNSIGNED)
FROM raw_stores
WHERE StoreID IS NOT NULL AND TRIM(StoreID) <> '';


-- 2. clean_transactions  (2024 + 2025 appended)
-- - TransactionID is the PRIMARY KEY: if an ID were duplicated across
DROP TABLE IF EXISTS clean_transactions;

CREATE TABLE clean_transactions (
    TransactionID          VARCHAR(50)  NOT NULL,
    StoreID                VARCHAR(20)  NOT NULL,
    txn_datetime           DATETIME     NULL,
    TransactionType        VARCHAR(10)  NOT NULL,
    OriginalTransactionID  VARCHAR(50)  NULL,
    source_year            SMALLINT     NOT NULL,
    source_file            VARCHAR(60)  NOT NULL,
    txn_date               DATE              GENERATED ALWAYS AS (DATE(txn_datetime))  STORED,
    txn_hour               TINYINT UNSIGNED  GENERATED ALWAYS AS (HOUR(txn_datetime))  STORED,
    has_valid_datetime     TINYINT(1)        GENERATED ALWAYS AS (txn_datetime IS NOT NULL) STORED,
    PRIMARY KEY (TransactionID)
);

INSERT INTO clean_transactions
    (TransactionID, StoreID, txn_datetime, TransactionType,
     OriginalTransactionID, source_year, source_file)
SELECT
    TRIM(TransactionID),
    TRIM(StoreID),
    txn_dt,
    TRIM(TransactionType),
    NULLIF(TRIM(OriginalTransactionID), ''),
    CAST(source_year AS UNSIGNED),
    source_file
FROM prof_transactions
WHERE TransactionID IS NOT NULL AND TRIM(TransactionID) <> ''
  AND StoreID       IS NOT NULL AND TRIM(StoreID)       <> ''
  AND TransactionType IS NOT NULL
  AND CAST(TRIM(TransactionType) AS BINARY) IN ('Sale', 'Return');


-- 3. clean_lines  (2024 + 2025 appended)
DROP TABLE IF EXISTS clean_lines;

CREATE TABLE clean_lines (
    SalesLineID          VARCHAR(50)    NOT NULL,
    TransactionID        VARCHAR(50)    NOT NULL,
    ProductID            VARCHAR(50)    NULL,
    Quantity             INT            NULL,
    UnitPriceCAD         DECIMAL(14,4)  NULL,
    DiscountAmountCAD    DECIMAL(14,4)  NULL,
    UnitCostAtSaleCAD    DECIMAL(14,4)  NULL,
    OriginalSalesLineID  VARCHAR(50)    NULL,
    source_year          SMALLINT       NOT NULL,
    source_file          VARCHAR(60)    NOT NULL,
    line_net_sales_cad   DECIMAL(18,4)
        GENERATED ALWAYS AS (Quantity * UnitPriceCAD - DiscountAmountCAD) STORED,
    PRIMARY KEY (SalesLineID)
);

INSERT INTO clean_lines
    (SalesLineID, TransactionID, ProductID, Quantity, UnitPriceCAD,
     DiscountAmountCAD, UnitCostAtSaleCAD, OriginalSalesLineID,
     source_year, source_file)
SELECT
    TRIM(SalesLineID),
    TRIM(TransactionID),
    NULLIF(TRIM(ProductID), ''),
    qty_num,
    price_num,
    disc_num,
    cost_num,
    NULLIF(TRIM(OriginalSalesLineID), ''),
    CAST(source_year AS UNSIGNED),
    source_file
FROM prof_lines
WHERE SalesLineID   IS NOT NULL AND TRIM(SalesLineID)   <> ''
  AND TransactionID IS NOT NULL AND TRIM(TransactionID) <> '';

-- 4. clean_footfall  (2024 + 2025 appended, one row per store-hour)
DROP TABLE IF EXISTS clean_footfall;

CREATE TABLE clean_footfall (
    StoreID        VARCHAR(20)       NOT NULL,
    obs_date       DATE              NOT NULL,
    hour_of_day    TINYINT UNSIGNED  NOT NULL,
    visitor_count  INT UNSIGNED      NULL,
    source_year    SMALLINT          NOT NULL,
    source_file    VARCHAR(60)       NOT NULL,
    PRIMARY KEY (StoreID, obs_date, hour_of_day)
);

INSERT INTO clean_footfall
    (StoreID, obs_date, hour_of_day, visitor_count, source_year, source_file)
SELECT
    TRIM(StoreID),
    obs_date,
    hour_num,
    CASE WHEN MIN(visitor_num) = MAX(visitor_num) THEN MIN(visitor_num) END,
    CAST(MIN(source_year) AS UNSIGNED),
    MIN(source_file)
FROM prof_footfall
WHERE StoreID IS NOT NULL AND TRIM(StoreID) <> ''
  AND obs_date IS NOT NULL
  AND hour_num BETWEEN 8 AND 19
GROUP BY TRIM(StoreID), obs_date, hour_num;

-- 5. Secondary indexes
ALTER TABLE clean_transactions
    ADD INDEX idx_txn_store_date (StoreID, txn_date),
    ADD INDEX idx_txn_original   (OriginalTransactionID);

ALTER TABLE clean_lines
    ADD INDEX idx_lines_txn      (TransactionID),
    ADD INDEX idx_lines_original (OriginalSalesLineID);

-- 6. Control totals: prove nothing disappeared silently

-- 6A. Rows before and after cleaning.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision, notes)
SELECT '02_cleaning', 'stores', 'n/a',
       'Rows removed or excluded during cleaning (raw minus clean)',
       (SELECT COUNT(*) FROM raw_stores) - (SELECT COUNT(*) FROM clean_stores),
       (SELECT COUNT(*) FROM raw_stores),
       'Control total: raw rows = clean rows + removed rows',
       CONCAT('raw=', (SELECT COUNT(*) FROM raw_stores),
              ' clean=', (SELECT COUNT(*) FROM clean_stores))
UNION ALL
SELECT '02_cleaning', 'transactions', r.source_year,
       'Rows removed or excluded during cleaning (raw minus clean)',
       r.n - IFNULL(c.n, 0), r.n,
       'Control total: raw rows = clean rows + removed rows',
       CONCAT('raw=', r.n, ' clean=', IFNULL(c.n, 0))
FROM (SELECT source_year, COUNT(*) AS n FROM prof_transactions GROUP BY source_year) r
LEFT JOIN (SELECT source_year, COUNT(*) AS n FROM clean_transactions GROUP BY source_year) c
       ON CAST(r.source_year AS UNSIGNED) = c.source_year
UNION ALL
SELECT '02_cleaning', 'lines', r.source_year,
       'Rows removed or excluded during cleaning (raw minus clean)',
       r.n - IFNULL(c.n, 0), r.n,
       'Control total: raw rows = clean rows + removed rows',
       CONCAT('raw=', r.n, ' clean=', IFNULL(c.n, 0))
FROM (SELECT source_year, COUNT(*) AS n FROM prof_lines GROUP BY source_year) r
LEFT JOIN (SELECT source_year, COUNT(*) AS n FROM clean_lines GROUP BY source_year) c
       ON CAST(r.source_year AS UNSIGNED) = c.source_year
UNION ALL
SELECT '02_cleaning', 'footfall', r.source_year,
       'Rows removed or excluded during cleaning (raw minus clean)',
       r.n - IFNULL(c.n, 0), r.n,
       'Control total: raw rows = clean rows + removed rows',
       CONCAT('raw=', r.n, ' clean=', IFNULL(c.n, 0))
FROM (SELECT source_year, COUNT(*) AS n FROM prof_footfall GROUP BY source_year) r
LEFT JOIN (SELECT source_year, COUNT(*) AS n FROM clean_footfall GROUP BY source_year) c
       ON CAST(r.source_year AS UNSIGNED) = c.source_year;

-- 6B. Footfall: why were rows removed?
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision, notes)
WITH raw_cnt AS (
    SELECT source_year,
           COUNT(*) AS raw_rows,
           COUNT(CASE WHEN StoreID IS NOT NULL AND TRIM(StoreID) <> ''
                       AND obs_date IS NOT NULL
                       AND hour_num BETWEEN 8 AND 19 THEN 1 END) AS usable_rows
    FROM prof_footfall
    GROUP BY source_year
),
clean_cnt AS (
    SELECT source_year, COUNT(*) AS clean_rows
    FROM clean_footfall
    GROUP BY source_year
)
SELECT '02_cleaning', 'footfall', r.source_year,
       'Rows excluded: unusable key (blank store, invalid date, hour outside 8-19)',
       r.raw_rows - r.usable_rows, r.raw_rows,
       'Excluded - a store-hour cannot be placed without a valid key',
       NULL
FROM raw_cnt r
UNION ALL
SELECT '02_cleaning', 'footfall', r.source_year,
       'Rows removed: duplicate store-hour (kept one row per store-hour)',
       r.usable_rows - IFNULL(c.clean_rows, 0), r.raw_rows,
       'Duplicates collapsed to one row; conflicting counts (if any) set to NULL',
       NULL
FROM raw_cnt r
LEFT JOIN clean_cnt c ON CAST(r.source_year AS UNSIGNED) = c.source_year;

-- 6C. Duplicate store-hours whose VisitorCount values CONFLICT
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision)
SELECT '02_cleaning', 'footfall', 'all',
       'Duplicate store-hours with conflicting VisitorCount (set to NULL)',
       (SELECT COUNT(*) FROM (
            SELECT 1
            FROM prof_footfall
            WHERE StoreID IS NOT NULL AND TRIM(StoreID) <> ''
              AND obs_date IS NOT NULL AND hour_num BETWEEN 8 AND 19
            GROUP BY TRIM(StoreID), obs_date, hour_num
            HAVING COUNT(*) > 1 AND MIN(visitor_num) <> MAX(visitor_num)
        ) AS x),
       (SELECT COUNT(*) FROM clean_footfall),
       'Never guess: conflicting counts become unknown (NULL)';

-- 6D. Net sales CAD: raw (computed from prof_lines) vs clean table.
--     The two totals must be identical. issue_count = rounded-up absolute difference.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision, notes)
SELECT '02_cleaning', 'lines', r.source_year,
       'Net sales CAD control total: raw vs clean (difference)',
       CEIL(ABS(r.net - IFNULL(c.net, 0))), r.n,
       'Control total: must be 0',
       CONCAT('raw_net_sales=', ROUND(r.net, 2), ' clean_net_sales=', ROUND(IFNULL(c.net, 0), 2))
FROM (SELECT source_year, COUNT(*) AS n, SUM(qty_num * price_num - disc_num) AS net
      FROM prof_lines GROUP BY source_year) r
LEFT JOIN (SELECT source_year, SUM(line_net_sales_cad) AS net
           FROM clean_lines GROUP BY source_year) c
       ON CAST(r.source_year AS UNSIGNED) = c.source_year;

-- 6E. Footfall visitors: raw total vs clean total.
--     The difference should equal the visitors in the removed duplicate rows.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision, notes)
SELECT '02_cleaning', 'footfall', r.source_year,
       'Known visitors control total: raw minus clean (visitors in removed duplicates)',
       r.visitors - IFNULL(c.visitors, 0), r.n,
       'Control total: difference must be fully explained by removed duplicate rows',
       CONCAT('raw_visitors=', r.visitors, ' clean_visitors=', IFNULL(c.visitors, 0))
FROM (SELECT source_year, COUNT(*) AS n, SUM(visitor_num) AS visitors
      FROM prof_footfall GROUP BY source_year) r
LEFT JOIN (SELECT source_year, SUM(visitor_count) AS visitors
           FROM clean_footfall GROUP BY source_year) c
       ON CAST(r.source_year AS UNSIGNED) = c.source_year;

-- 6F. IDs are still unique after appending 2024 + 2025
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision)
SELECT '02_cleaning', 'transactions', '2024+2025',
       'TransactionID not unique after append (rows beyond first)',
       COUNT(*) - COUNT(DISTINCT TransactionID), COUNT(*),
       'Must be 0 (also enforced by PRIMARY KEY)'
FROM clean_transactions
UNION ALL
SELECT '02_cleaning', 'lines', '2024+2025',
       'SalesLineID not unique after append (rows beyond first)',
       COUNT(*) - COUNT(DISTINCT SalesLineID), COUNT(*),
       'Must be 0 (also enforced by PRIMARY KEY)'
FROM clean_lines;

-- 6G. Rows that stay in the clean tables but cannot be used for some metrics.
--     (They are kept, flagged and counted - never silently dropped.)
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, decision)
SELECT '02_cleaning', 'transactions', CAST(source_year AS CHAR),
       'Transactions kept but without a valid datetime (excluded from date-based metrics)',
       COUNT(CASE WHEN has_valid_datetime = 0 THEN 1 END), COUNT(*),
       'Kept with NULL date - an invalid date is never invented'
FROM clean_transactions
GROUP BY source_year
UNION ALL
SELECT '02_cleaning', 'lines', CAST(source_year AS CHAR),
       'Line items kept but net sales cannot be computed (missing/invalid number)',
       COUNT(CASE WHEN line_net_sales_cad IS NULL THEN 1 END), COUNT(*),
       'Kept with NULL net sales - values are never invented'
FROM clean_lines
GROUP BY source_year
UNION ALL
SELECT '02_cleaning', 'footfall', CAST(source_year AS CHAR),
       'Store-hours kept with unknown VisitorCount (NULL, not zero)',
       COUNT(CASE WHEN visitor_count IS NULL THEN 1 END), COUNT(*),
       'Kept as NULL - missing visitors must not become zero'
FROM clean_footfall
GROUP BY source_year;


-- 7. Record the decisions for the issues found in 01
-- Fills the "decision" column of the 01 log rows, so the exported
-- Data_Quality_Log.csv shows issue + decision together.

-- 7A. Checks with no issue.
UPDATE data_quality_log
SET decision = 'No issue found - no action needed'
WHERE script_name = '01_setup_profiling'
  AND issue_count = 0
  AND check_name NOT LIKE 'Raw row count%'
  AND decision LIKE 'Pending%';

-- 7B. Raw row counts are only the "before" control totals.
UPDATE data_quality_log
SET decision = 'Informational - used as the before-cleaning control total'
WHERE script_name = '01_setup_profiling'
  AND check_name LIKE 'Raw row count%';

-- 7C. Duplicate footfall store-hours.
UPDATE data_quality_log
SET decision = 'Exact duplicate rows: one row kept per store-hour in clean_footfall (see 02 control totals)'
WHERE script_name = '01_setup_profiling'
  AND check_name LIKE 'Duplicate StoreID + date + hour key%'
  AND issue_count > 0;

-- 7D. Zero visitors.
UPDATE data_quality_log
SET decision = 'Kept as a known value (a zero is not a missing value); reviewed in Step 8 of 02_cleaning.sql'
WHERE script_name = '01_setup_profiling'
  AND check_name LIKE 'VisitorCount equals 0%'
  AND issue_count > 0;

-- 7E. Negative "missing" count caused by the duplicates.
UPDATE data_quality_log
SET decision = 'Explained by duplicate rows (negative = more rows than expected); coverage is recalculated from unique store-hours in 04'
WHERE script_name = '01_setup_profiling'
  AND check_name LIKE 'Store-hours without a known VisitorCount%'
  AND issue_count <> 0;

-- 8. Review: store-hours with VisitorCount = 0
-- A zero is a KNOWN value, so it stays. But we check whether purchases
-- were recorded in a zero-visitor hour (that would be odd for conversion).

-- 8A. Zero-visitor store-hours and the number of Sale transactions in
--     that same store-hour.
SELECT f.StoreID, f.obs_date, f.hour_of_day, f.visitor_count,
       COUNT(DISTINCT t.TransactionID) AS sale_transactions_same_hour
FROM clean_footfall f
LEFT JOIN clean_transactions t
       ON  t.StoreID         = f.StoreID
       AND t.txn_date        = f.obs_date
       AND t.txn_hour        = f.hour_of_day
       AND t.TransactionType = 'Sale'
WHERE f.visitor_count = 0
GROUP BY f.StoreID, f.obs_date, f.hour_of_day, f.visitor_count
ORDER BY f.StoreID, f.obs_date, f.hour_of_day;

-- 8B. The full opening day around each zero-visitor hour, to judge if
--     the zero looks genuine (e.g. a closure) or like a placeholder.
SELECT f.StoreID, f.obs_date, f.hour_of_day, f.visitor_count
FROM clean_footfall f
JOIN (SELECT DISTINCT StoreID, obs_date
      FROM clean_footfall
      WHERE visitor_count = 0) z
  ON z.StoreID = f.StoreID AND z.obs_date = f.obs_date
ORDER BY f.StoreID, f.obs_date, f.hour_of_day;

-- 8C. Record the result of this review in the log (replaces the
--     provisional decision written in Step 7d).
UPDATE data_quality_log
SET decision = 'Kept as a known zero. Reviewed: 3 isolated hours at ST10 in 2025 (6 Jan h19, 23 Jan h18, 18 Feb h8); neighbouring hours are normal; no Sale transactions in those hours, so conversion is unaffected. Check these days in the Q2 sensitivity test.'
WHERE script_name = '01_setup_profiling'
  AND check_name LIKE 'VisitorCount equals 0%'
  AND issue_count > 0;

-- 9. Final review

-- 9A. Row counts of the clean tables by source year.
SELECT 'clean_stores' AS table_name, 'n/a' AS source_year, COUNT(*) AS row_count FROM clean_stores
UNION ALL SELECT 'clean_transactions', CAST(source_year AS CHAR), COUNT(*) FROM clean_transactions GROUP BY source_year
UNION ALL SELECT 'clean_lines',        CAST(source_year AS CHAR), COUNT(*) FROM clean_lines        GROUP BY source_year
UNION ALL SELECT 'clean_footfall',     CAST(source_year AS CHAR), COUNT(*) FROM clean_footfall     GROUP BY source_year;

-- 9B. Column types of the clean tables (must be numbers/dates, not text).
SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME IN ('clean_stores', 'clean_transactions', 'clean_lines', 'clean_footfall')
ORDER BY TABLE_NAME, ORDINAL_POSITION;

-- 9C. This script's log rows.
SELECT table_name, source_year, check_name, issue_count, total_rows, notes
FROM data_quality_log
WHERE script_name = '02_cleaning'
ORDER BY log_id;

-- 9D. Full log (export as Data_Quality_Log.csv at the very end).
SELECT * FROM data_quality_log ORDER BY log_id;


