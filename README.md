# Larkspur Revenue Recognition — ASC 606 SQL Model

> Part of the **Larkspur Supply Co.** demonstration series · [Live dashboard](https://portfolio.aureyn.io/projects/larkspur-2-revenue-recognition.html)

SQL model that recognises subscription revenue ratably over each contract's performance period, in accordance with ASC 606 step 5. Handles monthly and annual contracts, mid-cycle upgrades and downgrades, prorated month boundaries, refunds, and cancellations — all in standard SQLite SQL with no extensions.

## What it demonstrates

Technical accounting fluency applied in SQL. Most BI work is backward-looking aggregation; this model implements the forward-looking recognition schedule an auditor or CFO would reconcile against the GL. The deferred revenue balance produced here ties directly to the balance sheet line item.

## Dataset

`generate_larkspur.py` produces 369 synthetic subscription contracts over an 18-month period (Jan 2024 – Jun 2025), with:
- Monthly and annual contract types
- Mid-cycle modification events (upgrades, downgrades, refunds, cancellations)
- Random start dates that create partial-month proration requirements

## Method

`sql/02_revenue_recognition.sql` uses a recursive CTE to generate a monthly calendar spine (no calendar table dependency), then:

1. **Calendar spine** — recursive CTE generates one row per month Jan 2024 – Jun 2025
2. **Contract monthly value** — for each (contract × month) pair, calculates the effective monthly value after applying any upgrades/downgrades that occurred before that month
3. **Pro-ration** — overlap days between the contract period and the calendar month, divided by days in the month, applied to the effective monthly value
4. **Refund events** — refund amounts subtracted from recognised revenue in the event month
5. **Aggregation** — rolls up to one row per month with `recognised_revenue`, `cash_collected`, `deferred_revenue_added`, `active_contracts`, split by contract type

The difference between `cash_collected` and `recognised_revenue` is the deferred revenue movement — the number that reconciles to the balance sheet.

## How to run

```bash
git clone https://github.com/RDavidZ/larkspur-revenue-recognition
cd larkspur-revenue-recognition
pip install -r requirements.txt
python3 generate_larkspur.py          # generates data/raw/ CSVs
sqlite3 larkspur.db < sql/01_staging.sql
# load CSVs into SQLite staging tables, then:
sqlite3 larkspur.db < sql/02_revenue_recognition.sql
sqlite3 larkspur.db "SELECT * FROM rev_recognition ORDER BY period;"
```

> **Full pipeline:** To load CSVs into SQLite automatically, use the flagship repo's `pipeline.py` — it handles all loading and runs all SQL models in order.

**Output table: `rev_recognition`**

| Column | Description |
|---|---|
| `period` | Month start date (YYYY-MM-DD) |
| `recognised_revenue` | ASC 606 recognised amount for the month |
| `cash_collected` | Cash received from new contract starts |
| `deferred_revenue_added` | Cash collected minus recognised (balance sheet movement) |
| `active_contracts` | Contracts generating revenue this month |
| `annual_recognised` | Recognised from annual contracts only |
| `monthly_recognised` | Recognised from monthly contracts only |

## File structure

```
larkspur-revenue-recognition/
├── generate_larkspur.py          # synthetic data generation
├── sql/
│   ├── 01_staging.sql            # SQLite DDL for staging tables
│   └── 02_revenue_recognition.sql
└── requirements.txt
```

## Larkspur Supply Co. series

| # | Project | Repo |
|---|---|---|
| 01 | Data Pipeline | [larkspur-data-pipeline](https://github.com/RDavidZ/larkspur-data-pipeline) |
| 02 | **ASC 606 Revenue Recognition** ← you are here | — |
| 03 | Vendor & Duplicate Payment Detection | [larkspur-vendor-duplicate-detection](https://github.com/RDavidZ/larkspur-vendor-duplicate-detection) |
| 04 | Transaction Anomaly Detection | [larkspur-transaction-anomaly-detection](https://github.com/RDavidZ/larkspur-transaction-anomaly-detection) |
| 05 | Cash Flow Forecasting | [larkspur-cash-flow-forecast](https://github.com/RDavidZ/larkspur-cash-flow-forecast) |
| 06 | Flagship End-to-End Pipeline | [larkspur-supply-co](https://github.com/RDavidZ/larkspur-supply-co) |

---

*Synthetic data only. All contracts and events are generated programmatically — no real company data is used or referenced.*
