-- M3: Answers to the 12 Business Questions

-- Q1. Total delivered orders after cleaning (all 16 weeks)
SELECT
    COUNT(*) AS delivered_orders
FROM analytics.orders_refund_adjusted;

-- Answer: 316981


-- Q2. Net GMV by city since launch, ranked
SELECT
    cleaned_city AS city,
    COUNT(*) AS total_orders,
    ROUND(SUM(gmv), 2) AS gross_gmv,
    ROUND(SUM(-refund_gmv), 2) AS refunded_gmv,
    ROUND(SUM(net_gmv), 2) AS net_gmv,
    RANK() OVER (ORDER BY SUM(net_gmv) DESC) AS city_rank
FROM analytics.orders_refund_adjusted
WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
GROUP BY cleaned_city
ORDER BY city_rank;

-- Bengaluru: 32123771.74
-- Mumbai:    29164027.49
-- Gurugram:  17017372.66
-- Hyderabad: 16815852.52


-- Q3. Percentage of night orders since launch
SELECT
    COUNT(*) AS total_orders,
    COUNT(*) FILTER (
        WHERE hour_band = 'Night'
    ) AS night_orders,

    ROUND(
        100.0 * COUNT(*) FILTER (WHERE hour_band = 'Night')
        / NULLIF(COUNT(*), 0),
        2
    ) AS night_order_share

FROM analytics.orders_variable_cost
WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00';

-- Answer: 16.89%


-- Q4. Average order value by hour band
SELECT
    hour_band,
    COUNT(*) AS total_orders,
    ROUND(SUM(gmv), 2) AS total_gmv,
    ROUND(AVG(gmv), 2) AS average_order_value
FROM analytics.orders_variable_cost
WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
GROUP BY hour_band;

-- Day: Rs.575.30
-- Night: Rs.475.08


-- Q5. On-time delivery percentage
SELECT
    hour_band,
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE delivered_minutes <= promised_minutes
    ) AS on_time_orders,

    COUNT(*) FILTER (
        WHERE delivered_minutes > promised_minutes
    ) AS late_orders,

    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE delivered_minutes <= promised_minutes
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS on_time_percentage

FROM analytics.orders_variable_cost
WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
GROUP BY hour_band;

-- Day: 66.58%
-- Night: 80.31%


-- Q6. Contribution margin per order
-- Includes the cost of store-nights with no orders.
SELECT
    hour_band,
    SUM(total_orders) AS total_orders,
    ROUND(SUM(total_net_revenue), 2) AS total_net_revenue,
    ROUND(SUM(total_rider_cost), 2) AS total_rider_cost,
    ROUND(SUM(total_packaging_cost), 2) AS total_packaging_cost,
    ROUND(SUM(total_store_cost), 2) AS total_store_cost,
    ROUND(SUM(total_contribution_margin), 2)
        AS total_contribution_margin,

    ROUND(
        SUM(total_contribution_margin)
        / NULLIF(SUM(total_orders), 0),
        2
    ) AS contribution_margin_per_order

FROM analytics.unit_economics_by_city_band
GROUP BY hour_band;

-- Day: Rs.97.17
-- Night: -Rs.21.52


-- Q7. City with the most negative night contribution margin
SELECT
    city,
    total_orders AS night_orders,

    ROUND(
        total_contribution_margin / NULLIF(total_orders, 0),
        2
    ) AS contribution_margin_per_order,

    RANK() OVER (
        ORDER BY total_contribution_margin
            / NULLIF(total_orders, 0)
    ) AS loss_rank

FROM analytics.unit_economics_by_city_band
WHERE hour_band = 'Night'
  AND total_orders > 0
ORDER BY loss_rank;

-- Answer: Hyderabad (-Rs.52.14 per night order)


-- Q8. Night repeat rate
WITH customer_orders AS (
    SELECT
        customer_id,
        COUNT(*) AS night_orders
    FROM analytics.orders_variable_cost
    WHERE hour_band = 'Night'
      AND created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
    GROUP BY customer_id
)
SELECT
    COUNT(*) AS total_night_customers,

    COUNT(*) FILTER (
        WHERE night_orders = 1
    ) AS one_time_customers,

    COUNT(*) FILTER (
        WHERE night_orders >= 2
    ) AS repeat_customers,

    ROUND(
        100.0 * COUNT(*) FILTER (WHERE night_orders >= 2)
        / NULLIF(COUNT(*), 0),
        2
    ) AS repeat_rate_percentage,

    ROUND(AVG(night_orders), 2) AS avg_orders_per_customer,
    SUM(night_orders) AS total_night_orders

FROM customer_orders;

-- Answer: 85.72%


-- Q9. Refunded GMV as a percentage of gross GMV
SELECT
    hour_band,
    COUNT(*) AS total_orders,

    COUNT(*) FILTER (
        WHERE refund_gmv < 0
    ) AS refunded_orders,

    ROUND(SUM(gmv), 2) AS gross_gmv,
    ROUND(SUM(-refund_gmv), 2) AS total_refunded_gmv,
    ROUND(SUM(net_gmv), 2) AS net_gmv,

    ROUND(
        100.0 * SUM(-refund_gmv)
        / NULLIF(SUM(gmv), 0),
        2
    ) AS refund_rate_percentage

FROM analytics.orders_variable_cost
WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
GROUP BY hour_band;

-- Day: 1.81%
-- Night: 2.72%


-- Q10. Number of duplicate order rows removed
SELECT
    (SELECT COUNT(*) FROM staging.orders_raw)
    -
    (SELECT COUNT(*) FROM analytics.orders_deduplicated)
        AS duplicates_removed;

-- Answer: 3702


-- Q11. Number of raw rows with UTC timestamps
SELECT
    COUNT(*) AS utc_timestamp_rows
FROM staging.orders_raw
WHERE created_at LIKE '%Z';

-- Answer: 102224


-- Q12. Experiment: night orders per assigned user
WITH group_metrics AS (
    SELECT
        e.experiment_group,
        COUNT(DISTINCT e.customer_id) AS assigned_users,
        COUNT(DISTINCT o.customer_id) AS active_night_users,
        COUNT(o.order_id) AS total_night_orders,

        COUNT(o.order_id)::numeric
            / NULLIF(COUNT(DISTINCT e.customer_id), 0)
            AS orders_per_assigned_user

    FROM staging.experiment_assignment_raw e
    LEFT JOIN analytics.orders_variable_cost o
        ON e.customer_id = o.customer_id
        AND o.hour_band = 'Night'
        AND o.created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
    GROUP BY e.experiment_group
)
SELECT
    experiment_group,
    assigned_users,
    active_night_users,
    assigned_users - active_night_users AS inactive_night_users,
    total_night_orders,
    ROUND(orders_per_assigned_user, 4) AS orders_per_assigned_user
FROM group_metrics;


-- Calculate percentage lift
WITH group_rates AS (
    SELECT
        e.experiment_group,
        COUNT(o.order_id)::numeric
            / NULLIF(COUNT(DISTINCT e.customer_id), 0) AS order_rate
    FROM staging.experiment_assignment_raw e
    LEFT JOIN analytics.orders_variable_cost o
        ON e.customer_id = o.customer_id
        AND o.hour_band = 'Night'
        AND o.created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
    GROUP BY e.experiment_group
),
rates AS (
    SELECT
        MAX(order_rate) FILTER (
            WHERE experiment_group = 'control'
        ) AS control_rate,
        MAX(order_rate) FILTER (
            WHERE experiment_group = 'free_delivery'
        ) AS treatment_rate
    FROM group_rates
)
SELECT
    ROUND(control_rate, 4) AS control_rate,
    ROUND(treatment_rate, 4) AS free_delivery_rate,
    ROUND(treatment_rate - control_rate, 4) AS absolute_difference,

    ROUND(
        100.0 * (treatment_rate - control_rate)
        / NULLIF(control_rate, 0),
        2
    ) AS percentage_lift

FROM rates;

-- Control: 0.6501
-- Free delivery: 0.7467
-- Lift: 14.85%