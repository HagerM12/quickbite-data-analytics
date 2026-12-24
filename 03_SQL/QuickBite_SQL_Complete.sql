-- QUICKBITE | COMPLETE SQL WORKFLOW | MySQL 8.0+
-- Source: p2_orders_cleaned.csv (21 columns, 14,673 orders).
-- Reconstructed import and validation workflow, not the original raw cleaning history.
-- Run in a fresh schema or use the existing prepared quickbite.orders table.
-- Optional setup/import is commented out to protect existing data.
-- Enable LOCAL INFILE only for trusted files and connections.
-- Update the CSV path before running the optional setup.

/* OPTIONAL SETUP: run only if quickbite.orders does not already exist.
CREATE DATABASE IF NOT EXISTS quickbite;
USE quickbite;
CREATE TABLE orders (
 order_id VARCHAR(20) PRIMARY KEY,
 customer_id VARCHAR(20), restaurant_id VARCHAR(20), rider_id VARCHAR(20),
 order_time DATETIME, order_month CHAR(7), order_hour TINYINT,
 promised_minutes INT, delivered_time DATETIME, delivery_minutes DECIMAL(10,2),
 is_late TINYINT, status VARCHAR(20), cancel_reason VARCHAR(100),
 items_count INT, order_value DECIMAL(12,2), discount DECIMAL(12,2),
 delivery_fee DECIMAL(12,2), net_revenue DECIMAL(12,2),
 coupon_code VARCHAR(30), payment_mode VARCHAR(20), rating DECIMAL(3,1)
);
LOAD DATA LOCAL INFILE 'C:/path/to/p2_orders_cleaned.csv'
INTO TABLE orders CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n' IGNORE 1 LINES
(@oid,@cid,@restaurant,@rider,@ot,@month,@hour,@promised,@dt,@minutes,@late,@status,@reason,@items,@value,@discount,@fee,@net,@coupon,@payment,@rating)
SET order_id=TRIM(@oid), customer_id=NULLIF(TRIM(@cid),''),
 restaurant_id=NULLIF(TRIM(@restaurant),''), rider_id=NULLIF(TRIM(@rider),''),
 order_time=NULLIF(@ot,''), order_month=NULLIF(@month,''), order_hour=NULLIF(@hour,''),
 promised_minutes=NULLIF(@promised,''), delivered_time=NULLIF(@dt,''),
 delivery_minutes=NULLIF(@minutes,''), is_late=CAST(NULLIF(@late,'') AS DECIMAL(3,1)),
 status=NULLIF(TRIM(@status),''), cancel_reason=NULLIF(TRIM(@reason),''),
 items_count=NULLIF(@items,''), order_value=NULLIF(@value,''), discount=NULLIF(@discount,''),
 delivery_fee=NULLIF(@fee,''), net_revenue=NULLIF(@net,''),
 coupon_code=NULLIF(TRIM(@coupon),''), payment_mode=NULLIF(TRIM(@payment),''),
 rating=NULLIF(TRIM(REPLACE(@rating,CHAR(13),'')),'');
SHOW WARNINGS;
-- Optional snapshot of imported prepared data (not the original raw data):
CREATE TABLE orders_import_snapshot LIKE orders;
INSERT INTO orders_import_snapshot SELECT * FROM orders;
*/

USE quickbite;
-- 0. Data quality and preparation validation (read-only)
SHOW COLUMNS FROM orders;
SELECT COUNT(*) AS total_rows, COUNT(DISTINCT order_id) AS unique_orders,
 SUM(order_id IS NULL OR TRIM(order_id)='') AS missing_order_ids,
 COUNT(*)-COUNT(DISTINCT order_id) AS duplicate_or_missing_ids
FROM orders;
SELECT status, COUNT(*) AS orders,
 SUM(rider_id IS NULL OR TRIM(rider_id)='') AS missing_rider,
 SUM(delivered_time IS NULL) AS missing_delivered_time,
 SUM(delivery_minutes IS NULL) AS missing_delivery_minutes,
 SUM(is_late IS NULL) AS missing_late_flag,
 SUM(rating IS NULL) AS missing_rating
FROM orders GROUP BY status;
SELECT
 SUM(NOT (order_month <=> DATE_FORMAT(order_time,'%Y-%m'))) AS month_mismatches,
 SUM(NOT (order_hour <=> HOUR(order_time))) AS hour_mismatches,
 SUM(CASE WHEN status='Delivered' AND delivery_minutes IS NOT NULL AND promised_minutes IS NOT NULL
 THEN NOT (is_late <=> (delivery_minutes > promised_minutes)) ELSE 0 END) AS late_flag_mismatches,
 SUM(CASE WHEN status='Delivered' AND delivered_time IS NOT NULL AND delivery_minutes IS NOT NULL
 THEN ABS(TIMESTAMPDIFF(SECOND,order_time,delivered_time)/60.0-delivery_minutes)>0.01 ELSE 0 END) AS duration_mismatches,
 SUM(CASE WHEN rating IS NOT NULL AND rating NOT BETWEEN 1 AND 5 THEN 1 ELSE 0 END) AS invalid_ratings,
 SUM(CASE WHEN status IS NULL OR status NOT IN ('Delivered','Cancelled') THEN 1 ELSE 0 END) AS unexpected_status
FROM orders;
-- Missing ratings and delivery fields are retained, not imputed.
-- New customers are first observed; monthly inactivity is not permanent churn.
-- Revenue is the dataset-defined metric, not profit. Comparisons are observational.

-- 1. Dataset and Business Overview

SELECT
    COUNT(*) AS total_orders,
    COUNT(DISTINCT customer_id) AS total_customers,
    COUNT(DISTINCT restaurant_id) AS total_restaurants,
    COUNT(DISTINCT rider_id) AS total_riders,
    MIN(order_time) AS first_order_date,
    MAX(order_time) AS last_order_date
FROM orders;

-- 2. Order Performance Analysis

SELECT
    status,
    COUNT(*) AS total_orders,
    ROUND(
        COUNT(*) * 100.0 /
        (SELECT COUNT(*) FROM orders), 2
    ) AS percentage
FROM orders
GROUP BY status
ORDER BY total_orders DESC;

-- 3. Revenue and Financial Performance
-- 3.1 Financial Breakdown by Order Status

SELECT
    status,
    COUNT(*) AS total_orders,
    SUM(order_value) AS total_order_value,
    SUM(discount) AS total_discount,
    SUM(delivery_fee) AS total_delivery_fee,
    SUM(net_revenue) AS total_net_revenue,
    ROUND(AVG(order_value), 2) AS avg_order_value
FROM orders
GROUP BY status;

-- 3.2 Revenue Calculation Validation

SELECT
    status,
    COUNT(*) AS total_orders,
    SUM(
        CASE
            WHEN net_revenue <=>
                CASE
                    WHEN status = 'Delivered'
                    THEN order_value - discount + delivery_fee
                    WHEN status = 'Cancelled'
                    THEN 0
                END
            THEN 0
            ELSE 1
        END
    ) AS revenue_mismatch
FROM orders
GROUP BY status;

-- 3.3 Financial KPI Calculation

SELECT
    COUNT(*) AS delivered_orders,

    SUM(order_value) AS gross_order_value,

    SUM(net_revenue) AS total_net_revenue,

    ROUND(AVG(order_value), 2)
        AS average_order_value,

    ROUND(AVG(net_revenue), 2)
        AS avg_net_revenue_per_order,

    SUM(discount) AS total_discounts,

    ROUND(
        SUM(discount) * 100.0 /
        NULLIF(SUM(order_value), 0), 2
    ) AS discount_rate_pct,

    SUM(delivery_fee) AS total_delivery_fees

FROM quickbite.orders

WHERE status = 'Delivered';

-- 3.4 Monthly Financial Performance Analysis

SELECT
    order_month,

    COUNT(*) AS delivered_orders,

    SUM(order_value) AS gross_order_value,

    SUM(net_revenue) AS total_net_revenue,

    ROUND(AVG(order_value), 2)
        AS average_order_value,

    SUM(discount) AS total_discounts,

    ROUND(
        SUM(discount) * 100.0 /
        NULLIF(SUM(order_value), 0), 2
    ) AS discount_rate_pct,

    SUM(delivery_fee) AS total_delivery_fees

FROM quickbite.orders

WHERE status = 'Delivered'

GROUP BY order_month

ORDER BY order_month;

-- 3.5 Month-over-Month Growth Analysis

WITH monthly_performance AS (

    SELECT
        order_month,
        COUNT(*) AS delivered_orders,
        SUM(net_revenue) AS net_revenue

    FROM quickbite.orders

    WHERE status = 'Delivered'

    GROUP BY order_month
),

monthly_comparison AS (

    SELECT
        order_month,
        delivered_orders,
        net_revenue,

        LAG(delivered_orders) OVER (
            ORDER BY order_month
        ) AS previous_month_orders,

        LAG(net_revenue) OVER (
            ORDER BY order_month
        ) AS previous_month_revenue

    FROM monthly_performance
)

SELECT
    order_month,
    delivered_orders,
    previous_month_orders,

    ROUND(
        (delivered_orders - previous_month_orders)
        * 100.0 /
        NULLIF(previous_month_orders, 0), 2
    ) AS order_growth_pct,

    net_revenue,
    previous_month_revenue,

    ROUND(
        (net_revenue - previous_month_revenue)
        * 100.0 /
        NULLIF(previous_month_revenue, 0), 2
    ) AS revenue_growth_pct

FROM monthly_comparison

ORDER BY order_month;

-- 3.6 Revenue Growth Drivers Analysis

WITH monthly_metrics AS (

    SELECT
        order_month,

        COUNT(*) AS delivered_orders,

        AVG(order_value) AS avg_order_value,

        AVG(discount) AS avg_discount,

        AVG(delivery_fee) AS avg_delivery_fee,

        AVG(net_revenue) AS avg_net_revenue

    FROM quickbite.orders

    WHERE status = 'Delivered'

    GROUP BY order_month
),

monthly_comparison AS (

    SELECT
        *,

        LAG(avg_net_revenue) OVER (
            ORDER BY order_month
        ) AS previous_avg_net_revenue

    FROM monthly_metrics
)

SELECT
    order_month,
    delivered_orders,

    ROUND(avg_order_value, 2)
        AS avg_order_value,

    ROUND(avg_discount, 2)
        AS avg_discount_per_order,

    ROUND(avg_delivery_fee, 2)
        AS avg_delivery_fee,

    ROUND(avg_net_revenue, 2)
        AS avg_net_revenue_per_order,

    ROUND(
        (avg_net_revenue - previous_avg_net_revenue)
        * 100.0 /
        NULLIF(previous_avg_net_revenue, 0), 2
    ) AS revenue_per_order_growth_pct

FROM monthly_comparison

ORDER BY order_month;

-- 3.7 Basket Size and Customer Spending Analysis

SELECT
    order_month,

    COUNT(*) AS delivered_orders,

    SUM(items_count) AS total_items,

    ROUND(AVG(items_count), 2)
        AS avg_items_per_order,

    ROUND(AVG(order_value), 2)
        AS avg_order_value,

    ROUND(
        SUM(order_value) /
        NULLIF(SUM(items_count), 0), 2
    ) AS avg_value_per_item

FROM quickbite.orders

WHERE status = 'Delivered'
    AND items_count > 0
    AND order_value IS NOT NULL

GROUP BY order_month

ORDER BY order_month;

-- 4. Customer and Operational Analysis

-- 4. Customer and Operational Analytics

-- 4.1 Monthly Active Customers and Order Frequency

SELECT
    order_month,

    COUNT(DISTINCT customer_id)
        AS active_customers,

    COUNT(*)
        AS delivered_orders,

    ROUND(
        COUNT(*) /
        NULLIF(COUNT(DISTINCT customer_id), 0), 2
    ) AS orders_per_customer,

    ROUND(
        SUM(net_revenue) /
        NULLIF(COUNT(DISTINCT customer_id), 0), 2
    ) AS revenue_per_customer

FROM quickbite.orders

WHERE status = 'Delivered'

GROUP BY order_month

ORDER BY order_month;

-- 4.2 New vs. Returning Customers Analysis

WITH first_purchase AS (
    SELECT
        customer_id,
        MIN(order_month) AS first_order_month
    FROM quickbite.orders
    WHERE status = 'Delivered'
    GROUP BY customer_id
),

monthly_customers AS (
    SELECT DISTINCT
        order_month,
        customer_id
    FROM quickbite.orders
    WHERE status = 'Delivered'
)

SELECT
    m.order_month,

    COUNT(*) AS active_customers,

    SUM(
        CASE
            WHEN m.order_month = f.first_order_month
            THEN 1 ELSE 0
        END
    ) AS new_customers,

    SUM(
        CASE
            WHEN m.order_month > f.first_order_month
            THEN 1 ELSE 0
        END
    ) AS returning_customers,

    ROUND(
        100.0 * SUM(
            CASE
                WHEN m.order_month > f.first_order_month
                THEN 1 ELSE 0
            END
        ) / COUNT(*), 2
    ) AS returning_customer_pct

FROM monthly_customers m

JOIN first_purchase f
    ON m.customer_id = f.customer_id

GROUP BY m.order_month

ORDER BY m.order_month;

-- 4.3 Monthly Customer Retention and Churn Analysis

WITH monthly_customers AS (
    SELECT DISTINCT
        customer_id,
        CAST(
            CONCAT(order_month, '-01') AS DATE
        ) AS month_start
    FROM quickbite.orders
    WHERE status = 'Delivered'
),

retention AS (
    SELECT
        p.month_start AS previous_month,

        DATE_ADD(
            p.month_start, INTERVAL 1 MONTH
        ) AS current_month,

        COUNT(*) AS previous_month_customers,

        COUNT(c.customer_id) AS retained_customers

    FROM monthly_customers p

    LEFT JOIN monthly_customers c
        ON p.customer_id = c.customer_id
        AND c.month_start = DATE_ADD(
            p.month_start, INTERVAL 1 MONTH
        )

    WHERE p.month_start < (
        SELECT MAX(month_start)
        FROM monthly_customers
    )

    GROUP BY p.month_start
)

SELECT
    DATE_FORMAT(previous_month, '%Y-%m')
        AS previous_month,

    DATE_FORMAT(current_month, '%Y-%m')
        AS current_month,

    previous_month_customers,

    retained_customers,

    previous_month_customers - retained_customers
        AS inactive_customers,

    ROUND(
        retained_customers * 100.0 /
        NULLIF(previous_month_customers, 0), 2
    ) AS retention_rate_pct,

    ROUND(
        (previous_month_customers - retained_customers)
        * 100.0 /
        NULLIF(previous_month_customers, 0), 2
    ) AS monthly_inactivity_pct

FROM retention

ORDER BY previous_month;

-- 4.4 Customer Reactivation Analysis

WITH monthly_customers AS (
    SELECT DISTINCT
        customer_id,
        CAST(
            CONCAT(order_month, '-01') AS DATE
        ) AS month_start
    FROM quickbite.orders
    WHERE status = 'Delivered'
),

customer_history AS (
    SELECT
        customer_id,
        month_start,

        MIN(month_start) OVER (
            PARTITION BY customer_id
        ) AS first_active_month,

        LAG(month_start) OVER (
            PARTITION BY customer_id
            ORDER BY month_start
        ) AS previous_active_month

    FROM monthly_customers
),

customer_classification AS (
    SELECT
        customer_id,
        month_start,

        CASE
            WHEN month_start = first_active_month
                THEN 'New'

            WHEN previous_active_month =
                DATE_SUB(month_start, INTERVAL 1 MONTH)
                THEN 'Retained'

            ELSE 'Reactivated'
        END AS customer_type

    FROM customer_history
)

SELECT
    DATE_FORMAT(month_start, '%Y-%m')
        AS order_month,

    COUNT(*) AS active_customers,

    SUM(customer_type = 'New')
        AS new_customers,

    SUM(customer_type = 'Retained')
        AS retained_customers,

    SUM(customer_type = 'Reactivated')
        AS reactivated_customers,

    ROUND(
        100.0 * SUM(customer_type = 'Reactivated')
        / COUNT(*), 2
    ) AS reactivated_customer_share_pct

FROM customer_classification

GROUP BY month_start

ORDER BY month_start;

-- 4.5 Customer Cohort Retention Analysis

WITH monthly_activity AS (
    SELECT DISTINCT
        customer_id,
        CAST(
            CONCAT(order_month, '-01') AS DATE
        ) AS activity_month
    FROM quickbite.orders
    WHERE status = 'Delivered'
),

customer_cohorts AS (
    SELECT
        customer_id,
        MIN(activity_month) AS cohort_month
    FROM monthly_activity
    GROUP BY customer_id
),

cohort_sizes AS (
    SELECT
        cohort_month,
        COUNT(*) AS cohort_size
    FROM customer_cohorts
    GROUP BY cohort_month
),

cohort_activity AS (
    SELECT
        c.cohort_month,

        TIMESTAMPDIFF(
            MONTH,
            c.cohort_month,
            m.activity_month
        ) AS month_number,

        COUNT(DISTINCT m.customer_id)
            AS active_customers

    FROM monthly_activity m

    JOIN customer_cohorts c
        ON m.customer_id = c.customer_id

    GROUP BY
        c.cohort_month,
        month_number
)

SELECT
    DATE_FORMAT(a.cohort_month, '%Y-%m')
        AS cohort_month,

    s.cohort_size,

    a.month_number,

    a.active_customers,

    ROUND(
        100.0 * a.active_customers /
        NULLIF(s.cohort_size, 0), 2
    ) AS retention_rate_pct

FROM cohort_activity a

JOIN cohort_sizes s
    ON a.cohort_month = s.cohort_month

ORDER BY
    a.cohort_month,
    a.month_number;

-- 4.6 Customer Purchase Frequency Analysis

WITH customer_summary AS (
    SELECT
        customer_id,
        COUNT(*) AS completed_orders,
        SUM(net_revenue) AS customer_revenue
    FROM quickbite.orders
    WHERE status = 'Delivered'
    GROUP BY customer_id
),

customer_segments AS (
    SELECT
        customer_id,
        completed_orders,
        customer_revenue,
        CASE
            WHEN completed_orders = 1 THEN '1 Order'
            WHEN completed_orders BETWEEN 2 AND 3
                THEN '2-3 Orders'
            WHEN completed_orders BETWEEN 4 AND 5
                THEN '4-5 Orders'
            WHEN completed_orders BETWEEN 6 AND 10
                THEN '6-10 Orders'
            ELSE '11+ Orders'
        END AS frequency_segment
    FROM customer_summary
)

SELECT
    frequency_segment,

    COUNT(*) AS total_customers,

    ROUND(
        COUNT(*) * 100.0 /
        (SELECT COUNT(*) FROM customer_summary),
        2
    ) AS customer_share_pct,

    SUM(completed_orders) AS total_orders,

    SUM(customer_revenue) AS total_revenue,

    ROUND(
        SUM(customer_revenue) * 100.0 /
        NULLIF(
            (SELECT SUM(customer_revenue)
             FROM customer_summary), 0
        ), 2
    ) AS revenue_share_pct,

    ROUND(AVG(customer_revenue), 2)
        AS avg_revenue_per_customer

FROM customer_segments

GROUP BY frequency_segment

ORDER BY MIN(completed_orders);

-- 4.7 Time to Second Purchase Analysis

WITH ranked_orders AS (
    SELECT
        customer_id,
        order_time,
        ROW_NUMBER() OVER (
            PARTITION BY customer_id
            ORDER BY order_time, order_id
        ) AS order_rank
    FROM quickbite.orders
    WHERE status = 'Delivered'
),

customer_purchases AS (
    SELECT
        customer_id,

        MIN(CASE
            WHEN order_rank = 1
            THEN order_time
        END) AS first_purchase,

        MIN(CASE
            WHEN order_rank = 2
            THEN order_time
        END) AS second_purchase

    FROM ranked_orders
    WHERE order_rank <= 2
    GROUP BY customer_id
),

eligible_customers AS (
    SELECT
        customer_id,
        first_purchase,
        second_purchase,

        TIMESTAMPDIFF(
            SECOND,
            first_purchase,
            second_purchase
        ) / 86400.0 AS days_to_second_purchase

    FROM customer_purchases

    WHERE first_purchase <= DATE_SUB(
        (SELECT MAX(order_time)
         FROM quickbite.orders),
        INTERVAL 30 DAY
    )
)

SELECT
    COUNT(*) AS eligible_customers,

    COUNT(second_purchase)
        AS observed_repeat_customers,

    SUM(CASE
        WHEN days_to_second_purchase <= 7
        THEN 1 ELSE 0
    END) AS repeat_within_7_days,

    SUM(CASE
        WHEN days_to_second_purchase <= 14
        THEN 1 ELSE 0
    END) AS repeat_within_14_days,

    SUM(CASE
        WHEN days_to_second_purchase <= 30
        THEN 1 ELSE 0
    END) AS repeat_within_30_days,

    ROUND(
        AVG(CASE
            WHEN days_to_second_purchase <= 30
            THEN 1.0 ELSE 0.0
        END) * 100, 2
    ) AS repeat_conversion_30d_pct,

    ROUND(
        AVG(CASE
            WHEN days_to_second_purchase <= 30
            THEN days_to_second_purchase
        END), 2
    ) AS avg_days_to_second_purchase_30d

FROM eligible_customers;

-- 4.8 RFM Customer Segmentation
-- Fixed scoring thresholds for the observed analysis period.

WITH reference_date AS (
    SELECT
        DATE_ADD(
            DATE(MAX(order_time)),
            INTERVAL 1 DAY
        ) AS analysis_date
    FROM quickbite.orders
),

customer_rfm AS (
    SELECT
        o.customer_id,

        DATEDIFF(
            r.analysis_date,
            MAX(o.order_time)
        ) AS recency_days,

        COUNT(*) AS frequency,

        SUM(o.net_revenue) AS monetary_value,

        DATEDIFF(
            r.analysis_date,
            MIN(o.order_time)
        ) AS customer_tenure_days

    FROM quickbite.orders o

    CROSS JOIN reference_date r

    WHERE o.status = 'Delivered'

    GROUP BY
        o.customer_id,
        r.analysis_date
),

rfm_scores AS (
    SELECT
        *,

        CASE
            WHEN recency_days <= 8 THEN 5
            WHEN recency_days <= 24 THEN 4
            WHEN recency_days <= 60 THEN 3
            WHEN recency_days <= 105 THEN 2
            ELSE 1
        END AS r_score,

        CASE
            WHEN frequency >= 8 THEN 5
            WHEN frequency >= 5 THEN 4
            WHEN frequency >= 3 THEN 3
            WHEN frequency = 2 THEN 2
            ELSE 1
        END AS f_score,

        CASE
            WHEN monetary_value > 4157 THEN 5
            WHEN monetary_value > 2491.20 THEN 4
            WHEN monetary_value > 1465.60 THEN 3
            WHEN monetary_value > 725 THEN 2
            ELSE 1
        END AS m_score

    FROM customer_rfm
),

customer_segments AS (
    SELECT
        *,

        CONCAT(
            r_score,
            f_score,
            m_score
        ) AS rfm_code,

        r_score + f_score + m_score
            AS total_rfm_score,

        CASE
            WHEN r_score >= 4
                AND f_score >= 4
                AND m_score >= 4
                THEN 'Champions'

            WHEN r_score <= 2
                AND (f_score >= 4 OR m_score >= 4)
                THEN 'High-Value At Risk'

            WHEN r_score >= 3
                AND f_score >= 4
                THEN 'Loyal Customers'

            WHEN r_score >= 4
                AND f_score = 1
                THEN 'Recent One-Time Customers'

            WHEN r_score >= 4
                AND f_score >= 2
                THEN 'Potential Loyalists'

            WHEN r_score = 3
                AND f_score <= 3
                THEN 'Need Attention'

            WHEN r_score = 2
                THEN 'At Risk'

            WHEN r_score = 1
                THEN 'Inactive Customers'

            ELSE 'Unclassified'

        END AS customer_segment

    FROM rfm_scores
)

SELECT
    customer_segment,

    COUNT(*) AS total_customers,

    ROUND(
        COUNT(*) * 100.0 /
        SUM(COUNT(*)) OVER (), 2
    ) AS customer_share_pct,

    SUM(frequency) AS total_orders,

    ROUND(
        SUM(monetary_value), 2
    ) AS total_net_revenue,

    ROUND(
        SUM(monetary_value) * 100.0 /
        SUM(SUM(monetary_value)) OVER (), 2
    ) AS revenue_share_pct,

    ROUND(
        AVG(monetary_value), 2
    ) AS avg_revenue_per_customer,

    ROUND(
        AVG(recency_days), 2
    ) AS avg_recency_days,

    ROUND(
        AVG(frequency), 2
    ) AS avg_frequency,

    ROUND(
        AVG(total_rfm_score), 2
    ) AS avg_rfm_score

FROM customer_segments

GROUP BY customer_segment

ORDER BY total_net_revenue DESC;

-- =====================================================
-- 4.9 Delivery and Operational Performance Analysis
-- =====================================================

-- 4.9.1 Delivery Performance Overview

SELECT
    COUNT(*) AS total_delivered_orders,

    COUNT(delivery_minutes)
        AS orders_with_delivery_time,

    SUM(delivery_minutes IS NULL)
        AS missing_delivery_time,

    ROUND(AVG(delivery_minutes), 2)
        AS avg_actual_delivery_minutes,

    MIN(delivery_minutes)
        AS min_delivery_minutes,

    MAX(delivery_minutes)
        AS max_delivery_minutes,

    ROUND(STDDEV_POP(delivery_minutes), 2)
        AS delivery_time_stddev,

    SUM(is_late = 0)
        AS on_time_orders,

    SUM(is_late = 1)
        AS late_orders,

    SUM(is_late IS NULL)
        AS unknown_delivery_status,

    ROUND(
        SUM(is_late = 0) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS on_time_rate_pct,

    ROUND(
        SUM(is_late = 1) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_rate_pct

FROM quickbite.orders

WHERE status = 'Delivered';

-- 4.9.2 Promised vs. Actual Delivery Time

SELECT
    COUNT(*) AS analyzed_orders,

    ROUND(AVG(promised_minutes), 2)
        AS avg_promised_minutes,

    ROUND(AVG(delivery_minutes), 2)
        AS avg_actual_minutes,

    ROUND(
        AVG(delivery_minutes - promised_minutes), 2
    ) AS avg_delivery_gap_minutes,

    ROUND(
        AVG(
            CASE
                WHEN delivery_minutes > promised_minutes
                THEN delivery_minutes - promised_minutes
            END
        ), 2
    ) AS avg_delay_minutes,

    MAX(delivery_minutes - promised_minutes)
        AS max_delivery_delay,

    SUM(
        CASE
            WHEN delivery_minutes <= promised_minutes
            THEN 1 ELSE 0
        END
    ) AS on_time_orders,

    SUM(
        CASE
            WHEN delivery_minutes - promised_minutes
                BETWEEN 1 AND 5
            THEN 1 ELSE 0
        END
    ) AS delayed_1_to_5_min,

    SUM(
        CASE
            WHEN delivery_minutes - promised_minutes > 5
             AND delivery_minutes - promised_minutes <= 15
            THEN 1 ELSE 0
        END
    ) AS delayed_5_to_15_min,

    SUM(
        CASE
            WHEN delivery_minutes - promised_minutes > 15
            THEN 1 ELSE 0
        END
    ) AS delayed_over_15_min

FROM quickbite.orders

WHERE status = 'Delivered'
    AND delivery_minutes IS NOT NULL
    AND promised_minutes IS NOT NULL;

-- 4.9.3 Monthly Delivery Performance

SELECT
    DATE_FORMAT(order_time, '%Y-%m')
        AS order_month,

    COUNT(*) AS total_delivered_orders,

    COUNT(delivery_minutes)
        AS valid_delivery_records,

    ROUND(AVG(delivery_minutes), 2)
        AS avg_delivery_minutes,

    ROUND(AVG(promised_minutes), 2)
        AS avg_promised_minutes,

    ROUND(
        AVG(delivery_minutes - promised_minutes), 2
    ) AS avg_delivery_gap,

    SUM(is_late = 1)
        AS late_orders,

    ROUND(
        SUM(is_late = 1) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_rate_pct,

    ROUND(
        SUM(is_late = 0) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS on_time_rate_pct,

    ROUND(
        AVG(
            CASE
                WHEN delivery_minutes > promised_minutes
                THEN delivery_minutes - promised_minutes
            END
        ), 2
    ) AS avg_delay_minutes

FROM quickbite.orders

WHERE status = 'Delivered'

GROUP BY DATE_FORMAT(order_time, '%Y-%m')

ORDER BY order_month;

-- 4.9.4 Delivery Performance by Hour

SELECT
    HOUR(order_time) AS order_hour,

    COUNT(*) AS total_delivered_orders,

    ROUND(AVG(delivery_minutes), 2)
        AS avg_delivery_minutes,

    SUM(is_late = 1)
        AS late_orders,

    ROUND(
        SUM(is_late = 1) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_rate_pct,

    ROUND(
        AVG(
            CASE
                WHEN is_late = 1
                THEN delivery_minutes - promised_minutes
            END
        ), 2
    ) AS avg_delay_minutes,

    SUM(
        CASE
            WHEN MONTH(order_time) = 6
            THEN 1 ELSE 0
        END
    ) AS june_orders,

    ROUND(
        SUM(
            CASE
                WHEN MONTH(order_time) = 6
                 AND is_late = 1
                THEN 1 ELSE 0
            END
        ) * 100.0 /
        NULLIF(
            SUM(
                CASE
                    WHEN MONTH(order_time) = 6
                     AND is_late IS NOT NULL
                    THEN 1 ELSE 0
                END
            ), 0
        ), 2
    ) AS june_late_rate_pct

FROM quickbite.orders

WHERE status = 'Delivered'

GROUP BY HOUR(order_time)

ORDER BY order_hour;

-- 4.9.5 Delivery Performance by Day of Week

SELECT
    DAYNAME(order_time) AS day_name,

    COUNT(*) AS total_delivered_orders,

    COUNT(DISTINCT DATE(order_time))
        AS active_days,

    ROUND(
        COUNT(*) * 1.0 /
        NULLIF(COUNT(DISTINCT DATE(order_time)), 0), 2
    ) AS avg_daily_orders,

    ROUND(AVG(delivery_minutes), 2)
        AS avg_delivery_minutes,

    SUM(is_late = 1)
        AS late_orders,

    ROUND(
        SUM(is_late = 1) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_rate_pct,

    ROUND(
        AVG(
            CASE
                WHEN is_late = 1
                THEN delivery_minutes - promised_minutes
            END
        ), 2
    ) AS avg_delay_minutes

FROM quickbite.orders

WHERE status = 'Delivered'

GROUP BY
    WEEKDAY(order_time),
    DAYNAME(order_time)

ORDER BY WEEKDAY(order_time);

-- =====================================================
-- 4.10 Cancellation Analysis
-- =====================================================

-- 4.10.1 Cancellation Overview & Financial Impact

SELECT
    COUNT(*) AS total_orders,

    SUM(status = 'Delivered')
        AS delivered_orders,

    SUM(status = 'Cancelled')
        AS cancelled_orders,

    ROUND(
        SUM(status = 'Cancelled') * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS cancellation_rate_pct,

    COUNT(
        DISTINCT CASE
            WHEN status = 'Cancelled'
            THEN customer_id
        END
    ) AS affected_customers,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Cancelled'
                THEN order_value
                ELSE 0
            END
        ), 2
    ) AS cancelled_gross_order_value,

    ROUND(
        AVG(
            CASE
                WHEN status = 'Cancelled'
                THEN order_value
            END
        ), 2
    ) AS avg_cancelled_order_value,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Cancelled'
                THEN net_revenue
                ELSE 0
            END
        ), 2
    ) AS cancelled_net_revenue

FROM quickbite.orders;

-- 4.10.2 Monthly Cancellation Trends

SELECT
    DATE_FORMAT(order_time, '%Y-%m')
        AS order_month,

    COUNT(*) AS total_orders,

    SUM(status = 'Delivered')
        AS delivered_orders,

    SUM(status = 'Cancelled')
        AS cancelled_orders,

    ROUND(
        SUM(status = 'Cancelled') * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS cancellation_rate_pct,

    COUNT(
        DISTINCT CASE
            WHEN status = 'Cancelled'
            THEN customer_id
        END
    ) AS affected_customers,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Cancelled'
                THEN order_value
                ELSE 0
            END
        ), 2
    ) AS cancelled_order_value,

    ROUND(
        AVG(
            CASE
                WHEN status = 'Cancelled'
                THEN order_value
            END
        ), 2
    ) AS avg_cancelled_order_value

FROM quickbite.orders

GROUP BY DATE_FORMAT(order_time, '%Y-%m')

ORDER BY order_month;

-- 4.10.3 Recorded Cancellation Reasons

SELECT
    COALESCE(
        NULLIF(TRIM(cancel_reason), ''),
        'Unknown'
    ) AS cancellation_reason,

    COUNT(*) AS cancelled_orders,

    ROUND(
        COUNT(*) * 100.0 /
        SUM(COUNT(*)) OVER (), 2
    ) AS cancellation_share_pct,

    COUNT(DISTINCT customer_id)
        AS affected_customers,

    ROUND(SUM(order_value), 2)
        AS cancelled_order_value,

    ROUND(
        SUM(order_value) * 100.0 /
        NULLIF(SUM(SUM(order_value)) OVER (), 0), 2
    ) AS cancelled_value_share_pct,

    ROUND(AVG(order_value), 2)
        AS avg_cancelled_order_value

FROM quickbite.orders

WHERE status = 'Cancelled'

GROUP BY
    COALESCE(
        NULLIF(TRIM(cancel_reason), ''),
        'Unknown'
    )

ORDER BY cancelled_orders DESC;

-- 4.10.4 Cancellation by Hour & Peak Demand

SELECT
    HOUR(order_time) AS order_hour,

    COUNT(*) AS total_orders,

    SUM(status = 'Cancelled')
        AS cancelled_orders,

    ROUND(
        SUM(status = 'Cancelled') * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS cancellation_rate_pct,

    SUM(
        CASE
            WHEN status = 'Cancelled'
             AND cancel_reason = 'Rider not found'
            THEN 1 ELSE 0
        END
    ) AS rider_related_cancellations,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Cancelled'
                 AND cancel_reason = 'Rider not found'
                THEN 1 ELSE 0
            END
        ) * 100.0 /
        NULLIF(SUM(status = 'Cancelled'), 0), 2
    ) AS rider_share_of_cancellations_pct,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Cancelled'
                 AND cancel_reason = 'Rider not found'
                THEN 1 ELSE 0
            END
        ) * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS rider_cancellation_rate_pct,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Cancelled'
                THEN order_value
                ELSE 0
            END
        ), 2
    ) AS cancelled_order_value

FROM quickbite.orders

GROUP BY HOUR(order_time)

ORDER BY order_hour;

-- =====================================================
-- 4.11 Customer Satisfaction Analysis
-- =====================================================

-- 4.11.1 Customer Satisfaction Overview

SELECT
    COUNT(*) AS total_delivered_orders,

    COUNT(rating) AS rated_orders,

    SUM(rating IS NULL) AS unrated_orders,

    ROUND(
        COUNT(rating) * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS rating_response_rate_pct,

    ROUND(AVG(rating), 2)
        AS avg_customer_rating,

    MIN(rating) AS min_rating,

    MAX(rating) AS max_rating,

    SUM(rating = 1) AS one_star_orders,

    SUM(rating = 2) AS two_star_orders,

    SUM(rating = 3) AS three_star_orders,

    SUM(rating = 4) AS four_star_orders,

    SUM(rating = 5) AS five_star_orders,

    ROUND(
        SUM(rating >= 4) * 100.0 /
        NULLIF(COUNT(rating), 0), 2
    ) AS positive_rating_pct,

    ROUND(
        SUM(rating <= 2) * 100.0 /
        NULLIF(COUNT(rating), 0), 2
    ) AS negative_rating_pct

FROM quickbite.orders

WHERE status = 'Delivered';

-- 4.11.2 Association of Delivery Delays with Customer Satisfaction

WITH delivery_categories AS (
    SELECT
        rating,
        delivery_minutes,
        promised_minutes,

        CASE
            WHEN delivery_minutes <= promised_minutes
                THEN 'On Time / Early'

            WHEN delivery_minutes - promised_minutes <= 5
                THEN 'Minor Delay'

            WHEN delivery_minutes - promised_minutes <= 15
                THEN 'Moderate Delay'

            ELSE 'Severe Delay'

        END AS delivery_category

    FROM quickbite.orders

    WHERE status = 'Delivered'
        AND delivery_minutes IS NOT NULL
        AND promised_minutes IS NOT NULL
)

SELECT
    delivery_category,

    COUNT(*) AS total_orders,

    COUNT(rating) AS rated_orders,

    ROUND(
        COUNT(rating) * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS rating_response_rate_pct,

    ROUND(AVG(rating), 2)
        AS avg_customer_rating,

    SUM(rating >= 4)
        AS positive_ratings,

    ROUND(
        SUM(rating >= 4) * 100.0 /
        NULLIF(COUNT(rating), 0), 2
    ) AS positive_rating_pct,

    SUM(rating <= 2)
        AS negative_ratings,

    ROUND(
        SUM(rating <= 2) * 100.0 /
        NULLIF(COUNT(rating), 0), 2
    ) AS negative_rating_pct

FROM delivery_categories

GROUP BY delivery_category

ORDER BY FIELD(
    delivery_category,
    'On Time / Early',
    'Minor Delay',
    'Moderate Delay',
    'Severe Delay'
);

-- 4.11.3 Monthly Customer Satisfaction Trends

SELECT
    DATE_FORMAT(order_time, '%Y-%m')
        AS order_month,

    COUNT(*) AS delivered_orders,

    COUNT(rating) AS rated_orders,

    ROUND(
        COUNT(rating) * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS rating_response_rate_pct,

    ROUND(AVG(rating), 2)
        AS avg_customer_rating,

    ROUND(
        SUM(rating >= 4) * 100.0 /
        NULLIF(COUNT(rating), 0), 2
    ) AS positive_rating_pct,

    ROUND(
        SUM(rating <= 2) * 100.0 /
        NULLIF(COUNT(rating), 0), 2
    ) AS negative_rating_pct,

    ROUND(
        SUM(is_late = 1) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_rate_pct,

    ROUND(
        AVG(
            CASE
                WHEN is_late = 0
                THEN rating
            END
        ), 2
    ) AS avg_on_time_rating,

    ROUND(
        AVG(
            CASE
                WHEN is_late = 1
                THEN rating
            END
        ), 2
    ) AS avg_late_delivery_rating

FROM quickbite.orders

WHERE status = 'Delivered'

GROUP BY DATE_FORMAT(order_time, '%Y-%m')

ORDER BY order_month;


-- =====================================================
-- 4.12 Restaurant Performance Analysis
-- =====================================================

-- 4.12.1 Restaurant Performance Overview

SELECT
    restaurant_id,

    COUNT(*) AS total_orders,

    SUM(status = 'Delivered')
        AS delivered_orders,

    SUM(status = 'Cancelled')
        AS cancelled_orders,

    ROUND(
        SUM(status = 'Cancelled') * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS cancellation_rate_pct,

    COUNT(
        DISTINCT CASE
            WHEN status = 'Delivered'
            THEN customer_id
        END
    ) AS unique_customers,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Delivered'
                THEN net_revenue
                ELSE 0
            END
        ), 2
    ) AS total_net_revenue,

    ROUND(
        AVG(
            CASE
                WHEN status = 'Delivered'
                THEN net_revenue
            END
        ), 2
    ) AS avg_net_order_value,

    ROUND(
        AVG(
            CASE
                WHEN status = 'Delivered'
                THEN delivery_minutes
            END
        ), 2
    ) AS avg_delivery_minutes,

    ROUND(
        SUM(
            CASE
                WHEN status = 'Delivered'
                 AND is_late = 1
                THEN 1 ELSE 0
            END
        ) * 100.0 /
        NULLIF(
            SUM(
                CASE
                    WHEN status = 'Delivered'
                     AND is_late IS NOT NULL
                    THEN 1 ELSE 0
                END
            ), 0
        ), 2
    ) AS late_delivery_rate_pct,

    COUNT(
        CASE
            WHEN status = 'Delivered'
            THEN rating
        END
    ) AS rated_orders,

    ROUND(
        AVG(
            CASE
                WHEN status = 'Delivered'
                THEN rating
            END
        ), 2
    ) AS avg_customer_rating,

    SUM(
        CASE
            WHEN status = 'Cancelled'
             AND cancel_reason = 'Restaurant closed'
            THEN 1 ELSE 0
        END
    ) AS restaurant_closed_cancellations

FROM quickbite.orders

GROUP BY restaurant_id

ORDER BY total_net_revenue DESC;

-- =====================================================
-- 4.13 Rider Performance Analysis
-- =====================================================

-- 4.13.1 Rider Performance Overview

SELECT
    rider_id,

    COUNT(*) AS delivered_orders,

    COUNT(delivery_minutes)
        AS valid_delivery_records,

    ROUND(AVG(delivery_minutes), 2)
        AS avg_delivery_minutes,

    ROUND(AVG(promised_minutes), 2)
        AS avg_promised_minutes,

    SUM(is_late = 0)
        AS on_time_orders,

    SUM(is_late = 1)
        AS late_orders,

    ROUND(
        SUM(is_late = 1) * 100.0 /
        NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_rate_pct,

    ROUND(
        AVG(
            CASE
                WHEN delivery_minutes > promised_minutes
                THEN delivery_minutes - promised_minutes
            END
        ), 2
    ) AS avg_delay_minutes,

    SUM(
        CASE
            WHEN delivery_minutes - promised_minutes > 15
            THEN 1 ELSE 0
        END
    ) AS severe_delay_orders,

    COUNT(rating) AS rated_orders,

    ROUND(AVG(rating), 2)
        AS avg_customer_rating,

    COUNT(DISTINCT restaurant_id)
        AS restaurants_served,

    COUNT(DISTINCT DATE(order_time))
        AS active_days,

    ROUND(
        COUNT(*) * 1.0 /
        NULLIF(COUNT(DISTINCT DATE(order_time)), 0), 2
    ) AS avg_orders_per_active_day,

    ROUND(SUM(net_revenue), 2)
        AS associated_net_revenue

FROM quickbite.orders

WHERE status = 'Delivered'
    AND rider_id IS NOT NULL
    AND TRIM(rider_id) <> ''

GROUP BY rider_id

ORDER BY delivered_orders DESC;

-- =====================================================
-- 4.14 Discount & Promotion Effectiveness
-- =====================================================

-- 4.14.1 Discount Performance Overview

WITH discount_groups AS (
    SELECT *,
        CASE
            WHEN discount > 0 THEN 'Discounted'
            WHEN discount = 0 THEN 'Non-Discounted'
            ELSE 'Unknown'
        END AS discount_category

    FROM quickbite.orders
)

SELECT
    discount_category,

    COUNT(*) AS total_orders,

    SUM(status = 'Delivered')
        AS delivered_orders,

    SUM(status = 'Cancelled')
        AS cancelled_orders,

    ROUND(
        SUM(status = 'Cancelled') * 100.0 /
        NULLIF(COUNT(*), 0), 2
    ) AS cancellation_rate_pct,

    COUNT(
        DISTINCT CASE
            WHEN status = 'Delivered'
            THEN customer_id
        END
    ) AS unique_customers,

    ROUND(SUM(
        CASE WHEN status = 'Delivered'
        THEN order_value ELSE 0 END
    ), 2) AS gross_order_value,

    ROUND(SUM(
        CASE WHEN status = 'Delivered'
        THEN discount ELSE 0 END
    ), 2) AS total_discount,

    ROUND(SUM(
        CASE WHEN status = 'Delivered'
        THEN net_revenue ELSE 0 END
    ), 2) AS total_net_revenue,

    ROUND(AVG(
        CASE WHEN status = 'Delivered'
        THEN order_value END
    ), 2) AS avg_gross_order_value,

    ROUND(AVG(
        CASE WHEN status = 'Delivered'
        THEN net_revenue END
    ), 2) AS avg_net_order_value,

    ROUND(AVG(
        CASE WHEN status = 'Delivered'
        THEN rating END
    ), 2) AS avg_customer_rating

FROM discount_groups

GROUP BY discount_category;

-- =====================================================
-- 4.15 Integrated Business Insights
-- =====================================================

-- 4.15.1 Executive KPI Summary

SELECT
    DATE(MIN(order_time)) AS analysis_start_date,
    DATE(MAX(order_time)) AS analysis_end_date,

    COUNT(*) AS total_orders,

    SUM(status = 'Delivered') AS delivered_orders,

    SUM(status = 'Cancelled') AS cancelled_orders,

    ROUND(
        SUM(status = 'Delivered') * 100.0 /
        COUNT(*), 2
    ) AS completion_rate_pct,

    ROUND(
        SUM(status = 'Cancelled') * 100.0 /
        COUNT(*), 2
    ) AS cancellation_rate_pct,

    COUNT(DISTINCT customer_id) AS total_customers,

    COUNT(DISTINCT CASE
        WHEN status = 'Delivered'
        THEN customer_id
    END) AS active_customers,

    COUNT(DISTINCT restaurant_id) AS total_restaurants,

    COUNT(DISTINCT CASE
        WHEN status = 'Delivered'
        THEN NULLIF(TRIM(rider_id), '')
    END) AS active_riders,

    ROUND(SUM(net_revenue), 2) AS total_net_revenue,

    ROUND(AVG(CASE
        WHEN status = 'Delivered'
        THEN net_revenue
    END), 2) AS avg_net_order_value,

    ROUND(SUM(CASE
        WHEN status = 'Delivered'
        THEN discount ELSE 0
    END), 2) AS total_discounts,

    ROUND(SUM(CASE
        WHEN status = 'Cancelled'
        THEN order_value ELSE 0
    END), 2) AS cancelled_order_value,

    ROUND(AVG(CASE
        WHEN status = 'Delivered'
        THEN delivery_minutes
    END), 2) AS avg_delivery_minutes,

    ROUND(
        SUM(CASE
            WHEN status = 'Delivered'
            AND is_late = 1
            THEN 1 ELSE 0
        END) * 100.0 /
        NULLIF(COUNT(CASE
            WHEN status = 'Delivered'
            THEN is_late
        END), 0), 2
    ) AS late_delivery_rate_pct,

    ROUND(AVG(CASE
        WHEN status = 'Delivered'
        THEN rating
    END), 2) AS avg_customer_rating,

    ROUND(
        COUNT(CASE
            WHEN status = 'Delivered'
            THEN rating
        END) * 100.0 /
        NULLIF(SUM(status = 'Delivered'), 0), 2
    ) AS rating_response_rate_pct

FROM quickbite.orders;

-- End of workflow.
