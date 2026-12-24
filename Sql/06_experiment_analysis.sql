-- M4: A/B Experiment Analysis

-- 1. Experiment assignment distribution
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,

    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (),
        2
    ) AS assignment_percentage

FROM staging.experiment_assignment_raw
GROUP BY experiment_group;


-- 2. Sample Ratio Mismatch check
WITH assignment AS (
    SELECT
        experiment_group,
        COUNT(*) AS observed_users
    FROM staging.experiment_assignment_raw
    GROUP BY experiment_group
),
expected AS (
    SELECT SUM(observed_users) / 2.0 AS expected_users
    FROM assignment
)
SELECT
    experiment_group,
    observed_users,
    expected_users,
    observed_users - expected_users AS difference,

    ROUND(
        POWER(observed_users - expected_users, 2)
        / expected_users,
        4
    ) AS chi_square_component

FROM assignment
CROSS JOIN expected;

-- Total chi-square: 0.9147
-- P-value from Python: 0.3389


-- 3. Randomization balance by city
SELECT
    analytics.clean_city(c.city) AS city,
    e.experiment_group,
    COUNT(*) AS total_users,

    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (
            PARTITION BY e.experiment_group
        ),
        2
    ) AS group_city_percentage,

    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (
            PARTITION BY analytics.clean_city(c.city)
        ),
        2
    ) AS city_assignment_percentage

FROM staging.experiment_assignment_raw e
JOIN staging.customers_raw c
    ON e.customer_id = c.customer_id
GROUP BY 1, 2
ORDER BY 1, 2;


-- 4. Validate experiment assignment dates
SELECT
    experiment_group,
    COUNT(*) AS total_users,
    COUNT(DISTINCT assigned_at) AS unique_timestamps,
    MIN(assigned_at::date) AS earliest_assignment,
    MAX(assigned_at::date) AS latest_assignment,
    COUNT(*) FILTER (
        WHERE assigned_at IS NULL
    ) AS missing_assignments
FROM staging.experiment_assignment_raw
GROUP BY experiment_group;


-- 5. Customer-level dataset for randomization analysis
CREATE OR REPLACE VIEW analytics.experiment_customers AS
SELECT
    e.customer_id,
    e.experiment_group,
    analytics.clean_city(c.city) AS city,
    c.signup_date::date AS signup_date
FROM staging.experiment_assignment_raw e
JOIN staging.customers_raw c
    ON e.customer_id = c.customer_id;


-- Export as experiment_customers.csv
SELECT *
FROM analytics.experiment_customers
ORDER BY customer_id;


-- 6. Customer tenure balance
SELECT
    experiment_group,
    COUNT(*) AS total_users,

    ROUND(
        AVG(DATE '2026-09-28' - signup_date),
        2
    ) AS mean_tenure,

    PERCENTILE_CONT(0.5) WITHIN GROUP (
        ORDER BY DATE '2026-09-28' - signup_date
    ) AS median_tenure,

    ROUND(
        STDDEV_SAMP(DATE '2026-09-28' - signup_date),
        2
    ) AS std_dev

FROM analytics.experiment_customers
GROUP BY experiment_group;


-- 7. Pre-launch customer behaviour
CREATE OR REPLACE VIEW analytics.experiment_pre_launch AS
SELECT
    e.customer_id,
    e.experiment_group,
    COUNT(o.order_id) AS pre_launch_orders,
    COALESCE(SUM(o.gmv), 0) AS pre_launch_gmv,
    COALESCE(SUM(o.net_gmv), 0) AS pre_launch_net_gmv,
    AVG(o.gmv) AS pre_launch_aov,

    CASE
        WHEN COUNT(o.order_id) > 0 THEN 1
        ELSE 0
    END AS pre_launch_active

FROM staging.experiment_assignment_raw e
LEFT JOIN analytics.orders_refund_adjusted o
    ON e.customer_id = o.customer_id
    AND o.created_at_ist >= TIMESTAMP '2026-08-03'
    AND o.created_at_ist < TIMESTAMP '2026-09-28'
GROUP BY e.customer_id, e.experiment_group;


-- Export as experiment_pre_launch.csv
SELECT *
FROM analytics.experiment_pre_launch
ORDER BY customer_id;


-- 8. Pre-launch group comparison
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,
    ROUND(100.0 * AVG(pre_launch_active), 4) AS conversion_rate,
    ROUND(AVG(pre_launch_orders), 4) AS orders_per_assigned_user,
    ROUND(AVG(pre_launch_gmv), 4) AS gmv_per_assigned_user,

    ROUND(
        SUM(pre_launch_gmv)
        / NULLIF(SUM(pre_launch_orders), 0),
        4
    ) AS average_order_value

FROM analytics.experiment_pre_launch
GROUP BY experiment_group;


-- 9. Post-launch customer-level night order dataset
-- LEFT JOIN retains all assigned users,
-- including customers who placed zero orders.

CREATE OR REPLACE VIEW analytics.experiment_post_launch AS
SELECT
    e.customer_id,
    e.experiment_group,
    COUNT(o.order_id) AS night_orders,

    CASE
        WHEN COUNT(o.order_id) > 0 THEN 1
        ELSE 0
    END AS night_active,

    COALESCE(SUM(o.gmv), 0) AS night_gmv,
    COALESCE(SUM(o.net_gmv), 0) AS night_net_gmv,
    COALESCE(SUM(o.discount), 0) AS total_discount,
    COALESCE(SUM(o.delivery_fee), 0) AS total_delivery_fee,
    COALESCE(SUM(o.net_revenue), 0) AS total_net_revenue,
    COALESCE(SUM(o.rider_cost), 0) AS total_rider_cost,
    COALESCE(SUM(o.packaging_cost), 0) AS total_packaging_cost,
    COALESCE(SUM(o.allocated_store_cost), 0) AS total_store_cost,

    COALESCE(SUM(o.margin_before_store_cost), 0)
        AS margin_before_store_cost,

    COALESCE(SUM(o.contribution_margin), 0)
        AS total_contribution_margin

FROM staging.experiment_assignment_raw e
LEFT JOIN analytics.orders_contribution_margin o
    ON e.customer_id = o.customer_id
    AND o.hour_band = 'Night'
GROUP BY e.customer_id, e.experiment_group;


-- Export as experiment_post_launch.csv
SELECT *
FROM analytics.experiment_post_launch
ORDER BY customer_id;


-- 10. Experiment dataset validation
SELECT
    COUNT(*) AS assigned_users,
    COUNT(DISTINCT customer_id) AS unique_users,
    SUM(night_orders) AS total_night_orders,
    SUM(night_active) AS active_night_users,
    ROUND(SUM(night_gmv), 2) AS total_night_gmv,
    ROUND(SUM(total_store_cost), 2) AS total_store_cost,
    ROUND(SUM(total_contribution_margin), 2)
        AS total_contribution_margin
FROM analytics.experiment_post_launch;


-- 11. Conversion and frequency analysis
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,
    SUM(night_active) AS active_users,
    SUM(night_orders) AS total_orders,
    ROUND(100.0 * AVG(night_active), 4) AS conversion_rate,
    ROUND(AVG(night_orders), 4) AS orders_per_assigned_user,

    ROUND(
        SUM(night_orders)::numeric
        / NULLIF(SUM(night_active), 0),
        4
    ) AS orders_per_active_user,

    ROUND(
        100.0 * COUNT(*) FILTER (WHERE night_orders >= 2)
        / NULLIF(SUM(night_active), 0),
        4
    ) AS repeat_rate

FROM analytics.experiment_post_launch
GROUP BY experiment_group;


-- 12. AOV analysis
SELECT
    experiment_group,

    ROUND(
        SUM(night_gmv) / NULLIF(SUM(night_orders), 0),
        4
    ) AS gross_aov,

    ROUND(
        SUM(night_net_gmv) / NULLIF(SUM(night_orders), 0),
        4
    ) AS net_aov,

    ROUND(AVG(night_gmv), 4) AS gmv_per_assigned_user,

    ROUND(
        SUM(total_delivery_fee)
        / NULLIF(SUM(night_orders), 0),
        4
    ) AS delivery_fee_per_order,

    ROUND(
        SUM(total_discount) / NULLIF(SUM(night_orders), 0),
        4
    ) AS discount_per_order

FROM analytics.experiment_post_launch
GROUP BY experiment_group;


-- 13. Contribution margin comparison
SELECT
    experiment_group,

    ROUND(
        SUM(total_net_revenue)
        / NULLIF(SUM(night_orders), 0),
        4
    ) AS revenue_per_order,

    ROUND(
        SUM(margin_before_store_cost)
        / NULLIF(SUM(night_orders), 0),
        4
    ) AS variable_margin_per_order,

    ROUND(
        SUM(total_store_cost)
        / NULLIF(SUM(night_orders), 0),
        4
    ) AS store_cost_per_order,

    ROUND(
        SUM(total_contribution_margin)
        / NULLIF(SUM(night_orders), 0),
        4
    ) AS contribution_margin_per_order,

    ROUND(AVG(total_contribution_margin), 4)
        AS contribution_margin_per_assigned_user,

    ROUND(AVG(margin_before_store_cost), 4)
        AS variable_margin_per_assigned_user

FROM analytics.experiment_post_launch
GROUP BY experiment_group;


-- 14. Weekly customer-level dataset for novelty analysis
CREATE OR REPLACE VIEW analytics.experiment_weekly AS
WITH weeks AS (
    SELECT GENERATE_SERIES(1, 8) AS week_number
),
weekly_orders AS (
    SELECT
        customer_id,
        1 + (
            (created_at_ist::date - DATE '2026-09-28') / 7
        ) AS week_number,

        COUNT(*) AS night_orders,
        SUM(gmv) AS night_gmv,
        SUM(net_gmv) AS night_net_gmv,
        SUM(margin_before_store_cost) AS variable_margin,
        SUM(contribution_margin) AS contribution_margin

    FROM analytics.orders_contribution_margin
    WHERE hour_band = 'Night'
      AND created_at_ist < TIMESTAMP '2026-11-23'
    GROUP BY 1, 2
)
SELECT
    e.customer_id,
    e.experiment_group,
    w.week_number,
    COALESCE(o.night_orders, 0) AS night_orders,

    CASE
        WHEN COALESCE(o.night_orders, 0) > 0 THEN 1
        ELSE 0
    END AS night_active,

    COALESCE(o.night_gmv, 0) AS night_gmv,
    COALESCE(o.night_net_gmv, 0) AS night_net_gmv,
    COALESCE(o.variable_margin, 0) AS variable_margin,
    COALESCE(o.contribution_margin, 0) AS contribution_margin

FROM staging.experiment_assignment_raw e
CROSS JOIN weeks w
LEFT JOIN weekly_orders o
    ON e.customer_id = o.customer_id
    AND w.week_number = o.week_number;


-- Export as experiment_weekly.csv
SELECT *
FROM analytics.experiment_weekly
ORDER BY customer_id, week_number;


-- 15. Weekly dataset validation
SELECT
    week_number,
    COUNT(*) AS assigned_users,
    SUM(night_orders) AS total_night_orders
FROM analytics.experiment_weekly
GROUP BY week_number
ORDER BY week_number;

-- Expected: 42000 records per week
-- Total: 336000 customer-week records


-- 16. Weekly novelty effect
WITH weekly_rates AS (
    SELECT
        week_number,

        AVG(night_orders) FILTER (
            WHERE experiment_group = 'control'
        ) AS control_rate,

        AVG(night_orders) FILTER (
            WHERE experiment_group = 'free_delivery'
        ) AS treatment_rate

    FROM analytics.experiment_weekly
    GROUP BY week_number
)
SELECT
    week_number,
    ROUND(control_rate, 4) AS control,
    ROUND(treatment_rate, 4) AS free_delivery,
    ROUND(treatment_rate - control_rate, 4)
        AS absolute_difference,

    ROUND(
        100.0 * (treatment_rate - control_rate)
        / NULLIF(control_rate, 0),
        4
    ) AS relative_lift_pct

FROM weekly_rates
ORDER BY week_number;


-- 17. Early vs late experiment comparison
WITH periods AS (
    SELECT
        customer_id,
        experiment_group,

        SUM(night_orders) FILTER (
            WHERE week_number BETWEEN 1 AND 4
        ) AS early_orders,

        SUM(night_orders) FILTER (
            WHERE week_number BETWEEN 5 AND 8
        ) AS late_orders

    FROM analytics.experiment_weekly
    GROUP BY customer_id, experiment_group
)
SELECT
    experiment_group,
    ROUND(AVG(early_orders), 4) AS early_frequency,
    ROUND(AVG(late_orders), 4) AS late_frequency,
    ROUND(AVG(late_orders - early_orders), 4)
        AS order_frequency_change
FROM periods
GROUP BY experiment_group;


-- 18. Weekly margin comparison
SELECT
    week_number,
    experiment_group,
    ROUND(AVG(variable_margin), 4)
        AS variable_margin_per_assigned_user,
    ROUND(AVG(contribution_margin), 4)
        AS contribution_margin_per_assigned_user
FROM analytics.experiment_weekly
GROUP BY week_number, experiment_group
ORDER BY week_number, experiment_group;


-- 19. Refund-adjusted experiment sensitivity
SELECT
    e.experiment_group,
    COUNT(*) AS total_orders,

    ROUND(SUM(-o.refund_gmv), 2)
        AS refunded_gmv,

    ROUND(SUM(-o.refund_gmv * 0.22), 2)
        AS refund_margin_impact,

    ROUND(
        SUM(o.margin_before_store_cost + o.refund_gmv * 0.22),
        2
    ) AS adjusted_variable_margin,

    ROUND(
        SUM(o.contribution_margin + o.refund_gmv * 0.22),
        2
    ) AS adjusted_contribution_margin,

    ROUND(
        AVG(o.contribution_margin + o.refund_gmv * 0.22),
        4
    ) AS adjusted_cm_per_order

FROM analytics.orders_contribution_margin o
JOIN staging.experiment_assignment_raw e
    ON o.customer_id = e.customer_id
WHERE o.hour_band = 'Night'
GROUP BY e.experiment_group;