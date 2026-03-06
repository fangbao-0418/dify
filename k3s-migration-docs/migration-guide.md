# Dify 迁移到 K3s 操作指南

## 1. 迁移准备

### 1.1 环境检查
- ✅ K3s 集群已搭建完成
- ✅ kubectl 命令已配置并能正常访问 K3s 集群
- ✅ 现有 Dify 服务运行正常
- ✅ 备份现有数据（数据库、Redis、向量库等）
- ✅ 确保 K3s 集群有足够的资源（CPU、内存、存储）

### 1.2 工具准备
- **kubectl**：用于操作 K3s 集群
- **helm**（可选）：用于管理 K3s 应用
- **pg_dump/psql**：用于数据库备份和恢复
- **redis-cli**：用于 Redis 数据迁移
- **备份工具**：用于备份现有数据

### 1.3 配置准备
- 检查并更新 `k3s-deployment/configmap.yaml` 中的配置
- 检查并更新 `k3s-deployment/secret.yaml` 中的敏感信息
- 确保 PVC 配置符合实际存储需求

## 2. 迁移步骤

### 2.1 步骤 1：创建命名空间

```bash
kubectl apply -f k3s-deployment/namespace.yaml
```

### 2.2 步骤 2：创建配置文件

1. **创建 ConfigMap**：
   ```bash
   kubectl apply -f k3s-deployment/configmap.yaml
   ```

2. **创建 Secret**：
   ```bash
   kubectl apply -f k3s-deployment/secret.yaml
   ```

### 2.3 步骤 3：创建持久卷声明

```bash
kubectl apply -f k3s-deployment/pvc.yaml
```

### 2.4 步骤 4：部署数据服务

1. **部署 PostgreSQL**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-postgres.yaml
   ```
   - 等待 PostgreSQL 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=postgres -n dify --timeout=300s
     ```

2. **部署 Redis**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-redis.yaml
   ```
   - 等待 Redis 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=redis -n dify --timeout=300s
     ```

3. **部署 Weaviate（向量库）**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-weaviate.yaml
   ```
   - 等待 Weaviate 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=weaviate -n dify --timeout=600s
     ```

### 2.5 步骤 5：部署核心服务

1. **部署 API 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-api.yaml
   ```
   - 等待 API 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=api -n dify --timeout=300s
     ```

2. **部署 Worker 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-worker.yaml
   ```
   - 等待 Worker 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=worker -n dify --timeout=300s
     ```

3. **部署 Worker Beat 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-worker-beat.yaml
   ```
   - 等待 Worker Beat 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=worker-beat -n dify --timeout=300s
     ```

### 2.6 步骤 6：部署辅助服务

1. **部署 Web 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-web.yaml
   ```
   - 等待 Web 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=web -n dify --timeout=300s
     ```

2. **部署 Plugin Daemon 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-plugin-daemon.yaml
   ```
   - 等待 Plugin Daemon 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=plugin-daemon -n dify --timeout=300s
     ```

3. **部署 Sandbox 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-sandbox.yaml
   ```
   - 等待 Sandbox 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=sandbox -n dify --timeout=300s
     ```

4. **部署 SSRF Proxy 服务**：
   ```bash
   kubectl apply -f k3s-deployment/deployment-ssrf-proxy.yaml
   ```
   - 等待 SSRF Proxy 服务就绪：
     ```bash
     kubectl wait --for=condition=ready pod -l app=ssrf-proxy -n dify --timeout=300s
     ```

### 2.7 步骤 7：部署 Ingress

```bash
kubectl apply -f k3s-deployment/ingress.yaml
```

### 2.8 步骤 8：数据迁移

#### 8.1 数据库迁移
1. **从现有 PostgreSQL 导出数据**：
   ```bash
   pg_dump -h localhost -U postgres -d dify -F c > dify_db_backup.dump
   ```

2. **将备份文件复制到 K3s 集群**：
   ```bash
   kubectl cp dify_db_backup.dump dify/$(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}'):/tmp/
   ```

3. **导入到 K3s 中的 PostgreSQL**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- pg_restore -U postgres -d dify /tmp/dify_db_backup.dump
   ```

#### 8.2 Redis 数据迁移
1. **从现有 Redis 导出数据**：
   ```bash
   redis-cli -a difyai123456 save
   cp /path/to/redis/dump.rdb redis_backup.rdb
   ```

2. **将备份文件复制到 K3s 集群**：
   ```bash
   kubectl cp redis_backup.rdb dify/$(kubectl get pod -l app=redis -n dify -o jsonpath='{.items[0].metadata.name}'):/data/
   ```

3. **重启 Redis Pod**：
   ```bash
   kubectl delete pod $(kubectl get pod -l app=redis -n dify -o jsonpath='{.items[0].metadata.name}') -n dify
   ```

#### 8.3 向量库数据迁移
1. **从现有 Weaviate 导出数据**：
   ```bash
   # 使用 Weaviate 的备份 API
   curl -X POST http://localhost:8080/v1/backups/create?backupId=dify-backup -H "Authorization: Bearer <api-key>"
   ```

2. **将备份文件复制到 K3s 集群**：
   ```bash
   kubectl cp /path/to/weaviate/backups dify/$(kubectl get pod -l app=weaviate -n dify -o jsonpath='{.items[0].metadata.name}'):/var/lib/weaviate/backups/
   ```

3. **导入到 K3s 中的 Weaviate**：
   ```bash
   # 使用 Weaviate 的恢复 API
   curl -X POST http://weaviate:8080/v1/backups/restore?backupId=dify-backup -H "Authorization: Bearer <api-key>"
   ```

### 2.9 步骤 9：验证服务状态

1. **检查所有 Pod 是否正常运行**：
   ```bash
   kubectl get pods -n dify
   ```

2. **检查服务是否正常**：
   ```bash
   kubectl get services -n dify
   ```

3. **检查 Ingress 是否正常**：
   ```bash
   kubectl get ingress -n dify
   ```

4. **测试服务访问**：
   ```bash
   # 测试 API 服务
   curl http://dify.local/api/health
   
   # 测试 Web 服务
   curl http://dify.local/
   ```

### 2.10 步骤 10：切换流量

1. **更新 DNS 或负载均衡器**：将流量指向 K3s 集群
2. **测试所有功能**：确保所有功能正常运行
3. **确认迁移成功**：验证数据完整性和服务稳定性
4. **停止旧服务**：确认迁移成功后，停止旧的 docker-compose 服务

## 3. 配置调整

### 3.1 环境变量调整

- 根据实际情况调整 ConfigMap 中的配置
- 特别是以下配置项：
  - `CONSOLE_API_URL`：控制台 API URL
  - `CONSOLE_WEB_URL`：控制台 Web URL
  - `SERVICE_API_URL`：服务 API URL
  - `APP_API_URL`：应用 API URL
  - `APP_WEB_URL`：应用 Web URL
  - `FILES_URL`：文件服务 URL

### 3.2 资源调整

- 根据集群资源情况，调整各服务的 CPU 和内存请求与限制
- 示例：
  ```yaml
  resources:
    requests:
      cpu: "500m"
      memory: "1Gi"
    limits:
      cpu: "1"
      memory: "2Gi"
  ```

- 调整副本数以适应负载：
  ```yaml
  replicas: 2
  ```

### 3.3 网络配置

- 确保 Ingress 配置正确，路由规则无误
- 确保服务之间的网络通信正常
- 如需修改 Ingress 主机名，更新 `ingress.yaml` 中的 `host` 字段

## 4. 常见问题与解决方案

### 4.1 服务启动失败

- **检查 Pod 日志**：
  ```bash
  kubectl logs <pod-name> -n dify
  ```
- **检查配置是否正确**：确认 ConfigMap 和 Secret 配置无误
- **检查持久卷是否挂载成功**：
  ```bash
  kubectl describe pod <pod-name> -n dify
  ```

### 4.2 数据库连接失败

- **检查数据库 Pod 是否正常运行**：
  ```bash
  kubectl get pods -l app=postgres -n dify
  ```
- **检查数据库连接配置是否正确**：确认 `DB_HOST`、`DB_PORT`、`DB_PASSWORD` 等配置
- **检查网络是否可达**：
  ```bash
  kubectl exec -it <api-pod> -n dify -- ping postgres
  ```

### 4.3 向量库连接失败

- **检查向量库 Pod 是否正常运行**：
  ```bash
  kubectl get pods -l app=weaviate -n dify
  ```
- **检查向量库连接配置是否正确**：确认 `WEAVIATE_ENDPOINT`、`WEAVIATE_API_KEY` 等配置
- **检查网络是否可达**：
  ```bash
  kubectl exec -it <api-pod> -n dify -- curl http://weaviate:8080/v1/meta
  ```

### 4.4 Ingress 访问失败

- **检查 Ingress 配置是否正确**：
  ```bash
  kubectl describe ingress dify-ingress -n dify
  ```
- **检查 Traefik 或其他 Ingress Controller 是否正常运行**：
  ```bash
  kubectl get pods -n kube-system | grep traefik
  ```
- **检查服务是否正常运行**：
  ```bash
  kubectl get services -n dify
  ```

### 4.5 数据迁移失败

- **检查备份文件是否完整**：确认备份文件大小和格式正确
- **检查目标服务是否就绪**：确保目标数据库、Redis、向量库服务正常运行
- **检查权限是否正确**：确保迁移过程中有足够的权限

## 5. 最佳实践

### 5.1 监控与日志

- **配置 Prometheus 和 Grafana**：监控 K3s 集群和 Dify 服务
- **配置 ELK 或其他日志系统**：收集和分析服务日志
- **设置告警**：对关键指标设置告警，及时发现问题

### 5.2 备份策略

- **定期备份数据库**：使用 CronJob 定期执行数据库备份
- **定期备份持久卷数据**：使用 Velero 等工具备份持久卷
- **制定灾难恢复计划**：确保在发生故障时能够快速恢复

### 5.3 扩展策略

- **使用 HPA（水平 Pod 自动缩放）**：根据 CPU 和内存使用率自动调整副本数
  ```yaml
  apiVersion: autoscaling/v2
  kind: HorizontalPodAutoscaler
  metadata:
    name: api-hpa
    namespace: dify
  spec:
    scaleTargetRef:
      apiVersion: apps/v1
      kind: Deployment
      name: api
    minReplicas: 1
    maxReplicas: 5
    metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
    - type: Resource
      resource:
        name: memory
        target:
          type: Utilization
          averageUtilization: 80
  ```

- **考虑使用集群自动缩放器**：根据集群负载自动调整节点数量

### 5.4 安全最佳实践

- **定期更新镜像**：使用最新的安全补丁
- **限制 Pod 权限**：使用最小权限原则
- **加密敏感数据**：确保 Secret 中的敏感数据得到适当保护
- **配置网络策略**：限制服务之间的网络通信

## 6. 总结

通过以上步骤，您可以将 Dify 从 docker-compose 成功迁移到 K3s 集群，获得更好的可运维性、可扩展性和可靠性。在迁移过程中，请注意以下几点：

1. **数据备份**：在迁移前一定要备份所有数据，确保数据安全
2. **逐步迁移**：按照步骤顺序执行，确保每个服务都正常运行后再进行下一步
3. **验证测试**：在切换流量前，充分测试所有功能，确保服务正常
4. **监控运维**：迁移后建立完善的监控和运维体系，确保服务稳定运行

祝您迁移顺利！