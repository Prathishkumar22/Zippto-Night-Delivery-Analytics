-- M5: Power BI Reporting Views
-- Star Schema Data Model


-- 1. Fact orders
CREATE OR REPLACE VIEW reporting.fact_orders AS
SELECT
    o.order_id,
    o.customer_id,
    o.store_id,
    o.rider_id,
    o.cleaned_city AS city,
    o.created_at_ist AS order_timestamp,
    o.created_at_ist::date AS order_date,
    o.order_hour,
    o.hour_band,

    CASE
        WHEN o.created_at_ist >= TIMESTAMP '2026-09-28'
            THEN 'Post-Launch'
        ELSE 'Pre-Launch'
    END AS launch_period,

    o.gmv AS gross_gmv,
    o.discount,
    o.delivery_fee,
    -o.refund_gmv AS refunded_gmv,
    o.net_gmv,

    o.sales_after_discount,
    o.goods_margin,
    o.net_revenue,
    o.rider_cost,
    o.packaging_cost,
    o.total_variable_cost,
    o.margin_before_store_cost,
    c.allocated_store_cost,
    c.contribution_margin,

    o.promised_minutes,
    o.delivered_minutes,

    CASE
        WHEN o.delivered_minutes <= o.promised_minutes THEN 1
        ELSE 0
    END AS is_on_time,

    CASE
        WHEN o.refund_gmv < 0 THEN 1
        ELSE 0
    END AS is_refunded,

    o.promo_code

FROM analytics.orders_variable_cost o
LEFT JOIN analytics.orders_contribution_margin c
    ON o.order_id = c.order_id;


-- 2. Customer dimension
CREATE OR REPLACE VIEW reporting.dim_customers AS
SELECT
    c.customer_id,
    analytics.clean_city(c.city) AS customer_city,
    c.signup_date::date AS signup_date,
    e.experiment_group,
    e.assigned_at::date AS assigned_date
FROM staging.customers_raw c
LEFT JOIN staging.experiment_assignment_raw e
    ON c.customer_id = e.customer_id;


-- 3. Store dimension
CREATE OR REPLACE VIEW reporting.dim_stores AS
SELECT
    store_id,
    analytics.clean_city(city) AS store_city,
    night_enabled::boolean AS night_enabled
FROM staging.stores_raw;


-- 4. Rider dimension
CREATE OR REPLACE VIEW reporting.dim_riders AS
SELECT
    rider_id,
    analytics.clean_city(city) AS rider_city
FROM staging.riders_raw;


-- 5. Date dimension
CREATE OR REPLACE VIEW reporting.dim_date AS
WITH dates AS (
    SELECT d::date AS date
    FROM GENERATE_SERIES(
        DATE '2026-08-03',
        DATE '2026-11-22',
        INTERVAL '1 day'
    ) AS d
)
SELECT
    date,
    EXTRACT(YEAR FROM date)::integer AS year,
    EXTRACT(MONTH FROM date)::integer AS month_number,
    TO_CHAR(date, 'FMMonth') AS month_name,
    EXTRACT(DAY FROM date)::integer AS day,
    TO_CHAR(date, 'FMDay') AS day_name,
    EXTRACT(ISODOW FROM date)::integer AS day_number,

    1 + ((date - DATE '2026-08-03') / 7)
        AS dataset_week,

    CASE
        WHEN date >= DATE '2026-09-28'
            THEN 1 + ((date - DATE '2026-09-28') / 7)
        ELSE NULL
    END AS experiment_week,

    CASE
        WHEN date >= DATE '2026-09-28'
            THEN 'Post-Launch'
        ELSE 'Pre-Launch'
    END AS launch_period

FROM dates;


-- 6. Hour dimension
CREATE OR REPLACE VIEW reporting.dim_hour AS
SELECT
    order_hour,

    LPAD(order_hour::text, 2, '0') || ':00'
        AS hour_label,

    CASE
        WHEN order_hour BETWEEN 0 AND 3 THEN 'Night'
        ELSE 'Day'
    END AS hour_band,

    rider_cost

FROM analytics.rider_cost;


-- 7. Store-night reporting view
-- Retains operating costs even for nights with zero orders.

CREATE OR REPLACE VIEW reporting.fact_store_nights AS
SELECT
    store_id,
    city,
    operating_date AS date,
    total_orders,
    total_net_revenue,
    night_store_cost,
    variable_margin,
    contribution_margin
FROM analytics.store_night_performance;


-- 8. Validate the final fact table
SELECT
    COUNT(*) AS total_orders,
    COUNT(DISTINCT order_id) AS unique_orders,
    COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_orders,
    MIN(order_date) AS first_order_date,
    MAX(order_date) AS last_order_date,
    ROUND(SUM(gross_gmv), 2) AS total_gross_gmv,
    ROUND(SUM(refunded_gmv), 2) AS total_refunded_gmv,
    ROUND(SUM(net_gmv), 2) AS total_net_gmv
FROM reporting.fact_orders;

-- Expected total orders: 316981
-- Duplicate orders: 0


-- 9. Validate post-launch KPIs
SELECT
    hour_band,
    COUNT(*) AS total_orders,
    ROUND(SUM(gross_gmv), 2) AS gross_gmv,
    ROUND(AVG(gross_gmv), 2) AS average_order_value,
    ROUND(100.0 * AVG(is_on_time), 2) AS on_time_percentage,
    ROUND(SUM(contribution_margin), 2)
        AS total_contribution_margin,
    ROUND(AVG(contribution_margin), 2)
        AS contribution_margin_per_order
FROM reporting.fact_orders
WHERE launch_period = 'Post-Launch'
GROUP BY hour_band;


-- 10. Validate dimension records
SELECT 'Fact Orders' AS table_name, COUNT(*) AS total_rows
FROM reporting.fact_orders

UNION ALL

SELECT 'Dim Customers', COUNT(*)
FROM reporting.dim_customers

UNION ALL

SELECT 'Dim Stores', COUNT(*)
FROM reporting.dim_stores

UNION ALL

SELECT 'Dim Riders', COUNT(*)
FROM reporting.dim_riders

UNION ALL

SELECT 'Dim Date', COUNT(*)
FROM reporting.dim_date

UNION ALL

SELECT 'Dim Hour', COUNT(*)
FROM reporting.dim_hour;

-- power bi reporting views for star schema data model created successfully