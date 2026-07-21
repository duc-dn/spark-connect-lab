# Hướng dẫn chi tiết về RBAC trong Kubernetes (K8s)

Tài liệu này giải thích chi tiết cơ chế điều khiển truy cập dựa trên vai trò (**Role-Based Access Control - RBAC**) trong Kubernetes, đi kèm sơ đồ luồng (flows) giúp bạn dễ dàng hình dung và thiết kế phân quyền bảo mật.

---

## 1. Mô hình 3 câu hỏi cơ bản của RBAC

Để hiểu RBAC, hãy nghĩ về câu hỏi: **"Ai (Subject) được phép làm Cái gì (Verbs) trên Tài nguyên nào (Resources) và ở Đâu (Scope)?"**

```
+------------------------------------+
| 1. SUBJECT (Who)                   | -> User, Group, ServiceAccount
+------------------------------------+
                 |
                 v [Được liên kết bởi RoleBinding / ClusterRoleBinding]
                 |
+------------------------------------+
| 2. ROLE / CLUSTERROLE (What)       | -> Quyền hạn (API Groups, Resources, Verbs)
+------------------------------------+
                 |
                 v
+------------------------------------+
| 3. SCOPE (Where)                   | -> Namespace cụ thể hoặc Toàn bộ Cluster
+------------------------------------+
```

---

## 2. Bản đồ các thành phần trong RBAC (Component Mapping)

Dưới đây là sơ đồ thể hiện mối quan hệ giữa **Đối tượng (Subject)**, **Bộ liên kết (Binding)**, và **Vai trò (Role / ClusterRole)**:

```mermaid
graph TD
    %% Định nghĩa các lớp đối tượng (Subjects)
    subgraph Subjects ["1. Đối tượng yêu cầu (Who)"]
        User["User (Người dùng thật)"]
        Group["Group (Nhóm người dùng)"]
        SA["ServiceAccount (Ứng dụng/Pod)"]
    end

    %% Định nghĩa bộ liên kết (Bindings)
    subgraph Bindings ["3. Bộ liên kết (Binding)"]
        RB["RoleBinding<br/>(Giới hạn trong 1 Namespace)"]
        CRB["ClusterRoleBinding<br/>(Áp dụng toàn bộ Cluster)"]
    end

    %% Định nghĩa vai trò (Roles)
    subgraph Roles ["2. Quyền hạn (What)"]
        R["Role<br/>(Chỉ định nghĩa quyền trong 1 Namespace)"]
        CR["ClusterRole<br/>(Định nghĩa quyền toàn Cluster hoặc Non-namespaced)"]
    end

    %% Mối quan hệ liên kết
    User --> RB
    Group --> RB
    SA --> RB

    User --> CRB
    Group --> CRB
    SA --> CRB

    %% Liên kết tới các Role
    RB -->|Tham chiếu| R
    RB -->|Tham chiếu hạn chế trong namespace| CR
    CRB -->|Tham chiếu toàn cụm| CR

    classDef subjectFill fill:#e1f5fe,stroke:#01579b,stroke-width:2px;
    classDef bindingFill fill:#fff9c4,stroke:#fbc02d,stroke-width:2px;
    classDef roleFill fill:#e8f5e9,stroke:#2e7d32,stroke-width:2px;
    
    class User,Group,SA subjectFill;
    class RB,CRB bindingFill;
    class R,CR roleFill;
```

---

## 3. Sơ đồ chi tiết liên kết giữa các trường YAML (YAML Relationship Flow)

Để dễ hình dung cách K8s liên kết các file cấu hình lại với nhau, sơ đồ dưới đây chỉ ra các trường (`fields`) tương ứng trong file YAML tham chiếu chéo lẫn nhau:

```mermaid
graph TD
    subgraph SA ["ServiceAccount YAML (Đối tượng nhận quyền)"]
        saName["metadata:<br/>&nbsp;&nbsp;name: <b>spark-connect-sa</b>"]
    end

    subgraph RB ["RoleBinding YAML (Bộ keo liên kết)"]
        rbSubj["subjects:<br/>&nbsp;&nbsp;- kind: ServiceAccount<br/>&nbsp;&nbsp;&nbsp;&nbsp;name: <b>spark-connect-sa</b>"]
        rbRef["roleRef:<br/>&nbsp;&nbsp;kind: Role<br/>&nbsp;&nbsp;name: <b>spark-connect-role</b>"]
    end

    subgraph R ["Role YAML (Tập hợp quyền)"]
        rName["metadata:<br/>&nbsp;&nbsp;name: <b>spark-connect-role</b>"]
        rRules["rules:<br/>&nbsp;&nbsp;- apiGroups: ['']<br/>&nbsp;&nbsp;&nbsp;&nbsp;resources: [<b>'pods'</b>]<br/>&nbsp;&nbsp;&nbsp;&nbsp;verbs: [<b>'create'</b>]"]
    end

    rbSubj -->|1. Trùng khớp với tên của ServiceAccount| saName
    rbRef -->|2. Chỉ định Role muốn gán| rName
    rRules -->|3. Cấp quyền thực tế| Actions["Hành động được phép:<br/><b>Cho phép tạo Pod (create pods)</b>"]

    style saName fill:#e3f2fd,stroke:#1565c0,stroke-width:1px
    style rbSubj fill:#fffde7,stroke:#f57f17,stroke-width:1px
    style rbRef fill:#fffde7,stroke:#f57f17,stroke-width:1px
    style rName fill:#f1f8e9,stroke:#33691e,stroke-width:1px
    style rRules fill:#f1f8e9,stroke:#33691e,stroke-width:1px
    style Actions fill:#ffebee,stroke:#c62828,stroke-width:2px
```

* **Bước 1:** `RoleBinding` liệt kê `subjects` (đối tượng nhận quyền) bằng tên `spark-connect-sa`. Đối tượng này phải trùng khớp với `metadata.name` trong `ServiceAccount`.
* **Bước 2:** `RoleBinding` định nghĩa `roleRef` (vai trò tham chiếu) bằng tên `spark-connect-role`. Vai trò này phải trùng khớp với `metadata.name` trong `Role`.
* **Bước 3:** `Role` quy định chi tiết các tài nguyên (`resources`) và hành động (`verbs`) được thực hiện.

---

## 4. Luồng xử lý một Request trong K8s (API Request Flow)

Khi một Client (ví dụ: công cụ `kubectl` của bạn hoặc một Pod chạy Spark Driver) gửi một yêu cầu đến K8s API Server, luồng kiểm tra quyền diễn ra như sau:

```mermaid
sequenceDiagram
    autonumber
    actor Client as Client (User / Pod)
    participant API as K8s API Server
    participant Authn as 1. Authentication (Ai?)
    participant Authz as 2. Authorization (Có quyền không?)
    participant DB as etcd (Database)

    Client->>API: Gửi Request (Ví dụ: tạo Pod mới)
    
    Note over API,Authn: BƯỚC 1: XÁC THỰC DANH TÍNH
    API->>Authn: Kiểm tra Token, Cert hoặc OIDC
    Authn-->>API: Trả về danh tính (ví dụ: ServiceAccount 'spark-sa')
    
    Note over API,Authz: BƯỚC 2: PHÂN QUYỀN (RBAC)
    API->>Authz: Kiểm tra quyền hạn của 'spark-sa'
    
    rect rgb(240, 248, 255)
        Note over Authz: Hệ thống duyệt danh sách các Binding:<br/>1. Tìm các RoleBinding liên kết với 'spark-sa'<br/>2. Lấy Role/ClusterRole tương ứng<br/>3. Đối chiếu xem có quyền 'create' đối với tài nguyên 'pods' không
    end

    alt HỢP LỆ (Allowed)
        Authz-->>API: Cho phép (Allow)
        API->>DB: Ghi log & tạo Pod trong etcd
        DB-->>API: Xác nhận đã lưu dữ liệu
        API-->>Client: 201 Created (Tạo thành công)
    else KHÔNG HỢP LỆ (Denied)
        Authz-->>API: Từ chối (Deny)
        API-->>Client: 403 Forbidden (Không đủ quyền)
    end
```

---

## 5. Phân biệt Scope trong RBAC: Namespace vs Cluster

Việc hiểu sự khác biệt giữa hai cấp độ phạm vi (Namespace-scoped và Cluster-wide) là cực kỳ quan trọng:

| Khái niệm | Phạm vi áp dụng | Mô tả |
| :--- | :--- | :--- |
| **Role** | Namespace | Chỉ định nghĩa quyền trên tài nguyên **bên trong một Namespace nhất định** (ví dụ: pods, services, configmaps). |
| **ClusterRole** | Toàn bộ cụm | Định nghĩa quyền trên: <br>1. Tài nguyên thuộc Namespace (nhưng có thể tái sử dụng). <br>2. Tài nguyên cấp Cluster (ví dụ: `Node`, `PersistentVolume`, `Namespace`). <br>3. Đường dẫn không phải tài nguyên (ví dụ: `/healthz`). |
| **RoleBinding** | Namespace | Liên kết Subject với **Role** hoặc **ClusterRole**, nhưng **chỉ cấp quyền trong Namespace chứa RoleBinding đó**. |
| **ClusterRoleBinding** | Toàn bộ cụm | Liên kết Subject với **ClusterRole** và cấp quyền **trên toàn bộ các Namespace** và toàn cụm K8s. |

### Các mô hình phối hợp thường gặp:

1. **Role + RoleBinding**:
   * *Ý nghĩa:* Cấp quyền cho một ứng dụng chỉ hoạt động trong một Namespace duy nhất.
   * *Ví dụ:* Pod Spark Connect Driver chỉ được phép quản lý Executor trong namespace `spark-operator`.

2. **ClusterRole + RoleBinding (Khuyên dùng cho tính tái sử dụng)**:
   * *Ý nghĩa:* Định nghĩa một tập quyền chuẩn một lần (`ClusterRole` như `view` hoặc `edit`), sau đó dùng `RoleBinding` để gán cho các đối tượng ở từng Namespace cụ thể mà không cần khai báo lại các `Role` trùng lặp.

3. **ClusterRole + ClusterRoleBinding**:
   * *Ý nghĩa:* Cấp quyền quản trị viên, giám sát hệ thống hoặc các công cụ thu thập log (như Prometheus, Fluentd) cần đọc dữ liệu từ tất cả các namespace hoặc đọc thông tin phần cứng (`Nodes`).

---

## 6. Áp dụng thực tế: Case Study cụm Spark Connect

Quay lại ví dụ cấu hình cụm Spark Connect ở file [DEPLOY_SPARK_CONNECT.md](file:///Users/ducdn/Desktop/spark-connect/DEPLOY_SPARK_CONNECT.md):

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

### Phân tích luồng thực thi cụ thể:

```mermaid
graph LR
    %% Định nghĩa các node
    SA["ServiceAccount:<br/>'spark-connect-sa'"]
    Binding["RoleBinding:<br/>'spark-connect-role-binding'"]
    Role["Role:<br/>'spark-connect-role'"]
    
    subgraph Action ["Tác vụ Driver Pod thực hiện"]
        CreatePod["Tự động tạo Pod Executors"]
        ReadConfig["Đọc ConfigMaps cấu hình"]
        WatchStatus["Theo dõi trạng thái Pods"]
    end

    %% Luồng liên kết
    SA -->|Được gán bởi| Binding
    Binding -->|Tham chiếu tới| Role
    Role -->|Cho phép thực hiện| Action

    classDef saColor fill:#e3f2fd,stroke:#1565c0,stroke-width:1px;
    classDef bindColor fill:#fffde7,stroke:#f57f17,stroke-width:1px;
    classDef roleColor fill:#f1f8e9,stroke:#33691e,stroke-width:1px;
    
    class SA saColor;
    class Binding bindColor;
    class Role roleColor;
```

1. **Tại sao Driver Pod cần ServiceAccount này?**
   * Mặc định, các Pod chạy trong K8s được gán ServiceAccount `default` với quyền hạn cực kỳ hạn chế (không thể tạo Pod khác).
   * Khi Spark Connect Server chạy, nó đóng vai trò là Spark Driver. Theo cơ chế của Spark on K8s, Driver phải tự mình gọi API Kubernetes để tạo thêm các Pod **Executor** chạy các phân đoạn công việc nhỏ.
2. **Hành vi thực tế:**
   * Khi bạn khởi tạo cụm Spark Connect, Spark Operator sẽ gán `serviceAccount: spark-connect-sa` vào Driver Pod.
   * Khi ứng dụng Client gửi mã Python/SQL tới Driver Pod, Driver Pod sẽ dùng token của `spark-connect-sa` gửi yêu cầu tạo Pod lên API Server.
   * Nhờ có **RoleBinding** liên kết tới **Role** định nghĩa quyền tạo (`create`) tài nguyên `pods`, API Server duyệt yêu cầu và các Executor Pods được sinh ra thành công.
