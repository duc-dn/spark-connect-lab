# Spark Connect on Kubernetes with Iceberg & dbt

Dự án này hướng dẫn cách cấu hình và triển khai cụm **Spark Connect Server (Spark 4.0.1)** trên môi trường Kubernetes sử dụng **Spark Operator**, tích hợp đồng thời nhiều **Iceberg Catalogs** (kết nối qua Hive Metastore và Object Storage S3) và cấu hình **dbt-spark** để biến đổi dữ liệu tăng trưởng (incremental load) bằng chiến lược `merge`.

---

## 1. Cấu Trúc Thư Mục Dự Án

*   **`k8s/`**: Chứa các file YAML để triển khai lên Kubernetes.
    *   `rbac.yaml`: Cấp quyền ServiceAccount, Role và RoleBinding cho Spark Connect Server và các Executors.
    *   `spark-connect.yaml`: Định nghĩa tài nguyên `SparkConnect` chứa cấu hình Spark 4.0.1, nạp thư viện Iceberg, S3 credentials, và mở cổng NodePort.
*   **`dbt_lab/`**: Thư mục dự án **dbt** (Data Build Tool) dùng để biến đổi dữ liệu qua Spark Connect.
    *   `dbt_project.yml`: Cấu hình dự án dbt.
    *   `profiles.yml`: Cấu hình profile kết nối Spark Connect thông qua phương thức `session` và cấu hình `"spark.remote"`.
    *   `models/`: Khai báo nguồn dữ liệu (`schema.yml`) và các SQL models (như model tải tăng trưởng `lineitem_transformed.sql`).
    *   `macros/`: Macro tùy chỉnh để ghi đè cách đặt tên schema của dbt (`generate_schema_name.sql`).
*   **`notebooks/`**: Các Jupyter Notebook mẫu dùng để kết nối và truy vấn thử từ client local.
*   **`requirements.txt`**: Khai báo các thư viện Python client (PySpark Connect, dbt-spark, pandas, pyarrow).

---

## 2. Các Bước Triển Khai Trên Kubernetes

### Bước 1: Điền Thông Tin Credentials S3
Trước khi triển khai, hãy mở file [k8s/spark-connect.yaml](k8s/spark-connect.yaml) và điền các khóa truy cập S3 thực tế của bạn tại các vị trí placeholder:
*   `<YOUR_SQL_DEMO_S3_ACCESS_KEY>` / `<YOUR_SQL_DEMO_S3_SECRET_KEY>`
*   `<YOUR_GOCONNECT_S3_ACCESS_KEY>` / `<YOUR_GOCONNECT_S3_SECRET_KEY>`

### Bước 2: Apply RBAC Quyền Lực
Khởi tạo ServiceAccount và cấp các quyền quản lý Pod/ConfigMap cần thiết trong namespace chạy Spark:
```bash
KUBECONFIG=~/.kube/poc-kubeconfig.yaml kubectl apply -f k8s/rbac.yaml
```

### Bước 3: Triển Khai Cụm Spark Connect
Áp dụng file cấu hình Custom Resource:
```bash
KUBECONFIG=~/.kube/poc-kubeconfig.yaml kubectl apply -f k8s/spark-connect.yaml
```

### Bước 4: Lấy Cổng NodePort Kết Nối
Kiểm tra Service được tạo ra để lấy cổng NodePort tương ứng với cổng gRPC `15002` của Spark Connect:
```bash
KUBECONFIG=~/.kube/poc-kubeconfig.yaml kubectl get service my-spark-connect-server -n spark-operator
```
*Ví dụ kết quả:* `15002:32403/TCP` -> Cổng kết nối từ local là **`32403`**.

---

## 3. Cấu Hình Client & Chạy Jupyter Notebook từ Local

### Bước 1: Khởi Tạo Môi Trường Python
```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

### Bước 2: Kiểm Tra Kết Nối Bằng Python
Sử dụng script Python mẫu để kết nối đến cụm Spark Connect và kiểm tra catalog:
```python
from pyspark.sql import SparkSession

# Thay đổi endpoint NodePort cho đúng với cổng K8s cung cấp
spark = SparkSession.builder \
    .remote("sc://localhost:32403") \
    .getOrCreate()

# Hiển thị các database trong catalog sql_demo
spark.sql("SHOW SCHEMAS IN sql_demo").show()
```

---

## 4. Cấu Hình và Chạy dbt (Data Build Tool)

Dự án sử dụng adapter `dbt-spark` kết nối theo phương thức `session` giúp tận dụng trực tiếp kết nối gRPC của Spark Connect.

### Bước 1: Cấu hình `profiles.yml`
Chỉnh sửa file [dbt_lab/profiles.yml](dbt_lab/profiles.yml) khớp với cổng NodePort của bạn:
```yaml
dbt_lab:
  target: dev
  outputs:
    dev:
      type: spark
      method: session
      schema: stress_test
      host: localhost
      server_side_parameters:
        spark.remote: "sc://localhost:32403" # Endpoint Spark Connect
```

### Bước 2: Chạy các Lệnh dbt
Di chuyển vào thư mục `dbt_lab/` và thực thi:

*   **Kiểm tra kết nối dbt**:
    ```bash
    dbt debug --profiles-dir .
    ```
*   **Build các bảng dữ liệu (Run)**:
    ```bash
    dbt run --profiles-dir .
    ```
*   **Chạy kiểm thử chất lượng dữ liệu (Test)**:
    ```bash
    dbt test --profiles-dir .
    ```

---

## 5. Cơ Chế Incremental Loading Với Iceberg

Trong dự án này, model [lineitem_transformed.sql](dbt_lab/models/lineitem_transformed.sql) được cấu hình chạy dưới dạng **Incremental** (tải tăng trưởng) sử dụng chiến lược **`merge`** của Iceberg:

*   **Lần chạy đầu tiên (Initial Load)**: Bạn chạy lệnh sau để khởi tạo bảng:
    ```bash
    dbt run --select lineitem_transformed --full-refresh --profiles-dir .
    ```
    dbt sẽ tạo mới bảng bằng câu lệnh `CREATE OR REPLACE TABLE ... USING ICEBERG`.
*   **Các lần chạy tiếp theo (Incremental Run)**: Bạn chỉ cần chạy lệnh thông thường:
    ```bash
    dbt run --select lineitem_transformed --profiles-dir .
    ```
    dbt sẽ tự động chuyển sang câu lệnh **`MERGE INTO`** để UPSERT (cập nhật nếu trùng khóa `orderkey` và `linenumber`, chèn mới nếu chưa tồn tại) các dòng dữ liệu mới dựa trên điều kiện lọc tăng trưởng `shipdate > max(shipdate)`.
