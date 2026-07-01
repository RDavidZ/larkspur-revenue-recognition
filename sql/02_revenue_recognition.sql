-- =============================================================================
-- 02_revenue_recognition.sql
-- Larkspur Supply Co. — ASC 606 Revenue Recognition Model
-- =============================================================================
-- Purpose:  Recognise subscription revenue ratably over each contract's
--           performance period, in accordance with ASC 606 step 5
--           (Recognise revenue when/as performance obligations are satisfied).
--
-- Approach:
--   - Generate one row per contract per calendar month in the performance period
--   - Recognise monthly_value for each month fully within the contract term
--   - Pro-rate partial months at start and end
--   - Apply contract modification events (upgrades/downgrades) from event_date forward
--   - Refund events reduce recognised revenue in the event month
--   - Cancellations truncate the recognition schedule
--
-- This SQL runs in SQLite 3.35+. The calendar spine is generated via a
-- recursive CTE rather than a calendar table dependency.
--
-- Output table: rev_recognition
-- =============================================================================

DROP TABLE IF EXISTS rev_recognition;

CREATE TABLE rev_recognition AS

-- Step 1: Build a monthly calendar spine (Jan 2024 – Jun 2025)
WITH RECURSIVE months(month_start) AS (
    SELECT date('2024-01-01')
    UNION ALL
    SELECT date(month_start, '+1 month')
    FROM months
    WHERE month_start < date('2025-06-01')
),

-- Step 2: For each contract, determine the effective monthly value at each month.
-- Upgrades/downgrades modify the remaining obligation from event_date forward.
-- We take the last event before each month_start as the effective modifier.
contract_monthly_value AS (
    SELECT
        c.contract_id,
        c.product_id,
        c.start_date,
        c.end_date,
        c.contract_type,
        c.status,
        m.month_start,
        date(m.month_start, '+1 month', '-1 day') AS month_end,
        -- Base monthly value + any cumulative upgrade/downgrade delta applied to remaining months
        c.monthly_value + COALESCE((
            SELECT SUM(e.delta_amount) / 12.0
            FROM stg_contract_events e
            WHERE e.contract_id = c.contract_id
              AND e.event_type IN ('upgrade','downgrade')
              AND e.event_date <= m.month_start
        ), 0) AS effective_monthly_value,
        -- Sum of refunds in this month
        COALESCE((
            SELECT SUM(ABS(e.delta_amount))
            FROM stg_contract_events e
            WHERE e.contract_id = c.contract_id
              AND e.event_type = 'refund'
              AND substr(e.event_date,1,7) = substr(m.month_start,1,7)
        ), 0) AS refund_amount
    FROM stg_contracts c
    CROSS JOIN months m
    -- Only include months that overlap with the contract performance period
    WHERE m.month_start <= c.end_date
      AND date(m.month_start, '+1 month', '-1 day') >= c.start_date
),

-- Step 3: Calculate recognised revenue per contract per month (with pro-ration)
recognition_detail AS (
    SELECT
        cmv.contract_id,
        cmv.product_id,
        cmv.contract_type,
        cmv.month_start,

        -- Days in this calendar month
        CAST(strftime('%d', date(cmv.month_start, '+1 month', '-1 day')) AS INTEGER) AS days_in_month,

        -- Overlap days between contract period and calendar month
        CAST(
            julianday(MIN(cmv.month_end, cmv.end_date)) -
            julianday(MAX(cmv.month_start, cmv.start_date))
            + 1
        AS INTEGER) AS overlap_days,

        cmv.effective_monthly_value,
        cmv.refund_amount,

        -- Pro-rated recognised amount for this month
        ROUND(
            cmv.effective_monthly_value *
            (
                CAST(
                    julianday(MIN(cmv.month_end, cmv.end_date)) -
                    julianday(MAX(cmv.month_start, cmv.start_date))
                    + 1
                AS REAL) /
                CAST(strftime('%d', date(cmv.month_start, '+1 month', '-1 day')) AS REAL)
            )
            - cmv.refund_amount
        , 2) AS recognised_revenue,

        -- Cash collected this month (new contracts starting in this month only)
        CASE
            WHEN substr(cmv.start_date,1,7) = substr(cmv.month_start,1,7)
            THEN ROUND(cmv.effective_monthly_value, 2)
            ELSE 0
        END AS cash_collected

    FROM contract_monthly_value cmv
    WHERE cmv.effective_monthly_value > 0
)

-- Step 4: Aggregate to monthly totals
SELECT
    rd.month_start                         AS period,
    SUM(rd.recognised_revenue)             AS recognised_revenue,
    SUM(rd.cash_collected)                 AS cash_collected,
    SUM(rd.cash_collected)
        - SUM(rd.recognised_revenue)       AS deferred_revenue_added,
    COUNT(DISTINCT rd.contract_id)         AS active_contracts,
    SUM(CASE WHEN rd.contract_type='annual' THEN rd.recognised_revenue ELSE 0 END)
                                           AS annual_recognised,
    SUM(CASE WHEN rd.contract_type='monthly' THEN rd.recognised_revenue ELSE 0 END)
                                           AS monthly_recognised
FROM recognition_detail rd
GROUP BY rd.month_start
ORDER BY rd.month_start;
