# Hướng dẫn Deploy cụm Spark Connect trên Kubernetes

Tài liệu này hướng dẫn chi tiết các bước để deploy một cụm **Spark Connect** sử dụng **Spark Operator** trên môi trường Kubernetes.

---

## 1. Spark Connect là gì?

Từ Spark 3.4 trở đi, **Spark Connect** giới thiệu một kiến trúc client-server mới cho phép kết nối từ xa đến các cụm Spark thông qua giao thức gRPC. 
* **Thin Client:** Ứng dụng client (ví dụ: PySpark, Scala, Java client chạy trên local) không cần cài đặt đầy đủ các thư viện Spark hay chạy JVM phức tạp, chỉ cần kết nối thông qua một kết nối gRPC siêu nhẹ.
* **Spark Connect Server:** Server chạy trên Kubernetes Driver Pod nhận các câu lệnh từ Client và phân phối tác vụ tới các Executor để thực thi.

---

## 2. Các yêu cầu chuẩn bị (Prerequisites)

Trước khi bắt đầu, hãy đảm bảo hệ thống của bạn đã sẵn sàng:
1. Một cụm Kubernetes đang chạy.
2. Công cụ `kubectl` cấu hình đúng context truy cập cụm.
3. **Spark Operator** đã được cài đặt trong cụm (thường nằm ở namespace `spark-operator`). Nếu chưa cài đặt, xem hướng dẫn nhanh ở mục 3.
4. Quyền RBAC thích hợp trong namespace đích để tạo `ServiceAccount`, `Role`, `RoleBinding` và tài nguyên `SparkConnect`.

---

## 3. Cài đặt Spark Operator (Nếu chưa cài đặt)

Nếu cụm của bạn chưa có Spark Operator, bạn có thể cài đặt nó bằng Helm:

```bash
# Thêm Helm repo cho Spark Operator
helm repo add spark-operator https://kubeflow.github.io/spark-operator

# Cập nhật repo
helm repo update

# Cài đặt Spark Operator vào namespace spark-operator
helm install my-release spark-operator/spark-operator \
  --namespace spark-operator \
  --create-namespace \
  --set webhook.enable=true
```

> [!NOTE]
> Bạn có thể tùy chỉnh các tham số cài đặt thông qua file `values.yaml` nằm trong thư mục `spark-operator/values.yaml` cục bộ của bạn.

---

## 4. Các bước Deploy cụm Spark Connect

Để deploy Spark Connect, chúng ta cần cấu hình hai phần chính:
1. **RBAC (Role-Based Access Control):** Cấp quyền cho Spark Connect Driver tự động tạo và quản lý các Pod Executor trong cụm.
2. **SparkConnect Custom Resource:** Định nghĩa thông số cụm Spark Connect (version, image, số lượng executor, cpu/memory...).

### Bước 4.1: Các file cấu hình trong thư mục `k8s/`

Chúng ta chia nhỏ cấu hình thành 2 file riêng biệt trong thư mục `k8s/`:

1. **[k8s/rbac.yaml](file:///Users/ducdn/Desktop/spark-connect/k8s/rbac.yaml)**: Quản lý ServiceAccount và quyền hạn khởi tạo Executor Pod.
2. **[k8s/spark-connect.yaml](file:///Users/ducdn/Desktop/spark-connect/k8s/spark-connect.yaml)**: Định nghĩa tài nguyên cụm Spark Connect sử dụng Spark 4.0+.

#### Nội dung `k8s/rbac.yaml`:
```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: spark-connect-sa
  namespace: spark-operator
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: spark-connect-role
  namespace: spark-operator
rules:
  - apiGroups: [""]
    resources: ["pods", "configmaps", "persistentvolumeclaims", "services"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete", "deletecollection"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: spark-connect-role-binding
  namespace: spark-operator
subjects:
  - kind: ServiceAccount
    name: spark-connect-sa
    namespace: spark-operator
roleRef:
  kind: Role
  name: spark-connect-role
  apiGroup: rbac.authorization.k8s.io
```

#### Nội dung `k8s/spark-connect.yaml` (Spark 4.0.1):
```yaml
apiVersion: sparkoperator.k8s.io/v1alpha1
kind: SparkConnect
metadata:
  name: my-spark-connect
  namespace: spark-operator
spec:
  sparkVersion: 4.0.1
  image: "docker.io/library/spark:4.0.1" # Spark 4.0+ tích hợp sẵn Spark Connect, không cần cài thêm package jar ngoài
  server:
    template:
      spec:
        containers:
        - name: spark-kubernetes-driver
          resources:
            requests:
              cpu: 500m
              memory: 1Gi
            limits:
              cpu: 1000m
              memory: 2Gi
        serviceAccount: spark-connect-sa
  executor:
    instances: 2
    cores: 1
    memory: "1g"
```

### Bước 4.2: Apply manifest lên Kubernetes

Chạy lệnh sau để tạo RBAC và deploy cụm Spark Connect:

```bash
kubectl apply -f k8s/rbac.yaml
kubectl apply -f k8s/spark-connect.yaml
```

### Bước 4.3: Kiểm tra trạng thái cụm

1. **Kiểm tra trạng thái SparkConnect Resource:**
   ```bash
   kubectl get sparkconnect -n spark-operator
   ```

2. **Kiểm tra các Pod đang chạy:**
   ```bash
   kubectl get pods -n spark-operator -l sparkoperator.k8s.io/app-name=my-spark-connect
   ```
   Bạn sẽ thấy một Driver pod chạy Spark Connect Server và các Executor pods được khởi tạo:
   * `my-spark-connect-driver` (chạy Spark Connect Server)
   * `my-spark-connect-exec-1` (Executor 1)
   * `my-spark-connect-exec-2` (Executor 2)

---

## 5. Kết nối tới Spark Connect Server từ Client Local

Sau khi Server đã chạy ở trạng thái `Running`, Spark Operator sẽ tự động tạo hoặc cấu hình một Service có tên dạng `<tài-nguyên>-server` (trong trường hợp này là `my-spark-connect-server`). 

Bạn có hai cách để kết nối ứng dụng từ máy local tới cụm:

### Cách 1: Kết nối trực tiếp qua NodePort (Khuyên dùng)

Do chúng ta đã cấu hình Service dạng `NodePort` trong file `k8s/spark-connect.yaml`, bạn không cần duy trì lệnh `port-forward` thủ công.

1. **Lấy cổng NodePort được gán cho gRPC (cổng 15002):**
   ```bash
   kubectl get svc my-spark-connect-server -n spark-operator
   ```
   Tìm cột `PORT(S)` ở dòng ứng với cổng `15002`. Ví dụ, nếu kết quả hiển thị `15002:31174/TCP`, cổng NodePort của bạn là **`31174`**.

2. **Lấy địa chỉ IP của một Kubernetes Node:**
   ```bash
   kubectl get nodes -o wide
   ```
    Lấy một địa chỉ IP ở cột `INTERNAL-IP` (ví dụ: `localhost`).

3. **Chuỗi kết nối (Connection URI) sẽ là:** `sc://localhost:<YOUR_NODE_PORT>` (thay bằng Node IP và NodePort thực tế của cụm của bạn).

---

### Cách 2: Kết nối thông qua Port-Forward

Nếu môi trường mạng của bạn chặn cổng NodePort hoặc bạn muốn truy cập qua localhost:

1. **Thực hiện Port-Forward:**
   ```bash
   kubectl port-forward svc/my-spark-connect-server 15002:15002 -n spark-operator
   ```
   > [!IMPORTANT]
   > Hãy giữ terminal này chạy liên tục để duy trì kết nối hầm (tunnel) giữa máy local và cụm Kubernetes.

2. **Chuỗi kết nối (Connection URI) sẽ là:** `sc://localhost:15002`

---

### Bước 5.2: Cài đặt thư viện Spark Connect Client trên Local

Trên máy local của bạn (hoặc trong môi trường chạy ứng dụng), cài đặt thư viện PySpark client hỗ trợ Connect (phiên bản 4.0.1):

```bash
pip install "pyspark[connect]==4.0.1"
```
*(Đảm bảo phiên bản PySpark Client khớp với phiên bản Spark Server trên cụm - ví dụ: 4.0.1)*

### Bước 5.3: Chạy ứng dụng Python thử nghiệm

Tạo một file python (ví dụ: `test_connect.py`) để chạy thử nghiệm:

```python
from pyspark.sql import SparkSession

# Kết nối qua NodePort (Cách 1) hoặc Port-forward (Cách 2)
# Thay đổi endpoint phù hợp với cụm của bạn
spark = SparkSession.builder \
    .remote("sc://localhost:<YOUR_NODE_PORT>") \
    .getOrCreate()

print(">>> Đang kết nối tới Spark Connect thành công! <<<")

# Tạo dữ liệu test
data = [("Anh", 25), ("Bình", 30), ("Chi", 28)]
columns = ["Tên", "Tuổi"]

df = spark.createDataFrame(data, schema=columns)
df.show()

# Thực hiện phép biến đổi đơn giản
df_filtered = df.filter(df.Tuổi > 26)
df_filtered.show()

# Đóng session kết nối
spark.stop()
```

Chạy file python trên:
```bash
python test_connect.py
```

---

## 6. Xóa cụm Spark Connect

Khi không còn nhu cầu sử dụng, bạn có thể xóa cụm Spark Connect và các tài nguyên RBAC đi kèm bằng lệnh:

```bash
kubectl delete -f k8s/spark-connect.yaml
kubectl delete -f k8s/rbac.yaml
```

---

## 7. Các lỗi thường gặp & Cách xử lý (Troubleshooting)

### 1. Lỗi RBAC `Forbidden` khi apply manifest
* **Triệu chứng:** Khi chạy `kubectl apply` bạn gặp lỗi:
  `Error from server (Forbidden): sparkconnects.sparkoperator.k8s.io is forbidden: User "system:serviceaccount:..." cannot list/create resource...`
* **Cách xử lý:** Service account hiện tại bạn đang dùng để tương tác với `kubectl` thiếu quyền quản lý tài nguyên `SparkConnect`. Bạn cần liên hệ Admin cụm để cấp quyền hoặc sử dụng tài khoản có quyền ClusterRole admin/edit trên namespace đó để apply.

### 2. Driver Pod báo lỗi tạo Executor
* **Triệu chứng:** Driver Pod chạy nhưng không khởi tạo được Executor Pods, hoặc log báo lỗi `Forbidden` khi tương tác với Kubernetes API.
* **Cách xử lý:** Đảm bảo `serviceAccount` của Driver pod được cấu hình đúng (`spark-connect-sa`) và RoleBinding đã được áp dụng chính xác. Driver pod cần các quyền `create`, `list`, `watch`, `delete` đối với tài nguyên `pods` để tự động scale và quản lý Executor.
