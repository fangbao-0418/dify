# Dify `plugin_daemon` 文档整理

## 1. 角色定位

`plugin_daemon` 是 Dify 插件系统的独立守护进程，负责插件相关能力的运行与管理。  
它与 `api` 分进程部署，`api` 通过内部 HTTP 调用它的能力。

在当前仓库中，它的定位可以从以下位置确认：

- 编排服务定义：`docker/docker-compose.yaml` 的 `plugin_daemon` 服务
- API 调用入口：`api/core/plugin/impl/base.py`
- 集成测试注释：`api/tests/test_containers_integration_tests/conftest.py`

## 2. 运行拓扑与调用关系

核心链路：

1. 前端请求到 `api`（例如插件安装、工具调用、模型调用、触发器调用）。
2. `api` 的 plugin client（`api/core/plugin/impl/*.py`）发起对 `plugin_daemon` 的请求。
3. `plugin_daemon` 处理插件生命周期或执行请求，返回统一响应格式给 `api`。
4. `api` 负责把领域错误转换为业务侧可读错误。

鉴权与超时：

- `api` 请求时会自动注入 `X-Api-Key: PLUGIN_DAEMON_KEY`
- 默认超时由 `PLUGIN_DAEMON_TIMEOUT` 控制（默认 600 秒）

见：`api/core/plugin/impl/base.py`

## 3. 能力边界（按路径分组）

从 `api/core/plugin/impl/` 可归纳出 `plugin_daemon` 的主要能力域：

- `management/*`：插件生命周期
  - 列表、安装、卸载、升级、读取 README、拉取 manifest、安装任务查询
- `dispatch/tool/*`：插件工具调用
  - 工具执行、凭证校验、运行时参数获取
- `dispatch/model/*`：插件模型调用
  - 模型 schema、凭证校验、LLM/Embedding/Rerank/TTS 等能力调度
- `dispatch/oauth/*`：OAuth 授权流程
  - 获取授权地址、换取凭证、刷新凭证
- `dispatch/trigger/*`：触发器
  - 事件分发、订阅/取消订阅、凭证校验
- `endpoint/*`：插件 endpoint 管理
  - 创建、更新、启停、删除 endpoint

参考文件：

- `api/core/plugin/impl/plugin.py`
- `api/core/plugin/impl/tool.py`
- `api/core/plugin/impl/model.py`
- `api/core/plugin/impl/oauth.py`
- `api/core/plugin/impl/trigger.py`
- `api/core/plugin/impl/endpoint.py`

## 4. 关键配置项

后端（`api`）侧关键配置（`api/configs/feature/__init__.py`）：

- `PLUGIN_DAEMON_URL`：`api` 访问 daemon 的地址
- `PLUGIN_DAEMON_KEY`：`api` 访问 daemon 的密钥
- `PLUGIN_DAEMON_TIMEOUT`：请求超时，支持 `None`（不超时）
- `PLUGIN_MAX_FILE_SIZE`：插件产物（如二进制 blob 合并后）大小上限

Compose 中 daemon 侧关键配置（`docker/docker-compose.yaml`）：

- `SERVER_PORT` / `SERVER_KEY`
- `PLUGIN_MAX_EXECUTION_TIMEOUT`
- `PLUGIN_STORAGE_TYPE` + 各类对象存储参数
- `PLUGIN_WORKING_PATH`、`PLUGIN_INSTALLED_PATH`、`PLUGIN_PACKAGE_CACHE_PATH`
- `DIFY_INNER_API_URL` / `DIFY_INNER_API_KEY`

## 5. 对外访问与网关

Nginx 会把 `/e/` 前缀反代到 `plugin_daemon:5002`（常用于插件 endpoint 入口）。  
见：`docker/nginx/conf.d/default.conf.template`。

## 6. 部署与联调检查清单

1. 容器是否启动：`docker compose ps plugin_daemon`
2. `api` 是否能访问 daemon：
   - 检查 `PLUGIN_DAEMON_URL`
   - 检查 `PLUGIN_DAEMON_KEY` 与 daemon `SERVER_KEY` 一致
3. 存储路径是否可写：
   - `docker/volumes/plugin_daemon` 是否挂载正常
4. 插件安装/调用超时：
   - 调大 `PLUGIN_DAEMON_TIMEOUT`（api 侧）
   - 调大 `PLUGIN_MAX_EXECUTION_TIMEOUT`（daemon 侧）
5. 签名校验失败：
   - 检查 `FORCE_VERIFYING_SIGNATURE` 配置与插件来源

## 7. 常见错误与定位建议

- `Request to Plugin Daemon Service failed`
  - 多为网络连通性、地址错误、服务未启动
  - 入口：`api/core/plugin/impl/base.py`
- 401/鉴权类错误（如 unauthorized）
  - 多为 `PLUGIN_DAEMON_KEY` 与 `SERVER_KEY` 不一致
- 插件 endpoint 删除报错
  - `api` 对 “record not found” 做了幂等兼容，见 `api/core/plugin/impl/endpoint.py`

## 8. 版本与兼容性提醒

- 仓库中 daemon 镜像标签在不同文件可能不同（例如测试、compose 模板、主 compose）。
- 升级时应成组检查：
  - `docker-compose*.yaml` 镜像版本
  - `api` 对 daemon 响应结构的解析模型（`api/core/plugin/entities/plugin_daemon.py`）

