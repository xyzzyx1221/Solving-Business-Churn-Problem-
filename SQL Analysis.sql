SELECT*FROM customers
SELECT*FROM orders

# Analyzing The Scope Of The Dataset

#### 1. Calculating Total Customers, Total Orders, Range Of Order Dates

SELECT
  (SELECT COUNT(*) FROM customers) AS total_customers,
  (SELECT COUNT(*) FROM orders)    AS total_orders,
  (SELECT MIN(order_date) FROM orders) AS earliest_order,
  (SELECT MAX(order_date) FROM orders) AS latest_order;
  #### Findings: 20000 Customers, 250000 Orders, Range Is 2023-01-03 00:00:00_2025-12-31 00:00:00
  
#### 2. Calculating Churn Rate 
SELECT historical_churn, COUNT(*) AS customers, COUNT(*) * 100.0 / (SELECT COUNT(*) FROM customers) AS pct_of_total
FROM customers
GROUP BY historical_churn
#### Findings: Churn Rate Is 29.44% ( 5887 Of 20000 )( Base Churn ), Segment Churn Can Be Analyzed Relative To The Base Churn Rate

# Who Is Churning ? ( Segmentation )

#### 1. Churn Rate By Membershipship Tier
SELECT membership_type, COUNT(*) AS total_customers, SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct, SUM(total_spend) AS revenue_generated_by_this_tier
FROM customers
GROUP BY membership_type
ORDER BY churn_rate_pct DESC;
#### Findings: Basic ( 47.3 % ), Silver ( 22.57 % ), Gold ( 9.87 % ), Premium ( 2.55 % )

#### 2. Churn rate by acquisition channel
SELECT acquisition_channel, COUNT(*) AS total_customers, SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers
GROUP BY acquisition_channel
ORDER BY churn_rate_pct DESC
#### Findings: Flat, 29.1%-30.2% across all channels. Acquisition source is NOT a churn driver here 

#### 3. Churn rate by state
SELECT state, COUNT(*) AS total_customers, SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers
GROUP BY state
HAVING COUNT(*) > 100
ORDER BY churn_rate_pct DESC;
#### Findings: Mild spread, 26.0% (Tamil Nadu) to 32.1% (Telangana) - not a headline driver 

#### 4. Churn rate by product category (order-level)
SELECT o.product_category, COUNT(DISTINCT o.customer_id) AS customers, AVG(c.historical_churn) AS churn_rate
FROM orders o JOIN customers c ON o.customer_id = c.customer_id
GROUP BY o.product_category
ORDER BY churn_rate DESC;
#### Findings: Flat, 9-10% across all 9 categories. Not a differentiator.

#### 5. Top 10 highest-value churned customers (retention priority list)
SELECT customer_id, total_spend, days_since_last_order, membership_type
FROM customers
WHERE historical_churn = 1
ORDER BY total_spend DESC
LIMIT 10;
#### Findings : Top churned customer alone = 702,664 in lifetime spend, mostly Gold/Premium tier, These Peoples Are The Priority For Retention Work

# When Are Customers Churning ?

#### 1. Churn Rate By Tenure Bucket 
SELECT
  CASE
    WHEN tenure_days < 90  THEN '0-3 months'
    WHEN tenure_days < 365 THEN '3-12 months'
    WHEN tenure_days < 730 THEN '1-2 years'
    ELSE '2+ years'
  END AS tenure_bucket,
  COUNT(*) AS total,
  SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers
GROUP BY tenure_bucket
ORDER BY churn_rate_pct DESC;
#### Findings:(very strong): 0-3 months = 0% churn, 3-12 months = 0%,
#### then a sharp jump to 45.82% (1-2 yrs) and 48.18% (2+ yrs). Churn is
#### overwhelmingly concentrated past the 1-year mark 

#### 2. Signup-month cohort vs churn rate
SELECT DATE_FORMAT(signup_date, '%Y-%m') AS signup_month,
       COUNT(*) AS total,
       SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers
GROUP BY signup_month
ORDER BY signup_month;
-- FINDING (read with caution): 2023 cohorts show 44-52% churn, but
-- cohorts from mid-2025 onward show ~0%. This is NOT "we fixed
-- retention recently" - it's right-censoring: customers who signed up
-- 2 months ago haven't had TIME to churn yet. Only compare cohorts that
-- have had equal time to mature (e.g. 2023 vs 2023), not 2023 vs 2025.

#### 3. Seasonality, Order Volume And Festival Sales 
SELECT MONTH(order_date) AS order_month, SUM(CASE WHEN festival_sale = 1 THEN 1 ELSE 0 END) AS festival_orders,COUNT(DISTINCT customer_id) AS active_customers
FROM orders
GROUP BY MONTH(order_date)
ORDER BY order_month;
#### Findings: Festival spikes in Jan, Aug, and especially Oct (29,556) orders - Diwali season). Active customers also peak Oct-Dec.

#### 4. Suport Channel Type Vs Customer Churn Analysis
SELECT support_channel_preference, SUM(historical_churn)*100/(SELECT COUNT(*) FROM customers) AS churn_pctg
FROM customers
WHERE historical_churn = 1
GROUP BY support_channel_preference
ORDER BY churn_pctg DESC;
#### Findings: Chat Support Channel Is Giving Maximum Churn ( 16 % ), Which Is Quite Higher Than The Email And SMS 

#### 5. Engagement recency vs churn (the recency signal that actually works)
SELECT historical_churn, AVG(days_since_last_login) AS avg_days_since_login, AVG(engagement_score)AS avg_engagement
FROM customers
GROUP BY historical_churn;
#### Findings: Churned customers average 128 days since last login vs 21
#### for retained - a huge, clean gap. NOTE: days_since_last_order shows
#### almost no signal in this dataset version (near-zero correlation) -
#### use LOGIN recency as your primary "when" signal instead, and flag
#### the order-recency feature for a re-check in your pipeline.

# WHY are customers churning (root cause)

#### 1.Support experience vs churn
SELECT historical_churn,
       AVG(support_friction_score) AS avg_friction,
       AVG(avg_csat_score)         AS avg_csat,
       AVG(total_support_tickets)  AS avg_tickets
FROM customers
GROUP BY historical_churn;
#### Findings: Churned customers show ~2x support friction (10.88 vs 5.58), more tickets (3.33 vs 1.95), lower CSAT (3.37 vs 3.85).

#### 2.Product dissatisfaction vs churn
SELECT c.historical_churn,
       AVG(o.review_rating) AS avg_rating,
       AVG(CASE WHEN o.returned = 1 THEN 1.0 ELSE 0 END) AS return_rate
FROM customers c JOIN orders o ON c.customer_id = o.customer_id
GROUP BY c.historical_churn;
#### Findings: Churned customers rate products lower (3.51 vs 4.20) and return more (24% vs 15%)

#### 3.Return reasons among churned customers
SELECT o.return_reason, COUNT(*) AS occurrences
FROM orders o JOIN customers c ON o.customer_id = c.customer_id
WHERE c.historical_churn = 1 AND o.returned = 1
GROUP BY o.return_reason
ORDER BY occurrences DESC;
#### Findings : Top reasons - "Not as Described" (1,348), "Changed Mind", (1,266), "Quality Issue" (1,029), Listing accuracy is the #1 concrete complaint, Quality Is # 2, not shipping.

#### 4.Discount dependency vs churn
SELECT historical_churn, AVG(discount_dependency_ratio) AS avg_discount_dependency
FROM customers
GROUP BY historical_churn;
#### Findings (counter-intuitive, report as-is): churned customers are LESS, discount-dependent (18%) than retained (23%) - discount-chasers stay, engaged; full-price customers who leave are leaving for other reasons.
#### As Per The Fiding We Should Give Discounts To Retain Customers Is Not Correct As There Are Other Reasons Clearly Mentioned In The Above Analysis And That Is Not Due To High Price
#### So This Is Just A Matter Of Fact That Discount Dependency Is Lower Of Churned Customers 

#### 5. Recency, Frequency, Order_value Based Customer Analysis
SELECT
  CASE
    WHEN c.days_since_last_login <= 30 AND COALESCE(o.total_orders, 0) >= 10 AND c.total_spend >= 50000 THEN 'Champions'
    WHEN c.days_since_last_login <= 30 AND COALESCE(o.total_orders, 0) < 10  THEN 'New/Growing'
    WHEN c.days_since_last_login > 90  AND c.total_spend >= 50000            THEN 'At Risk High Value'
    WHEN c.days_since_last_login > 90                                       THEN 'At Risk Low Value'
    ELSE 'Steady'
  END AS rfm_segment,
  COUNT(*) AS total,
  SUM(c.historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers c
LEFT JOIN (
    SELECT customer_id, COUNT(*) AS total_orders
    FROM orders
    GROUP BY customer_id
) o ON c.customer_id = o.customer_id
GROUP BY rfm_segment
ORDER BY churn_rate_pct DESC;
#### Findings:  "At Risk Low Value" segment churns at 88.7% - versus just 7.0% for "Champions".

#### 6. First-purchase category vs eventual churn (does entry category predict retention?)
SELECT first_order.product_category, COUNT(*) AS total, SUM(c.historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM (
  SELECT o.*, ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_date ASC) AS rn
  FROM orders o
) first_order
JOIN customers c ON first_order.customer_id = c.customer_id
WHERE first_order.rn = 1
GROUP BY first_order.product_category
ORDER BY churn_rate_pct DESC;
#### Findings: Mild spread (24.9% Books to 28.9% Grocery) - a customer's
#### FIRST category doesn't strongly predict long-term churn. Weak signal

#### 7. Preferred payment method vs churn
SELECT preferred_payment_method, COUNT(*) AS total, SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers
GROUP BY preferred_payment_method
ORDER BY churn_rate_pct DESC;
#### Findings: Flat, 28.8%-30.6%. Not a differentiator.

#### 8. Most-used shipping type vs churn
SELECT primary_shipping_type, COUNT(*) AS total, SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM (
  SELECT c.customer_id, c.historical_churn,
         (SELECT o.shipping_type FROM orders o
          WHERE o.customer_id = c.customer_id
          GROUP BY o.shipping_type
          ORDER BY COUNT(*) DESC LIMIT 1) AS primary_shipping_type
  FROM customers c
) t
WHERE primary_shipping_type IS NOT NULL
GROUP BY primary_shipping_type
ORDER BY churn_rate_pct DESC;
#### Findings (unexpected, worth investigating): customers who mostly use Same-Day shipping churn at 42.2%, Express at 38.0% - both well above Standard shipping's 23.8%
#### This Finding Is Telling Us That Express Type Shipping Are Give More Churn Customers Than Normal Shipping Type, Which Is Quite Stranger
## Query To Investigate Deeper This Finding (Shipping type churn rate, STRATIFIED by order frequency )
SELECT
  CASE
    WHEN total_orders <= 5  THEN 'Low (1-5 orders)'
    WHEN total_orders <= 15 THEN 'Medium (6-15)'
    ELSE 'High (16+)'
  END AS freq_band,
  primary_shipping_type,
  COUNT(*) AS total,
  SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM (
  SELECT
    c.customer_id,
    c.historical_churn,
    COALESCE(o.total_orders, 0) AS total_orders,
    ship.shipping_type AS primary_shipping_type
  FROM customers c
  LEFT JOIN (
    SELECT customer_id, COUNT(*) AS total_orders
    FROM orders
    GROUP BY customer_id
  ) o ON c.customer_id = o.customer_id
  LEFT JOIN (
    SELECT customer_id, shipping_type,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY COUNT(*) DESC) AS rn
    FROM orders
    GROUP BY customer_id, shipping_type
  ) ship ON ship.customer_id = c.customer_id AND ship.rn = 1
) t
WHERE primary_shipping_type IS NOT NULL
GROUP BY freq_band, primary_shipping_type
ORDER BY freq_band, churn_rate_pct DESC
LIMIT 0, 1000;
#### Findings: High Orders Are Giving Same Churn Rate And Low And Medium Orders Are Giving Higher Churn In Same_day_delivery And Express Shipping Type
#### That Means The Previous Analysis Indicates There Are Customers Who Just Needed The Item Fast So They Randomly Chosen The Platform 
#### They Were The Customers Of Some Other Platforms
#### Shipping Type Has No Impact On Churn
#### It Also Shows The Customers Who Has Attained The Steady Amount Of Orders Is Churning Very Low

#### 9. High-value but disengaged customers (the "save list")
SELECT customer_id, total_spend, engagement_score, historical_churn
FROM customers
WHERE total_spend >= (SELECT total_spend FROM (
                         SELECT total_spend, PERCENT_RANK() OVER (ORDER BY total_spend) AS pr
                         FROM customers) t
                       WHERE pr >= 0.80 LIMIT 1)
  AND engagement_score < 0
  AND historical_churn = 0
ORDER BY total_spend DESC;
#### Findings: 296 customers ( First Run Without Historical Churn = 0 Condition ) are simultaneously top-20% spenders AND
#### digitally disengaged; 265 of them haven't churned YET. Combined
#### value still at risk: 38,029,020.70.

#### 10. Support ticket timing vs churn (complaint with no follow-up purchase)
SELECT
  CASE WHEN c.last_support_ticket_date > last_order.last_order_date
       THEN 'Ticket AFTER last order' ELSE 'Ticket before/no gap' END AS ticket_timing,
  COUNT(*) AS total,
  SUM(c.historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM customers c
JOIN (SELECT customer_id, MAX(order_date) AS last_order_date FROM orders GROUP BY customer_id) last_order
  ON c.customer_id = last_order.customer_id
WHERE c.last_support_ticket_date IS NOT NULL
GROUP BY ticket_timing;
#### Findings: customers whose last support ticket came AFTER their last order - i.e. they complained and never bought again - churn at 58.5%, versus 24.6% for everyone else. This
#### is a near-perfect trigger for a "complaint with no resolution
#### follow-up" retention alert.

#### 11. Spend trend (declining/stable/increasing across order history) vs churn
-- Requires a customer to have 4+ orders to compare first-half vs second-half
SELECT trend, COUNT(*) AS total,
       SUM(historical_churn) * 100.0 / COUNT(*) AS churn_rate_pct
FROM (
  SELECT customer_id,
    CASE
      WHEN second_half_avg < first_half_avg * 0.8 THEN 'Declining'
      WHEN second_half_avg > first_half_avg * 1.2 THEN 'Increasing'
      ELSE 'Stable'
    END AS trend,
    historical_churn
  FROM (
    SELECT o.customer_id,
           AVG(CASE WHEN half_flag = 'first' THEN net_value END) AS first_half_avg,
           AVG(CASE WHEN half_flag = 'second' THEN net_value END) AS second_half_avg,
           MAX(c.historical_churn) AS historical_churn
    FROM (
      SELECT *,
             CASE WHEN ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_date)
                       <= COUNT(*) OVER (PARTITION BY customer_id) / 2
                  THEN 'first' ELSE 'second' END AS half_flag
      FROM orders
    ) o
    JOIN customers c ON o.customer_id = c.customer_id
    GROUP BY o.customer_id
    HAVING COUNT(*) >= 4
  ) sub
) final
GROUP BY trend
ORDER BY churn_rate_pct DESC;
#### Findings: "Declining" spend customers churn at 20.0%,
#### "Increasing" at 19.8% - almost identical - but "Stable" spenders
#### churn at only 11.3%, That Means Business Should Pay Attention When There Is A Swing In Order_Value Trend

# Cost Of The Churn Customers

#### 1. Total lifetime value lost to churn
SELECT SUM(total_spend) AS lost_lifetime_value
FROM customers
WHERE historical_churn = 1;
#### Findings: 101,512,887.64 in lifetime value sitting with churned
#### customers, Means This Amount Is The Revenue Hole Created By The Churn Customers
#### As If These Customers Not Churn Then They Can Create More Revenue In The Company 



#### Summary Of The Analysis
#### Scope Of Dataset 
#### Who Churned ? ( 5 Different Analysis )
#### When Churned ? ( 5 Different Analysis )
#### Why Churned ? ( 11 Different Analysis )
#### Cost Of Churn ? 






