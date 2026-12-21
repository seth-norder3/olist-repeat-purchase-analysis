-- data quality checks
SELECT order_status, count(*) FROM orders GROUP BY 1 ORDER BY 2 DESC;
SELECT count(*) - count(DISTINCT order_id) AS dup_orders FROM orders;
SELECT count(*) FROM orders
WHERE order_status = 'delivered' AND order_delivered_customer_date IS NULL;
SELECT count(*) FROM products WHERE product_category_name IS NULL;

-- clean order table
CREATE VIEW order_summary AS
SELECT o.order_id,
       c.customer_unique_id,
       c.customer_state,
       o.order_purchase_timestamp,
       date_trunc('month', o.order_purchase_timestamp)::date AS order_month,
       p.total_payment,
       EXTRACT(day FROM o.order_delivered_customer_date - o.order_purchase_timestamp) AS delivery_days,
       (o.order_delivered_customer_date > o.order_estimated_delivery_date) AS late
FROM orders o
JOIN customers c USING (customer_id)
LEFT JOIN (SELECT order_id, sum(payment_value) AS total_payment
           FROM order_payments GROUP BY order_id) p USING (order_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL;

-- check: delivered orders in the raw table vs rows in the view
-- result:96470
SELECT
  (SELECT count(*) FROM orders
   WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL) AS raw_delivered,
  (SELECT count(*) FROM order_summary) AS view_rows;

-- check: duplicate orders in the view
-- result:0
SELECT count(*) - count(DISTINCT order_id) AS dup_orders FROM order_summary;

-- check: revenue in the view vs payments for the same orders
-- result:15421083
SELECT
  (SELECT round(sum(total_payment)) FROM order_summary) AS view_revenue,
  (SELECT round(sum(p.payment_value)) FROM order_payments p
   JOIN order_summary o USING (order_id)) AS payments_revenue;