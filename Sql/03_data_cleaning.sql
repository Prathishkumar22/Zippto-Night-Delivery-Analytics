-- M1: Data Cleaning and Transformation

-- 1. Standardize city names
CREATE OR REPLACE FUNCTION analytics.clean_city(city_name TEXT)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
AS $$
    SELECT CASE
        WHEN LOWER(TRIM(city_name)) IN
            ('bengaluru', 'bangalore', 'blr')
            THEN 'Bengaluru'

        WHEN LOWER(TRIM(city_name)) IN
            ('mumbai', 'bombay')
            THEN 'Mumbai'

        WHEN LOWER(TRIM(city_name)) IN
            ('gurugram', 'gurgaon')
            THEN 'Gurugram'

        WHEN LOWER(TRIM(city_name)) IN
            ('hyderabad', 'hyd')
            THEN 'Hyderabad'

        ELSE NULL
    END;
$$;


CREATE OR REPLACE VIEW analytics.orders_city_cleaned AS
SELECT
    *,
    analytics.clean_city(city) AS cleaned_city
FROM staging.orders_raw;


-- Validate standardized cities
SELECT
    cleaned_city,
    COUNT(*) AS total_rows
FROM analytics.orders_city_cleaned
GROUP BY cleaned_city;


-- 2. Convert all timestamps to IST
CREATE OR REPLACE VIEW analytics.orders_time_cleaned AS
SELECT
    *,
    CASE
        WHEN created_at LIKE '%Z'
            THEN created_at::timestamptz
                 AT TIME ZONE 'Asia/Kolkata'
        ELSE created_at::timestamp
    END AS created_at_ist
FROM analytics.orders_city_cleaned;


-- 3. Remove duplicate order IDs
-- Prefer the app record over legacy POS duplicates.
CREATE OR REPLACE VIEW analytics.orders_deduplicated AS
SELECT DISTINCT ON (order_id)
    *
FROM analytics.orders_time_cleaned
ORDER BY
    order_id,
    CASE WHEN source_system = 'app' THEN 1 ELSE 2 END,
    created_at_ist,
    created_at,
    city;


-- Validate duplicate removal
SELECT
    (SELECT COUNT(*) FROM staging.orders_raw) AS before_cleaning,
    COUNT(*) AS after_cleaning,
    (SELECT COUNT(*) FROM staging.orders_raw)
        - COUNT(*) AS duplicates_removed
FROM analytics.orders_deduplicated;

-- Expected duplicates removed: 3702


-- 4. Remove test orders
CREATE OR REPLACE VIEW analytics.orders_no_test AS
SELECT *
FROM analytics.orders_deduplicated
WHERE is_test::boolean = FALSE;


-- 5. Convert text columns into appropriate data types
CREATE MATERIALIZED VIEW analytics.orders_processed AS
SELECT
    order_id,
    customer_id,
    store_id,
    rider_id,
    cleaned_city,
    created_at_ist,
    source_system,
    UPPER(TRIM(status)) AS status,
    gmv::numeric AS gmv,
    discount::numeric AS discount,
    delivery_fee::numeric AS delivery_fee,
    NULLIF(TRIM(promo_code), '') AS promo_code,
    NULLIF(promised_minutes, '')::numeric AS promised_minutes,
    NULLIF(delivered_minutes, '')::numeric AS delivered_minutes
FROM analytics.orders_no_test;


-- Create indexes for faster analysis
CREATE UNIQUE INDEX idx_processed_order_id
ON analytics.orders_processed(order_id);

CREATE INDEX idx_processed_customer
ON analytics.orders_processed(customer_id);

CREATE INDEX idx_processed_timestamp
ON analytics.orders_processed(created_at_ist);

ANALYZE analytics.orders_processed;


-- 6. Validate refund matching
WITH refunds AS (
    SELECT
        order_id AS refund_order_id,
        REGEXP_REPLACE(order_id, '-R$', '') AS original_order_id
    FROM analytics.orders_processed
    WHERE status = 'REFUNDED'
)
SELECT
    COUNT(*) AS total_refunds,
    COUNT(o.order_id) AS matched_refunds,
    COUNT(*) - COUNT(o.order_id) AS unmatched_refunds
FROM refunds r
LEFT JOIN analytics.orders_processed o
    ON r.original_order_id = o.order_id
    AND o.status = 'DELIVERED';

-- Expected: 10005 matched, 0 unmatched


-- 7. Attach negative refund records to original orders
CREATE MATERIALIZED VIEW analytics.orders_refund_adjusted AS
WITH refunds AS (
    SELECT
        REGEXP_REPLACE(order_id, '-R$', '') AS original_order_id,
        SUM(gmv) AS refund_gmv
    FROM analytics.orders_processed
    WHERE status = 'REFUNDED'
    GROUP BY 1
)
SELECT
    o.*,
    COALESCE(r.refund_gmv, 0) AS refund_gmv,
    o.gmv + COALESCE(r.refund_gmv, 0) AS net_gmv
FROM analytics.orders_processed o
LEFT JOIN refunds r
    ON o.order_id = r.original_order_id
WHERE o.status = 'DELIVERED';


CREATE UNIQUE INDEX idx_adjusted_order_id
ON analytics.orders_refund_adjusted(order_id);

CREATE INDEX idx_adjusted_customer
ON analytics.orders_refund_adjusted(customer_id);

CREATE INDEX idx_adjusted_timestamp
ON analytics.orders_refund_adjusted(created_at_ist);

ANALYZE analytics.orders_refund_adjusted;


-- 8. Final cleaning reconciliation
SELECT 'Raw rows' AS cleaning_stage, COUNT(*) AS total_rows
FROM staging.orders_raw

UNION ALL

SELECT 'After duplicate removal', COUNT(*)
FROM analytics.orders_deduplicated

UNION ALL

SELECT 'After test order removal', COUNT(*)
FROM analytics.orders_no_test

UNION ALL

SELECT 'Final delivered orders', COUNT(*)
FROM analytics.orders_refund_adjusted;


-- 9. Validate cleaned records and GMV
SELECT
    COUNT(*) AS delivered_orders,
    COUNT(*) FILTER (
        WHERE refund_gmv < 0
    ) AS refunded_orders,
    SUM(gmv) AS gross_gmv,
    SUM(refund_gmv) AS total_refunds,
    SUM(net_gmv) AS net_gmv
FROM analytics.orders_refund_adjusted;

-- Expected:
-- Delivered orders: 316981
-- Gross GMV: 179631206.20
-- Refunds: -3374553.45
-- Net GMV: 176256652.75


-- 10. Validate missing values after cleaning
SELECT
    COUNT(*) FILTER (WHERE order_id IS NULL) AS missing_order_id,
    COUNT(*) FILTER (WHERE customer_id IS NULL) AS missing_customer_id,
    COUNT(*) FILTER (WHERE store_id IS NULL) AS missing_store_id,
    COUNT(*) FILTER (WHERE rider_id IS NULL) AS missing_rider_id,
    COUNT(*) FILTER (WHERE cleaned_city IS NULL) AS missing_city,
    COUNT(*) FILTER (WHERE created_at_ist IS NULL) AS missing_timestamp,
    COUNT(*) FILTER (WHERE gmv IS NULL) AS missing_gmv,
    COUNT(*) FILTER (WHERE discount IS NULL) AS missing_discount,
    COUNT(*) FILTER (WHERE delivery_fee IS NULL) AS missing_delivery_fee,
    COUNT(*) FILTER (WHERE promised_minutes IS NULL) AS missing_promised,
    COUNT(*) FILTER (WHERE delivered_minutes IS NULL) AS missing_delivered
FROM analytics.orders_refund_adjusted;


-- 11. Validate missing promo codes
SELECT
    CASE
        WHEN promo_code IS NULL THEN 'No Promo Code'
        ELSE 'With Promo Code'
    END AS promo_status,
    COUNT(*) AS total_orders,
    COUNT(*) FILTER (WHERE discount > 0) AS discounted_orders,
    SUM(discount) AS total_discount
FROM analytics.orders_refund_adjusted
GROUP BY 1;


-- 12. Check invalid values
SELECT *
FROM analytics.orders_refund_adjusted
WHERE gmv <= 0
   OR discount < 0
   OR discount > gmv
   OR delivery_fee < 0
   OR promised_minutes <= 0
   OR delivered_minutes < 0
   OR net_gmv < 0;


-- 13. Check unmatched reference keys
SELECT
    COUNT(*) FILTER (
        WHERE c.customer_id IS NULL
    ) AS unmatched_customers,
    COUNT(*) FILTER (
        WHERE s.store_id IS NULL
    ) AS unmatched_stores,
    COUNT(*) FILTER (
        WHERE r.rider_id IS NULL
    ) AS unmatched_riders
FROM analytics.orders_refund_adjusted o
LEFT JOIN staging.customers_raw c
    ON o.customer_id = c.customer_id
LEFT JOIN staging.stores_raw s
    ON o.store_id = s.store_id
LEFT JOIN staging.riders_raw r
    ON o.rider_id = r.rider_id;