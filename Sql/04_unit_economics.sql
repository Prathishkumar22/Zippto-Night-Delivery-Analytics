-- M2: Unit Economics Analysis

-- 1. Cost assumptions from the supplied cost sheet
CREATE OR REPLACE VIEW analytics.cost_config AS
SELECT
    0.22::numeric AS goods_margin_rate,
    7.00::numeric AS packaging_cost,
    2300.00::numeric AS night_store_cost;


-- 2. Standardize rider costs
CREATE OR REPLACE VIEW analytics.rider_cost AS
SELECT
    hour::integer AS order_hour,
    rider_cost_per_order::numeric AS rider_cost
FROM staging.cost_rider_by_hour_raw;


-- 3. Calculate net revenue
CREATE OR REPLACE VIEW analytics.orders_revenue AS
SELECT
    o.*,
    o.gmv - o.discount AS sales_after_discount,
    (o.gmv - o.discount) * c.goods_margin_rate AS goods_margin,
    (o.gmv - o.discount) * c.goods_margin_rate
        + o.delivery_fee AS net_revenue
FROM analytics.orders_refund_adjusted o
CROSS JOIN analytics.cost_config c;


-- 4. Calculate variable costs
CREATE MATERIALIZED VIEW analytics.orders_variable_cost AS
SELECT
    o.*,
    EXTRACT(HOUR FROM o.created_at_ist)::integer AS order_hour,

    CASE
        WHEN EXTRACT(HOUR FROM o.created_at_ist) < 4
            THEN 'Night'
        ELSE 'Day'
    END AS hour_band,

    r.rider_cost,
    c.packaging_cost,
    r.rider_cost + c.packaging_cost AS total_variable_cost,

    o.net_revenue - r.rider_cost - c.packaging_cost
        AS margin_before_store_cost

FROM analytics.orders_revenue o
JOIN analytics.rider_cost r
    ON EXTRACT(HOUR FROM o.created_at_ist) = r.order_hour
CROSS JOIN analytics.cost_config c;


CREATE UNIQUE INDEX idx_variable_order
ON analytics.orders_variable_cost(order_id);

CREATE INDEX idx_variable_store_date
ON analytics.orders_variable_cost(store_id, created_at_ist);

CREATE INDEX idx_variable_customer
ON analytics.orders_variable_cost(customer_id);

ANALYZE analytics.orders_variable_cost;


-- 5. Calculate day and night variable margin
SELECT
    hour_band,
    COUNT(*) AS total_orders,
    ROUND(SUM(net_revenue), 2) AS total_revenue,
    ROUND(SUM(rider_cost), 2) AS total_rider_cost,
    ROUND(SUM(packaging_cost), 2) AS total_packaging_cost,
    ROUND(SUM(total_variable_cost), 2) AS total_variable_cost,
    ROUND(SUM(margin_before_store_cost), 2) AS total_margin,
    ROUND(AVG(margin_before_store_cost), 2) AS margin_per_order
FROM analytics.orders_variable_cost
WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
GROUP BY hour_band;


-- 6. Create night operating calendar
CREATE OR REPLACE VIEW analytics.night_calendar AS
SELECT
    d::date AS operating_date
FROM GENERATE_SERIES(
    DATE '2026-09-28',
    DATE '2026-11-22',
    INTERVAL '1 day'
) AS d;


-- 7. Generate every scheduled store-night
-- Includes store-nights with zero orders.
CREATE OR REPLACE VIEW analytics.store_nights AS
SELECT
    s.store_id,
    analytics.clean_city(s.city) AS city,
    d.operating_date,
    c.night_store_cost
FROM staging.stores_raw s
CROSS JOIN analytics.night_calendar d
CROSS JOIN analytics.cost_config c
WHERE s.night_enabled::boolean = TRUE;


-- 8. Fixed operating cost by city
SELECT
    city,
    COUNT(DISTINCT store_id) AS night_enabled_stores,
    COUNT(DISTINCT operating_date) AS operating_days,
    COUNT(*) AS store_nights,
    SUM(night_store_cost) AS total_store_cost
FROM analytics.store_nights
GROUP BY city;


-- 9. Store-night performance
CREATE MATERIALIZED VIEW analytics.store_night_performance AS
WITH night_orders AS (
    SELECT
        store_id,
        created_at_ist::date AS operating_date,
        COUNT(*) AS total_orders,
        SUM(net_revenue) AS total_net_revenue,
        SUM(margin_before_store_cost) AS variable_margin
    FROM analytics.orders_variable_cost
    WHERE hour_band = 'Night'
      AND created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
    GROUP BY store_id, created_at_ist::date
)
SELECT
    s.*,
    COALESCE(o.total_orders, 0) AS total_orders,
    COALESCE(o.total_net_revenue, 0) AS total_net_revenue,
    COALESCE(o.variable_margin, 0) AS variable_margin,
    COALESCE(o.variable_margin, 0) - s.night_store_cost
        AS contribution_margin
FROM analytics.store_nights s
LEFT JOIN night_orders o
    ON s.store_id = o.store_id
    AND s.operating_date = o.operating_date;


CREATE UNIQUE INDEX idx_store_night
ON analytics.store_night_performance(store_id, operating_date);


-- 10. Check store-nights with no orders
SELECT
    city,
    COUNT(*) AS scheduled_store_nights,
    COUNT(*) FILTER (
        WHERE total_orders > 0
    ) AS active_store_nights,
    COUNT(*) FILTER (
        WHERE total_orders = 0
    ) AS zero_order_store_nights,
    SUM(night_store_cost) FILTER (
        WHERE total_orders = 0
    ) AS zero_order_store_cost
FROM analytics.store_night_performance
GROUP BY city;


-- 11. Allocate store cost to individual night orders
CREATE MATERIALIZED VIEW analytics.orders_contribution_margin AS
SELECT
    o.*,

    CASE
        WHEN o.hour_band = 'Night'
            THEN s.night_store_cost / NULLIF(s.total_orders, 0)
        ELSE 0
    END AS allocated_store_cost,

    o.margin_before_store_cost -
    CASE
        WHEN o.hour_band = 'Night'
            THEN s.night_store_cost / NULLIF(s.total_orders, 0)
        ELSE 0
    END AS contribution_margin

FROM analytics.orders_variable_cost o
LEFT JOIN analytics.store_night_performance s
    ON o.store_id = s.store_id
    AND o.created_at_ist::date = s.operating_date
    AND o.hour_band = 'Night'
WHERE o.created_at_ist >= TIMESTAMP '2026-09-28 00:00:00';


CREATE UNIQUE INDEX idx_cm_order
ON analytics.orders_contribution_margin(order_id);

CREATE INDEX idx_cm_customer
ON analytics.orders_contribution_margin(customer_id);

ANALYZE analytics.orders_contribution_margin;


-- 12. Unit economics by city and hour band
-- Fixed costs include ALL scheduled store-nights.

CREATE OR REPLACE VIEW analytics.unit_economics_by_city_band AS
WITH order_metrics AS (
    SELECT
        cleaned_city AS city,
        hour_band,
        COUNT(*) AS total_orders,
        SUM(gmv) AS gross_gmv,
        SUM(net_gmv) AS net_gmv,
        SUM(net_revenue) AS total_net_revenue,
        SUM(rider_cost) AS total_rider_cost,
        SUM(packaging_cost) AS total_packaging_cost,
        SUM(margin_before_store_cost) AS variable_margin
    FROM analytics.orders_variable_cost
    WHERE created_at_ist >= TIMESTAMP '2026-09-28 00:00:00'
    GROUP BY cleaned_city, hour_band
),
fixed_costs AS (
    SELECT
        city,
        'Night'::text AS hour_band,
        SUM(night_store_cost) AS total_store_cost
    FROM analytics.store_nights
    GROUP BY city
)
SELECT
    COALESCE(o.city, f.city) AS city,
    COALESCE(o.hour_band, f.hour_band) AS hour_band,
    COALESCE(o.total_orders, 0) AS total_orders,
    COALESCE(o.gross_gmv, 0) AS gross_gmv,
    COALESCE(o.net_gmv, 0) AS net_gmv,
    COALESCE(o.total_net_revenue, 0) AS total_net_revenue,
    COALESCE(o.total_rider_cost, 0) AS total_rider_cost,
    COALESCE(o.total_packaging_cost, 0) AS total_packaging_cost,
    COALESCE(o.variable_margin, 0) AS variable_margin,
    COALESCE(f.total_store_cost, 0) AS total_store_cost,

    COALESCE(o.variable_margin, 0)
        - COALESCE(f.total_store_cost, 0)
        AS total_contribution_margin

FROM order_metrics o
FULL JOIN fixed_costs f
    ON o.city = f.city
    AND o.hour_band = f.hour_band;


-- 13. Contribution margin per order by city
SELECT
    city,
    hour_band,
    total_orders,
    ROUND(gross_gmv, 2) AS gross_gmv,
    ROUND(net_gmv, 2) AS net_gmv,

    ROUND(total_net_revenue / NULLIF(total_orders, 0), 2)
        AS revenue_per_order,

    ROUND(total_rider_cost / NULLIF(total_orders, 0), 2)
        AS rider_cost_per_order,

    ROUND(total_packaging_cost / NULLIF(total_orders, 0), 2)
        AS packaging_cost_per_order,

    ROUND(total_store_cost / NULLIF(total_orders, 0), 2)
        AS store_cost_per_order,

    ROUND(total_contribution_margin, 2)
        AS total_contribution_margin,

    ROUND(total_contribution_margin / NULLIF(total_orders, 0), 2)
        AS contribution_margin_per_order

FROM analytics.unit_economics_by_city_band
ORDER BY city, hour_band;


-- 14. Break-even analysis
WITH break_even AS (
    SELECT
        city,
        total_orders AS actual_orders,
        variable_margin / NULLIF(total_orders, 0)
            AS variable_margin_per_order,
        total_store_cost,
        CEIL(
            total_store_cost /
            NULLIF(
                variable_margin / NULLIF(total_orders, 0),
                0
            )
        ) AS break_even_orders
    FROM analytics.unit_economics_by_city_band
    WHERE hour_band = 'Night'
      AND variable_margin > 0
)
SELECT
    city,
    actual_orders,
    ROUND(variable_margin_per_order, 2) AS margin_before_fixed_cost,
    total_store_cost,
    break_even_orders,
    break_even_orders - actual_orders AS additional_orders_required,

    ROUND(
        100.0 * (break_even_orders - actual_orders)
        / NULLIF(actual_orders, 0),
        2
    ) AS required_growth_pct
FROM break_even
ORDER BY required_growth_pct DESC;


-- 15. Refund-adjusted contribution margin sensitivity
SELECT
    hour_band,
    ROUND(SUM(contribution_margin), 2) AS base_margin,
    ROUND(SUM(-refund_gmv * 0.22), 2) AS refund_margin_impact,
    ROUND(SUM(contribution_margin + refund_gmv * 0.22), 2)
        AS refund_adjusted_margin
FROM analytics.orders_contribution_margin
GROUP BY hour_band;

-- Base contribution margin follows the original cost model.
-- Refund-adjusted contribution margin is a sensitivity analysis.