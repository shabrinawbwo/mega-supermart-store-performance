-- 1. Create and select the database
CREATE DATABASE IF NOT EXISTS t3_mega_supermart
    DEFAULT CHARACTER SET utf8mb4;

USE t3_mega_supermart;

-- 2. Raw tables 
-- 2A. Create table
CREATE TABLE IF NOT EXISTS raw_stores (
    StoreID        VARCHAR(100),
    StoreName      VARCHAR(100),
    City           VARCHAR(100),
    Province       VARCHAR(100),
    BusinessUnit   VARCHAR(100),
    Division       VARCHAR(100),
    FloorAreaSqFt  VARCHAR(100),
    OpeningHour    VARCHAR(100),
    ClosingHour    VARCHAR(100)
);

CREATE TABLE IF NOT EXISTS raw_transactions_2024 (
    TransactionID          VARCHAR(100),
    StoreID                VARCHAR(100),
    TransactionDateTime    VARCHAR(100),
    TransactionType        VARCHAR(100),
    OriginalTransactionID  VARCHAR(100)
);
CREATE TABLE IF NOT EXISTS raw_transactions_2025 LIKE raw_transactions_2024;

CREATE TABLE IF NOT EXISTS raw_lines_2024 (
    SalesLineID          VARCHAR(100),
    TransactionID        VARCHAR(100),
    ProductID            VARCHAR(100),
    Quantity             VARCHAR(100),
    UnitPriceCAD         VARCHAR(100),
    DiscountAmountCAD    VARCHAR(100),
    UnitCostAtSaleCAD    VARCHAR(100),
    OriginalSalesLineID  VARCHAR(100)
);
CREATE TABLE IF NOT EXISTS raw_lines_2025 LIKE raw_lines_2024;

CREATE TABLE IF NOT EXISTS raw_footfall_2024 (
    StoreID          VARCHAR(100),
    ObservationDate  VARCHAR(100),
    HourOfDay        VARCHAR(100),
    VisitorCount     VARCHAR(100)
);
CREATE TABLE IF NOT EXISTS raw_footfall_2025 LIKE raw_footfall_2024;

SHOW VARIABLES LIKE 'local_infile';
SET GLOBAL local_infile = 1;

-- 2B. Import table
LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/Stores.csv'
INTO TABLE raw_stores
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/SalesTransactions2024.csv'
INTO TABLE raw_transactions_2024
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/SalesTransactions2025.csv'
INTO TABLE raw_transactions_2025
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/SalesLineItems2024.csv'
INTO TABLE raw_lines_2024
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/SalesLineItems2025.csv'
INTO TABLE raw_lines_2025
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/StoreFootfall2024.csv'
INTO TABLE raw_footfall_2024
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Users/shabrina wibowo/Downloads/TASK 3_RDAMP/Group_3/StoreFootfall2025.csv'
INTO TABLE raw_footfall_2025
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

-- Check the line ending and the first column right after loading:
SELECT ClosingHour, HEX(ClosingHour) AS closing_hex FROM raw_stores LIMIT 1;
--   If the CSV was saved with a BOM, the very first StoreID may start
SELECT StoreID, HEX(StoreID) AS store_hex FROM raw_stores LIMIT 1;

-- 3. Verify Imported Data
-- 3A. Row count of every raw table
SELECT 'raw_stores'            AS table_name, COUNT(*) AS row_count FROM raw_stores
UNION ALL SELECT 'raw_transactions_2024', COUNT(*) FROM raw_transactions_2024
UNION ALL SELECT 'raw_transactions_2025', COUNT(*) FROM raw_transactions_2025
UNION ALL SELECT 'raw_lines_2024',        COUNT(*) FROM raw_lines_2024
UNION ALL SELECT 'raw_lines_2025',        COUNT(*) FROM raw_lines_2025
UNION ALL SELECT 'raw_footfall_2024',     COUNT(*) FROM raw_footfall_2024
UNION ALL SELECT 'raw_footfall_2025',     COUNT(*) FROM raw_footfall_2025;

-- 3b. Do the 2024 and 2025 tables have the same columns?
SELECT REGEXP_REPLACE(TABLE_NAME, '_[0-9]{4}$', '') AS table_family,
       COLUMN_NAME
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME REGEXP '^raw_(transactions|lines|footfall)_20(24|25)$'
GROUP BY REGEXP_REPLACE(TABLE_NAME, '_[0-9]{4}$', ''), COLUMN_NAME
HAVING MAX(RIGHT(TABLE_NAME, 4) = '2024') + MAX(RIGHT(TABLE_NAME, 4) = '2025') < 2;

-- 4. Data Quality Log
CREATE TABLE IF NOT EXISTS data_quality_log (
    log_id        INT AUTO_INCREMENT PRIMARY KEY,
    logged_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    script_name   VARCHAR(50),
    table_name    VARCHAR(50),
    source_year   VARCHAR(10),
    check_name    VARCHAR(200),
    issue_count   BIGINT,
    total_rows    BIGINT,
    pct_affected  DECIMAL(9,4)
        GENERATED ALWAYS AS (ROUND(100 * issue_count / NULLIF(total_rows, 0), 4)) STORED,
    decision      VARCHAR(255) DEFAULT 'Pending - decide in 02_cleaning.sql',
    notes         VARCHAR(255)
);

-- 5. Profiling Views
-- 5A. Transaction
CREATE OR REPLACE VIEW prof_transactions AS
SELECT
    u.source_year,
    u.source_file,
    u.TransactionID,
    u.StoreID,
    u.TransactionDateTime,
    u.TransactionType,
    u.OriginalTransactionID,
    CASE
        WHEN TRIM(u.TransactionDateTime)
             REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$'
        THEN STR_TO_DATE(TRIM(u.TransactionDateTime), '%Y-%m-%d %H:%i:%s')
    END AS txn_dt
FROM (
    SELECT '2024' AS source_year, 'SalesTransactions2024.csv' AS source_file,
           TransactionID, StoreID, TransactionDateTime, TransactionType, OriginalTransactionID
    FROM raw_transactions_2024
    UNION ALL
    SELECT '2025', 'SalesTransactions2025.csv',
           TransactionID, StoreID, TransactionDateTime, TransactionType, OriginalTransactionID
    FROM raw_transactions_2025
) AS u;

-- 5B. Line Items
CREATE OR REPLACE VIEW prof_lines AS
SELECT
    u.source_year,
    u.source_file,
    u.SalesLineID,
    u.TransactionID,
    u.ProductID,
    u.Quantity,
    u.UnitPriceCAD,
    u.DiscountAmountCAD,
    u.UnitCostAtSaleCAD,
    u.OriginalSalesLineID,
    CASE WHEN TRIM(u.Quantity) REGEXP '^-?[0-9]+$'
         THEN CAST(TRIM(u.Quantity) AS SIGNED) END                    AS qty_num,
    CASE WHEN TRIM(u.UnitPriceCAD) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(TRIM(u.UnitPriceCAD) AS DECIMAL(18,4)) END         AS price_num,
    CASE WHEN TRIM(u.DiscountAmountCAD) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(TRIM(u.DiscountAmountCAD) AS DECIMAL(18,4)) END    AS disc_num,
    CASE WHEN TRIM(u.UnitCostAtSaleCAD) REGEXP '^-?[0-9]+([.][0-9]+)?$'
         THEN CAST(TRIM(u.UnitCostAtSaleCAD) AS DECIMAL(18,4)) END    AS cost_num
FROM (
    SELECT '2024' AS source_year, 'SalesLineItems2024.csv' AS source_file,
           SalesLineID, TransactionID, ProductID, Quantity, UnitPriceCAD,
           DiscountAmountCAD, UnitCostAtSaleCAD, OriginalSalesLineID
    FROM raw_lines_2024
    UNION ALL
    SELECT '2025', 'SalesLineItems2025.csv',
           SalesLineID, TransactionID, ProductID, Quantity, UnitPriceCAD,
           DiscountAmountCAD, UnitCostAtSaleCAD, OriginalSalesLineID
    FROM raw_lines_2025
) AS u;

-- 5C. Footfall
CREATE OR REPLACE VIEW prof_footfall AS
SELECT
    u.source_year,
    u.source_file,
    u.StoreID,
    u.ObservationDate,
    u.HourOfDay,
    u.VisitorCount,
    CASE WHEN TRIM(u.ObservationDate) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
         THEN STR_TO_DATE(TRIM(u.ObservationDate), '%Y-%m-%d') END    AS obs_date,
    CASE WHEN TRIM(u.HourOfDay) REGEXP '^[0-9]{1,2}$'
         THEN CAST(TRIM(u.HourOfDay) AS UNSIGNED) END                 AS hour_num,
    CASE WHEN TRIM(u.VisitorCount) REGEXP '^[0-9]+$'
         THEN CAST(TRIM(u.VisitorCount) AS UNSIGNED) END              AS visitor_num
FROM (
    SELECT '2024' AS source_year, 'StoreFootfall2024.csv' AS source_file,
           StoreID, ObservationDate, HourOfDay, VisitorCount
    FROM raw_footfall_2024
    UNION ALL
    SELECT '2025', 'StoreFootfall2025.csv',
           StoreID, ObservationDate, HourOfDay, VisitorCount
    FROM raw_footfall_2025
) AS u;

-- 6. Profiles Store
-- 6A. Look at the whole table
SELECT * FROM raw_stores ORDER BY StoreID;

-- 6B. Log the checks.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows)
WITH s AS (
    SELECT
        COUNT(*) AS total_rows,
        COUNT(CASE WHEN StoreID IS NULL OR TRIM(StoreID) = '' THEN 1 END)       AS blank_store_id,
        COUNT(*) - COUNT(DISTINCT TRIM(StoreID))                                AS dup_store_id,
        COUNT(CASE WHEN StoreID <> TRIM(StoreID) THEN 1 END)                    AS untrimmed_store_id,
        COUNT(CASE WHEN TRIM(FloorAreaSqFt) NOT REGEXP '^[0-9]+([.][0-9]+)?$'
                     OR CAST(TRIM(FloorAreaSqFt) AS DECIMAL(18,2)) <= 0 THEN 1 END) AS bad_floor_area,
        COUNT(CASE WHEN TRIM(OpeningHour) <> '8' AND TRIM(OpeningHour) <> '08' THEN 1 END) AS opening_not_8,
        COUNT(CASE WHEN TRIM(ClosingHour) <> '20' THEN 1 END)                   AS closing_not_20
    FROM raw_stores
)
SELECT '01_setup_profiling', 'stores', 'n/a', 'Blank StoreID',                    blank_store_id,     total_rows FROM s
UNION ALL SELECT '01_setup_profiling', 'stores', 'n/a', 'Duplicate StoreID (rows beyond first)', dup_store_id, total_rows FROM s
UNION ALL SELECT '01_setup_profiling', 'stores', 'n/a', 'StoreID with leading/trailing spaces', untrimmed_store_id, total_rows FROM s
UNION ALL SELECT '01_setup_profiling', 'stores', 'n/a', 'FloorAreaSqFt not a positive number', bad_floor_area, total_rows FROM s
UNION ALL SELECT '01_setup_profiling', 'stores', 'n/a', 'OpeningHour is not 08:00',  opening_not_8,   total_rows FROM s
UNION ALL SELECT '01_setup_profiling', 'stores', 'n/a', 'ClosingHour is not 20:00',  closing_not_20,  total_rows FROM s;

-- 7. Profile Transaction
-- 7A. Row count, date range and distinct stores per file.
SELECT source_year,
       COUNT(*)                         AS row_count,
       COUNT(DISTINCT TransactionID)    AS distinct_transaction_ids,
       MIN(txn_dt)                      AS first_valid_datetime,
       MAX(txn_dt)                      AS last_valid_datetime,
       COUNT(DISTINCT TRIM(StoreID))    AS distinct_stores
FROM prof_transactions
GROUP BY source_year;

-- 7B. Which transaction types exist?
SELECT source_year, TransactionType, COUNT(*) AS row_count
FROM prof_transactions
GROUP BY source_year, TransactionType
ORDER BY source_year, row_count DESC;

-- 7C. Sample of invalid or unparseable dates
SELECT source_year, TransactionID, StoreID, TransactionDateTime
FROM prof_transactions
WHERE txn_dt IS NULL
LIMIT 20;

-- 7D. Log the checks.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows)
WITH t AS (
    SELECT
        source_year,
        COUNT(*) AS total_rows,
        COUNT(CASE WHEN TransactionID IS NULL OR TRIM(TransactionID) = '' THEN 1 END) AS blank_id,
        COUNT(*) - COUNT(DISTINCT TRIM(TransactionID))                                AS dup_id,
        COUNT(CASE WHEN TransactionID <> TRIM(TransactionID) THEN 1 END)              AS untrimmed_id,
        COUNT(CASE WHEN StoreID IS NULL OR TRIM(StoreID) = '' THEN 1 END)             AS blank_store,
        COUNT(CASE WHEN txn_dt IS NULL THEN 1 END)                                    AS bad_dt,
        COUNT(CASE WHEN txn_dt IS NOT NULL
                    AND YEAR(txn_dt) <> CAST(source_year AS UNSIGNED) THEN 1 END)     AS dt_other_year,
        COUNT(CASE WHEN txn_dt IS NOT NULL
                    AND (HOUR(txn_dt) < 8 OR HOUR(txn_dt) >= 20) THEN 1 END)          AS outside_hours,
        COUNT(CASE WHEN TransactionType IS NULL
                    OR CAST(TRIM(TransactionType) AS BINARY) NOT IN ('Sale', 'Return') THEN 1 END) AS bad_type,
        COUNT(CASE WHEN CAST(TRIM(TransactionType) AS BINARY) = 'Sale'
                    AND TRIM(IFNULL(OriginalTransactionID, '')) <> '' THEN 1 END)     AS sale_with_orig,
        COUNT(CASE WHEN CAST(TRIM(TransactionType) AS BINARY) = 'Return'
                    AND TRIM(IFNULL(OriginalTransactionID, '')) = '' THEN 1 END)      AS return_no_orig
    FROM prof_transactions
    GROUP BY source_year
)
SELECT '01_setup_profiling', 'transactions', source_year, 'Blank TransactionID', blank_id, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Duplicate TransactionID within file (rows beyond first)', dup_id, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'TransactionID with leading/trailing spaces', untrimmed_id, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Blank StoreID', blank_store, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Missing, wrongly formatted or impossible TransactionDateTime', bad_dt, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Valid date but year differs from file year', dt_other_year, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Transaction time outside 08:00-19:59 opening hours', outside_hours, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'TransactionType not exactly Sale or Return', bad_type, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Sale with an OriginalTransactionID (should be blank)', sale_with_orig, total_rows FROM t
UNION ALL SELECT '01_setup_profiling', 'transactions', source_year, 'Return without an OriginalTransactionID', return_no_orig, total_rows FROM t;

-- 7E. Same TransactionID used in BOTH years? (must be unique after appending)
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows)
SELECT '01_setup_profiling', 'transactions', '2024+2025',
       'TransactionID appearing in both 2024 and 2025 files',
       (SELECT COUNT(*) FROM (
            SELECT TRIM(TransactionID) AS id
            FROM prof_transactions
            GROUP BY TRIM(TransactionID)
            HAVING COUNT(DISTINCT source_year) > 1
        ) AS x),
       (SELECT COUNT(*) FROM prof_transactions);
       
-- 8. Profile Sales Line Item
-- 8A.Row count per file and basic ranges
SELECT source_year,
       COUNT(*)                       AS row_count,
       COUNT(DISTINCT SalesLineID)    AS distinct_line_ids,
       MIN(qty_num)  AS min_qty,   MAX(qty_num)   AS max_qty,
       MIN(price_num) AS min_price, MAX(price_num) AS max_price,
       MIN(disc_num) AS min_disc,  MAX(disc_num)  AS max_disc
FROM prof_lines
GROUP BY source_year;

-- 8B. Sample of values that are not valid numbers (to see which tokens occur).
SELECT source_year, SalesLineID, Quantity, UnitPriceCAD, DiscountAmountCAD, UnitCostAtSaleCAD
FROM prof_lines
WHERE qty_num IS NULL OR price_num IS NULL OR disc_num IS NULL OR cost_num IS NULL
LIMIT 20;

-- 8C. Log the checks.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows)
WITH l AS (
    SELECT
        source_year,
        COUNT(*) AS total_rows,
        COUNT(CASE WHEN SalesLineID IS NULL OR TRIM(SalesLineID) = '' THEN 1 END)     AS blank_id,
        COUNT(*) - COUNT(DISTINCT TRIM(SalesLineID))                                  AS dup_id,
        COUNT(CASE WHEN TransactionID IS NULL OR TRIM(TransactionID) = '' THEN 1 END) AS blank_txn,
        COUNT(CASE WHEN ProductID IS NULL OR TRIM(ProductID) = '' THEN 1 END)         AS blank_product,
        COUNT(CASE WHEN qty_num IS NULL THEN 1 END)                                   AS bad_qty,
        COUNT(CASE WHEN qty_num = 0 THEN 1 END)                                       AS zero_qty,
        COUNT(CASE WHEN price_num IS NULL THEN 1 END)                                 AS bad_price,
        COUNT(CASE WHEN price_num <= 0 THEN 1 END)                                    AS nonpositive_price,
        COUNT(CASE WHEN disc_num IS NULL THEN 1 END)                                  AS bad_disc,
        COUNT(CASE WHEN cost_num IS NULL THEN 1 END)                                  AS bad_cost,
        COUNT(CASE WHEN (qty_num > 0 AND disc_num < 0)
                     OR (qty_num < 0 AND disc_num > 0) THEN 1 END)                    AS sign_conflict
    FROM prof_lines
    GROUP BY source_year
)
SELECT '01_setup_profiling', 'lines', source_year, 'Blank SalesLineID', blank_id, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'Duplicate SalesLineID within file (rows beyond first)', dup_id, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'Blank TransactionID', blank_txn, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'Blank ProductID', blank_product, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'Quantity missing or not an integer', bad_qty, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'Quantity equals zero', zero_qty, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'UnitPriceCAD missing or not numeric', bad_price, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'UnitPriceCAD zero or negative', nonpositive_price, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'DiscountAmountCAD missing or not numeric', bad_disc, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'UnitCostAtSaleCAD missing or not numeric', bad_cost, total_rows FROM l
UNION ALL SELECT '01_setup_profiling', 'lines', source_year, 'Quantity and discount have conflicting signs', sign_conflict, total_rows FROM l;

-- 8D. Same SalesLineID used in BOTH years?
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows)
SELECT '01_setup_profiling', 'lines', '2024+2025',
       'SalesLineID appearing in both 2024 and 2025 files',
       (SELECT COUNT(*) FROM (
            SELECT TRIM(SalesLineID) AS id
            FROM prof_lines
            GROUP BY TRIM(SalesLineID)
            HAVING COUNT(DISTINCT source_year) > 1
        ) AS x),
       (SELECT COUNT(*) FROM prof_lines);
       
-- 9. Profile Store Footfall
-- 9A. Row count, date range and distinct stores per file.
SELECT source_year,
       COUNT(*)                         AS row_count,
       MIN(obs_date)                    AS first_valid_date,
       MAX(obs_date)                    AS last_valid_date,
       COUNT(DISTINCT TRIM(StoreID))    AS distinct_stores,
       MIN(hour_num)                    AS min_hour,
       MAX(hour_num)                    AS max_hour
FROM prof_footfall
GROUP BY source_year;

-- 9B. Which non-numeric VisitorCount values exist?
SELECT source_year,
       IFNULL(VisitorCount, '<SQL NULL>') AS raw_value,
       COUNT(*)                           AS row_count
FROM prof_footfall
WHERE visitor_num IS NULL
GROUP BY source_year, IFNULL(VisitorCount, '<SQL NULL>')
ORDER BY row_count DESC
LIMIT 20;

-- 9C. Observed coverage per store and year.
SELECT t.*,
       ROUND(100 * t.known_visitor_rows / t.expected_rows, 2) AS known_coverage_pct
FROM (
    SELECT
        source_year,
        TRIM(StoreID)                                                  AS store_id,
        COUNT(*)                                                       AS rows_in_file,
        COUNT(DISTINCT CONCAT_WS('|', obs_date, hour_num))             AS distinct_store_hours,
        COUNT(visitor_num)                                             AS known_visitor_rows,
        CASE WHEN source_year = '2024' THEN 366 * 12 ELSE 365 * 12 END AS expected_rows
    FROM prof_footfall
    GROUP BY source_year, TRIM(StoreID)
) AS t
ORDER BY t.source_year, t.store_id;

-- 9D. Log the checks.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows)
WITH f AS (
    SELECT
        source_year,
        COUNT(*) AS total_rows,
        COUNT(CASE WHEN StoreID IS NULL OR TRIM(StoreID) = '' THEN 1 END)             AS blank_store,
        COUNT(CASE WHEN obs_date IS NULL THEN 1 END)                                  AS bad_date,
        COUNT(CASE WHEN obs_date IS NOT NULL
                    AND YEAR(obs_date) <> CAST(source_year AS UNSIGNED) THEN 1 END)    AS date_other_year,
        COUNT(CASE WHEN hour_num IS NULL OR hour_num NOT BETWEEN 8 AND 19 THEN 1 END)  AS bad_hour,
        COUNT(CASE WHEN VisitorCount IS NULL OR TRIM(VisitorCount) = '' THEN 1 END)    AS visitor_missing,
        COUNT(CASE WHEN visitor_num IS NULL
                    AND VisitorCount IS NOT NULL AND TRIM(VisitorCount) <> '' THEN 1 END) AS visitor_invalid,
        COUNT(CASE WHEN visitor_num = 0 THEN 1 END)                                   AS visitor_zero,
        COUNT(*) - COUNT(DISTINCT CONCAT_WS('|', TRIM(StoreID), obs_date, hour_num))  AS dup_key
    FROM prof_footfall
    GROUP BY source_year
)
SELECT '01_setup_profiling', 'footfall', source_year, 'Blank StoreID', blank_store, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'ObservationDate missing or invalid', bad_date, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'Valid date but year differs from file year', date_other_year, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'HourOfDay missing or outside 8-19', bad_hour, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'VisitorCount blank or NULL (must stay unknown, not zero)', visitor_missing, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'VisitorCount present but not a non-negative integer', visitor_invalid, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'VisitorCount equals 0 (informational - genuine zero or placeholder?)', visitor_zero, total_rows FROM f
UNION ALL SELECT '01_setup_profiling', 'footfall', source_year, 'Duplicate StoreID + date + hour key (rows beyond first)', dup_key, total_rows FROM f;

-- 9E. Store-hours without a known VisitorCount versus the expected grid
--     (stores present in the footfall file x days x 12 hours).
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '01_setup_profiling', 'footfall', source_year,
       'Store-hours without a known VisitorCount vs expected grid',
       SUM(expected_rows) - SUM(known_visitor_rows),
       SUM(expected_rows),
       'Expected = stores in file x days x 12 hours; stores absent from the file are not counted'
FROM (
    SELECT
        source_year,
        TRIM(StoreID)                                                  AS store_id,
        COUNT(visitor_num)                                             AS known_visitor_rows,
        CASE WHEN source_year = '2024' THEN 366 * 12 ELSE 365 * 12 END AS expected_rows
    FROM prof_footfall
    GROUP BY source_year, TRIM(StoreID)
) AS cov
GROUP BY source_year;

-- 10. Raw row counts for the control totals
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '01_setup_profiling', 'transactions', source_year, 'Raw row count (control total, informational)', 0, COUNT(*), 'Before cleaning'
FROM prof_transactions GROUP BY source_year
UNION ALL
SELECT '01_setup_profiling', 'lines', source_year, 'Raw row count (control total, informational)', 0, COUNT(*), 'Before cleaning'
FROM prof_lines GROUP BY source_year
UNION ALL
SELECT '01_setup_profiling', 'footfall', source_year, 'Raw row count (control total, informational)', 0, COUNT(*), 'Before cleaning'
FROM prof_footfall GROUP BY source_year
UNION ALL
SELECT '01_setup_profiling', 'stores', 'n/a', 'Raw row count (control total, informational)', 0, COUNT(*), 'Before cleaning'
FROM raw_stores;

-- STEP 11. Review the log
SELECT table_name, source_year, check_name, issue_count, total_rows, pct_affected
FROM data_quality_log
WHERE script_name = '01_setup_profiling'
  AND issue_count > 0
ORDER BY table_name, check_name, source_year;

-- Full log 
SELECT * FROM data_quality_log ORDER BY log_id;
