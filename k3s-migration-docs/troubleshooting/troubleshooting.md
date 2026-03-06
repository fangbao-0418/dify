# 故障排除指南

## 常见问题与解决方案

### 1. 服务启动失败

**症状**：Pod 状态显示 `CrashLoopBackOff` 或 `Error`

**解决方案**：
- 检查 Pod 日志：
  ```bash
  kubectl logs <pod-name> -n dify
  ```
- 检查 Pod 描述信息：
  ```bash
  kubectl describe pod <pod-name> -n dify
  ```
- 常见原因：
  - 配置错误：检查 ConfigMap 和 Secret 配置
  - 依赖服务未就绪：确保数据库、Redis 等服务已正常运行
  - 资源不足：检查集群资源是否足够
  - 网络问题：检查网络连接是否正常

### 2. 数据库连接失败

**症状**：API 服务无法连接到数据库

**解决方案**：
- 检查数据库 Pod 是否正常运行：
  ```bash
  kubectl get pods -l app=postgres -n dify
  ```
- 检查数据库服务是否正常：
  ```bash
  kubectl get services -l app=postgres -n dify
  ```
- 检查数据库连接配置：
  - 确认 `DB_HOST` 配置为 `postgres`
  - 确认 `DB_PASSWORD` 配置正确
- 测试网络连接：
  ```bash
  kubectl exec -it <api-pod> -n dify -- ping postgres
  kubectl exec -it <api-pod> -n dify -- telnet postgres 5432
  ```

### 3. Redis 连接失败

**症状**：API 服务或 Worker 服务无法连接到 Redis

**解决方案**：
- 检查 Redis Pod 是否正常运行：
  ```bash
  kubectl get pods -l app=redis -n dify
  ```
- 检查 Redis 服务是否正常：
  ```bash
  kubectl get services -l app=redis -n dify
  ```
- 检查 Redis 连接配置：
  - 确认 `REDIS_HOST` 配置为 `redis`
  - 确认 `REDIS_PASSWORD` 配置正确
- 测试 Redis 连接：
  ```bash
  kubectl exec -it <api-pod> -n dify -- redis-cli -h redis -a difyai123456 ping
  ```

### 4. 向量库连接失败

**症状**：API 服务无法连接到 Weaviate

**解决方案**：
- 检查 Weaviate Pod 是否正常运行：
  ```bash
  kubectl get pods -l app=weaviate -n dify
  ```
- 检查 Weaviate 服务是否正常：
  ```bash
  kubectl get services -l app=weaviate -n dify
  ```
- 检查 Weaviate 连接配置：
  - 确认 `WEAVIATE_ENDPOINT` 配置为 `http://weaviate:8080`
  - 确认 `WEAVIATE_API_KEY` 配置正确
- 测试 Weaviate 连接：
  ```bash
  kubectl exec -it <api-pod> -n dify -- curl http://weaviate:8080/v1/meta
  ```

### 5. Ingress 访问失败

**症状**：无法通过 Ingress 访问 Dify 服务

**解决方案**：
- 检查 Ingress 配置：
  ```bash
  kubectl describe ingress dify-ingress -n dify
  ```
- 检查 Ingress Controller 是否正常运行（K3s 默认使用 Traefik）：
  ```bash
  kubectl get pods -n kube-system | grep traefik
  ```
- 检查服务是否正常运行：
  ```bash
  kubectl get services -n dify
  ```
- 检查 DNS 配置：
  - 确保 `dify.local` 已解析到 K3s 集群的 IP 地址
  - 或在本地 `/etc/hosts` 文件中添加解析
- 测试 Ingress 访问：
  ```bash
  curl http://dify.local/api/health
  ```

### 6. 数据迁移失败

**症状**：数据导入过程中出现错误

**解决方案**：
- 检查备份文件是否完整：
  ```bash
  ls -lh dify_db_backup.dump
  ```
- 检查目标服务是否就绪：
  ```bash
  kubectl wait --for=condition=ready pod -l app=postgres -n dify --timeout=300s
  ```
- 检查导入命令是否正确：
  - 确认数据库名称正确
  - 确认用户权限足够
- 查看导入日志：
  ```bash
  kubectl exec -it <postgres-pod> -n dify -- pg_restore -U postgres -d dify /tmp/dify_db_backup.dump
  ```

### 7. 服务资源不足

**症状**：Pod 状态显示 `OOMKilled` 或 `Evicted`

**解决方案**：
- 检查 Pod 资源配置：
  - 根据实际情况调整 `resources.requests` 和 `resources.limits`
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
- 检查集群资源：
  ```bash
  kubectl describe node
  ```
- 考虑添加更多节点或调整服务副本数

### 8. 网络策略问题

**症状**：服务之间无法通信

**解决方案**：
- 检查网络策略配置：
  - 如果配置了 NetworkPolicy，确保允许服务之间的通信
- 测试服务之间的网络连接：
  ```bash
  kubectl exec -it <api-pod> -n dify -- ping <service-name>
  ```
- 检查 K3s 网络插件状态：
  ```bash
  kubectl get pods -n kube-system | grep cni
  ```

## 日志查看技巧

### 查看 Pod 日志
```bash
# 查看最新日志
kubectl logs <pod-name> -n dify

# 查看日志流
kubectl logs -f <pod-name> -n dify

# 查看前 100 行日志
kubectl logs --tail=100 <pod-name> -n dify

# 查看特定容器的日志
kubectl logs <pod-name> -c <container-name> -n dify
```

### 查看事件
```bash
# 查看命名空间中的所有事件
kubectl get events -n dify

# 查看特定 Pod 的事件
kubectl describe pod <pod-name> -n dify | grep -A 20 "Events"
```

## 紧急恢复措施

### 1. 回滚到旧环境

如果迁移过程中出现严重问题，可以回滚到旧的 docker-compose 环境：

1. 停止 K3s 中的 Dify 服务：
   ```bash
   kubectl delete namespace dify
   ```

2. 启动旧的 docker-compose 服务：
   ```bash
   cd /path/to/dify/docker
   docker-compose up -d
   ```

### 2. 恢复数据

如果数据迁移出现问题，可以从备份恢复：

1. 停止相关服务：
   ```bash
   kubectl scale deployment postgres -n dify --replicas=0
   ```

2. 恢复数据：
   - 对于 PostgreSQL：使用 pg_restore 从备份恢复
   - 对于 Redis：复制备份的 dump.rdb 文件并重启服务
   - 对于 Weaviate：使用备份/恢复 API

3. 重启服务：
   ```bash
   kubectl scale deployment postgres -n dify --replicas=1
   ```

## 联系支持

如果遇到无法解决的问题，可以联系 Dify 支持团队：

- GitHub Issues：https://github.com/langgenius/dify/issues
- Discord 社区：https://discord.gg/dify-ai
- 官方文档：https://docs.dify.ai

## 最佳实践

1. **提前测试**：在正式迁移前，在测试环境中进行完整的迁移测试
2. **备份数据**：在迁移前备份所有数据，确保数据安全
3. **监控服务**：迁移过程中监控服务状态，及时发现问题
4. **逐步迁移**：按照步骤顺序执行，确保每个服务都正常运行后再进行下一步
5. **文档记录**：记录迁移过程中的问题和解决方案，为后续维护提供参考