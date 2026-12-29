# Kho dữ liệu & Phân tích OLAP Kinh doanh Du lịch (Tour Data Warehouse & OLAP)

Dự án xây dựng **Kho dữ liệu (Data Warehouse)** theo lược đồ hình sao (**Star Schema**), quy trình tích hợp dữ liệu **ETL** và hệ thống truy vấn phân tích đa chiều **OLAP** phục vụ ra quyết định quản trị trong kinh doanh lữ hành.

- **Tác giả:** Dương Thế Sang – Ngành Hệ thống thông tin, Đại học Cần Thơ (CTU)
- **Lĩnh vực:** Data Warehouse, ETL Pipeline, Multi-dimensional OLAP Analytics, Business Intelligence (BI)
- **Công nghệ:** MySQL 8.0 / MariaDB (Window Functions, `WITH ROLLUP`, CTEs), Star Schema Modeling

---

## 1. Kiến trúc Kho dữ liệu (Star Schema)

Dữ liệu từ hệ thống tác nghiệp **OLTP** (`ql_tourdulich` – 22 bảng chuẩn 3NF) được trích xuất, làm sạch và nạp vào kho dữ liệu phân tích theo mô hình **Star Schema**:

```mermaid
erDiagram
    DIM_DATE ||--o{ FACT_TOUR_BOOKING : "date_key"
    DIM_TOUR ||--o{ FACT_TOUR_BOOKING : "tour_key"
    DIM_DESTINATION ||--o{ FACT_TOUR_BOOKING : "destination_key"
    DIM_CUSTOMER ||--o{ FACT_TOUR_BOOKING : "customer_key"

    FACT_TOUR_BOOKING {
        BIGINT booking_fact_id PK
        INT date_key FK
        INT tour_key FK
        INT destination_key FK
        INT customer_key FK
        VARCHAR source_booking_code
        INT pax_count
        DECIMAL gross_revenue
        DECIMAL paid_amount
        TINYINT is_cancelled
    }
    DIM_DATE {
        INT date_key PK
        DATE full_date
        TINYINT month_num
        TINYINT quarter_num
        SMALLINT year_num
        VARCHAR season_label
    }
    DIM_TOUR {
        INT tour_key PK
        VARCHAR source_tour_id
        VARCHAR tour_name
        INT duration_days
        VARCHAR price_tier
        INT max_capacity
    }
    DIM_DESTINATION {
        INT destination_key PK
        VARCHAR province_name
        VARCHAR region_name
    }
    DIM_CUSTOMER {
        INT customer_key PK
        VARCHAR source_customer_id
        VARCHAR gender
        VARCHAR age_group
        VARCHAR city_province
    }
```

---

## 2. Các bài toán phân tích OLAP tiêu biểu

| Nhóm KPI | Kỹ thuật OLAP / SQL sử dụng | Ý nghĩa quản trị |
| :--- | :--- | :--- |
| **Roll-up Doanh thu Đa chiều** | `GROUP BY year, quarter, region WITH ROLLUP` | Tổng hợp doanh thu từ cấp Tỉnh/Vùng lên Quý/Năm và toàn công ty |
| **Tăng trưởng Doanh thu (QoQ / MoM)** | `LAG() OVER (ORDER BY year, month)` | Theo dõi tốc độ tăng trưởng và tính mùa vụ du lịch |
| **Xếp hạng Tuyến điểm Chủ lực** | `DENSE_RANK() OVER (PARTITION BY year ORDER BY revenue DESC)` | Xác định Top tuyến điểm mang lại biên doanh thu cao nhất |
| **Phân tích Tỷ lệ Lấp đầy (Occupancy)** | `SUM(pax_count) / max_capacity` | Tối ưu quy mô đoàn, điều chỉnh lịch mở bán và giá tour |
| **Phân khúc Khách hàng RFM** | `NTILE(4)` trên Recency, Frequency, Monetary | Nhận diện khách hàng VIP, khách có nguy cơ rời bỏ để chăm sóc |

---

## 3. Cấu trúc Tệp tin

- `sql/01_star_schema_ddl.sql`: Kịch bản khởi tạo CSDL Kho dữ liệu (`dw_tourdulich`), các bảng chiều (`Dim_*`) và bảng sự kiện (`Fact_*`) kèm chỉ mục tối ưu truy vấn.
- `sql/02_etl_pipeline.sql`: Quy trình ETL trích xuất dữ liệu từ hệ thống OLTP `ql_tourdulich`, chuẩn hóa vùng miền, phân nhóm độ tuổi/khung giá và nạp vào bảng Fact.
- `sql/03_olap_analytics_queries.sql`: Tập hợp 5 truy vấn OLAP phục vụ báo cáo BI Dashboard (Roll-up, Slice & Dice, Window Ranking, Occupancy Rate, RFM Segmentation).
