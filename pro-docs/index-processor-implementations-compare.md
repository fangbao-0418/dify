# IndexProcessor 实现对比：Paragraph vs QA vs Parent-Child

## 1. 目标

本文对 Dify 的三种索引处理器实现做逐文件对比：

- `ParagraphIndexProcessor`
- `QAIndexProcessor`
- `ParentChildIndexProcessor`

对比维度：

- 输入数据结构
- transform/load/index/clean/retrieve 行为差异
- 与 `DatasetDocumentStore` / `Vector` / `Keyword` 的协作方式
- 适配场景与改造风险

---

## 2. 类型映射与入口

索引结构类型定义：`index_type.py`

- `text_model` -> `PARAGRAPH_INDEX`
- `qa_model` -> `QA_INDEX`
- `hierarchical_model` -> `PARENT_CHILD_INDEX`

工厂入口：`IndexProcessorFactory.init_index_processor()`

- `text_model` -> `ParagraphIndexProcessor`
- `qa_model` -> `QAIndexProcessor`
- `hierarchical_model` -> `ParentChildIndexProcessor`

这意味着三种实现对外接口一致，但内部数据语义不同。

---

## 3. 数据模型差异

统一文档模型：`core/rag/models/document.py`

- `Document`：主文本块
- `ChildDocument`：子块（仅 parent-child 结构用）
- `AttachmentDocument`：附件（多模态）

输入 chunk 结构：

- Paragraph：`list[str]` 或 `MultimodalGeneralStructureChunk`
- QA：`QAStructureChunk`（question/answer）
- Parent-Child：`ParentChildStructureChunk`（parent_content + child_contents）

存储落点（`DatasetDocumentStore`）：

- `DocumentSegment`：三种都会写
- `ChildChunk`：仅 parent-child 在 `save_child=True` 时写
- `SegmentAttachmentBinding`：有附件时写关联

---

## 4. transform 阶段对比

## 4.1 Paragraph

- 清洗文本（`CleanProcessor.clean`）
- 按规则切分（splitter）
- 每个 chunk 生成 `doc_id/doc_hash`
- 可提取 markdown 图片并绑定附件
- 去掉 leading symbols

输出：`list[Document]`

## 4.2 QA

- 清洗 + 基础切分后，再做“问答抽取/生成”
- 通过 `LLMGenerator.generate_qa_document` 生成 Q/A 对
- question 做 `page_content`，answer 写入 metadata

输出：`list[Document]`（metadata 含 answer）

说明：QA transform 的语义是把原文重写成问答索引单元。

## 4.3 Parent-Child

- 支持两种父块模式：`paragraph` / `full_doc`
- 父块切分后，对每个父块再切 child chunks
- child 生成独立 `doc_id/doc_hash`
- 可附加多模态附件

输出：`list[Document]`，其中每个 `Document` 可带 `children`

---

## 5. load/index 阶段对比

## 5.1 Paragraph

- `DatasetDocumentStore.add_documents(..., save_child=False)`
- `high_quality`：写 Vector（含可选 multimodal）
- `economy`：写 Keyword

## 5.2 QA

- `DatasetDocumentStore.add_documents(..., save_child=False)`
- 强制 `high_quality` 才允许索引（`economy` 会报错）
- 向量内容是 question，answer 存 metadata/segment.answer

## 5.3 Parent-Child

- `DatasetDocumentStore.add_documents(..., save_child=True)`
- 父块写 `DocumentSegment`，子块写 `ChildChunk`
- `high_quality` 下向量写入的是 child chunks
- 可附加多模态附件向量
- 会额外写 `DatasetProcessRule` 的 parent_mode 信息

关键区别：

- Paragraph/QA 的检索单位是 segment
- Parent-Child 的检索单位更偏向 child chunk，父块承担组织与展示语义

---

## 6. clean 阶段对比

三者共同点：

- 支持按 `node_ids` 精准删除或全量删除
- 可选删除 summary（`delete_summaries`）

差异：

1. Paragraph
- 删 vector/keyword（取决于 indexing_technique）

2. QA
- 仅删 vector（无 keyword 路径）

3. Parent-Child
- 删除 parent 对应 child 向量
- 可选 `delete_child_chunks=True` 删除 `ChildChunk` 记录
- 支持 `precomputed_child_node_ids` 避免竞态

---

## 7. retrieve 阶段对比

三者在 `retrieve(...)` 上表面一致：

- 都调用 `RetrievalService.retrieve(...)`
- 都按 score_threshold 过滤
- 都返回 `list[Document]`

但底层语义不同：

- Paragraph：命中通常对应普通段落
- QA：命中通常对应 question 索引项（answer 需从 metadata/segment 拿）
- Parent-Child：命中更可能是 child chunk，再回溯到 parent 组织展示

---

## 8. preview 与 summary 对比

## 8.1 Paragraph

- `format_preview` 返回 `preview: [{content}]`
- 支持 summary 预览并发生成
- `generate_summary_preview` 失败会直接抛错（preview 模式强一致）

## 8.2 QA

- `format_preview` 返回 `qa_preview: [{question, answer}]`
- `generate_summary_preview` 直接原样返回（QA 不做 summary）

## 8.3 Parent-Child

- `format_preview` 返回父块 + 子块结构
- summary 只对父块生成（并发）
- 失败同样会在 preview 抛错

---

## 9. 与 DatasetDocumentStore 的耦合点

`DatasetDocumentStore.add_documents` 的 `save_child` 参数是关键分叉：

- `False`：只维护 `DocumentSegment`
- `True`：维护 `DocumentSegment + ChildChunk`

因此 parent-child 改造要特别注意：

- child chunk 的 index_node_id 生命周期
- clean 时 child 向量与 child DB 的一致删除

---

## 10. 场景选择建议

1. `ParagraphIndexProcessor`
- 通用文档检索首选
- 同时支持 `high_quality/economy`

2. `QAIndexProcessor`
- 适合 FAQ/明确问答对
- 依赖 LLM 抽问答，成本更高
- 仅高质量索引路径

3. `ParentChildIndexProcessor`
- 适合长文档层级检索
- 结构复杂，维护成本最高
- 对清理和一致性要求更高

---

## 11. 改造风险清单

1. 改 chunk 结构时，必须同步：
- `models/document.py`
- 对应 processor 的 `index/format_preview`
- `DatasetDocumentStore.add_documents`

2. 改 clean 逻辑时，需校验：
- vector 删除与 DB 删除是否同事务语义
- parent-child 是否出现孤儿 child chunk

3. 改 QA transform 时，需校验：
- `answer` 字段从 metadata 到 segment.answer 的落库链路
- 检索结果格式是否仍兼容下游

4. 改 summary 逻辑时，需区分：
- preview 强一致（失败即报错）
- production 异步容错（失败不应拖垮主链路）

---

## 12. 结论

三种 IndexProcessor 的核心差异不是“检索 API 是否一致”，而是“索引单元和落库结构不同”：

- Paragraph：平面段落索引
- QA：问答重写索引
- Parent-Child：层级父子索引

如果你后续要优化召回质量，建议优先从这两点切入：

1. 根据数据类型选择合适的索引结构（而不是默认 paragraph）
2. 明确 child/summary/attachment 在检索排序中的权重和回传策略

