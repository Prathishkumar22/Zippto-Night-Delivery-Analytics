-- CREATE DATABASE zippto_analysis;

CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS analytics;
CREATE SCHEMA IF NOT EXISTS reporting;


-- Raw orders table
CREATE TABLE IF NOT EXISTS staging.orders_raw (
    order_id TEXT,
    customer_id TEXT,
    store_id TEXT,
    rider_id TEXT,
    city TEXT,
    created_at TEXT,
    source_system TEXT,
    status TEXT,
    gmv TEXT,
    discount TEXT,
    delivery_fee TEXT,
    promo_code TEXT,
    promised_minutes TEXT,
    delivered_minutes TEXT,
    is_test TEXT
);


-- Raw customers table
CREATE TABLE IF NOT EXISTS staging.customers_raw (
    customer_id TEXT,
    city TEXT,
    signup_date TEXT
);


-- Raw stores table
CREATE TABLE IF NOT EXISTS staging.stores_raw (
    store_id TEXT,
    city TEXT,
    night_enabled TEXT
);


-- Raw riders table
CREATE TABLE IF NOT EXISTS staging.riders_raw (
    rider_id TEXT,
    city TEXT
);


-- Experiment assignment table
CREATE TABLE IF NOT EXISTS staging.experiment_assignment_raw (
    customer_id TEXT,
    experiment_group TEXT,
    assigned_at TEXT
);


-- Rider cost table
CREATE TABLE IF NOT EXISTS staging.cost_rider_by_hour_raw (
    hour TEXT,
    rider_cost_per_order TEXT
);

-- Validate imported records
SELECT 'Orders' AS table_name, COUNT(*) AS total_rows
FROM staging.orders_raw

UNION ALL

SELECT 'Customers', COUNT(*)
FROM staging.customers_raw

UNION ALL

SELECT 'Stores', COUNT(*)
FROM staging.stores_raw

UNION ALL

SELECT 'Riders', COUNT(*)
FROM staging.riders_raw

UNION ALL

SELECT 'Experiment Assignment', COUNT(*)
FROM staging.experiment_assignment_raw

UNION ALL

SELECT 'Rider Cost', COUNT(*)
FROM staging.cost_rider_by_hour_raw;