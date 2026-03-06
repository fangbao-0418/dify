# Dify 接口生成文档（`fastopenapi`）

## 1. 目标与现状

当前仓库在 `api` 中接入了 `fastopenapi`，用于生成 OpenAPI 文档与交互式页面（PoC 性质）。

核心入口：

- 路由容器：`api/controllers/fastopenapi.py`
- 扩展初始化：`api/extensions/ext_fastopenapi.py`
- 应用初始化挂载：`api/app_factory.py`

## 2. 文档地址与开关

在 `SWAGGER_UI_ENABLED=true` 时，`ext_fastopenapi` 会暴露：

- `GET /fastopenapi/docs`
- `GET /fastopenapi/redoc`
- `GET /fastopenapi/openapi.json`

配置定义见：`api/configs/feature/__init__.py`（`SwaggerUIConfig`）。

## 3. 当前纳入 OpenAPI 的接口范围

目前 `fastopenapi` 通过 `console_router` 聚合路由，已覆盖的示例接口包括：

- `GET /console/api/ping`
- `GET /console/api/init`
- `POST /console/api/init`
- `GET /console/api/setup`
- `POST /console/api/setup`
- `GET /console/api/version`

对应文件：

- `api/controllers/console/ping.py`
- `api/controllers/console/init_validate.py`
- `api/controllers/console/setup.py`
- `api/controllers/console/version.py`

说明：并非所有 Flask Blueprint 路由都会自动进入这份 OpenAPI 文档；只有通过 `console_router` 注册的接口会被收集。

## 4. 如何“生成接口文档”

这里的“生成”是运行时生成，不是离线静态文件编译。

### 4.1 运行后直接查看

1. 启动 `api` 服务。
2. 访问 `/fastopenapi/docs` 或 `/fastopenapi/redoc`。

### 4.2 导出 OpenAPI JSON

可通过 HTTP 获取：

```bash
curl -sS http://<api-host>/fastopenapi/openapi.json -o openapi.json
```

导出的 `openapi.json` 可用于后续 SDK 生成或接口比对。

## 5. 新增接口并纳入文档的标准写法

以 `console` 路由为例：

1. 在控制器中定义 Pydantic 请求/响应模型。
2. 使用 `@console_router.get/post/...` 装饰器声明路由。
3. 显式声明 `response_model`、`status_code`、`tags`。
4. 保持函数签名使用模型参数（而不是手工解析 `request.json`）。

示例（简化）：

```python
from pydantic import BaseModel
from controllers.fastopenapi import console_router


class DemoRequest(BaseModel):
    name: str


class DemoResponse(BaseModel):
    result: str


@console_router.post("/demo", response_model=DemoResponse, tags=["console"], status_code=201)
def create_demo(payload: DemoRequest) -> DemoResponse:
    return DemoResponse(result=f"ok:{payload.name}")
```

## 6. 扩展时的注意事项

1. `ext_fastopenapi.py` 里通过 `import` 确保模块内装饰器被执行；新增路由模块后需要被该扩展加载到。
2. 如果接口仍使用传统 Blueprint 而非 `console_router`，默认不会出现在 `fastopenapi/openapi.json`。
3. CORS 由 `ext_fastopenapi.py` 对 `/console/api/.*` 单独配置，新增路径策略需与该配置保持一致。

## 7. 回归验证建议

新增/调整文档生成相关接口后，优先执行以下单测：

```bash
uv run --project api pytest api/tests/unit_tests/controllers/console/test_fastopenapi_ping.py
uv run --project api pytest api/tests/unit_tests/controllers/console/test_fastopenapi_init_validate.py
uv run --project api pytest api/tests/unit_tests/controllers/console/test_fastopenapi_setup.py
uv run --project api pytest api/tests/unit_tests/controllers/console/test_fastopenapi_version.py
```

可按需补充：

- `api/tests/unit_tests/controllers/console/test_fastopenapi_remote_files.py`

