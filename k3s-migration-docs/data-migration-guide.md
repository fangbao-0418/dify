# 数据迁移详细指南

## 1. 概述

数据迁移是将 Dify 从 docker-compose 迁移到 K3s 过程中的关键步骤。本指南详细介绍如何迁移数据库、Redis 和向量库中的数据，确保数据完整性和服务连续性。

## 2. 迁移前准备

### 2.1 备份现有数据

在开始迁移前，必须备份所有现有数据：

1. **停止服务**（可选）：
   ```bash
   cd /path/to/dify/docker
   docker-compose down
   ```

2. **备份数据库**：
   ```bash
   docker exec -it docker-db_postgres-1 pg_dump -U postgres -d dify -F c > dify_db_backup.dump
   ```

3. **备份 Redis**：
   ```bash
   docker exec -it docker-redis-1 redis-cli save
   docker cp docker-redis-1:/data/dump.rdb redis_backup.rdb
   ```

4. **备份 Weaviate**（向量库）：
   ```bash
   # 使用 Weaviate 的备份 API
   curl -X POST http://localhost:8080/v1/backups/create?backupId=dify-backup -H "Authorization: Bearer <api-key>"
   # 复制备份文件
   docker cp docker-weaviate-1:/var/lib/weaviate/backups ./weaviate_backups
   ```

### 2.2 验证备份文件

确保备份文件完整且可用于恢复：

```bash
# 检查数据库备份文件
ls -lh dify_db_backup.dump

# 检查 Redis 备份文件
ls -lh redis_backup.rdb

# 检查 Weaviate 备份文件
ls -lh ./weaviate_backups/dify-backup/
```

## 3. 数据库迁移

### 3.1 导出数据

从现有 PostgreSQL 数据库导出数据：

```bash
# 方法 1：使用 pg_dump（推荐）
pgsql -h localhost -U postgres -d dify -F c > dify_db_backup.dump

# 方法 2：从 Docker 容器导出
docker exec -it <postgres-container> pg_dump -U postgres -d dify -F c > dify_db_backup.dump
```

### 3.2 导入数据

将数据导入到 K3s 中的 PostgreSQL：

1. **将备份文件复制到 K3s 集群**：
   ```bash
   kubectl cp dify_db_backup.dump dify/$(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}'):/tmp/
   ```

2. **导入数据**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- pg_restore -U postgres -d dify /tmp/dify_db_backup.dump
   ```

3. **验证数据导入**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- psql -U postgres -d dify -c "SELECT count(*) FROM users;"
   ```

## 4. Redis 数据迁移

### 4.1 导出数据

从现有 Redis 导出数据：

```bash
# 方法 1：使用 redis-cli
redis-cli -h localhost -a difyai123456 save
cp /path/to/redis/dump.rdb redis_backup.rdb

# 方法 2：从 Docker 容器导出
docker exec -it <redis-container> redis-cli save
docker cp <redis-container>:/data/dump.rdb redis_backup.rdb
```

### 4.2 导入数据

将数据导入到 K3s 中的 Redis：

1. **将备份文件复制到 K3s 集群**：
   ```bash
   kubectl cp redis_backup.rdb dify/$(kubectl get pod -l app=redis -n dify -o jsonpath='{.items[0].metadata.name}'):/data/
   ```

2. **重启 Redis Pod**：
   ```bash
   kubectl delete pod $(kubectl get pod -l app=redis -n dify -o jsonpath='{.items[0].metadata.name}') -n dify
   ```

3. **验证数据导入**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=redis -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- redis-cli -a difyai123456 keys "*"
   ```

## 5. 向量库数据迁移

### 5.1 Weaviate 数据迁移

#### 5.1.1 导出数据

从现有 Weaviate 导出数据：

```bash
# 创建备份
curl -X POST http://localhost:8080/v1/backups/create?backupId=dify-backup -H "Authorization: Bearer <api-key>"

# 等待备份完成
curl -X GET http://localhost:8080/v1/backups/dify-backup/status

# 复制备份文件
docker cp <weaviate-container>:/var/lib/weaviate/backups ./weaviate_backups
```

#### 5.1.2 导入数据

将数据导入到 K3s 中的 Weaviate：

1. **将备份文件复制到 K3s 集群**：
   ```bash
   kubectl cp ./weaviate_backups/dify-backup dify/$(kubectl get pod -l app=weaviate -n dify -o jsonpath='{.items[0].metadata.name}'):/var/lib/weaviate/backups/
   ```

2. **导入备份**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=weaviate -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- curl -X POST http://localhost:8080/v1/backups/restore?backupId=dify-backup -H "Authorization: Bearer <api-key>"
   ```

3. **验证数据导入**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=weaviate -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- curl -X GET http://localhost:8080/v1/schema -H "Authorization: Bearer <api-key>"
   ```

### 5.2 其他向量库数据迁移

如果使用其他向量库，如 Qdrant、Milvus 等，请参考相应的官方文档进行数据迁移。

## 6. 存储数据迁移

### 6.1 上传文件迁移

将现有存储中的上传文件迁移到 K3s 环境：

1. **从现有环境复制文件**：
   ```bash
   docker cp <api-container>:/app/api/storage ./storage_backup
   ```

2. **将文件复制到 K3s 环境**：
   ```bash
   kubectl cp ./storage_backup dify/$(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}'):/app/api/
   ```

3. **设置正确的权限**：
   ```bash
   kubectl exec -it $(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- chown -R 1001:1001 /app/api/storage
   ```

## 7. 数据迁移验证

### 7.1 验证数据库

```bash
# 检查数据库连接
kubectl exec -it $(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- python -c "import psycopg2; conn = psycopg2.connect(host='postgres', port=5432, dbname='dify', user='postgres', password='difyai123456'); print('Database connection successful'); conn.close()"

# 检查数据完整性
kubectl exec -it $(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- psql -U postgres -d dify -c "SELECT count(*) FROM users;"
kubectl exec -it $(kubectl get pod -l app=postgres -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- psql -U postgres -d dify -c "SELECT count(*) FROM apps;"
```

### 7.2 验证 Redis

```bash
# 检查 Redis 连接
kubectl exec -it $(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- python -c "import redis; r = redis.Redis(host='redis', port=6379, password='difyai123456'); print('Redis connection successful'); r.close()"

# 检查数据完整性
kubectl exec -it $(kubectl get pod -l app=redis -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- redis-cli -a difyai123456 keys "*"
```

### 7.3 验证向量库

```bash
# 检查 Weaviate 连接
kubectl exec -it $(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- curl http://weaviate:8080/v1/meta

# 检查数据完整性
kubectl exec -it $(kubectl get pod -l app=weaviate -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- curl -X GET http://localhost:8080/v1/schema
```

### 7.4 验证存储

```bash
# 检查存储目录
kubectl exec -it $(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- ls -la /app/api/storage

# 检查文件数量
kubectl exec -it $(kubectl get pod -l app=api -n dify -o jsonpath='{.items[0].metadata.name}') -n dify -- find /app/api/storage -type f | wc -l
```

## 8. 常见问题与解决方案

### 8.1 数据库导入失败

**症状**：pg_restore 命令执行失败

**解决方案**：
- 检查备份文件是否完整
- 确保目标数据库已创建
- 确保用户权限足够
- 查看导入日志：
  ```bash
  kubectl exec -it <postgres-pod> -n dify -- pg_restore -v -U postgres -d dify /tmp/dify_db_backup.dump
  ```

### 8.2 Redis 数据丢失

**症状**：Redis 启动后数据为空

**解决方案**：
- 确保 dump.rdb 文件复制到正确的目录
- 确保文件权限正确
- 检查 Redis 日志：
  ```bash
  kubectl logs <redis-pod> -n dify
  ```

### 8.3 向量库数据迁移失败

**症状**：Weaviate 备份恢复失败

**解决方案**：
- 检查备份文件是否完整
- 确保 Weaviate 服务正常运行
- 查看 Weaviate 日志：
  ```bash
  kubectl logs <weaviate-pod> -n dify
  ```

### 8.4 存储文件权限问题

**症状**：API 服务无法访问存储文件

**解决方案**：
- 设置正确的文件权限：
  ```bash
  kubectl exec -it <api-pod> -n dify -- chown -R 1001:1001 /app/api/storage
  ```

## 9. 最佳实践

1. **备份验证**：在迁移前验证备份文件的完整性
2. **测试迁移**：在测试环境中先进行数据迁移测试
3. **增量迁移**：对于大型数据库，考虑使用增量迁移策略
4. **监控迁移**：在迁移过程中监控系统资源和服务状态
5. **回滚计划**：准备好回滚方案，以防迁移失败
6. **文档记录**：记录迁移过程中的问题和解决方案

## 10. 总结

数据迁移是 Dify 从 docker-compose 迁移到 K3s 过程中的关键环节。通过本指南的步骤，您可以确保数据的完整性和服务的连续性。在迁移过程中，一定要注意备份数据、验证备份文件、按照正确的步骤执行迁移，并在迁移后进行充分的验证。

祝您迁移顺利！