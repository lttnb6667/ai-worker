# Tasks: 智能待办与日程编排 Agent — 阶段 1（基础设施与数据层）

**Input**: `D:/huawei/AiWorker/spec/smart-todo-schedule-agent/spec.md`、`plan.md`
**Prerequisites**: plan.md ✅、spec.md ✅
**Scope**: 本任务清单只覆盖**阶段 1**；阶段 2–5 不在此拆解（见文末路线图）。

**Tests**: 是。spec FR-012 与阶段 1 提示词明确要求 ≥18 条真实运行的 `validateExtraction` 单测，属强制任务。
**Organization**: 按用户故事分组；Setup / Foundational / Polish / Verification 不带 `[USx]`。

## Format: `[ID] [P?] [Story] Description`

- **[P]**: 可与同阶段其它任务并行（不同文件、无未完成依赖）
- **[Story]**: US1=抽取校验门禁，US2=本地持久化，US5=Agentic 能力层
- 所有任务均带绝对文件路径

## Path Conventions

- 工程根：`D:/huawei/AiWorker`
- 源码：`D:/huawei/AiWorker/entry/src/main/ets/`
- 本地单测：`D:/huawei/AiWorker/entry/src/test/`
- 设备测：`D:/huawei/AiWorker/entry/src/ohosTest/ets/test/`
- 证据：`D:/huawei/AiWorker/artifacts/`

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: 固定工具链与测试入口，避免执行期反复探索命令（总纲明令禁止）。

- [X] T001 记录构建/测试工具链可用性：执行 `devecocli --version`、`node -v`，并检查工程根是否存在 `hvigorw`/`hvigorw.bat`；将原始输出写入 `D:/huawei/AiWorker/artifacts/stage1_env.txt`
- [X] T002 [P] 新建本地单测注册入口 `D:/huawei/AiWorker/entry/src/test/List.test.ets`，`export default function testsuite()` 内部调用 `validatorTest()`（从 `./Validator.test` 导入）
- [X] T003 [P] 保留并登记脚手架既有用例 `D:/huawei/AiWorker/entry/src/test/LocalUnit.test.ets`（在 `List.test.ets` 中一并调用，避免其失效）

**Checkpoint**: 测试入口可被 hvigor 识别，工具链路径已固化。

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: 阶段 1 的全部基础设施。未完成前不得进入任何用户故事验收。

**⚠️ CRITICAL**: 所有后续任务依赖本阶段。

- [X] T004 实现 `D:/huawei/AiWorker/entry/src/main/ets/common/prompt.ts` 的常量与类型：`PROMPT_VERSION='v2.0.0'`、`SYSTEM_PROMPT`（与 Part C 门禁一致的 v2 文本，含 7 字段与枚举约束说明）、`SCHEMA_V2`（显式 `Record<string, Object>` 类型的 JSON Schema 对象）、`ExtractionItem`/`ExtractionResult`/`ValidationResult` 接口
- [X] T005 在 `D:/huawei/AiWorker/entry/src/main/ets/common/prompt.ts` 实现 `userPrompt(now: string, text: string): string`（按 User Prompt 模板拼接，now 为 `YYYY-MM-DDTHH:mm`）与 `isValidLocalDateTime(s: string): boolean`（定长 16 + 分隔符位置 + 月/日/时/分范围）
- [X] T006 在 `D:/huawei/AiWorker/entry/src/main/ets/common/prompt.ts` 实现 `validateExtraction(obj: Object): ValidationResult` 全门禁：顶层仅 `version/items/warnings`、`version===2`、items 为数组、item 恰好 7 字段无多余、type/priority 枚举、title 1–20、时间 null 或 `YYYY-MM-DDTHH:mm`、`endTime>=startTime`、confidence 为 0–1 有限数、warnings 为字符串数组；任何异常一律返回 `{ok:false, reason}` 不抛出
- [X] T007 实现 `D:/huawei/AiWorker/entry/src/main/ets/common/Database.ets` 的建表（10 列 + `idx_schedule_start` 索引）与 `initDb/insertItems/queryAll/updateDone/deleteById`，集中实现下划线↔驼峰映射与 done 0/1↔boolean 转换，`queryAll` 使用 `ORDER BY (start_time IS NULL), start_time ASC, id ASC`
- [X] T008 在 `D:/huawei/AiWorker/entry/src/main/ets/common/Database.ets` 实现对象序列化通道 `exportItemsJson(): Promise<string>` 与 `importItemsJson(json, 'merge'|'replace')`，导入逐条调用 `validateExtraction` 同源规则并返回 `{imported, skipped}`
- [X] T009 在 `D:/huawei/AiWorker/entry/src/main/ets/common/Database.ets` 实现整库快照通道 `dumpDatabase(): Promise<Uint8Array>` 与 `restoreDatabase(data: Uint8Array): Promise<void>`（magic `AIDB` + 版本 + 建表 SQL + 行级长度前缀 JSON，事务内先清表再插入，失败回滚）；**禁止**复用 T008 的函数
- [X] T010 实现 `D:/huawei/AiWorker/entry/src/main/ets/common/Config.ets`：`ProviderConfig`/`AgentConfig` 接口、`initConfig/getConfig/saveConfig`、`maskApiKey`；preferences 文件名 `agent_config`，扁平键（`primary.name`、`primary.apiKey` 等），apiKey 默认空且仅经偏好读写
- [X] T011 实现 `D:/huawei/AiWorker/entry/src/main/ets/common/AgenticCapabilities.ets`：`CapabilityId` 6 项（intentDispatch/xiaoYiAgent/calendarWrite/serviceCard/voiceInput/distributed）、`AgenticCapability` 接口（id/kitName/isEnabled/enable/degrade）、6 个降级实现、`listCapabilities/getCapability/tryInvoke`；文件头注释逐项写明 Kit 名称、启用前提、开启步骤、降级原因；真实 Kit 适配代码一律不写入

**Checkpoint**: 基础设施齐备，可进入校验与验收任务。

---

## Phase 3: User Story 1 - 抽取校验门禁 (Priority: P1) 🎯 MVP

**Goal**: 用真实运行的 18+ 用例证明 `validateExtraction` 精确执行 Part C 全部门禁。
**Independent Test**: `hvigorw test --mode module ...`（或已固化的 fallback）执行后，原始输出显示 18/18 + golden 用例全部通过。

### Tests for User Story 1 ⚠️

> 先写用例，确认其对未实现版本会失败，再接入实现。

- [X] T012 [US1] 在 `D:/huawei/AiWorker/entry/src/test/Validator.test.ets` 编写 ≥18 条用例：合法对象通过；多余顶层键、version 错、缺字段、多字段、英文 type、越界 type、title 超 20、空 title、时间格式错、endTime 早于 start、非法 priority、confidence<0、confidence>1、confidence 非数字、warnings 非字符串数组、warnings 非数组、顶层非对象、item 非对象、合法 null 时间通过；每条带唯一用例 ID（S1-TC01…）并在 `it()` 名称中体现
- [X] T013 [US1] 在 `D:/huawei/AiWorker/entry/src/test/Validator.test.ets` 追加 Part D 两条已给期望输出的断言用例：会议语句 → `type=会议/15:00–16:30/location=3号会议室`；季度报告 → `type=任务/priority=高`，并断言两者均通过 `validateExtraction`
- [X] T014 [US1] 运行本地单测并把**原始输出**写入 `D:/huawei/AiWorker/artifacts/stage1_test_output.txt`（命令：`hvigorw test --mode module -p module=entry@default -p product=default -p buildMode=debug`；不可用时按 T001 固化的 fallback 最多试一次，仍不通记 `blocked` 并保留原始输出）

**Checkpoint**: 门禁用例真实通过，证据落盘。

---

## Phase 4: User Story 2 - 本地持久化契约 (Priority: P1)

**Goal**: 证明 DAO 与迁移双通道契约自洽，且可在设备侧冒烟。
**Independent Test**: 编译通过 + 设备侧冒烟用例（阶段 5 复用）静态审阅；本阶段以构建与代码契约审阅为准。

- [X] T015 [US2] 在 `D:/huawei/AiWorker/entry/src/ohosTest/ets/test/DbSmoke.test.ets` 编写设备侧冒烟：建库→插 2 条（含一条 startTime=null）→`queryAll` 断言 null 排后→`updateDone`→`deleteById`→`exportItemsJson` 可解析→`dumpDatabase`/`restoreDatabase` 往返行数一致；并在 `D:/huawei/AiWorker/entry/src/ohosTest/ets/test/List.test.ets` 注册
- [X] T016 [US2] 静态契约核对并记录到 `D:/huawei/AiWorker/artifacts/stage1_db_contract.md`：10 列名与业务字段映射表、排序子句、JSON 与 dump 两通道的函数调用链互斥证据（列出各自调用的函数名）

**Checkpoint**: 数据层契约可被设备侧与阶段 5 直接复用。

---

## Phase 5: User Story 5 - Agentic 能力层 (Priority: P2)

**Goal**: 证明 6 项能力三件套齐全且主流程零真实 Kit 依赖。
**Independent Test**: grep 输出为空集/仅注释命中，且 6 个 id 的接口+flag+降级均存在。

- [X] T017 [US5] 执行并保存 grep 证据到 `D:/huawei/AiWorker/artifacts/stage1_grep.txt`：①主流程 `entry/src/main/ets/` 中 `@kit.Intents|@kit.AgentFramework|@kit.CoreSpeech|@kit.CalendarKit|@kit.FormKit|@kit.Distributed` 的命中（应仅在 `AgenticCapabilities.ets` 注释行）；②`sk-[A-Za-z0-9]` 硬编码密钥命中（应为 0）；③`AgenticCapabilities.ets` 中 6 个 CapabilityId 与 `isEnabled/degrade` 的存在性

**Checkpoint**: A7-8/A7-9 的 grep 部分可判定。

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T018 [P] 代码规范自查：`entry/src/main/ets/common/` 下无 `any`/`unknown`/索引签名/无类型对象字面量，`prompt.ts` 无任何 Kit import；结果记入 `D:/huawei/AiWorker/artifacts/stage1_lint_review.md`
- [X] T019 生成阶段 1 交付报告 `D:/huawei/AiWorker/artifacts/stage1_report.md`：准入检查、改动清单、用例统计（计划/执行/通过/失败/blocked/通过率）、A7 条目四类状态结论、需求追溯矩阵、缺陷清单、环境信息、准出结论

---

## Phase 7: Verification

<!-- verification_scope: build-only -->

**Purpose**: 构建与部署验证（本阶段不执行 UI 验证）。

- [X] T020 构建工程：执行 `devecocli build`，修复全部编译/静态检查错误直至成功；原始输出写入 `D:/huawei/AiWorker/artifacts/stage1_build_output.txt`
- [X] T021 部署应用：启动模拟器（`devecocli emulator start "Mate 90 Pro"`，若不可用记录并跳过）后执行 `devecocli run --skip-build`；原始输出写入 `D:/huawei/AiWorker/artifacts/stage1_deploy_output.txt`

---

## Dependencies & Execution Order

### 📊 Dependency Graph

```mermaid
graph TD
  T001 --> T014
  T002 --> T012
  T003 --> T012
  T004 --> T005 --> T006 --> T012
  T004 --> T007
  T007 --> T008 --> T009
  T010 --> T014
  T011 --> T017
  T006 --> T013
  T012 --> T014
  T013 --> T014
  T008 --> T015
  T009 --> T015
  T015 --> T016
  T014 --> T019
  T016 --> T019
  T017 --> T019
  T018 --> T019
  T019 --> T020
  T020 --> T021
```

## Parallel Example

### ⚡ Parallel Execution Guide

| Phase | Tasks | Required Files | Execution Notes |
|---|---|---|---|
| Setup | T002, T003 | `entry/src/test/List.test.ets` | 同一文件，顺序执行；可与 T001 并行 |
| Foundational | T004→T006, T007→T009, T010, T011 | `common/prompt.ts`、`common/Database.ets`、`common/Config.ets`、`common/AgenticCapabilities.ets` | 四个文件互不依赖，可并行；同文件内任务按 ID 顺序 |
| US1 | T012, T013 | `entry/src/test/Validator.test.ets` | 同文件顺序；可与 T015/T017 并行 |
| US2 | T015, T016 | `entry/src/ohosTest/ets/test/` | 与 US1/US5 并行 |
| US5 | T017 | 只读 grep | 与 US1/US2 并行，但需 T011 完成 |
| Verification | T020, T021 | 工程根 | 严格顺序 |

## Implementation Strategy

### MVP First（本阶段即 MVP）
1. T001–T003 打通工具链与测试入口
2. T004–T011 完成基础设施
3. T012–T014 用真实运行证明门禁
4. T015–T017 证明数据层契约与能力层
5. T018–T021 出报告并构建部署

### 需求追溯（本阶段）
| FR | 任务 |
|---|---|
| FR-001/002/003/004 | T004、T007、T010、T018 |
| FR-005 | T004、T005 |
| FR-006 | T006、T012、T013 |
| FR-007 | T007、T015 |
| FR-008 | T010 |
| FR-009 | T011、T017 |
| FR-010 | T011、T017 |
| FR-011 | T008、T009、T016 |
| FR-012 | T002、T012、T014 |
| A7-1 | T001、T020 |
| A7-8 / A7-9 | T017 |
| SC-001~SC-003 / SC-005~SC-007 | T012–T021 |

## Notes

- 阶段 2–5 路线（不在本次任务内）：LLM HTTP 客户端与重试/主备/降级 → 主页面生成与结果卡片 → 列表/时间轴/冲突重排 → 设置页双迁移 UI / README / tests.md / 全量回归。
- 阶段 1 全部验收为"构建 + 主机侧单测 + grep 静态证据"；设备冒烟用例只编写与注册，不要求本阶段在设备执行。
- 任何命令失败最多换一次替代方案，仍失败即记 `blocked` 并保留原始输出，不得伪造通过。

**Total**: 21 tasks（Setup 3 / Foundational 8 / US1 3 / US2 2 / US5 1 / Polish 2 / Verification 2）
