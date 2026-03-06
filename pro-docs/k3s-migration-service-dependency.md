# Dify 服务依赖关系图（K3s 迁移参考）

## 核心服务依赖关系

```mermaid
flowchart TD
    subgraph 核心服务
        A[api] --> DB[(数据库<br>postgres)]
        A --> R[(Redis)]
        A --> PD[plugin_daemon]
        A --> SB[sandbox]
        A --> SP[ssrf_proxy]
        A --> VS[(向量库<br>weaviate)]
        
        W[worker] --> DB
        W --> R
        W --> PD
        W --> SB
        W --> SP
        W --> VS
        
        WB[worker_beat] --> DB
        WB --> R
        
        PD --> DB
        
        SB --> SP
        
        N[Ingress] --> A
        N --> WEB[web]
    end
    
    subgraph 外部访问
        U[用户] --> N
    end
    
    subgraph K3s 资源
        CM[ConfigMap] -.-> A
        CM -.-> W
        CM -.-> WB
        CM -.-> PD
        CM -.-> SB
        CM -.-> SP
        CM -.-> WEB
        
        SEC[Secret] -.-> A
        SEC -.-> W
        SEC -.-> WB
        SEC -.-> PD
        SEC -.-> DB
        SEC -.-> R
        SEC -.-> VS
        
        PVC[PersistentVolumeClaim] -.-> DB
        PVC -.-> R
        PVC -.-> VS
        PVC -.-> A
        PVC -.-> PD
    end
    
    subgraph 网络
        A --- Net[K3s 网络]
        W --- Net
        WB --- Net
        PD --- Net
        SB --- Net
        SP --- Net
        DB --- Net
        R --- Net
        VS --- Net
        WEB --- Net
        N --- Net
    end
```

## 服务依赖详细说明

### 1. api 服务
- **依赖**：
  - 数据库（postgres）
  - Redis（缓存、Celery broker）
  - plugin_daemon（插件管理）
  - sandbox（代码执行）
  - ssrf_proxy（安全代理）
  - 向量库（weaviate）
- **K3s 资源**：
  - Deployment
  - Service
  - ConfigMap（环境变量）
  - Secret（敏感配置）
  - PVC（存储）

### 2. worker 服务
- **依赖**：
  - 数据库（postgres）
  - Redis（缓存、Celery broker）
  - plugin_daemon（插件执行）
  - sandbox（代码执行）
  - ssrf_proxy（安全代理）
  - 向量库（weaviate）
- **K3s 资源**：
  - Deployment
  - ConfigMap（环境变量）
  - Secret（敏感配置）

### 3. worker_beat 服务
- **依赖**：
  - 数据库（postgres）
  - Redis（定时任务调度）
- **K3s 资源**：
  - Deployment
  - ConfigMap（环境变量）
  - Secret（敏感配置）

### 4. web 服务
- **依赖**：无直接依赖，通过 Ingress 访问 api
- **K3s 资源**：
  - Deployment
  - Service
  - ConfigMap（环境变量）

### 5. plugin_daemon 服务
- **依赖**：
  - 数据库（postgres）
- **K3s 资源**：
  - Deployment
  - Service
  - ConfigMap（环境变量）
  - Secret（敏感配置）
  - PVC（存储）

### 6. sandbox 服务
- **依赖**：
  - ssrf_proxy（HTTP/HTTPS 代理）
- **K3s 资源**：
  - Deployment
  - Service
  - ConfigMap（环境变量）

### 7. ssrf_proxy 服务
- **依赖**：无直接依赖
- **K3s 资源**：
  - Deployment
  - Service
  - ConfigMap（环境变量）

### 8. 数据服务
- **数据库**（postgres）：
  - 无直接依赖
  - K3s 资源：Deployment、Service、Secret、PVC
- **Redis**：
  - 无直接依赖
  - K3s 资源：Deployment、Service、Secret、PVC
- **向量库**（weaviate）：
  - 无直接依赖
  - K3s 资源：Deployment、Service、Secret、PVC

## K3s 迁移注意事项

1. **网络配置**：
   - K3s 使用默认的 CNI 网络（通常是 Flannel）
   - 服务之间通过 Service 名称进行通信
   - 不需要额外创建网络，使用默认命名空间网络即可

2. **存储配置**：
   - 使用 PVC 作为持久化存储
   - 确保 StorageClass 配置正确
   - 对于生产环境，建议使用持久化存储解决方案

3. **依赖顺序**：
   - 数据服务（数据库、Redis、向量库）必须先启动
   - 核心服务（api、worker、worker_beat）依赖数据服务
   - 辅助服务（plugin_daemon、sandbox、ssrf_proxy）依赖核心服务
   - 前端服务（web）和 Ingress 最后部署

4. **环境变量**：
   - 使用 ConfigMap 存储非敏感配置
   - 使用 Secret 存储敏感配置（密码、API 密钥等）
   - 确保所有环境变量从 docker-compose 正确迁移

5. **健康检查**：
   - 为所有服务配置 livenessProbe 和 readinessProbe
   - 确保服务启动顺序正确，避免依赖服务未就绪导致的启动失败

6. **资源配置**：
   - 根据实际需求配置 CPU 和内存资源请求和限制
   - 避免资源不足导致的服务不稳定

## 部署顺序建议

1. **准备阶段**：
   - 创建命名空间
   - 配置 StorageClass
   - 准备 ConfigMap 和 Secret

2. **数据服务部署**：
   - 部署 PostgreSQL 数据库
   - 部署 Redis
   - 部署 Weaviate 向量库
   - 验证数据服务启动正常

3. **核心服务部署**：
   - 部署 api 服务
   - 部署 worker 服务
   - 部署 worker_beat 服务
   - 验证核心服务启动正常

4. **辅助服务部署**：
   - 部署 plugin_daemon 服务
   - 部署 sandbox 服务
   - 部署 ssrf_proxy 服务
   - 验证辅助服务启动正常

5. **前端和访问配置**：
   - 部署 web 服务
   - 配置 Ingress
   - 验证外部访问正常

6. **验证和测试**：
   - 进行功能验证
   - 进行性能测试
   - 进行安全测试

7. **监控和维护**：
   - 配置监控
   - 配置日志收集
   - 制定维护计划