USE t3_mega_supermart;

SET SQL_SAFE_UPDATES = 0;

-- Re-running this file? Remove only this script's old log rows.
DELETE FROM data_quality_log WHERE script_name = '03_relationships';

-- STEP 1. Store references
-- Every StoreID used in transactions and footfall must exist in Stores.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '03_relationships', 'transactions', CAST(t.source_year AS CHAR),
       'StoreID not found in clean_stores',
       COUNT(CASE WHEN s.StoreID IS NULL THEN 1 END), COUNT(*), NULL
FROM clean_transactions t
LEFT JOIN clean_stores s ON s.StoreID = t.StoreID
GROUP BY t.source_year
UNION ALL
SELECT '03_relationships', 'footfall', CAST(f.source_year AS CHAR),
       'StoreID not found in clean_stores',
       COUNT(CASE WHEN s.StoreID IS NULL THEN 1 END), COUNT(*), NULL
FROM clean_footfall f
LEFT JOIN clean_stores s ON s.StoreID = f.StoreID
GROUP BY f.source_year;

-- Which stores appear in each table? (quick look, expected: the 3 group stores)
SELECT 'stores' AS source, StoreID, 'n/a' AS year_label, 1 AS row_count FROM clean_stores
UNION ALL
SELECT 'transactions', StoreID, CAST(source_year AS CHAR), COUNT(*) FROM clean_transactions GROUP BY StoreID, source_year
UNION ALL
SELECT 'footfall', StoreID, CAST(source_year AS CHAR), COUNT(*) FROM clean_footfall GROUP BY StoreID, source_year
ORDER BY source, StoreID, year_label;

-- STEP 2. Line items <-> transaction headers
-- 2a. Orphan lines: a line whose TransactionID has no header would be
--     silently lost in an inner join. We count them and the net sales
--     they carry.
-- 2b. Headers with no lines: a Sale header without lines still counts
--     as a purchase (distinct TransactionID) but has zero net sales.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '03_relationships', 'lines', CAST(l.source_year AS CHAR),
       'Line items whose TransactionID is not in clean_transactions (orphan lines)',
       COUNT(CASE WHEN t.TransactionID IS NULL THEN 1 END), COUNT(*),
       CONCAT('net sales on orphan lines=',
              ROUND(IFNULL(SUM(CASE WHEN t.TransactionID IS NULL THEN l.line_net_sales_cad END), 0), 2))
FROM clean_lines l
LEFT JOIN clean_transactions t ON t.TransactionID = l.TransactionID
GROUP BY l.source_year
UNION ALL
SELECT '03_relationships', 'transactions', CAST(t.source_year AS CHAR),
       CONCAT('Transactions with no line items (', t.TransactionType, ')'),
       COUNT(CASE WHEN NOT EXISTS (SELECT 1 FROM clean_lines l
                                   WHERE l.TransactionID = t.TransactionID) THEN 1 END),
       COUNT(*), NULL
FROM clean_transactions t
GROUP BY t.source_year, t.TransactionType;

-- 3. Return links
-- 3A. Return headers.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
WITH r AS (
    SELECT rt.source_year,
           COUNT(*) AS n,
           COUNT(CASE WHEN o.TransactionID IS NULL THEN 1 END) AS orig_not_found,
           COUNT(CASE WHEN o.TransactionID IS NOT NULL
                       AND o.TransactionType <> 'Sale' THEN 1 END) AS orig_not_sale,
           COUNT(CASE WHEN o.TransactionID IS NOT NULL
                       AND o.StoreID <> rt.StoreID THEN 1 END) AS other_store,
           COUNT(CASE WHEN o.txn_datetime IS NOT NULL AND rt.txn_datetime IS NOT NULL
                       AND rt.txn_datetime < o.txn_datetime THEN 1 END) AS before_original,
           COUNT(CASE WHEN o.TransactionID IS NOT NULL
                       AND o.source_year < rt.source_year THEN 1 END) AS cross_year
    FROM clean_transactions rt
    LEFT JOIN clean_transactions o ON o.TransactionID = rt.OriginalTransactionID
    WHERE rt.TransactionType = 'Return'
    GROUP BY rt.source_year
)
SELECT '03_relationships', 'transactions', CAST(source_year AS CHAR),
       'Return whose OriginalTransactionID is not found', orig_not_found, n, NULL FROM r
UNION ALL SELECT '03_relationships', 'transactions', CAST(source_year AS CHAR),
       'Return whose original transaction is not a Sale', orig_not_sale, n, NULL FROM r
UNION ALL SELECT '03_relationships', 'transactions', CAST(source_year AS CHAR),
       'Return recorded in a different store than the original sale', other_store, n, NULL FROM r
UNION ALL SELECT '03_relationships', 'transactions', CAST(source_year AS CHAR),
       'Return dated before the original sale', before_original, n, NULL FROM r
UNION ALL SELECT '03_relationships', 'transactions', CAST(source_year AS CHAR),
       '(info) Return of a sale from an earlier year', cross_year, n,
       'Normal: a 2025 return can refer to a 2024 sale' FROM r;

-- 3B. Quantity sign versus transaction type.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
WITH q AS (
    SELECT l.source_year,
           COUNT(*) AS n,
           COUNT(CASE WHEN t.TransactionType = 'Sale'   AND l.Quantity < 0 THEN 1 END) AS sale_negative_qty,
           COUNT(CASE WHEN t.TransactionType = 'Return' AND l.Quantity > 0 THEN 1 END) AS return_positive_qty
    FROM clean_lines l
    JOIN clean_transactions t ON t.TransactionID = l.TransactionID
    GROUP BY l.source_year
)
SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Sale line with negative Quantity', sale_negative_qty, n, NULL FROM q
UNION ALL SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Return line with positive Quantity', return_positive_qty, n, NULL FROM q;

-- 3C. Return lines versus the original sale line.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
WITH rl AS (
    SELECT l.source_year,
           COUNT(CASE WHEN t.TransactionType = 'Return' THEN 1 END) AS return_lines,
           COUNT(CASE WHEN t.TransactionType = 'Return'
                       AND l.OriginalSalesLineID IS NULL THEN 1 END) AS no_original_line,
           COUNT(CASE WHEN t.TransactionType = 'Return'
                       AND l.OriginalSalesLineID IS NOT NULL
                       AND ol.SalesLineID IS NULL THEN 1 END) AS original_line_not_found,
           COUNT(CASE WHEN t.TransactionType = 'Return'
                       AND ol.SalesLineID IS NOT NULL
                       AND ol.TransactionID <> t.OriginalTransactionID THEN 1 END) AS wrong_original_txn,
           COUNT(CASE WHEN t.TransactionType = 'Return'
                       AND ol.SalesLineID IS NOT NULL
                       AND -l.Quantity > ol.Quantity THEN 1 END) AS qty_above_original,
           COUNT(CASE WHEN t.TransactionType = 'Sale'
                       AND l.OriginalSalesLineID IS NOT NULL THEN 1 END) AS sale_with_original
    FROM clean_lines l
    JOIN clean_transactions t ON t.TransactionID = l.TransactionID
    LEFT JOIN clean_lines ol ON ol.SalesLineID = l.OriginalSalesLineID
    GROUP BY l.source_year
)
SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Return line without an OriginalSalesLineID', no_original_line, return_lines, NULL FROM rl
UNION ALL SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Return line whose OriginalSalesLineID is not found', original_line_not_found, return_lines, NULL FROM rl
UNION ALL SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Return line pointing to a line of a different transaction than OriginalTransactionID', wrong_original_txn, return_lines, NULL FROM rl
UNION ALL SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Return quantity larger than the original sold quantity', qty_above_original, return_lines, NULL FROM rl
UNION ALL SELECT '03_relationships', 'lines', CAST(source_year AS CHAR),
       'Sale line carrying an OriginalSalesLineID (should be blank)', sale_with_original, return_lines, 'total_rows = return lines (reference size)' FROM rl;

-- 4. Join safety 
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '03_relationships', 'lines+transactions', CAST(b.source_year AS CHAR),
       'Join control: line rows before vs after joining to headers (difference)',
       ABS(b.n - IFNULL(a.n, 0)), b.n,
       CONCAT('before: rows=', b.n, ' net_sales=', ROUND(b.net, 2),
              ' | after: rows=', IFNULL(a.n, 0), ' net_sales=', ROUND(IFNULL(a.net, 0), 2))
FROM (SELECT source_year, COUNT(*) AS n, SUM(line_net_sales_cad) AS net
      FROM clean_lines GROUP BY source_year) b
LEFT JOIN (SELECT l.source_year, COUNT(*) AS n, SUM(l.line_net_sales_cad) AS net
           FROM clean_lines l
           JOIN clean_transactions t ON t.TransactionID = l.TransactionID
           GROUP BY l.source_year) a
       ON a.source_year = b.source_year;

-- Headers must stay one row per TransactionID after the join
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '03_relationships', 'lines+transactions', CAST(h.source_year AS CHAR),
       'Join control: distinct TransactionID in headers vs in joined result (difference)',
       ABS(h.n - IFNULL(j.n, 0)), h.n,
       CONCAT('headers=', h.n, ' distinct_in_joined_result=', IFNULL(j.n, 0),
              ' (headers without lines drop out of an inner join)')
FROM (SELECT source_year, COUNT(*) AS n FROM clean_transactions GROUP BY source_year) h
LEFT JOIN (SELECT t.source_year, COUNT(DISTINCT t.TransactionID) AS n
           FROM clean_transactions t
           JOIN clean_lines l ON l.TransactionID = t.TransactionID
           GROUP BY t.source_year) j
       ON j.source_year = h.source_year;

-- 5. Store-hour matching between sales and footfall
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
WITH sale_hours AS (
    SELECT StoreID, txn_date, txn_hour, YEAR(txn_date) AS data_year
    FROM clean_transactions
    WHERE TransactionType = 'Sale' AND has_valid_datetime = 1
    GROUP BY StoreID, txn_date, txn_hour
)
SELECT '03_relationships', 'transactions/footfall', CAST(h.data_year AS CHAR),
       'Store-hours with Sale transactions but NO footfall row',
       COUNT(CASE WHEN f.StoreID IS NULL THEN 1 END), COUNT(*),
       'Cannot be matched; excluded from conversion (numerator and denominator)'
FROM sale_hours h
LEFT JOIN clean_footfall f
       ON f.StoreID = h.StoreID AND f.obs_date = h.txn_date AND f.hour_of_day = h.txn_hour
GROUP BY h.data_year
UNION ALL
SELECT '03_relationships', 'transactions/footfall', CAST(h.data_year AS CHAR),
       'Store-hours with Sale transactions but unknown (NULL) VisitorCount',
       COUNT(CASE WHEN f.StoreID IS NOT NULL AND f.visitor_count IS NULL THEN 1 END), COUNT(*),
       'Cannot be matched; excluded from conversion (numerator and denominator)'
FROM sale_hours h
LEFT JOIN clean_footfall f
       ON f.StoreID = h.StoreID AND f.obs_date = h.txn_date AND f.hour_of_day = h.txn_hour
GROUP BY h.data_year
UNION ALL
SELECT '03_relationships', 'transactions/footfall', CAST(YEAR(f.obs_date) AS CHAR),
       '(info) Store-hours with known visitors but zero Sale transactions',
       COUNT(CASE WHEN h.StoreID IS NULL THEN 1 END), COUNT(*),
       'Valid: kept in conversion with 0 purchases (dropping them would overstate conversion)'
FROM clean_footfall f
LEFT JOIN sale_hours h
       ON h.StoreID = f.StoreID AND h.txn_date = f.obs_date AND h.txn_hour = f.hour_of_day
WHERE f.visitor_count IS NOT NULL
GROUP BY CAST(YEAR(f.obs_date) AS CHAR);

-- STEP 6. Date coverage per store and year
CREATE OR REPLACE VIEW v_store_year_coverage AS
SELECT
    s.StoreID,
    y.data_year,
    y.days_in_year,
    t.first_txn_date,
    t.last_txn_date,
    IFNULL(t.txn_days, 0)           AS days_with_transactions,
    IFNULL(f.footfall_days, 0)      AS days_with_footfall,
    IFNULL(f.full_footfall_days, 0) AS days_with_12_known_hours
FROM clean_stores s
CROSS JOIN (SELECT 2024 AS data_year, 366 AS days_in_year
            UNION ALL
            SELECT 2025, 365) y
LEFT JOIN (SELECT StoreID, YEAR(txn_date) AS data_year,
                  MIN(txn_date) AS first_txn_date,
                  MAX(txn_date) AS last_txn_date,
                  COUNT(DISTINCT txn_date) AS txn_days
           FROM clean_transactions
           WHERE has_valid_datetime = 1
           GROUP BY StoreID, YEAR(txn_date)) t
       ON t.StoreID = s.StoreID AND t.data_year = y.data_year
LEFT JOIN (SELECT StoreID, YEAR(obs_date) AS data_year,
                  COUNT(*)                  AS footfall_days,
                  SUM(known_hours = 12)     AS full_footfall_days
           FROM (SELECT StoreID, obs_date, COUNT(visitor_count) AS known_hours
                 FROM clean_footfall
                 GROUP BY StoreID, obs_date) d
           GROUP BY StoreID, YEAR(obs_date)) f
       ON f.StoreID = s.StoreID AND f.data_year = y.data_year;

-- Look at it (one row per store and year).
SELECT * FROM v_store_year_coverage ORDER BY StoreID, data_year;

-- Log the totals across stores.
INSERT INTO data_quality_log
    (script_name, table_name, source_year, check_name, issue_count, total_rows, notes)
SELECT '03_relationships', 'transactions', CAST(data_year AS CHAR),
       'Store-days without any transaction (days in year minus days with transactions)',
       SUM(days_in_year - days_with_transactions), SUM(days_in_year),
       'total_rows = store-days expected (stores x days in year)'
FROM v_store_year_coverage GROUP BY data_year
UNION ALL
SELECT '03_relationships', 'footfall', CAST(data_year AS CHAR),
       'Store-days without any footfall row',
       SUM(days_in_year - days_with_footfall), SUM(days_in_year),
       'total_rows = store-days expected (stores x days in year)'
FROM v_store_year_coverage GROUP BY data_year
UNION ALL
SELECT '03_relationships', 'footfall', CAST(data_year AS CHAR),
       '(info) Store-days WITHOUT all 12 known footfall hours (not usable for Question 2)',
       SUM(days_in_year - days_with_12_known_hours), SUM(days_in_year),
       CONCAT('usable store-days for Question 2 = ', SUM(days_with_12_known_hours))
FROM v_store_year_coverage GROUP BY data_year;

-- STEP 7. Record the decisions for this script's checks

-- 7A. Everything starts as "needs a decision".
UPDATE data_quality_log
SET decision = 'Review needed - decide before 04_metrics_views.sql'
WHERE script_name = '03_relationships';

-- 7B. Checks with no issue.
UPDATE data_quality_log
SET decision = 'No issue found - no action needed'
WHERE script_name = '03_relationships'
  AND issue_count = 0;

-- 7C. Informational checks (valid situations handled by the metric definitions).
UPDATE data_quality_log
SET decision = 'Informational - handled by the metric definitions in 04'
WHERE script_name = '03_relationships'
  AND check_name LIKE '(info)%';

-- 7D. Join control rows with a difference of 0 stay "no issue".
UPDATE data_quality_log
SET decision = 'Explained by transactions without line items (Step 2b); purchases are still counted as distinct TransactionID'
WHERE script_name = '03_relationships'
  AND check_name LIKE 'Join control: distinct TransactionID%'
  AND issue_count > 0;

-- STEP 8. Review

-- 8A. Only the checks that found something (or are informational).
SELECT table_name, source_year, check_name, issue_count, total_rows, notes
FROM data_quality_log
WHERE script_name = '03_relationships'
  AND (issue_count <> 0 OR check_name LIKE '(info)%')
ORDER BY log_id;

-- 8B. All checks of this script.
SELECT log_id, table_name, source_year, check_name, issue_count, total_rows, decision, notes
FROM data_quality_log
WHERE script_name = '03_relationships'
ORDER BY log_id;