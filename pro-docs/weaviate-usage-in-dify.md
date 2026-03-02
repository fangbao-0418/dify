# Dify 项目 Weaviate 使用文档

## 1. 文档目标

这份文档用于拆解 Dify 项目里 Weaviate 的实际使用方式，覆盖：

- 官方文档链接
- Docker 安装与端口
- 认证方式（账号/密码/API Key）
- 访问与验证方法
- Weaviate 在 Dify 中的调用链路（配置 -> 工厂 -> 存储/检索）
- 常见问题排查

---

## 2. 官方链接（上面的链接）

- Weaviate 官方首页: https://weaviate.io/
- Weaviate 官方文档入口: https://weaviate.io/developers/weaviate
- Weaviate 环境变量配置: https://weaviate.io/developers/weaviate/config-refs/env-vars
- Weaviate API 文档入口: https://weaviate.io/developers/weaviate/api
- Weaviate Python Client 文档: https://weaviate.io/developers/weaviate/client-libraries/python

Dify 项目中也在 compose 文件注释里直接引用了 Weaviate 的 env var 文档。

---

## 3. 本项目里的 Weaviate 部署方式

Dify 仓库里有两种常见方式。

### 3.1 完整部署（`docker-compose.yaml`）

Weaviate 服务定义在：

- `docker/docker-compose.yaml` 的 `weaviate` 服务块

关键点：

- 镜像: `semitechnologies/weaviate:1.27.0`
- profile: `weaviate`
- 持久化目录: `./volumes/weaviate:/var/lib/weaviate`
- 默认启用 API Key 认证（见环境变量）

注意：

- 在该 compose 文件中，Weaviate 没有显式 `ports` 映射到宿主机。
- 这意味着默认更适合容器内互联访问（例如 `api` 容器访问 `http://weaviate:8080`）。

### 3.2 中间件开发部署（`docker-compose.middleware.yaml`）

Weaviate 服务定义在：

- `docker/docker-compose.middleware.yaml` 的 `weaviate` 服务块

关键点：

- 同样镜像版本 `1.27.0`
- 默认端口映射到宿主机：
  - `EXPOSE_WEAVIATE_PORT:8080 -> 容器 8080`（HTTP）
  - `EXPOSE_WEAVIATE_GRPC_PORT:50051 -> 容器 50051`（gRPC）
- 默认会通过 `middleware.env` 读取环境变量

---

## 4. 端口、账号密码、认证方式

### 4.1 端口

在 Dify 中，Weaviate 常用端口：

- HTTP: `8080`
- gRPC: `50051`

对应默认 endpoint：

- HTTP: `http://weaviate:8080`
- gRPC: `grpc://weaviate:50051`

### 4.2 账号密码

Dify 当前默认配置不是用户名/密码登录，而是 **API Key 认证**。

默认配置（示例环境变量）通常是：

- `WEAVIATE_AUTHENTICATION_APIKEY_ENABLED=true`
- `WEAVIATE_AUTHENTICATION_APIKEY_ALLOWED_KEYS=WVF5YThaHlkYwhGUSmCRgsX3tD5ngdN8pkih`
- `WEAVIATE_AUTHENTICATION_APIKEY_USERS=hello@dify.ai`

解释：

- `hello@dify.ai` 是这个 key 对应的 user 标识（用户标记）
- 客户端访问时主要携带 API Key（Bearer Token）
- 并非传统“账号+密码”模式

---

## 5. 如何安装与启动（Docker）

### 5.1 启动中间件（推荐开发时快速验证）

```bash
cd docker
cp middleware.env.example middleware.env
docker compose --env-file middleware.env -f docker-compose.middleware.yaml -p dify up -d
```

如果只想启动 weaviate（以及它依赖的最小环境），可按实际 compose 选择服务名启动。

### 5.2 启动完整 Dify

```bash
cd docker
cp .env.example .env
docker compose up -d
```

确保：

- `.env` 里 `VECTOR_STORE=weaviate`
- profile 已包含 `weaviate`（通常由 `COMPOSE_PROFILES` 控制）

---

## 6. 如何访问 Weaviate

### 6.1 容器内部访问（Dify API 服务常用）

- HTTP: `http://weaviate:8080`
- gRPC: `grpc://weaviate:50051`

### 6.2 宿主机访问（middleware compose 常用）

- HTTP: `http://localhost:8080`
- gRPC: `grpc://localhost:50051`

### 6.3 健康检查示例

```bash
curl -H "Authorization: Bearer WVF5YThaHlkYwhGUSmCRgsX3tD5ngdN8pkih" \
  http://localhost:8080/v1/meta
```

如果你没有把 8080 暴露到宿主机，就在容器网络内请求 `http://weaviate:8080/v1/meta`。

---

## 7. Dify 中如何使用 Weaviate（项目实现原理）

这里按“配置层 -> 选择层 -> 实现层 -> 检索能力”来拆解。

### 7.1 配置层（环境变量注入）

主要变量：

- `VECTOR_STORE=weaviate`
- `WEAVIATE_ENDPOINT=http://weaviate:8080`
- `WEAVIATE_API_KEY=...`
- `WEAVIATE_GRPC_ENDPOINT=grpc://weaviate:50051`
- `WEAVIATE_TOKENIZATION=word`

代码上：

- `api/configs/middleware/vdb/weaviate_config.py` 定义 Weaviate 配置字段
- `api/configs/middleware/__init__.py` 的 `MiddlewareConfig` 混入 `WeaviateConfig`
- `api/configs/app_config.py` 的 `DifyConfig` 混入 `MiddlewareConfig`
- 最终通过 `configs.dify_config` 全局读取

### 7.2 选择层（Vector Factory 路由）

入口：`api/core/rag/datasource/vdb/vector_factory.py`

- `Vector.get_vector_factory()` 根据 `VECTOR_STORE` 选择实现
- 当类型是 `VectorType.WEAVIATE` 时，加载 `WeaviateVectorFactory`

这使得 Dify 可以用统一抽象支持多种向量库，Weaviate 只是其中一类后端。

### 7.3 实现层（Weaviate 适配器）

核心文件：`api/core/rag/datasource/vdb/weaviate/weaviate_vector.py`

主要行为：

1. 客户端初始化
- 通过 `weaviate.connect_to_custom(...)` 同时配置 HTTP 与 gRPC
- 支持 API Key (`Auth.api_key(...)`)
- `client.is_ready()` 检查可用性

2. Collection 管理
- 按数据集生成/复用 collection 名称
- 首次创建 collection 时定义属性：`content`、`document_id`、`doc_id`、`chunk_index`
- `vector_config= self_provided()`，表示向量由 Dify Embedding 侧提供

3. 写入
- `create()` -> `_create_collection()` -> `add_texts()`
- 批量写入对象与向量（dynamic batch）

4. 检索
- `search_by_vector()`：向量近邻检索（`near_vector`）
- `search_by_full_text()`：BM25 全文检索（`bm25`）
- 支持 `document_ids_filter` 过滤

5. 删除与维护
- 支持按 metadata 字段删除、按 id 删除、删整个 collection

### 7.4 能力层（前台可见能力）

在 Dataset 控制器中，`VectorType.WEAVIATE` 被归入“支持全检索能力”的类型，因此可用：

- 语义检索（semantic）
- 全文检索（full-text）
- 混合检索（hybrid）

这与上面的 `search_by_vector` + `search_by_full_text` 实现对应。

---

## 8. 项目内关键文件索引

- `docker/docker-compose.yaml`
- `docker/docker-compose.middleware.yaml`
- `docker/.env.example`
- `docker/middleware.env.example`
- `docker/README.md`
- `api/configs/middleware/vdb/weaviate_config.py`
- `api/configs/middleware/__init__.py`
- `api/configs/app_config.py`
- `api/core/rag/datasource/vdb/vector_type.py`
- `api/core/rag/datasource/vdb/vector_factory.py`
- `api/core/rag/datasource/vdb/weaviate/weaviate_vector.py`
- `api/controllers/console/datasets/datasets.py`
- `api/tests/integration_tests/vdb/weaviate/test_weaviate.py`

---

## 9. 快速排错清单

1. 连接失败 `ConnectionError: Vector database is not ready`
- 检查 weaviate 容器是否健康
- 检查 endpoint 是否可达（容器内地址 vs localhost）

2. 401/403 鉴权失败
- 检查 `WEAVIATE_API_KEY` 与 `WEAVIATE_AUTHENTICATION_APIKEY_ALLOWED_KEYS` 是否一致
- 检查请求头是否携带 `Authorization: Bearer <key>`

3. 本机访问不了 `localhost:8080`
- 你可能使用的是 `docker-compose.yaml`（默认未暴露 weaviate 端口）
- 换用 middleware compose，或手动添加 `ports` 映射

4. 检索结果为空
- 检查是否已完成 embedding 与入库
- 检查 collection 名和 dataset 的 index_struct 是否一致
- 检查 `document_ids_filter` 是否过窄

---

## 10. 结论

在 Dify 中，Weaviate 作为可插拔向量库后端接入，核心路径是：

- 环境变量配置 Weaviate 参数
- Vector Factory 按 `VECTOR_STORE` 选择 Weaviate 实现
- Weaviate 适配器负责 collection 建模、向量写入、向量检索与 BM25 检索

如果你下一步要做“实现原理拆解”，建议沿 `vector_factory.py -> weaviate_vector.py -> 检索调用上层（检索节点/知识库服务）` 继续画时序图。
