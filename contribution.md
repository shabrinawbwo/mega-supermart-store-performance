# Contribution statement: Group 3, Task 3

RDAMP Group 3 (four members). Allocated stores: ST02, ST09 and ST10.

## Agreed roles in the brief
| Role | Member |
| --- | --- |
| Data preparation | Shabrina Sekarayu Wibowo (me) |
| Question 1 | Veronica Wanjiku |
| Question 2 | Wilfred Chizurukeme |
| Dashboard and management briefing | Agyei Michael |

## What I personally did
- **Loading:** loaded 7 raw files (stores, transactions, sales lines and footfall for 2024 and 2025) into MySQL as text with `LOAD DATA LOCAL INFILE`. I fixed a line-terminator problem that first loaded 0 rows, and checked the totals against the brief (436,706 transactions).
- **Profiling and cleaning:** profiled keys, dates, store IDs, opening hours, orphan lines, unmatched returns and quantity signs. I recorded issues and decisions in a data-quality log.
- **Decisions I made:**
  - Removed 3 exact duplicate footfall rows at ST02 in 2025 (263 visitors).
  - Kept 3 zero-visitor store-hours at ST10 in 2025 as real zeros, because no sales occurred in those hours.
  - Kept missing visitor counts as NULL instead of zero.
- **Building:** built the clean tables, a store-hour fact table and analysis views. Sales and footfall are summarised separately before joining, so visitor counts are not repeated. I checked that line counts and net sales stayed identical across the joins.
- **Control checks:** reconciled net sales, purchases, returns and visitors across raw, clean and fact tables, and checked that the group row equals the sum of the store rows.
- **Exports and handover:** exported the result tables (year summary, year change, monthly sales, store-day, coverage, fact table, clean stores and the data-quality log) and wrote handover and reproduction notes for the team.
- **Tools:** MySQL and MySQL Workbench 8.0 CE. I used AI assistance (Claude) to draft SQL scripts and notes, and I ran, debugged and checked them myself.

## What teammates produced (credited, not claimed)
- **Question 1 analysis:** Veronica Wanjiku.
- **Question 2 analysis and report:** Wilfred Chizurukeme (correlation method, scatter, sensitivity check).
- **Dashboard and management briefing:** Agyei Michael.

The findings in the README come from my prepared tables and views, but the interpretation, dashboard and briefing are team outputs.

## Review of other sections
I have not yet documented a review of a teammate's section. This is listed as a planned improvement in the README and will be added only after the review has been done.
