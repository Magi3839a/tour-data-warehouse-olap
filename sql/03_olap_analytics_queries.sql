-- ============================================================================
-- 03_olap_analytics_queries.sql
-- Truy vấn phân tích đa chiều OLAP phục vụ báo cáo Quản trị & BI Dashboard
-- ============================================================================

USE dw_tourdulich;

-- [OLAP 1] ROLL-UP: Tổng hợp doanh thu thực thu theo Năm -> Quý -> Vùng miền
SELECT
    COALESCE(CAST(d.year_num AS CHAR), 'TẤT CẢ NĂM') AS nam,
    COALESCE(CONCAT('Quý ', d.quarter_num), 'Cả năm') AS quy,
    COALESCE(dest.region_name, 'Tất cả vùng miền') AS vung_mien,
    COUNT(f.booking_fact_id) AS tong_so_don,
    SUM(f.pax_count) AS tong_luot_khach,
    SUM(f.paid_amount) AS doanh_thu_thuc_thu
FROM fact_tour_booking f
JOIN dim_date d ON d.date_key = f.date_key
JOIN dim_destination dest ON dest.destination_key = f.destination_key
WHERE f.is_cancelled = 0
GROUP BY d.year_num, d.quarter_num, dest.region_name WITH ROLLUP;

-- [OLAP 2] WINDOW LAG: Phân tích tốc độ tăng trưởng doanh thu theo tháng (MoM Growth %)
WITH monthly_rev AS (
    SELECT
        d.year_num,
        d.month_num,
        SUM(f.paid_amount) AS monthly_revenue,
        SUM(f.pax_count) AS monthly_pax
    FROM fact_tour_booking f
    JOIN dim_date d ON d.date_key = f.date_key
    WHERE f.is_cancelled = 0
    GROUP BY d.year_num, d.month_num
)
SELECT
    year_num,
    month_num,
    monthly_pax,
    monthly_revenue,
    LAG(monthly_revenue) OVER (ORDER BY year_num, month_num) AS prev_month_revenue,
    ROUND(
        (monthly_revenue - LAG(monthly_revenue) OVER (ORDER BY year_num, month_num))
        * 100.0 / NULLIF(LAG(monthly_revenue) OVER (ORDER BY year_num, month_num), 0),
        2
    ) AS mom_growth_pct
FROM monthly_rev
ORDER BY year_num, month_num;

-- [OLAP 3] DENSE_RANK: Xếp hạng Top Tour hiệu quả theo Phân khúc Giá (Slice & Ranking)
SELECT
    t.price_tier,
    t.tour_name,
    SUM(f.pax_count) AS total_passengers,
    SUM(f.paid_amount) AS net_revenue,
    DENSE_RANK() OVER (
        PARTITION BY t.price_tier
        ORDER BY SUM(f.paid_amount) DESC
    ) AS tier_revenue_rank
FROM fact_tour_booking f
JOIN dim_tour t ON t.tour_key = f.tour_key
WHERE f.is_cancelled = 0
GROUP BY t.price_tier, t.tour_key, t.tour_name;

-- [OLAP 4] OCCUPANCY RATE: Phân tích tỷ lệ lấp đầy sức chứa Tour & Tỷ lệ hủy đơn
SELECT
    t.source_tour_id,
    t.tour_name,
    t.max_capacity,
    SUM(CASE WHEN f.is_cancelled = 0 THEN f.pax_count ELSE 0 END) AS active_pax,
    ROUND(
        SUM(CASE WHEN f.is_cancelled = 0 THEN f.pax_count ELSE 0 END) * 100.0 / NULLIF(t.max_capacity, 0),
        2
    ) AS occupancy_rate_pct,
    ROUND(
        SUM(f.is_cancelled) * 100.0 / NULLIF(COUNT(f.booking_fact_id), 0),
        2
    ) AS cancellation_rate_pct
FROM dim_tour t
LEFT JOIN fact_tour_booking f ON f.tour_key = t.tour_key
GROUP BY t.tour_key, t.source_tour_id, t.tour_name, t.max_capacity
ORDER BY occupancy_rate_pct DESC;

-- [OLAP 5] RFM CUSTOMER SEGMENTATION: Phân khúc giá trị khách hàng bằng NTILE(4)
WITH rfm_base AS (
    SELECT
        c.customer_key,
        c.source_customer_id,
        c.full_name,
        c.age_group,
        DATEDIFF(CURDATE(), MAX(d.full_date)) AS recency_days,
        COUNT(f.booking_fact_id) AS frequency_orders,
        SUM(f.paid_amount) AS monetary_value
    FROM fact_tour_booking f
    JOIN dim_customer c ON c.customer_key = f.customer_key
    JOIN dim_date d ON d.date_key = f.date_key
    WHERE f.is_cancelled = 0 AND f.is_paid = 1
    GROUP BY c.customer_key, c.source_customer_id, c.full_name, c.age_group
),
rfm_scores AS (
    SELECT
        *,
        NTILE(4) OVER (ORDER BY recency_days DESC) AS r_score,
        NTILE(4) OVER (ORDER BY frequency_orders ASC) AS f_score,
        NTILE(4) OVER (ORDER BY monetary_value ASC) AS m_score
    FROM rfm_base
)
SELECT
    source_customer_id,
    full_name,
    age_group,
    recency_days,
    frequency_orders,
    monetary_value,
    CONCAT(r_score, f_score, m_score) AS rfm_cell,
    CASE
        WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'Khách hàng VIP / Trung thành'
        WHEN r_score >= 3 AND m_score >= 3 THEN 'Khách hàng Tiềm năng Chi tiêu cao'
        WHEN r_score <= 2 AND f_score >= 3 THEN 'Khách hàng Cũ cần Tái kích hoạt'
        ELSE 'Khách hàng Phổ thông'
    END AS customer_segment
FROM rfm_scores
ORDER BY monetary_value DESC;
