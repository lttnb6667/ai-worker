# 阶段 1 交付报告（stage1_report.md）

**工程**：`D:/huawei/AiWorker`（bundleName `com.example.aiworker`，targetSdk 26.0.1 / compatible 6.1.1(24)）
**范围**：阶段 1 —— 基础设施与数据层（prompt 校验门禁、relationalStore 数据层与双迁移通道、preferences 配置、Agentic 能力层、门禁单测）。
**生成时间**：2026-12-17

---

## 1. 准入检查

| 项 | 结果 |
|---|---|
| 工程已存在（未重建，未执行 create） | ✅ |
| 工具链 `devecocli` | 1.3.4 |
| Node | v22.23.4 |
| `hvigorw` 在 PATH | ❌ 不在；使用 DevEco 内置 `D:\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat` |
| `DEVECO_SDK_HOME` | 未预置，构建/测试需指向 `D:\Huawei\DevEco Studio\sdk` |
| ArkTS 编译（CompileArkTS） | ✅ 成功（仅脚手架既有 EntryAbility 警告） |

## 2. 改动清单（新增文件）

| 文件 | 说明 | 关键任务 |
|---|---|---|
| `entry/src/main/ets/common/prompt.ts` | 纯 TS：`PROMPT_VERSION` / `SYSTEM_PROMPT` v2 / `userPrompt` / `SCHEMA_V2` / `isValidLocalDateTime` / `validateExtraction` 全门禁 | T004–T006 |
| `entry/src/main/ets/common/Database.ets` | relationalStore 建表+索引+DAO（`initDb/insertItems/queryAll/updateDone/deleteById`）；JSON 通道（`exportItemsJson/importItemsJson`）；二进制快照通道（`dumpDatabase/restoreDatabase`，互不复用） | T007–T009 |
| `entry/src/main/ets/common/Config.ets` | preferences 持久化 `ProviderConfig`/`AgentConfig`，`initConfig/getConfig/saveConfig/maskApiKey`，apiKey 仅偏好读写、无日志 | T010 |
| `entry/src/main/ets/common/AgenticCapabilities.ets` | 6 项能力接口+开关(默认 false)+降级实现，`listCapabilities/getCapability/tryInvoke`，文件头逐项登记 Kit/前提/步骤/降级原因，零真实 Kit import | T011 |
| `entry/src/test/List.test.ets` | 本地单测注册入口：`validatorTest()` + `localUnitTest()` | T002/T003 |
| `entry/src/test/Validator.test.ets` | `validateExtraction` 24 条用例（22 门禁 + 2 golden） | T012/T013 |
| `entry/src/ohosTest/ets/test/DbSmoke.test.ets` | 设备侧冒烟：建库→插入(含 null)→queryAll→updateDone→deleteById→export→dump/restore 往返 | T015 |
| `entry/src/ohosTest/ets/test/List.test.ets` | 追加注册 `dbSmokeTest()` | T015 |
| `artifacts/stage1_env.txt` | 环境与工具链证据 | T001 |
| `artifacts/stage1_test_output.txt` | 单测原始输出 + 明细结果 | T014 |
| `artifacts/stage1_grep.txt` | 三类 grep 静态证据 | T017 |
| `artifacts/stage1_db_contract.md` | 列↔字段映射、排序、双通道互斥证据 | T016 |
| `artifacts/stage1_lint_review.md` | 代码规范自查 | T018 |
| `artifacts/stage1_selfcheck_build.txt` | ArkTS 编译自检原始输出（额外证据） | — |

## 3. 用例统计

命令（有效 fallback）：
```
$env:DEVECO_SDK_HOME='D:\Huawei\DevEco Studio\sdk'
D:\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat test --mode module -p module=entry@default -p product=default -p buildMode=debug
```

| 指标 | 数值 |
|---|---|
| 计划用例 | 25（Validator 24 + 脚手架 LocalUnit 1） |
| 执行 | 25 |
| 通过 | 25 |
| 失败 | 0 |
| 错误 | 0 |
| 跳过 | 0 |
| blocked | 0 |
| 通过率 | 100% |

原始结果（`entry/.test/.../test_result.txt`）：`Tests run: 25, Failure: 0, Error: 0, Pass: 25, Ignore: 0`。
覆盖：合法通过、null 时间通过、多余顶层键、version≠2、缺 items、item 缺字段、item 多字段、英文 type、越界 type、title 超 20、空 title、startTime 格式错、endTime 早于 start、非法 priority、confidence<0、confidence>1、confidence 字符串、warnings 非字符串项、warnings 非数组、顶层 null、顶层数组、item 非对象，以及 2 条 golden。

## 4. grep 静态证据汇总

| 类别 | 命中 |
|---|---|
| ① 主流程真实 Kit import（`@kit.Intents|@kit.AgentFramework|@kit.CoreSpeech|@kit.CalendarKit|@kit.FormKit|@kit.Distributed`） | 7 条，**全部位于 `AgenticCapabilities.ets` 文件头注释行**（非 import 语句） |
| ② 硬编码密钥 `sk-[A-Za-z0-9]` | **0** |
| ③ 6 能力三件套（id/flag/degrade） | 6 个 CapabilityId 均存在；`isEnabled/enable/disable/degrade/tryInvoke/listCapabilities/getCapability` 均存在 |

## 5. A7 条目结论（本阶段可判定部分）

| 条目 | 结论 |
|---|---|
| A7-1 构建无编译错误 | ✅ ArkTS 编译成功（整包打包因缺 java 未完成，属环境问题，交 Verification） |
| A7-8 主流程无未受保护真实 AI Kit import | ✅ 仅注释命中 |
| A7-9 API Key 未硬编码进源码 | ✅ `sk-` 0 命中；Config 无 apiKey 日志 |
| A7-2/A7-3 golden | ✅ golden 用例字段断言通过（会议 15:00–16:30/3号会议室；任务/高） |
| A7-4/5/6/7/10 | ⏭ 属阶段 2–5，不在交付范围 |

## 6. 需求追溯（本阶段 FR）

| FR | 覆盖 |
|---|---|
| FR-004/005 | prompt.ts 常量、`SYSTEM_PROMPT`、`userPrompt`、`SCHEMA_V2` |
| FR-006 | `validateExtraction` + 24 门禁用例真实通过 |
| FR-007 | Database 建表/索引/DAO，`queryAll` NULL 排后 |
| FR-008 | Config preferences + `maskApiKey` |
| FR-009/010 | AgenticCapabilities 6 能力三件套、零真实 Kit import |
| FR-011 | export/import JSON 通道 与 dump/restore 快照通道实现隔离 |
| FR-012 | `entry/src/test/` 24 条 `validateExtraction` 单测并注册，真实运行通过 |

## 7. 缺陷与风险

| 编号 | 类型 | 描述 | 处理 |
|---|---|---|---|
| D-1 | 环境 | `hvigorw` 不在 PATH；直接调用内置 hvigorw 需 `DEVECO_SDK_HOME` | 已在 env 固化 fallback 命令，测试成功 |
| D-2 | 环境 | `assembleHap` 打包阶段 `spawn java ENOENT`（缺 Java/签名） | 不阻塞源码编译；V 阶段部署前需配置 Java/签名 |
| R-1 | 风险 | `DbSmoke.test.ets` 仅编写并注册，本阶段未在设备执行 | 阶段 5 回归时在模拟器执行 |
| R-2 | 风险 | `importItemsJson` 逐条复用 `validateExtraction`，非法条目跳过并汇总 | 已覆盖；设备冒烟将补 runtime 验证 |
| R-3 | 说明 | 脚手架既有 `LocalUnit.test.ets` 保留并继续运行（1 条） | 不影响门禁用例 |

## 8. 环境信息

- OS：Windows（PowerShell 5.1）
- Node：v22.23.4
- devecocli：1.3.4（无 `test` 子命令）
- hvigor：DevEco 内置 `hvigorw.bat`
- SDK：`D:\Huawei\DevEco Studio\sdk`（`DEVECO_SDK_HOME`）

## 9. 准出结论

阶段 1 基础设施与数据层**代码完成、ArkTS 编译通过、24+1 单测 25/25 全部真实通过**；grep 三类证据达标。设备冒烟用例已编写并注册，待阶段 5 在模拟器执行；整包签名/部署验证移交后续 Verification 阶段。**阶段 1 判定：准出（PASS，含上述环境遗留项）。**
