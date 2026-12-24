-- M1: Data Quality Audit

-- 1. Total raw orders
SELECT COUNT(*) AS total_raw_rows
FROM staging.orders_raw;


-- 2. Duplicate order IDs
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT order_id) AS unique_orders,
    COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_rows
FROM staging.orders_raw;


-- 3. Exact duplicate rows
SELECT
    COUNT(*) - COUNT(DISTINCT o) AS exact_duplicate_rows
FROM staging.orders_raw o;


-- 4. Inspect duplicate records
SELECT *
FROM staging.orders_raw
WHERE order_id IN (
    SELECT order_id
    FROM staging.orders_raw
    GROUP BY order_id
    HAVING COUNT(*) > 1
)
ORDER BY order_id;


-- 5. Check conflicting order statuses
SELECT
    order_id,
    COUNT(*) AS total_records,
    COUNT(DISTINCT status) AS distinct_statuses
FROM staging.orders_raw
GROUP BY order_id
HAVING COUNT(DISTINCT status) > 1;


-- 6. City spelling inconsistencies
SELECT
    city,
    COUNT(*) AS total_rows
FROM staging.orders_raw
GROUP BY city
ORDER BY total_rows DESC;


-- 7. Count non-standard city names
SELECT COUNT(*) AS rows_requiring_city_cleaning
FROM staging.orders_raw
WHERE city NOT IN (
    'Bengaluru', 'Mumbai', 'Gurugram', 'Hyderabad'
);


-- 8. UTC and IST timestamp distribution
SELECT
    CASE
        WHEN created_at LIKE '%Z' THEN 'UTC'
        ELSE 'IST'
    END AS timestamp_type,
    COUNT(*) AS total_rows
FROM staging.orders_raw
GROUP BY 1;


-- 9. Effect of timezone conversion on hour bands
WITH timestamps AS (
    SELECT
        REPLACE(created_at, 'Z', '')::timestamp AS raw_time,
        created_at::timestamptz
            AT TIME ZONE 'Asia/Kolkata' AS ist_time
    FROM staging.orders_raw
    WHERE created_at LIKE '%Z'
)
SELECT
    CASE WHEN EXTRACT(HOUR FROM raw_time) < 4
        THEN 'Night' ELSE 'Day'
    END AS original_hour_band,
    CASE WHEN EXTRACT(HOUR FROM ist_time) < 4
        THEN 'Night' ELSE 'Day'
    END AS corrected_hour_band,
    COUNT(*) AS affected_rows
FROM timestamps
GROUP BY 1, 2
ORDER BY 1, 2;


-- 10. Order status distribution
SELECT
    status,
    COUNT(*) AS total_rows
FROM staging.orders_raw
GROUP BY status;


-- 11. Test orders
SELECT
    status,
    COUNT(*) AS test_orders,
    SUM(gmv::numeric) AS test_gmv
FROM staging.orders_raw
WHERE is_test::boolean = TRUE
GROUP BY status;


-- 12. Refund records
SELECT
    COUNT(*) AS refund_records,
    COUNT(*) FILTER (
        WHERE gmv::numeric < 0
    ) AS negative_gmv_rows,
    COUNT(*) FILTER (
        WHERE gmv::numeric >= 0
    ) AS non_negative_gmv_rows,
    SUM(gmv::numeric) AS total_refund_gmv
FROM staging.orders_raw
WHERE status = 'REFUNDED';


-- 13. Missing essential fields
SELECT
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(order_id), '') IS NULL
    ) AS missing_order_id,
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(customer_id), '') IS NULL
    ) AS missing_customer_id,
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(store_id), '') IS NULL
    ) AS missing_store_id,
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(rider_id), '') IS NULL
    ) AS missing_rider_id,
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(city), '') IS NULL
    ) AS missing_city,
    COUNT(*) FILTER (
        WHERE NULLIF(TRIM(created_at), '') IS NULL
    ) AS missing_timestamp
FROM staging.orders_raw;


-- 14. Invalid numeric values
SELECT *
FROM staging.orders_raw
WHERE gmv !~ '^-?[0-9]+(\.[0-9]+)?$'
   OR discount !~ '^-?[0-9]+(\.[0-9]+)?$'
   OR delivery_fee !~ '^-?[0-9]+(\.[0-9]+)?$';


-- 15. Duplicate dimension keys
SELECT 'Customers' AS table_name,
       COUNT(*) - COUNT(DISTINCT customer_id) AS duplicates
FROM staging.customers_raw

UNION ALL

SELECT 'Stores',
       COUNT(*) - COUNT(DISTINCT store_id)
FROM staging.stores_raw

UNION ALL

SELECT 'Riders',
       COUNT(*) - COUNT(DISTINCT rider_id)
FROM staging.riders_raw

UNION ALL

SELECT 'Experiment Assignment',
       COUNT(*) - COUNT(DISTINCT customer_id)
FROM staging.experiment_assignment_raw;