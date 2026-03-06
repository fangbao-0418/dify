# Dify 服务关系图（基于 `docker/docker-compose.yaml`）

## 1. 核心服务关系（默认部署视角）

```mermaid
flowchart LR
    U[User / Browser]
    N[nginx]
    W[web]
    A[api]
    WK[worker]
    B[worker_beat]
    R[(redis)]
    DB[(db_postgres / db_mysql)]
    PD[plugin_daemon]
    SB[sandbox]
    SP[ssrf_proxy]
    VS[(vector store)]
    EXT[(External APIs / LLM / Marketplace)]

    U --> N
    N -->|/ /explore| W
    N -->|/console/api /api /v1 /files /mcp /triggers| A
    N -->|/e/*| PD

    W -->|HTTP API| A

    A --> DB
    A --> R
    A --> PD
    A --> SB
    A --> SP
    A --> VS
    A --> EXT

    WK --> DB
    WK --> R
    WK --> PD
    WK --> SB
    WK --> SP
    WK --> VS
    WK --> EXT

    B --> R
    B --> DB

    A -->|enqueue tasks| R
    R -->|Celery broker/backend| WK
    R -->|scheduler metadata| B

    PD --> DB
    PD --> A
    PD --> EXT

    SB -->|HTTP_PROXY/HTTPS_PROXY| SP
    SP --> EXT
```

## 2. 向量库分支关系（按 `VECTOR_STORE` 二选一/多选其一）

```mermaid
flowchart LR
    A[api / worker]
    V{VECTOR_STORE}
    WV[(weaviate)]
    QD[(qdrant)]
    MV[(milvus)]
    PGV[(pgvector / pgvecto-rs / vastbase / opengauss)]
    ES[(elasticsearch / opensearch)]
    CB[(couchbase)]
    CH[(chroma)]
    IR[(iris)]
    OC[(oceanbase)]
    SK[(seekdb)]
    MS[(myscale / matrixone)]
    OR[(oracle)]

    A --> V
    V --> WV
    V --> QD
    V --> MV
    V --> PGV
    V --> ES
    V --> CB
    V --> CH
    V --> IR
    V --> OC
    V --> SK
    V --> MS
    V --> OR
```

## 3. 关键说明

1. `api`、`worker`、`worker_beat` 共用大部分环境变量与基础依赖（DB/Redis 等），其中：
   - `api` 负责同步请求与任务投递
   - `worker` 消费异步任务
   - `worker_beat` 负责定时调度
2. `plugin_daemon` 是插件生命周期和插件执行的独立服务：
   - `api -> plugin_daemon`：插件管理与调用
   - `nginx -> plugin_daemon`：`/e/*` endpoint 回调流量
   - `plugin_daemon -> api`：通过 `DIFY_INNER_API_URL` 访问内部 API
3. `sandbox` 与 `api` 都可通过 `ssrf_proxy` 进行受控外部访问。
4. 生产入口通常是 `nginx`；若开发模式绕过 `nginx`，前后端也可按各自端口直连。

## 4. 配置与路由参考

- 编排定义：`docker/docker-compose.yaml`
- Nginx 路由：`docker/nginx/conf.d/default.conf.template`
- 插件守护进程专题：`pro-docs/plugin-daemon-guide.md`

