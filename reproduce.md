# How to reproduce or review Task 3

## Software
- MySQL Workbench 8.0 CE, connected to a MySQL server version 8.0 or later (the scripts use `WITH`, `REGEXP_REPLACE` and generated columns).
- `LOAD DATA LOCAL INFILE` must be enabled on the server and in the Workbench connection.

## Inputs
Seven RDAMP CSV files for Group 3: stores, transactions (2024 and 2025), sales lines (2024 and 2025) and footfall (2024 and 2025). They are not included in this repository; see `../data/README.md`.

## Ordered steps
1. Run `sql/01_setup_profiling.sql`. It creates database `t3_mega_supermart`, loads the raw tables as text and runs the profiling checks. In Workbench, set the file paths for your machine. Expected raw rows: 209,442 and 227,264 transactions; 507,366 and 550,158 lines; 13,176 and 13,143 footfall rows; 3 stores.
2. Run `sql/02_cleaning.sql`. It builds the clean tables and the data-quality log.
3. Run `sql/03_relationships.sql`. It checks keys, joins and returns.
4. Run `sql/04_metrics_views.sql`. It builds the store-hour fact table and the analysis views.
5. When exporting results from Workbench, set the result limit to "Don't Limit", otherwise only 1,000 rows are exported.

## Control-total checks
| Check | 2024 | 2025 |
| --- | --- | --- |
| Net sales, raw = clean = fact (CAD) | 55,275,794.03 | 61,957,030.73 |
| Transactions (Sale + Return) | 209,442 (204,084 + 5,358) | 227,264 (221,519 + 5,745) |
| Known visitors, clean footfall | 630,918 | 677,586 |
| Clean footfall rows | 13,176 | 13,140 |
| Observed store-hours per store | 4,392 | 4,380 |

The 2025 raw visitor total is 677,849. It differs from the clean total by 263, which equals the three removed duplicate footfall rows at ST02. All control checks at the end of script 04 should return 0.

## Access limits
The raw data cannot be redistributed. Reviewers need access through RDAMP to rerun the scripts. Question 1, Question 2, the dashboard and the briefing are teammates' outputs and are not reproduced from this repository.
