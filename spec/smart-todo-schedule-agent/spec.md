# Feature Specification: 智能待办与日程编排 Agent

**Created**: 2026-12-17
**Status**: Draft
**Input**: `.prompt_stage1.md`（总纲提示词 + 阶段 1 提示词）；权威规格《智能待办与日程编排Agent-工程化提示词 V2》Part A–F

## Overview

在 HarmonyOS NEXT 工程（`D:/huawei/AiWorker`，bundleName `com.example.aiworker`）中实现一个「智能待办与日程编排 Agent」：用户输入一句中文自然语言，应用调用云端大模型的 HTTP 接口，把语句抽取成符合 JSON Schema v2 的结构化日程条目，写入 relationalStore 本地库，并以列表与时间轴两种视图展示；同时对时间重叠的日程做冲突检测并给出一键重排建议。

整个交付按 5 个阶段增量完成，每个阶段以其**验收标准被真实测试证明通过**为唯一完成判据。本次任务交付范围 = 总纲（全局硬约束、测试铁律、正规测试流程）+ **阶段 1（基础设施与数据层）**；阶段 2–5 的规格在此一并登记（保证 A7 验收条目可追溯），但不在本次实现任务内。

## User Scenarios & Testing *(mandatory)*

### User Story 1 - 自然语言生成结构化日程（阶段 2 抽取判定 / 阶段 3 UI 展示）(Priority: P1)

用户在主页面输入「明天下午3点在3号会议室开项目周会，大概一个半小时」，点击生成后，应用调用云端模型抽取为一个会议条目：时间为 15:00–16:30、地点「3号会议室」，并以卡片形式展示在结果区。

**Why this priority**: 这是产品的核心价值链起点；没有可靠的抽取与校验门禁，后续存储、展示、冲突检测全部失去意义。

**Independent Test**: 用依赖注入的假 HTTP 客户端返回 Part D 期望 JSON，断言抽取结果字段正确且通过 `validateExtraction`；再用预置数据写入数据库验证卡片渲染。

**Acceptance Scenarios**:

1. **Given** 配置了可用的 provider 与 API Key，**When** 输入上述会议语句并触发生成，**Then** 产出的条目 `type=会议`、`startTime=次日T15:00`、`endTime=次日T16:30`、`location=3号会议室`，且通过校验门禁。
2. **Given** 输入「周五前把季度报告交了，挺急的」，**When** 触发生成，**Then** 产出 `type=任务` 且 `priority=高`。
3. **Given** 模型返回的 JSON 缺少字段或枚举越界，**When** 执行抽取流程，**Then** 校验门禁拒绝该结果并按策略重试/降级，不写入脏数据。

---

### User Story 2 - 本地持久化与列表/时间轴浏览（阶段 1 数据层 / 阶段 4 展示）(Priority: P1)

用户生成的日程被持久化到本地数据库，重启应用后仍可查看；列表按时间分组展示，可勾选完成、可删除；时间轴以纵向时间尺度展示当日安排。

**Why this priority**: 数据不丢失是工具的立身之本；列表/时间轴是用户日常使用的主界面。

**Independent Test**: 直接向数据库预置若干条目，启动应用观察分组、勾选状态、删除效果与时间轴位置；重启后确认数据仍在。

**Acceptance Scenarios**:

1. **Given** 库中已有 5 条日程，**When** 打开列表，**Then** 按时间升序分组展示，空时间条目排在最后。
2. **Given** 一条未完成日程，**When** 点击勾选，**Then** `done` 置 1 且 UI 即时更新，重启后状态保持。
3. **Given** 一条日程，**When** 执行删除，**Then** 该行从库中移除且列表刷新。

---

### User Story 3 - 冲突检测与重排建议（阶段 4）(Priority: P1)

当两条日程时间区间重叠时，界面高亮冲突条目并给出把其中一条后移到冲突结束之后的重排建议，用户可一键应用。

**Why this priority**: 这是产品相对普通待办的差异化价值，也是 A7-4 的硬验收项。

**Independent Test**: 预置两条重叠会议，断言冲突被识别、高亮出现、建议的新时间段不重叠。

**Acceptance Scenarios**:

1. **Given** 两条时间重叠的会议，**When** 打开列表，**Then** 两条均被高亮且展示重排建议。
2. **Given** 用户点击「应用建议」，**When** 重排完成，**Then** 被调整条目的开始时间不早于冲突结束时间，且冲突标记消失。
3. **Given** 两条首尾相接但不重叠（结束==下一条开始），**When** 检测冲突，**Then** 不判定为冲突（边界用例）。

---

### User Story 4 - 配置与数据迁移（阶段 5）(Priority: P2)

用户在设置页配置主/备两个大模型 provider（名称、模型、API Key、endpoint），API Key 只存偏好且不回显到日志；设置页另有**两个互不重叠**的迁移区块：JSON 导出/导入（人可读、可编辑、跨机合并/覆盖）与整库 dump/restore（机器原样还原、灾备）。

**Why this priority**: 无 Key 无法真实调用云端；迁移是一等需求，但依赖前序数据层。

**Independent Test**: 保存配置后重启回读一致；导出 JSON 可被另一环境导入并选择合并/覆盖；dump 后清库再 restore，行数与内容一致。

**Acceptance Scenarios**:

1. **Given** 输入主/备 provider 信息并保存，**When** 重启应用，**Then** 配置完整回读，API Key 不出现在任何 hilog 输出中。
2. **Given** 库中有 N 条数据，**When** 执行 JSON 导出，**Then** 得到含业务字段（type/title/startTime/endTime/location/priority/confidence/done）的可读数组；导入时可选合并或覆盖。
3. **Given** 执行整库 dump 后清空表，**When** 执行 restore，**Then** 表结构与全部行原样恢复。

---

### User Story 5 - Agentic 能力层（阶段 1 建立，全阶段 grep 复核）(Priority: P2)

代码中存在统一能力层，为意图分发、小艺拉起、系统日历、服务卡片、语音输入、多设备协同 6 项能力各提供「接口 + 能力开关 + 默认降级实现」，默认开关全为 false，模拟器下不 import 任何真实 Kit 即可编译运行。

**Why this priority**: A7-8 硬验收；同时保证未来真机/企业资质具备时可按注释路径启用，而非推倒重写。

**Independent Test**: grep 主流程无未受保护的真实 Kit import；静态阅读确认 6×3 件套齐全；模拟器构建通过。

**Acceptance Scenarios**:

1. **Given** 默认配置，**When** 构建并启动应用，**Then** 构建成功且运行时不因缺少 Kit 报错。
2. **Given** 能力开关全为 false，**When** 触发任一能力入口，**Then** 走降级路径（应用内输入/应用内时间轴/普通页面/文本输入/本机存储），并给出明确降级提示。
3. **Given** 源码，**When** 执行 grep 检查，**Then** 主流程文件不含 Intents/AgentFramework/CoreSpeech/CalendarKit/FormKit/DistributedKit 的直接 import。

### Edge Cases

- 模型返回包裹了 Markdown 代码围栏或前后多余文本 → 解析需剥离后仍失败则判定解析失败。
- `startTime` 为 null 但 `endTime` 非 null → 校验拒绝。
- `endTime` 早于 `startTime` → 校验拒绝。
- `title` 为空串或超过 20 字 → 校验拒绝。
- `confidence` 为字符串 "0.8" 或 NaN → 校验拒绝。
- 顶层出现 `items2`/`raw` 等多余键 → 校验拒绝。
- 断网 / 超时 → 错误提示，用户输入不清空。
- 全部 provider 失败 → 降级提示且不写库；用户可修正配置后重试。
- 数据库中 `start_time` 为 NULL 的行 → 查询时排在非空之后。
- 导入 JSON 内含非法条目 → 逐条校验，跳过非法条目并汇总报告，不整体崩溃。
- restore 的数据版本与当前表结构不匹配 → 拒绝恢复并提示，避免半恢复状态。

## Requirements *(mandatory)*

### Functional Requirements

**全局约束（阶段 1 起持续生效）**

- **FR-001**: 应用必须为 HarmonyOS NEXT + ArkTS + ArkUI 声明式 UI，能在 DevEco 模拟器构建与运行，不依赖真机/企业资质/上架。
- **FR-002**: 云端模型只能经 `@ohos.net.http`（或 `@kit.NetworkKit`）HTTP 调用；API Key 禁止硬编码进源码、禁止写入日志，只能来自设置页/偏好。
- **FR-003**: 本地存储必须使用 relationalStore；时间格式统一为 `YYYY-MM-DDTHH:mm`（Asia/Shanghai，无时区后缀）。
- **FR-004**: 代码必须保留 `PROMPT_VERSION = "v2.0.0"`。

**阶段 1：基础设施与数据层（本次交付）**

- **FR-005**: 必须提供 `common/prompt.ts`，导出 `PROMPT_VERSION="v2.0.0"`、`SYSTEM_PROMPT`（抽取用 System Prompt v2）、`userPrompt(now, text)`（按 User Prompt 模板以当前时间与用户文本拼接）、`SCHEMA_V2`（JSON Schema v2 对象）。
- **FR-006**: 必须提供 `validateExtraction(obj): { ok: boolean; reason?: string }`，实现 Part C/E 全部门禁：顶层键仅允许 `version/items/warnings`；`version === 2`；每个 item 恰好 7 个字段（`type/title/startTime/endTime/location/priority/confidence`）且无多余；`type ∈ {会议,任务,提醒,活动}`；`title` 长度 1–20；`startTime/endTime` 为 null 或 `YYYY-MM-DDTHH:mm` 格式；`endTime >= startTime`；`priority ∈ {高,中,低}`；`confidence ∈ [0,1]` 且为数字；`warnings` 为字符串数组；items 为数组。
- **FR-007**: 必须提供 `common/Database.ets`，使用 relationalStore 建表 `schedule_items(id, type, title, start_time, end_time, location, priority, confidence, done DEFAULT 0, created_at)`，并导出 `initDb/insertItems/queryAll/updateDone/deleteById`；列名下划线 ↔ 业务对象驼峰映射；`queryAll` 按 `start_time` 升序、NULL 排后。
- **FR-008**: 必须提供 `common/Config.ets`，用 preferences 持久化 `ProviderConfig` 与 `AgentConfig`（主+备 provider 的名称/模型/API Key/endpoint），导出 `initConfig/getConfig/saveConfig`；apiKey 默认空、仅从偏好读写。
- **FR-009**: 必须提供 `common/AgenticCapabilities.ets`，为意图分发、小艺拉起、系统日历、服务卡片、语音输入、多设备协同 6 项能力各定义接口 + capability flag（默认 false）+ 默认降级实现；文件头注释写明对应 Kit 名称、启用前提、开启步骤、当前降级原因。
- **FR-010**: 主流程不得出现真实 Kit（Intents/AgentFramework/CoreSpeech/CalendarKit/FormKit/DistributedKit）的无保护 import；其引用仅可存在于开关关闭时不会执行的适配代码、注释或配置中。
- **FR-011**: `Database.ets` 必须导出 `exportItemsJson(): string`（对象序列化路径，人类可读业务字段）与 `dumpDatabase(): Uint8Array` / `restoreDatabase(data: Uint8Array)`（整库快照路径，走数据库备份/整表读写 API）；两套实现底层不同、不得复用同一函数。
- **FR-012**: 必须为 `validateExtraction` 编写 ≥18 个本地单元测试，覆盖合法通过、多余顶层键、version 错、缺字段、多字段、英文 type、越界 type、title 超 20、空 title、时间格式错、endTime 早于 start、非法 priority、confidence<0/>1/非数字、warnings 非字符串数组/非数组，以及合法 null 时间通过；测试文件置于 `entry/src/test/` 并在 `entry/src/test/List.test.ets` 注册。

**阶段 2：云端 LLM 调用服务（已登记，不在本次实现）**

- **FR-013**: 必须实现基于 HTTP 的 LLM 客户端，支持主/备 provider 切换、超时、解析失败重试、校验失败重试。
- **FR-014**: 必须支持依赖注入的假 HTTP 客户端，覆盖成功/解析失败重试/校验失败重试/主备切换/全失败降级/超时六类测试分支。
- **FR-015**: 断网/超时/全失败时给出明确错误提示并降级，不写库、不清空用户输入。

**阶段 3：主页面 UI 与输入生成（已登记，不在本次实现）**

- **FR-016**: 主页面提供自然语言输入框与生成按钮；生成中显示 loading；生成成功展示结果卡片（含类型、标题、时间、地点、优先级、置信度）。
- **FR-017**: 网络错误/超时展示错误提示且输入内容保留。

**阶段 4：列表/时间轴/冲突重排（已登记，不在本次实现）**

- **FR-018**: 列表按时间分组展示，支持勾选完成与删除，状态持久化。
- **FR-019**: 时间轴视图按当日时间尺度纵向展示条目。
- **FR-020**: 重叠日程高亮并给出一键重排建议（后移至冲突结束之后），边界（首尾相接）不判冲突。
- **FR-021**: 端到端演示用预置数据直接写库驱动，不依赖云端 Key。

**阶段 5：设置页/文档/全量验收（已登记，不在本次实现）**

- **FR-022**: 设置页可配置主/备 provider 并持久化，API Key 仅存偏好且不落日志。
- **FR-023**: 设置页含两个明确分区：JSON 导出/导入（合并/覆盖策略）与整库 dump/restore，并各自标注用途。
- **FR-024**: README 必须含「Agentic 能力清单与启用路径」章节。
- **FR-025**: 必须有 `tests.md`：含测试摘要、用例统计、A7/FR 追溯矩阵、缺陷清单、剩余风险、准出结论。
- **FR-026**: 必须完成 A7-10 全流程模拟器集成回归。

**验收条目映射（A7 就地验收）**

- **A7-1** 模拟器构建无编译错误（阶段 1 起每阶段 build 验证，阶段 5 终确认）
- **A7-2** 会议语句 → 15:00–16:30 / 3号会议室（抽取：阶段 2；UI：阶段 3）
- **A7-3** 季度报告语句 → 任务/高优先级（阶段 2）
- **A7-4** 冲突高亮 + 重排建议（阶段 4）
- **A7-5** 列表分组/勾选完成/删除（阶段 4）
- **A7-6** 时间轴正常展示（阶段 4）
- **A7-7** 断网/超时 → 错误提示且输入保留（逻辑阶段 2 / UI 阶段 3）
- **A7-8** 无未受保护的真实端侧 AI Kit 引用（阶段 1 建立时查，每阶段 grep 复核）
- **A7-9** API Key 未出现在源码（阶段 1/2 查，阶段 5 终查）
- **A7-10** 全流程模拟器跑通（阶段 5 集成回归）

### Key Entities

- **ScheduleItem（日程条目）**: `id`（本地主键）、`type`（会议|任务|提醒|活动）、`title`（1–20 字）、`startTime`、`endTime`（null 或 `YYYY-MM-DDTHH:mm`）、`location`、`priority`（高|中|低）、`confidence`（0–1）、`done`（默认否）、`createdAt`。
- **ExtractionResult（抽取结果）**: `version`（===2）、`items`（ScheduleItem 数组）、`warnings`（字符串数组）。
- **ProviderConfig**: `name`、`model`、`apiKey`、`endpoint`；成对存在主/备两份。
- **AgentConfig**: 选择当前生效 provider、其它运行参数。
- **Capability（Agentic 能力）**: `id`（6 项之一）、`isEnabled`（默认 false）、`degradedImplementation`。

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 合法抽取结果 100% 通过校验门禁；构造的 18+ 反例 100% 被拒绝并给出可读原因。
- **SC-002**: 阶段 1 本地单元测试用例 18/18 通过，原始输出留证。
- **SC-003**: 静态检查 0 error、`devecocli build`/hvigor 构建成功，模拟器启动无崩溃。
- **SC-004**: 预置数据驱动下，列表、时间轴、冲突高亮、重排建议四个交互均可被真实点验（阶段 4）。
- **SC-005**: 6 项 Agentic 能力的接口/开关/降级实现三件套 100% 存在，主流程真实 Kit import 数为 0。
- **SC-006**: 源码中硬编码密钥（`sk-` 等模式）命中数为 0，日志中不出现 Key。
- **SC-007**: 两套迁移机制在设置页分区呈现，且底层实现互不复用（代码审阅 + 功能测试双重确认）。
- **SC-008**: 给定两条冲突会议，「应用建议」后新开始时间 ≥ 冲突结束时间，冲突标记消失。

## Assumptions

- **A1 权威文档可达性**：外部资料库文档（Part A–F）本会话不可读取；实现以 `.prompt_stage1.md` 中明确给出的字段/枚举/门禁规则为唯一事实来源（已与 Part C 语义一致）。`SYSTEM_PROMPT` 以与这些规则一致的 v2 文本实现，真实措辞联调时以官方文档为准（标注 `need-key`）。
- **A2 Golden Set 覆盖**：Part D 的 12 条中仅 A7-2、A7-3 两条期望输出在提示词中给出；其余用例由本规格按同一规则推导，并只对这两条断言精确字段。
- **A3 本次实现范围**：本次只实现阶段 1（基础设施与数据层），阶段 2–5 仅登记规格、不写代码；阶段 2–5 的提示词后续另行下发。
- **A4 构建/测试工具链**：`hvigorw` 不在 PATH；优先尝试 `devecocli build` / `devecocli test` / `hvigorw`（经 DevEco 内置 Node 调用），若 `hvigorw test --mode module` 任务在当前 SDK 不存在，最多再试一次 `onDeviceTest`，仍不可用则记 `blocked` 并留原始输出证据，不伪造通过。
- **A5 设备/模拟器**：阶段 1 全部为纯逻辑测试，不要求模拟器在线；构建与静态检查作为准入证据。
- **A6 存储与迁移 API**：整库 dump/restore 优先使用 relationalStore 备份/恢复能力；若当前 API 版本不提供，则以「整表读出 + 建表语句 + 版本号序列化」的机器格式快照实现，仍与 JSON 导出路径保持实现分离。
- **A7 当前脚手架**：工程已由 DevEco 脚手架生成（`entry/src/main/ets/pages/Index.ets` 为默认 Hello World，`main_pages.json` 仅注册 `pages/Index`，`entry/src/test/` 仅有 `LocalUnit.test.ets`），实现阶段在此基础上扩展，不重建工程。
- **A8 用户数据**：默认无任何日程；首次启动建空表；所有演示数据由预置脚本或设置页导入写入。

## Open Questions

- OQ-1：Part B `SYSTEM_PROMPT` 的官方逐字原文无法获取，是否接受"与 Part C 门禁一致的自拟 v2 文本"并在联调阶段替换？（默认：接受，并在 README 标注替换位置）
- OQ-2：`dumpDatabase` 的字节格式是否需与某个外部备份服务兼容？（默认：不兼容，纯本机灾备格式，带版本号与 magic 头）
- OQ-3：阶段 2–5 是否在本会话一次性连续交付？（默认：否，按提示词逐阶段下发，本次仅交付阶段 1）
