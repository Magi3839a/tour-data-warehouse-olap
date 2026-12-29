-- ============================================================================
-- 01_star_schema_ddl.sql
-- Thiết kế Kho dữ liệu (Star Schema) cho Phân tích Kinh doanh Tour Du lịch
-- ============================================================================

CREATE DATABASE IF NOT EXISTS dw_tourdulich
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE dw_tourdulich;

-- 1. Chiều Thời gian (Dim_Date)
CREATE TABLE IF NOT EXISTS dim_date (
    date_key INT NOT NULL,                  -- Định dạng YYYYMMDD
    full_date DATE NOT NULL,
    day_of_month TINYINT NOT NULL,
    day_name VARCHAR(20) NOT NULL,
    month_num TINYINT NOT NULL,
    month_name VARCHAR(25) NOT NULL,
    quarter_num TINYINT NOT NULL,
    year_num SMALLINT NOT NULL,
    is_weekend TINYINT(1) NOT NULL DEFAULT 0,
    season_label VARCHAR(30) NOT NULL,      -- Cao điểm Hè / Lễ Tết / Thường
    PRIMARY KEY (date_key),
    UNIQUE KEY uq_dim_date_full (full_date),
    KEY idx_dim_date_ymq (year_num, quarter_num, month_num)
) ENGINE=InnoDB;

-- 2. Chiều Tour Du lịch (Dim_Tour - SCD Type 1/2)
CREATE TABLE IF NOT EXISTS dim_tour (
    tour_key INT NOT NULL AUTO_INCREMENT,
    source_tour_id VARCHAR(20) NOT NULL,
    tour_name VARCHAR(200) NOT NULL,
    duration_days INT NOT NULL,
    duration_nights INT NOT NULL,
    unit_price DECIMAL(15,2) NOT NULL,
    price_tier VARCHAR(40) NOT NULL,        -- Tiết kiệm (<2tr) / Tiêu chuẩn (2-4tr) / Cao cấp (>4tr)
    max_capacity INT NOT NULL,
    effective_from DATE NOT NULL,
    is_current TINYINT(1) NOT NULL DEFAULT 1,
    PRIMARY KEY (tour_key),
    KEY idx_dim_tour_source (source_tour_id),
    KEY idx_dim_tour_tier (price_tier)
) ENGINE=InnoDB;

-- 3. Chiều Tuyến Điểm đến (Dim_Destination)
CREATE TABLE IF NOT EXISTS dim_destination (
    destination_key INT NOT NULL AUTO_INCREMENT,
    province_name VARCHAR(100) NOT NULL,
    region_name VARCHAR(50) NOT NULL,       -- Đồng bằng Sông Cửu Long / Đông Nam Bộ / Miền Trung - Tây Nguyên / Miền Bắc
    PRIMARY KEY (destination_key),
    UNIQUE KEY uq_dim_dest_province (province_name),
    KEY idx_dim_dest_region (region_name)
) ENGINE=InnoDB;

-- 4. Chiều Khách hàng (Dim_Customer)
CREATE TABLE IF NOT EXISTS dim_customer (
    customer_key INT NOT NULL AUTO_INCREMENT,
    source_customer_id VARCHAR(20) NOT NULL,
    full_name VARCHAR(100) NOT NULL,
    gender VARCHAR(15) NOT NULL DEFAULT 'Không rõ',
    age_group VARCHAR(30) NOT NULL,         -- Dưới 25 / 25-39 / 40-55 / Trên 55 / Chưa cập nhật
    city_province VARCHAR(100) NOT NULL DEFAULT 'Khác',
    PRIMARY KEY (customer_key),
    UNIQUE KEY uq_dim_cust_source (source_customer_id),
    KEY idx_dim_cust_demo (age_group, gender)
) ENGINE=InnoDB;

-- 5. Bảng Sự kiện Đặt Tour & Doanh thu (Fact_Tour_Booking)
CREATE TABLE IF NOT EXISTS fact_tour_booking (
    booking_fact_id BIGINT NOT NULL AUTO_INCREMENT,
    date_key INT NOT NULL,
    tour_key INT NOT NULL,
    destination_key INT NOT NULL,
    customer_key INT NOT NULL,
    source_booking_code VARCHAR(20) NOT NULL,
    payment_method VARCHAR(50) NOT NULL DEFAULT 'Chưa thanh toán',
    pax_count INT NOT NULL,
    gross_revenue DECIMAL(15,2) NOT NULL,
    paid_amount DECIMAL(15,2) NOT NULL,
    is_cancelled TINYINT(1) NOT NULL DEFAULT 0,
    is_paid TINYINT(1) NOT NULL DEFAULT 0,
    PRIMARY KEY (booking_fact_id),
    UNIQUE KEY uq_fact_booking_code (source_booking_code),
    KEY idx_fact_date (date_key),
    KEY idx_fact_tour (tour_key),
    KEY idx_fact_dest (destination_key),
    KEY idx_fact_cust (customer_key),
    CONSTRAINT fk_fact_dim_date FOREIGN KEY (date_key) REFERENCES dim_date (date_key),
    CONSTRAINT fk_fact_dim_tour FOREIGN KEY (tour_key) REFERENCES dim_tour (tour_key),
    CONSTRAINT fk_fact_dim_dest FOREIGN KEY (destination_key) REFERENCES dim_destination (destination_key),
    CONSTRAINT fk_fact_dim_cust FOREIGN KEY (customer_key) REFERENCES dim_customer (customer_key)
) ENGINE=InnoDB;
