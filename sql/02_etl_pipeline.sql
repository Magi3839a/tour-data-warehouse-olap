-- ============================================================================
-- 02_etl_pipeline.sql
-- Quy trình ETL trích xuất dữ liệu từ CSDL OLTP (ql_tourdulich) sang DW (dw_tourdulich)
-- ============================================================================

USE dw_tourdulich;

-- 1. Nạp chiều Thời gian (Dim_Date) từ các mốc ngày giao dịch & khởi hành
INSERT IGNORE INTO dim_date (
    date_key, full_date, day_of_month, day_name,
    month_num, month_name, quarter_num, year_num, is_weekend, season_label
)
SELECT DISTINCT
    CAST(DATE_FORMAT(d.ngay_goc, '%Y%m%d') AS UNSIGNED) AS date_key,
    d.ngay_goc AS full_date,
    DAY(d.ngay_goc) AS day_of_month,
    DAYNAME(d.ngay_goc) AS day_name,
    MONTH(d.ngay_goc) AS month_num,
    CONCAT('Tháng ', MONTH(d.ngay_goc)) AS month_name,
    QUARTER(d.ngay_goc) AS quarter_num,
    YEAR(d.ngay_goc) AS year_num,
    CASE WHEN DAYOFWEEK(d.ngay_goc) IN (1, 7) THEN 1 ELSE 0 END AS is_weekend,
    CASE
        WHEN MONTH(d.ngay_goc) IN (1, 2) THEN 'Mùa Lễ Tết'
        WHEN MONTH(d.ngay_goc) IN (6, 7, 8) THEN 'Cao điểm Hè'
        ELSE 'Mùa Thường'
    END AS season_label
FROM (
    SELECT NgayDat AS ngay_goc FROM ql_tourdulich.DON_DAT_TOUR WHERE NgayDat IS NOT NULL
    UNION
    SELECT NgayKhoiHanh AS ngay_goc FROM ql_tourdulich.TOUR WHERE NgayKhoiHanh IS NOT NULL
) AS d;

-- 2. Nạp chiều Tuyến Điểm đến (Dim_Destination) chuẩn hóa Vùng miền
INSERT INTO dim_destination (province_name, region_name)
SELECT DISTINCT
    TRIM(dd.TinhThanh) AS province_name,
    CASE
        WHEN dd.TinhThanh IN ('Cần Thơ', 'Kiên Giang', 'An Giang', 'Cà Mau', 'Bến Tre', 'Trà Vinh', 'Vĩnh Long', 'Đồng Tháp', 'Sóc Trăng', 'Tiền Giang', 'Bạc Liêu', 'Hậu Giang', 'Long An')
            THEN 'Đồng bằng Sông Cửu Long'
        WHEN dd.TinhThanh IN ('TP. Hồ Chí Minh', 'Bà Rịa - Vũng Tàu', 'Tây Ninh', 'Đồng Nai', 'Bình Dương')
            THEN 'Đông Nam Bộ'
        WHEN dd.TinhThanh IN ('Lâm Đồng', 'Khánh Hòa', 'Đà Nẵng', 'Thừa Thiên Huế', 'Quảng Nam', 'Bình Thuận', 'Bình Định')
            THEN 'Miền Trung & Tây Nguyên'
        ELSE 'Miền Bắc & Khu vực khác'
    END AS region_name
FROM ql_tourdulich.DIA_DIEM dd
WHERE dd.TinhThanh IS NOT NULL AND TRIM(dd.TinhThanh) <> ''
ON DUPLICATE KEY UPDATE region_name = VALUES(region_name);

INSERT IGNORE INTO dim_destination (province_name, region_name)
VALUES ('Chưa phân tuyến', 'Khác');

-- 3. Nạp chiều Khách hàng (Dim_Customer) chuẩn hóa nhóm tuổi & giới tính
INSERT INTO dim_customer (source_customer_id, full_name, gender, age_group, city_province)
SELECT
    kh.MaKH,
    kh.HoTen,
    COALESCE(NULLIF(TRIM(kh.GioiTinh), ''), 'Không rõ') AS gender,
    CASE
        WHEN kh.NgaySinh IS NULL THEN 'Chưa cập nhật'
        WHEN TIMESTAMPDIFF(YEAR, kh.NgaySinh, CURDATE()) < 25 THEN 'Dưới 25 tuổi'
        WHEN TIMESTAMPDIFF(YEAR, kh.NgaySinh, CURDATE()) BETWEEN 25 AND 39 THEN '25 - 39 tuổi'
        WHEN TIMESTAMPDIFF(YEAR, kh.NgaySinh, CURDATE()) BETWEEN 40 AND 55 THEN '40 - 55 tuổi'
        ELSE 'Trên 55 tuổi'
    END AS age_group,
    COALESCE(NULLIF(TRIM(SUBSTRING_INDEX(kh.DiaChi, ',', -1)), ''), 'Khác') AS city_province
FROM ql_tourdulich.KHACH_HANG kh
ON DUPLICATE KEY UPDATE
    full_name = VALUES(full_name),
    age_group = VALUES(age_group),
    city_province = VALUES(city_province);

-- 4. Nạp chiều Tour (Dim_Tour) kèm phân tầng giá (Price Tier)
INSERT INTO dim_tour (
    source_tour_id, tour_name, duration_days, duration_nights,
    unit_price, price_tier, max_capacity, effective_from, is_current
)
SELECT
    t.MaTour,
    t.TenTour,
    t.SoNgay,
    t.SoDem,
    t.GiaTour,
    CASE
        WHEN t.GiaTour < 2000000 THEN 'Tiết kiệm (< 2 triệu)'
        WHEN t.GiaTour <= 4000000 THEN 'Tiêu chuẩn (2 - 4 triệu)'
        ELSE 'Cao cấp (> 4 triệu)'
    END AS price_tier,
    t.SoLuongToiDa,
    COALESCE(t.NgayKhoiHanh, CURDATE()),
    1
FROM ql_tourdulich.TOUR t
WHERE NOT EXISTS (
    SELECT 1 FROM dim_tour dt
    WHERE dt.source_tour_id = t.MaTour AND dt.is_current = 1
);

-- 5. Nạp bảng Sự kiện (Fact_Tour_Booking)
INSERT INTO fact_tour_booking (
    date_key, tour_key, destination_key, customer_key,
    source_booking_code, payment_method, pax_count,
    gross_revenue, paid_amount, is_cancelled, is_paid
)
SELECT
    CAST(DATE_FORMAT(ddt.NgayDat, '%Y%m%d') AS UNSIGNED) AS date_key,
    dt.tour_key,
    COALESCE(ddest.destination_key, (SELECT destination_key FROM dim_destination WHERE province_name = 'Chưa phân tuyến' LIMIT 1)) AS destination_key,
    dc.customer_key,
    ddt.MaDon AS source_booking_code,
    COALESCE(hd.PhuongThucTT, 'Chưa thanh toán') AS payment_method,
    ddt.SoNguoi AS pax_count,
    (ddt.SoNguoi * t.GiaTour) AS gross_revenue,
    CASE WHEN hd.TrangThai = 'Đã thanh toán' THEN hd.TongTien ELSE 0 END AS paid_amount,
    CASE WHEN ddt.TrangThai = 'Đã hủy' THEN 1 ELSE 0 END AS is_cancelled,
    CASE WHEN hd.TrangThai = 'Đã thanh toán' THEN 1 ELSE 0 END AS is_paid
FROM ql_tourdulich.DON_DAT_TOUR ddt
JOIN ql_tourdulich.TOUR t ON t.MaTour = ddt.MaTour
JOIN dim_tour dt ON dt.source_tour_id = ddt.MaTour AND dt.is_current = 1
JOIN dim_customer dc ON dc.source_customer_id = ddt.MaKH
LEFT JOIN ql_tourdulich.HOA_DON hd ON hd.MaDon = ddt.MaDon
LEFT JOIN (
    SELECT tq.MaTour, MIN(dd.TinhThanh) AS primary_province
    FROM ql_tourdulich.THAM_QUAN tq
    JOIN ql_tourdulich.DIA_DIEM dd ON dd.MaDiaDiem = tq.MaDiaDiem
    GROUP BY tq.MaTour
) tour_prov ON tour_prov.MaTour = ddt.MaTour
LEFT JOIN dim_destination ddest ON ddest.province_name = tour_prov.primary_province
ON DUPLICATE KEY UPDATE
    paid_amount = VALUES(paid_amount),
    is_cancelled = VALUES(is_cancelled),
    is_paid = VALUES(is_paid),
    payment_method = VALUES(payment_method);
