# Knowledge Index 与 Knowledge Retrieval 节点调用链拆解

## 1. 目标

这份文档专门拆解 Dify 中两个关键节点的真实调用链：

- `knowledge-index`（入库/建索引）
- `knowledge-retrieval`（检索/返回引用内容）

重点回答：

- 节点如何被创建并注入依赖
- 节点如何被 GraphEngine 调度执行
- 节点内部如何调用 RAG 模块
- 输出与状态如何回写到 workflow runtime / DB

---

## 2. 总体调用框架

两个节点都运行在统一框架内：

1. `PipelineRunner` 构建 `VariablePool` 与 `GraphRuntimeState`
2. `Graph.init(...)` + `DifyNodeFactory` 实例化所有节点
3. `WorkflowEntry` 创建 `GraphEngine`
4. `GraphEngine` 的 worker 执行 `node.run()`
5. `Node.run()` 调子类 `_run()`，转成标准图事件
6. `EventHandler` 消费事件，推进后续节点和状态

也就是说：

- 节点只关心本身业务逻辑（`_run`）
- 调度、并发、状态流转由 graph engine 统一托管

---

## 3. 节点创建阶段（依赖注入）

关键文件：

- `api/core/app/workflow/node_factory.py`
- `api/core/app/apps/pipeline/pipeline_runner.py`
- `api/core/workflow/graph/graph.py`

## 3.1 PipelineRunner 注入系统变量

`PipelineRunner.run()` 会把 pipeline 相关系统变量注入 `SystemVariable`：

- `document_id`
- `original_document_id`
- `batch`
- `dataset_id`
- `datasource_type`
- `datasource_info`
- `invoke_from`

然后构建：

- `VariablePool(system_variables=..., user_inputs=...)`
- `GraphRuntimeState(variable_pool=...)`

这一步决定了后续 `knowledge-index` / `datasource` / `knowledge-retrieval` 能读到哪些上下文。

## 3.2 Graph.init 调用 DifyNodeFactory

`Graph.init(..., node_factory=DifyNodeFactory, ...)` 遍历 graph 配置创建节点实例。

`DifyNodeFactory.create_node(...)` 中的关键分支：

- `NodeType.KNOWLEDGE_RETRIEVAL` -> `KnowledgeRetrievalNode(..., rag_retrieval=DatasetRetrieval())`
- `NodeType.KNOWLEDGE_INDEX` -> 走默认 node class 构造（内部按需调用 `IndexProcessorFactory`）

关键差异：

- `knowledge-retrieval` 在创建时显式注入检索依赖 `DatasetRetrieval`
- `knowledge-index` 在运行时内部再按 dataset 配置创建 `index_processor`

---

## 4. 节点执行公共封装（Node.run）

关键文件：`api/core/workflow/nodes/base/node.py`

所有节点执行路径一致：

1. 生成并发出 `NodeRunStartedEvent`
2. 调用子类 `_run()`
3. `_run()` 返回 `NodeRunResult` 或事件流
4. 框架转换为 `NodeRunSucceededEvent` / `NodeRunFailedEvent`
5. 由 graph engine `EventHandler` 统一处理

因此两个节点的业务区别只在 `_run()`。

---

## 5. `knowledge-index` 节点调用链

关键文件：`api/core/workflow/nodes/knowledge_index/knowledge_index_node.py`

## 5.1 输入读取

`KnowledgeIndexNode._run()` 从 `variable_pool` 取：

- `sys.dataset_id`：目标 dataset
- `index_chunk_variable_selector`：上游分块数据（通常来自 datasource/extractor/transform 节点）
- `sys.invoke_from`：判断 debug preview 还是生产执行

校验失败则直接返回 FAILED。

## 5.2 主流程分支

有两条路径：

1. Preview/Debugger 模式
- 不落库
- 仅格式化预览 + 生成 summary 预览

2. 正常执行模式
- 调 `_invoke_knowledge_index(...)`
- 真正写入索引和文档状态

## 5.3 `_invoke_knowledge_index` 关键步骤

1. 从系统变量读取 `document_id`、`original_document_id`、`batch`
2. `IndexProcessorFactory(dataset.chunk_structure).init_index_processor()`
3. 若有 `original_document_id`：先清理旧 segment + vector index
4. `index_processor.index(dataset, document, chunks)` 执行入库/建索引
5. 更新 `Document` 状态：`indexing_status=completed`、`word_count` 等
6. 更新 `DocumentSegment` 状态为 completed + enabled
7. 触发 summary index 生成（同步或异步）

## 5.4 summary index 逻辑

- 仅 `high_quality` 且 summary 开启时生效
- preview 模式：线程池内同步生成 summary（失败可抛错）
- production 模式：异步投递 `generate_summary_index_task`

## 5.5 输出

成功返回结构含：

- `dataset_id / dataset_name`
- `document_id / document_name`
- `batch`
- `display_status=completed`

作为 `NodeRunSucceededEvent.node_run_result.outputs` 被后续节点消费。

---

## 6. `knowledge-retrieval` 节点调用链

关键文件：`api/core/workflow/nodes/knowledge_retrieval/knowledge_retrieval_node.py`

## 6.1 输入读取

`KnowledgeRetrievalNode._run()` 读取两类输入选择器：

- `query_variable_selector`（文本查询）
- `query_attachment_selector`（附件检索）

类型校验：

- query 必须是 `StringSegment`
- attachment 必须是 `ArrayFileSegment` 或 `FileSegment`

## 6.2 调用 `_fetch_dataset_retriever`

根据 `retrieval_mode` 分两类：

1. `single`
- 构造 `KnowledgeRetrievalRequest`，带 model provider/name/params
- 调 `self._rag_retrieval.knowledge_retrieval(request)`

2. `multiple`
- 组装 top_k/score_threshold/rerank 配置
- 可选 `reranking_model` 或 `weights`
- 调同一个 `knowledge_retrieval(request)`

这里 `self._rag_retrieval` 就是工厂注入的 `DatasetRetrieval`。

## 6.3 进入 RAG 引擎

调用落到：`api/core/rag/retrieval/dataset_retrieval.py`

`DatasetRetrieval.knowledge_retrieval(...)` 负责：

- 数据集可用性检查
- metadata filtering（可选）
- single/multiple 检索策略分发
- 调 `RetrievalService.retrieve(...)` 执行 semantic/fulltext/hybrid/keyword
- 统一格式化为 `Source` 列表返回

## 6.4 输出与 token usage

`KnowledgeRetrievalNode` 会：

- 读取 `self._rag_retrieval.llm_usage`
- 输出 `result = ArrayObjectSegment([...])`
- 在 metadata 里记录 total_tokens/price/currency

最终输出可被 LLM 节点等下游直接引用。

---

## 7. 与 graph engine 的衔接点

关键文件：

- `api/core/workflow/graph_engine/worker.py`
- `api/core/workflow/graph_engine/event_management/event_handlers.py`

执行衔接：

1. Worker 调 `node.run()`，产出 `NodeRunSucceeded/FailedEvent`
2. EventHandler 对成功事件：
- 写 outputs 到 variable pool
- 处理边与下游入队
- 对 response 节点更新 runtime outputs
3. 对失败事件：
- 按错误策略转重试/异常分支/失败中止

因此 `knowledge-index` 和 `knowledge-retrieval` 只要输出结构稳定，下游流程就能自动推进。

---

## 8. 两条“端到端链路图”（简化）

## 8.1 建索引链路

1. PipelineRunner 注入 system vars（dataset/document/batch）
2. GraphEngine 调度到 `knowledge-index`
3. 节点读取 chunk 输入与 dataset
4. IndexProcessorFactory 选具体 processor
5. processor 执行 index/load/vector 写入
6. 更新 Document/Segment 状态
7. 可选 summary 索引任务
8. 输出 indexing 完成结果

## 8.2 检索链路

1. GraphEngine 调度到 `knowledge-retrieval`
2. 节点读取 query/attachments
3. 组装 `KnowledgeRetrievalRequest`
4. DatasetRetrieval 执行检索策略
5. RetrievalService 调 vector/keyword/fulltext + rerank
6. 返回 `Source[]`
7. 节点输出 `result`（ArrayObjectSegment）+ usage
8. 下游 LLM/answer 节点消费

---

## 9. 关键实现要点与风险点

1. `knowledge-index` 强依赖 system vars
- 缺 `dataset_id/document_id/batch` 会失败

2. `knowledge-retrieval` 类型约束严格
- query/attachment selector 类型不匹配直接失败

3. preview 与 production 行为不一致
- summary 生成在 preview 是同步并可能抛错，production 是异步投任务

4. 依赖注入在 NodeFactory 固化
- 替换检索实现要改 `DifyNodeFactory` 的 `self._rag_retrieval`

5. 节点异常会进入统一事件层
- 是否中断全图执行由 error strategy 与 EventHandler 决定

---

## 10. 建议下一步深挖

1. `IndexProcessor` 三种实现逐个比对
- `paragraph` / `qa` / `parent_child` 的索引结构差异

2. `KnowledgeRetrievalRequest` 到 `Source` 的字段映射全链条
- 对齐前端消费字段，避免 schema 演进破坏兼容

3. `summary_index` 的生成与检索联动
- 何时写 summary、何时参与召回、何时回退原文

