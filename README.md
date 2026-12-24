# Store performance comparison for 2024 and 2025

RDAMP educational case study using supplied simulation data. Not a paid client engagement.

## Business problem
Mega Supermart is an educational case organisation. In this case study, the managers of three stores need to understand what changed between 2024 and 2025 and whether busier days tend to produce higher sales. The group answered two questions: (1) how did net sales, footfall and purchase conversion change from 2024 to 2025, and (2) within each store and year, is higher daily footfall associated with higher daily net sales?

## Scope and my role
- **Group project (RDAMP Group 3, four members).** Allocated stores: ST02 (Edmonton), ST09 (Brandon) and ST10 (Regina). I did not analyse the other stores.
- **Period:** calendar years 2024 (366 days) and 2025 (365 days).
- **Tools I used:** MySQL (scripts require 8.0 or later) and MySQL Workbench 8.0 CE.
- **My role: data preparation.** I loaded, profiled and cleaned the raw files, built the combined tables and analysis views, ran the control checks and exported the result tables. Question 1, Question 2, the dashboard and the management briefing were produced by teammates. See [`docs/contribution.md`](contribution.md) for the exact split.

## Preview
![Group dashboard preview](dashboard_group3.png)

The dashboard was built by teammate Agyei Michael. It is shown here as a group output, not my work.

## Data and preparation
- **Source:** supplied RDAMP simulation data for Group 3: stores, transactions, sales line items and hourly footfall for 2024 and 2025. Raw data is restricted and is not published here (see `data/README.md`).
- **Raw tables** (every column loaded as text so bad values stay visible; raw files never edited): one row per store, per transaction header, per sales line item and per store-date-hour of footfall.
- **Clean tables** (2024 and 2025 appended, with source year and file):

| Table | Rows (2024 + 2025) | Grain |
| --- | --- | --- |
| `clean_stores` | 3 | store |
| `clean_transactions` | 209,442 + 227,264 = 436,706 | transaction |
| `clean_lines` | 507,366 + 550,158 = 1,057,524 | sales line |
| `clean_footfall` | 13,176 + 13,140 = 26,316 | store, date, hour |

- **Net sales** per line = quantity x unit price (CAD) minus discount (CAD). Returns keep their negative sign.
- **Joins:** sales lines were summed to one figure per transaction, joined to headers, then summarised per store, date and hour. Footfall already has one row per store-hour. Both sides were then joined to the union of store-hours.
- **Cleaning decisions:**
  - A missing visitor count stays NULL and is never turned into zero.
  - 3 exact duplicate footfall rows at ST02 in 2025 were removed (263 visitors in total).
  - 3 store-hours with zero visitors at ST10 in 2025 were kept as real zeros; no sales occurred in those hours.
  - All other checks (blank or duplicate IDs, invalid dates, unknown stores, orphan lines, unmatched returns and others) found 0 issues. Decisions are recorded in `Data_Quality_Log`.
- **Control totals (source: clean tables):**
  - Net sales equal across raw, clean and analysis tables: 55,275,794.03 CAD (2024) and 61,957,030.73 CAD (2025).
  - Purchases (Sale transactions): 204,084 (2024) and 221,519 (2025). Return transactions: 5,358 and 5,745.
  - Known visitors: 630,918 (2024) and 677,586 (2025).
  - Observed store-hours: 4,392 per store (2024) and 4,380 per store (2025), which is 100% of expected store-hours.

## Questions and method
1. **Question 1:** net sales, footfall and purchase conversion for 2024 and 2025 by store and for the group.
2. **Question 2:** within each store and year, the relationship between daily footfall and daily net sales. One store on one date is one observation.

**Methods:**
- Sales and footfall were summarised separately at store-date-hour level and joined only afterwards. Joining each sales line directly to the visitor record would repeat visitor counts.
- Purchase conversion = 100 x matched purchases / matched visitors over the same store-hours. Group conversion comes from summed counts, not an average of store percentages.
- Leap year: mean daily net sales divides by 366 days (2024) and 365 days (2025). Visitors per observed store-hour use observed footfall divided by store-hours with a known count.
- Question 2 uses days with all 12 opening-hour counts; all 2,193 store-days qualify. The Q2 author used Pearson correlation as the main method, with a Spearman check, calculated per store and year and not pooled.

## Findings
Group 3 results. Money is nominal CAD excluding sales tax. Percentage change = 100 x (2025 / 2024 - 1). The metrics come from my analysis views; Question 1 was analysed by Veronica Wanjiku and Question 2 by Wilfred Chizurukeme.

| Finding from my results | Evidence and scope | Why it matters |
| --- | --- | --- |
| Net sales grew faster than footfall in all three stores. | Net sales, Group 3: 55,275,794.03 CAD (2024) to 61,957,030.73 CAD (2025), +12.09%. Observed footfall: 630,918 to 677,586 visitors, +7.40% (coverage 100%). Store net sales change: ST02 +11.75%, ST09 +12.58%, ST10 +13.15%. Source: store-year summary view built from the clean tables. | Sales growth was not only more visitors: sales rose faster than footfall in every allocated store. |
| Purchase conversion rose slightly, and ST02 converts better than ST09 and ST10. | Group conversion 32.3472% (204,084 purchases / 630,918 visitors) to 32.6924% (221,519 / 677,586), +0.3452 percentage points. 2025 by store: ST02 34.5115%, ST09 29.0873%, ST10 29.5375%. Matched store-hours, 2024 and 2025. | Conversion gaps between stores are larger than the year-on-year change, so ST09 and ST10 are the stores to review for purchase conversion. |
| Busier days go with higher sales in every store and year. | Pearson correlation of daily known visitors with daily net sales, one observation per store-day (n = 366 in 2024, 365 in 2025 per store): ST02 0.938 (2024) and 0.957 (2025); ST09 0.807 and 0.877; ST10 0.800 and 0.847. Source: Question 2 report. | Footfall is a useful planning signal for each store. This is association only, not cause. |

## Recommendations
These are proposed actions, not achieved results.
1. **Review purchase conversion at ST09 and ST10.** Owner: store managers for ST09 and ST10 with the regional operations manager. Review period: one quarter. Success measure: conversion in percentage points on matched store-hours, compared with the 2025 baseline.
2. **Test using expected daily footfall as an input to staffing and scheduling.** Owner: regional operations or scheduling manager. Review period: one season. Success measure: forecast footfall against actual footfall, and sales per staffed hour.
3. **Collect product, promotion and price data for future reviews.** Owner: data owner for the case. Success measure: product mix and promotion effects can be separated from footfall and conversion in the next comparison.

## Limitations
- Nominal CAD excluding sales tax; no inflation adjustment.
- Net sales are net of returns; purchases count Sale transactions only.
- Conversion compares transactions with visitor counts per hour. It does not follow individual visitors.
- 99 store-hours (76 in 2024 and 23 in 2025) had visitors but no sale and are kept with 0 purchases.
- No product table was supplied, so product mix, promotions and price effects could not be analysed.
- Footfall coverage is 100%, so no incomplete period had to be excluded.
- Results are descriptive. No causes are claimed, correlation is not causation, and no forecasting model was required or built.
- Only three stores of the case were analysed.

## My contribution
I was the data-preparation member (Member 1 in the brief). I:
- loaded the seven raw files with `LOAD DATA LOCAL INFILE` into MySQL as text, and profiled them;
- built the clean tables and recorded the data-quality log, including the duplicate footfall decision and the zero-visitor hours;
- built the store-hour fact table and the analysis views, checking joins so line counts and net sales stayed identical;
- ran the control checks and exported the result tables, and wrote the handover notes for the team.

I used AI assistance (Claude) to draft the SQL scripts and notes. I ran, debugged and checked the scripts myself.
Question 1 (Veronica Wanjiku), Question 2 (Wilfred Chizurukeme), the dashboard and the management briefing (Agyei Michael) are teammates' work, which I credit and do not claim. Details are in [`docs/contribution.md`](contribution.md).

## How to reproduce or review
See [reproduction steps](reproduce.md).
- Report: [`reports/Group 3_Report`](Group3_Task3_Management_Briefing.pdf) (group briefing)
- SQL: [`sql/profiling`](1_G3_setup_profiling.sql)
[`sql/cleaning`](2_G3_cleaning.sql)
[`sql/relation`](3_G3_relationship.sql)
[`sql/metrics`](4_G3_metrics.sql)
(scripts 01 to 04)
- Raw data is not publicly available. See [`data/README.md`](data_README.md).

## What I improved after feedback
**Feedback received (Task 3 contribution summary).** The reviewer rated my own-contribution evidence as strong. They asked for two improvements:
1. **Cross-review:** explain a meaningful review of another member's section, including what I checked and what changed as a result.
2. **Group connection:** link my data decisions to the final recommendations and the presentation defence.

**Status: not yet implemented.** Planned next steps: review one teammate section against the clean tables (for example, the Question 2 sensitivity run for the three ST10 zero-visitor days) and record the check and its outcome here; add a short note showing which data decisions underpin each recommendation. I will update this section only when the work is done.

**Technical fixes I made during preparation** (not from feedback):
- `LOAD DATA` returned 0 rows because the line terminator did not match the files. I corrected it and confirmed the row counts matched the brief (436,706 transactions in total).
- A text column was too short for the decision notes. I widened it.
- A grouping query failed MySQL's `only_full_group_by` rule. I corrected the grouping, and the control checks then returned 0.
- A Workbench limit exported only 1,000 rows; I set it to no limit and exported again.

## Credits and data access
Case provided through Realcare Data Analytics Mentorship Programme (RDAMP).
Teammates: Veronica Wanjiku (Question 1), Wilfred Chizurukeme (Question 2), Agyei Michael (dashboard and management briefing). Their work is credited and shared only with their agreement.
The supplied raw data is not published here; an authorised reviewer can obtain the inputs through RDAMP. No open-data licence is claimed.
