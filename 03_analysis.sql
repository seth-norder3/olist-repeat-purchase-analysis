-- monthly revenue and average order value (jan 2017 to aug 2018, other months have too little data)
SELECT order_month, count(*) AS orders,
       round(sum(total_payment)) AS revenue,
       round(avg(total_payment), 2) AS aov
FROM order_summary
WHERE order_month BETWEEN '2017-01-01' AND '2018-08-01'
GROUP BY 1 ORDER BY 1;

-- which categories bring in the most money
SELECT coalesce(t.product_category_name_english, 'unknown') AS category,
       count(DISTINCT oi.order_id) AS orders,
       round(sum(oi.price)) AS revenue
FROM order_items oi
JOIN order_summary os USING (order_id)
JOIN products p USING (product_id)
LEFT JOIN category_translation t USING (product_category_name)
GROUP BY 1 ORDER BY revenue DESC LIMIT 10;

-- do customers with a late first delivery come back less often?
WITH ranked AS (
  SELECT customer_unique_id, late,
         row_number() OVER (PARTITION BY customer_unique_id ORDER BY order_purchase_timestamp) AS rn,
         count(*) OVER (PARTITION BY customer_unique_id) AS n_orders
  FROM order_summary)
SELECT late, count(*) AS customers,
       round(100.0 * count(*) FILTER (WHERE n_orders > 1) / count(*), 2) AS repeat_pct
FROM ranked WHERE rn = 1 GROUP BY late;

-- does the review score on the first order change whether they come back?
WITH first_orders AS (
  SELECT os.customer_unique_id, os.order_id,
         row_number() OVER (PARTITION BY os.customer_unique_id ORDER BY os.order_purchase_timestamp) AS rn,
         count(*) OVER (PARTITION BY os.customer_unique_id) AS n_orders
  FROM order_summary os)
SELECT r.review_score, count(*) AS customers,
       round(100.0 * count(*) FILTER (WHERE f.n_orders > 1) / count(*), 2) AS repeat_pct
FROM first_orders f
JOIN (SELECT order_id, avg(review_score) AS review_score
      FROM order_reviews GROUP BY 1) r USING (order_id)
WHERE f.rn = 1
GROUP BY 1 ORDER BY 1;

-- repeat rate by the category of the first order
-- first category = priciest item in that order, order_item_id breaks ties so results don't change between runs
WITH first_orders AS (
  SELECT customer_unique_id, order_id,
         row_number() OVER (PARTITION BY customer_unique_id ORDER BY order_purchase_timestamp) AS rn,
         count(*) OVER (PARTITION BY customer_unique_id) AS n_orders
  FROM order_summary),
first_cat AS (
  SELECT DISTINCT ON (f.customer_unique_id)
         f.customer_unique_id, f.n_orders,
         coalesce(t.product_category_name_english, 'unknown') AS category
  FROM first_orders f
  JOIN order_items oi USING (order_id)
  JOIN products p USING (product_id)
  LEFT JOIN category_translation t USING (product_category_name)
  WHERE f.rn = 1
  ORDER BY f.customer_unique_id, oi.price DESC, oi.order_item_id)
SELECT category, count(*) AS customers,
       round(100.0 * count(*) FILTER (WHERE n_orders > 1) / count(*), 2) AS repeat_pct
FROM first_cat
GROUP BY 1 HAVING count(*) >= 500
ORDER BY repeat_pct DESC;

-- repeat rate by state (only states with 500+ customers)
SELECT customer_state, count(*) AS customers,
       round(100.0 * count(*) FILTER (WHERE n_orders > 1) / count(*), 2) AS repeat_pct
FROM (SELECT customer_unique_id,
             min(customer_state) AS customer_state,
             count(*) AS n_orders
      FROM order_summary GROUP BY 1) t
GROUP BY 1 HAVING count(*) >= 500
ORDER BY repeat_pct DESC;

-- same state numbers joined to ibge income and population
SELECT s.customer_state, s.customers, s.repeat_pct,
       i.gdp_per_capita_2022, i.population_2022
FROM (SELECT customer_state, count(*) AS customers,
             round(100.0 * count(*) FILTER (WHERE n_orders > 1) / count(*), 2) AS repeat_pct
      FROM (SELECT customer_unique_id, min(customer_state) AS customer_state,
                   count(*) AS n_orders
            FROM order_summary GROUP BY 1) t
      GROUP BY 1) s
JOIN state_stats i ON i.state_code = s.customer_state
WHERE s.customers >= 500
ORDER BY i.gdp_per_capita_2022 DESC;

-- headline numbers for the dashboard
SELECT count(*) AS orders,
       count(DISTINCT customer_unique_id) AS customers,
       round(sum(total_payment)) AS revenue,
       round(avg(total_payment), 2) AS aov
FROM order_summary;

-- 90 day repeat rate by month of first purchase
-- drops the last 90 days of data so every cohort gets the same window
WITH first_orders AS (
  SELECT customer_unique_id, min(order_purchase_timestamp) AS first_ts
  FROM order_summary
  GROUP BY 1),
returners AS (
  SELECT DISTINCT f.customer_unique_id
  FROM first_orders f
  JOIN order_summary o
    ON o.customer_unique_id = f.customer_unique_id
   AND o.order_purchase_timestamp > f.first_ts
   AND o.order_purchase_timestamp <= f.first_ts + interval '90 days')
SELECT date_trunc('month', f.first_ts)::date AS cohort_month,
       count(*) AS customers,
       count(r.customer_unique_id) AS returned_90d,
       round(100.0 * count(r.customer_unique_id) / count(*), 2) AS repeat_90d_pct
FROM first_orders f
LEFT JOIN returners r USING (customer_unique_id)
WHERE f.first_ts >= '2017-01-01'
  AND f.first_ts <= (SELECT max(order_purchase_timestamp) FROM order_summary) - interval '90 days'
GROUP BY 1
ORDER BY 1;