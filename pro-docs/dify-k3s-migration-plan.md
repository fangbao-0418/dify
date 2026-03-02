# Dify 迁移到 K3s 方案

## 1. 目标与范围

目标：将当前基于 `docker-compose` 的 Dify 部署迁移到 K3s，提升可运维性（滚动升级、弹性扩缩、服务治理、统一监控告警）。

范围基于当前仓库中的核心服务：

- 应用层：`api`、`worker`、`worker_beat`、`web`
- 辅助层：`plugin_daemon`、`sandbox`、`ssrf_proxy`
- 网关层：`nginx`（迁移后建议由 Ingress Controller 取代）
- 数据层：`postgres/mysql`、`redis`、`weaviate`

---

## 2. 当前架构基线（来自 compose）

关键入口：

- `docker/docker-compose.yaml`
- `docker/docker-compose.middleware.yaml`

现状特点：

1. `api`、`worker`、`worker_beat` 共享大量环境变量（`shared-api-worker-env`）并依赖 Redis/DB。
2. 邮件、索引、异步任务依赖 Celery worker（`MODE=worker`）。
3. 向量库默认可用 Weaviate（`VECTOR_STORE=weaviate`）。
4. `sandbox + ssrf_proxy` 组成受限网络执行路径。
5. 本地持久化卷较多（`./volumes/...`），迁移到 K8s 必须重构为 PVC 或外部托管。

---

## 3. 迁移原则

1. 先应用、后数据：先把无状态服务迁到 K3s，数据服务先保留现有或托管化，降低风险。
2. 先并行、后切流：新旧环境并行运行，通过网关灰度切换流量。
3. 可回滚：任意阶段失败都能快速切回 docker-compose。
4. 参数一致：确保 `.env` 到 K8s `ConfigMap/Secret` 的 1:1 映射。

---

## 4. 目标架构（K3s）

建议命名空间：`dify`

核心资源映射：

- `Deployment`
  - `dify-api`（MODE=api）
  - `dify-worker`（MODE=worker）
  - `dify-worker-beat`（MODE=beat）
  - `dify-web`
  - `dify-plugin-daemon`
  - `dify-sandbox`
  - `dify-ssrf-proxy`
- `Service`
  - 每个 Deployment 对应 ClusterIP
- `Ingress`
  - `/` -> `dify-web`
  - `/console/api`、`/api` -> `dify-api`
- `ConfigMap`
  - 非敏感配置（大部分功能开关）
- `Secret`
  - DB 密码、Redis 密码、API keys、SMTP/Resend 等
- `PersistentVolumeClaim`
  - `api/storage`
  - `plugin_daemon/storage`
  - （若自建）`postgres`、`redis`、`weaviate` 数据卷

---

## 5. 两种落地路线（推荐 A）

## A. 分层迁移（推荐）

- 阶段 1：仅迁移无状态应用（api/web/worker/beat/plugin_daemon/sandbox/ssrf_proxy）到 K3s
- 阶段 2：DB、Redis、Weaviate 先继续用现有 docker 或改为托管服务
- 阶段 3：再迁移数据层到 K3s（StatefulSet 或 Helm）

优点：

- 风险低，迁移窗口短
- 更容易快速回滚

## B. 一次性全量迁移

- 应用层 + 数据层同批切换

缺点：

- 风险显著高，排障维度多
- 对存储与网络一致性要求高

---

## 6. 服务级迁移设计

### 6.1 api / worker / worker_beat

建议：

- 用同一镜像 `langgenius/dify-api`，通过 `MODE` 区分角色
- `dify-worker` 设置 `replicas >= 2`
- `dify-worker-beat` 保持单副本，防止重复调度
- 健康探针：
  - `api`：HTTP `/health`（若已有）或进程探活
  - `worker/beat`：`exec` 探针检查主进程

关键注意：

- 邮件找回密码等异步流程依赖 worker；worker 不可缺席
- Redis 连接必须与 Celery broker/result backend 参数保持一致

### 6.2 web

建议：

- 单独 Deployment + Service
- Ingress 把前端域名流量路由到 `web`
- 环境变量保留：`CONSOLE_API_URL`、`APP_API_URL` 等

### 6.3 plugin_daemon

建议：

- 独立 Deployment
- 保留 PVC 挂载（插件缓存、执行目录）
- 暴露内部 Service 给 `api` 调用（`PLUGIN_DIFY_INNER_API_URL` 反向也要对齐）

### 6.4 sandbox + ssrf_proxy

建议：

- 两者分开 Deployment
- 使用 `NetworkPolicy` 限制 `sandbox` 外联能力（按当前 SSRF 保护设计）
- 保证 `sandbox` 访问代理地址在集群内可解析

### 6.5 数据层

推荐优先级：

1. PostgreSQL：优先外部托管（RDS/自建高可用）
2. Redis：优先外部托管（托管 Redis 或哨兵架构）
3. Weaviate：可先用现有容器，稳定后迁 K8s

若必须上 K3s 自建：

- PostgreSQL / Redis / Weaviate 使用 StatefulSet + PVC
- 明确 StorageClass（本地盘、NFS、Longhorn）
- 数据备份与恢复必须先演练

---

## 7. 配置迁移矩阵（.env -> K8s）

建议按下面分层：

1. `dify-config`（ConfigMap）
- `VECTOR_STORE`
- `WEAVIATE_ENDPOINT`
- `WEAVIATE_GRPC_ENDPOINT`
- `MAIL_TYPE`
- `SMTP_SERVER`
- 业务开关项

2. `dify-secret`（Secret）
- `DB_PASSWORD`
- `REDIS_PASSWORD`
- `WEAVIATE_API_KEY`
- `SECRET_KEY`
- `RESEND_API_KEY` / `SENDGRID_API_KEY` / `SMTP_PASSWORD`
- `PLUGIN_DIFY_INNER_API_KEY`

3. 每个 Deployment 使用 `envFrom`
- `envFrom.configMapRef`
- `envFrom.secretRef`

---

## 8. 网络与入口方案

1. 入口层
- K3s 默认 Traefik 可直接作为 Ingress Controller
- 若你已有 Nginx Ingress 体系，也可禁用 Traefik 改用 Nginx Ingress

2. TLS
- 推荐 `cert-manager + ClusterIssuer` 自动签发证书
- 替代现有 docker 里的 `nginx + certbot`

3. 服务发现
- 全部使用 Service DNS（如 `dify-api.dify.svc.cluster.local`）
- 避免硬编码 Pod IP

---

## 9. 存储与备份策略

必须先定义 RPO/RTO：

- RPO（可接受数据丢失窗口）：建议 <= 15 分钟
- RTO（可接受恢复时长）：建议 <= 60 分钟

最低要求：

1. PostgreSQL：每日全量 + 高频增量/WAL
2. Redis：AOF 或定时快照
3. Weaviate：数据目录快照或对象存储备份
4. `api/storage` 与 `plugin_daemon` 目录：定时备份

---

## 10. 分阶段实施计划

## 阶段 0：准备

- 建立 K3s 集群（建议 3 节点）
- 准备 StorageClass（例如 Longhorn/NFS）
- 安装 Ingress 与证书组件
- 建立 `dify` namespace

交付：

- 集群基线通过（节点、网络、存储、DNS、TLS）

## 阶段 1：配置与密钥迁移

- 从 `docker/.env` 生成 `ConfigMap + Secret`
- 对齐各服务环境变量

交付：

- 配置审计表（变量名、默认值、敏感级别、来源）

## 阶段 2：无状态服务上线

- 先部署 `api/web/worker/worker_beat`
- 再部署 `plugin_daemon/sandbox/ssrf_proxy`
- 连接现有 DB/Redis/Weaviate

交付：

- 冒烟测试通过（登录、对话、知识库索引、邮件发送）

## 阶段 3：灰度切流

- Ingress 先导入小流量（5% -> 20% -> 50% -> 100%）
- 每阶段观察错误率、时延、队列堆积

交付：

- 生产流量全量迁入 K3s

## 阶段 4：数据层迁移（可选）

- 将 DB/Redis/Weaviate 从旧环境迁入 K3s 或托管服务
- 做完整回放与一致性校验

交付：

- 数据服务迁移验收报告

---

## 11. 回滚方案

触发条件（任一满足即回滚）：

- API 5xx 连续 5 分钟超过阈值
- Celery 队列积压持续增长
- 登录/消息发送/知识检索核心链路失败

回滚步骤：

1. Ingress 流量切回 docker-compose 环境
2. 暂停 K3s 的 `api/worker` 写请求（防止双写）
3. 核对数据一致性
4. 恢复旧环境对外服务

---

## 12. 验收清单（UAT/生产）

功能验收：

- 用户登录、注册、找回密码
- 新建应用、对话调用、流式响应
- 知识库导入、索引、检索
- 插件安装与调用

稳定性验收：

- 24h 无严重错误
- worker 队列可持续消化
- Pod 重启不影响核心业务

运维验收：

- 监控、日志、告警可用
- 备份恢复演练通过
- 扩容与滚动升级流程可执行

---

## 13. 风险与对策

1. 配置遗漏风险
- 对策：建立 `.env -> ConfigMap/Secret` 对照表并双人核对

2. 异步任务丢失风险
- 对策：迁移窗口冻结高风险任务；切流时只保留单活 worker

3. 数据卷性能不足
- 对策：迁移前压测 StorageClass，必要时将数据层外置托管

4. sandbox 网络安全边界变化
- 对策：补齐 NetworkPolicy，并做 SSRF/外联验证

---

## 14. 最小可执行清单（建议先做）

1. 在 K3s 创建 `dify` namespace。
2. 生成并应用 `dify-config` 和 `dify-secret`。
3. 部署 `api/web/worker/worker_beat`，暂连现有 DB/Redis/Weaviate。
4. 部署 Ingress，仅放测试域名。
5. 完成功能冒烟后，再切生产域名流量。

---

## 15. 与当前项目文件的对应关系

- 服务拓扑来源：`docker/docker-compose.yaml`
- 中间件拆分参考：`docker/docker-compose.middleware.yaml`
- 变量基线：`docker/.env.example`、`docker/middleware.env.example`
- 启动说明：`docker/README.md`

