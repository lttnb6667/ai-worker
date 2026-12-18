# Implementation Plan: 智能待办与日程编排 Agent

**Input**: Feature specification from `D:/huawei/AiWorker/spec/smart-todo-schedule-agent/spec.md`
**Scope of this plan**: 阶段 1（基础设施与数据层）为本次实现目标；阶段 2–5 的模块边界在此一并预留，保证架构可演进、A7 条目可追溯。

## Summary

在既有 DevEco 脚手架工程（`D:/huawei/AiWorker`，bundleName `com.example.aiworker`，targetSdk 26.0.1 / compatibleSdk 6.1.1(24)，modelVersion 26.0.1）上增量实现「智能待办与日程编排 Agent」。阶段 1 交付三件套基础设施 + 能力层 + 迁移底层接口：

1. `common/prompt.ts` —— 纯 TypeScript 常量与纯函数（`PROMPT_VERSION`、`SYSTEM_PROMPT`、`userPrompt`、`SCHEMA_V2`、`validateExtraction`），不依赖任何 HarmonyOS Kit，因此可在**主机侧本地单测**中直接运行。
2. `common/Database.ets` —— `@kit.ArkData` 的 relationalStore 建表与 DAO，另含 JSON 导出与整库 dump/restore 两条实现互不复用的通道。
3. `common/Config.ets` —— `@kit.ArkData` 的 preferences 持久化主/备 `ProviderConfig` 与 `AgentConfig`。
4. `common/AgenticCapabilities.ets` —— 6 项 Agentic 能力的「接口 + 能力开关（默认 false）+ 降级实现」，主流程零真实 Kit import。

关键技术策略：纯逻辑与平台 API 严格分层（`.ts` 纯逻辑可主机测，`.ets` 平台封装走构建/设备测），从而在"必须真实跑测试"的前提下最大化可执行覆盖。

## Technical Context

**Language/Version**: ArkTS（HarmonyOS NEXT，API 24 / compatibleSdk `6.1.1(24)`，targetSdk `26.0.1`），TypeScript 风格纯逻辑模块  
**Primary Dependencies**: `@kit.ArkData`（relationalStore、preferences）；构建期 `@ohos/hypium 1.0.29`、`@ohos/hamock 1.0.0`（已在根 `oh-package.json5`）；阶段 2 起引入 `@kit.NetworkKit`（http）  
**State Management**: 新增页面采用 ArkUI State Management V2（`@ComponentV2` + `@Local`/`@Param`/`@Event`）；脚手架既有 `pages/Index.ets` 为 V1 `@Component`+`@State`，阶段 3 重写主页面时统一为 V2，不混用  
**Storage**: relationalStore（表 `schedule_items`）+ preferences（`ProviderConfig`/`AgentConfig`）  
**Testing**: `@ohos/hypium` 本地单测（`entry/src/test/`，经 `entry/src/test/List.test.ets` 注册）；构建/设备测优先 `devecocli build`、`devecocli test`、`hvigorw test --mode module -p module=entry@default -p product=default -p buildMode=debug`（`hvigorw` 不在 PATH 时的 fallback 见 Research R2）  
**Target Platform**: HarmonyOS NEXT 手机模拟器（DevEco 模拟器，不要求真机/企业资质）  
**Project Type**: mobile-app（单 entry 模块）  
**Performance Goals**: 列表 200 条以内首屏渲染 < 500ms；抽取请求超时上限 20s（阶段 2）；校验函数单次 < 1ms  
**Constraints**: 无硬编码密钥；时间 `YYYY-MM-DDTHH:mm` 无时区后缀；模拟器不 import 真实端侧 Kit 仍可编译运行；数据迁移两套机制实现隔离  
**Scale/Scope**: 单用户本机数据，千级条目；阶段 1 约 7–9 个源文件 + 1 个测试文件

## Project Structure

### Documentation (this feature)

```text
D:/huawei/AiWorker/spec/smart-todo-schedule-agent/
├── spec.md              # 需求规格（已完成）
├── plan.md              # 本文件
└── tasks.md             # 阶段 3 产出
```

### Source Code (repository root)

```text
D:/huawei/AiWorker/
├── AppScope/app.json5                       # 既有：bundleName com.example.aiworker
├── build-profile.json5                      # 既有：targetSdk 26.0.1 / compatible 6.1.1(24)
├── oh-package.json5                         # 既有：hypium/hamock devDependencies
└── entry/
    ├── oh-package.json5
    └── src/
        ├── main/
        │   ├── module.json5                 # 阶段 2/3 追加 ohos.permission.INTERNET
        │   ├── ets/
        │   │   ├── entryability/EntryAbility.ets       # 既有
        │   │   ├── pages/Index.ets                     # 既有 Hello World（阶段 3 重写）
        │   │   └── common/
        │   │       ├── prompt.ts                       # 新增：常量 + 纯校验逻辑
        │   │       ├── Database.ets                    # 新增：relationalStore DAO + 迁移底层
        │   │       ├── Config.ets                      # 新增：preferences 配置
        │   │       └── AgenticCapabilities.ets         # 新增：6 项能力层
        │   └── resources/                              # 既有，资源只放这里
        ├── test/
        │   ├── List.test.ets                           # 新增：注册入口
        │   └── Validator.test.ets                      # 新增：≥18 条 validateExtraction 用例
        └── ohosTest/                                   # 既有（Ability.test.ets），阶段 2 起扩展
```

**Structure Decision**: 沿用既有脚手架架构（incremental，不重构工程），阶段 1 严格落在 `entry/src/main/ets/common/` 与 `entry/src/test/`，与阶段 1 提示词指定的文件路径一致。该功能整体属于 MVVM 适用场景（多页面 + 持久化 + 业务算法 + 可测领域逻辑），但**阶段 1 尚无 UI/编排**，因此不提前建立 `viewmodel/`、`views/` 空目录；阶段 3 起按 `pages/`（页面装配）、`views/`（业务视图）、`components/`（复用组件）、`viewmodel/`（状态与编排）、`model/`（领域类型）、`service/`（LLM 客户端与算法封装）、`data/`（持久化）边界增量扩展，`common/` 仅保留跨层常量与纯函数。这样既满足 MVVM 职责边界，又避免阶段 1 产生空壳文件。

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| 纯逻辑 `.ts` 与平台 `.ets` 分层 | 主机侧本地单测无法执行 Kit API；把校验逻辑放 `.ets` 会导致"只能写不能跑" | 全部塞进 `.ets` 则 18+ 门禁用例无法在无设备环境真实运行，违反测试铁律 |
| `common/` 下并存数据层/配置/能力层 | 阶段 1 提示词明确指定该路径 | 提前拆 `data/`、`service/` 目录会偏离提示词约定，且阶段 1 无编排层可放 |

## Research & Decisions

**R1 relationalStore 整库快照 API 可用性**
- **Decision**: 优先调用 `relationalStore.RdbStore` 的备份/恢复能力；若当前 API 版本不提供，则实现「magic 头 + schemaVersion + 建表 SQL + 全表行 JSON」的自定义二进制快照（`Uint8Array`）。
- **Rationale**: 需求要求"字节级原样还原、灾备"，且必须与 JSON 导出实现不同；自定义快照在任何 API 版本都能落地。
- **Alternatives considered**: 直接复制数据库文件（沙箱路径不受控、跨版本不可靠）；只用 JSON 导出（与人读通道职责重叠，违反"两套机制不重复"约束）。

**R2 `hvigorw` 不在 PATH 时的测试执行路径**
- **Decision**: 依次尝试 (1) 工程内是否存在 `hvigorw.bat`/`hvigorw`；(2) `devecocli` 是否有 `test`/`build` 子命令（`devecocli --help` 确认，`devecocli build` 已验证可用）；(3) DevEco 内置 hvigor（`devecocli` 所在工具链的 node + hvigor 脚本）。本地单测命令按总纲给的原样执行，最多一次替代方案，否则记 `blocked` 并保存原始输出。
- **Rationale**: 环境已确认 `hvigorw` 不在 PATH、`devecocli 1.3.4` 可用，需有确定顺序避免"反复探索命令"。
- **Alternatives considered**: 只用 `devecocli`（可能无本地单测子命令）；手工调用 node（路径不稳定）。

**R3 主机侧单测能否 import `entry/src/main/ets/common/prompt.ts`**
- **Decision**: 将 `validateExtraction`/`SCHEMA_V2`/`userPrompt` 放入无 Kit 依赖的 `prompt.ts`，测试放 `entry/src/test/`，通过相对路径 `../main/ets/common/prompt` 引入。
- **Rationale**: hypium 本地单测运行在主机侧，仅能执行纯 TS；此布局让 18+ 用例真实可跑。
- **Alternatives considered**: 把校验放 `service/`（需跨目录、且仍然要纯 TS）；用 `ohosTest` 走设备（阶段 1 不要求设备，且慢）。

**R4 严格模式下对象字面量的类型标注**
- **Decision**: `SCHEMA_V2` 与所有 JSON 字面量都显式声明 `interface`/`Record` 类型；解析入口接受 `Object`/`Record<string, Object>` 并用 `typeof` 归一化，禁止 `any`/`unknown`/索引签名。
- **Rationale**: ArkTS 严格模式禁止无类型对象字面量与 `any`，而校验函数必须处理任意外部 JSON。
- **Alternatives considered**: 用 `ESObject`（被禁用）；用 `Object` 逐字段 `typeof` 判断（采用，配合类型守卫函数）。

**R5 能力层如何"零真实 Kit import"且不成为死代码**
- **Decision**: `AgenticCapabilities.ets` 内只定义接口、能力注册表（`Map`/`Record` 常量）、开关读取（默认 false）与降级实现类；真实 Kit 适配代码**不写入**，仅在文件头注释中给出 Kit 名称、`oh-package` 依赖、`module.json5` 权限与启用步骤。降级实现是真实可调用的函数（如 `degradedDispatchIntent(text)` 返回应用内输入结果）。
- **Rationale**: 满足"架构预留 + 降级"，同时模拟器零 Kit 依赖可编译。
- **Alternatives considered**: 用动态 `import()` 懒加载真实 Kit（ArkTS 禁止动态 import）；用条件编译（ArkTS 无此机制）。

**R6 时间字符串比较的正确性**
- **Decision**: 格式严格 `YYYY-MM-DDTHH:mm`（定长 16 字符），因此 `endTime >= startTime` 可直接做字典序比较；格式校验用定长 + 分隔符位置 + 数字范围（月 01–12、日 01–31、时 00–23、分 00–59）的组合判断，不用可变正则回溯。
- **Rationale**: 定长 ISO 本地时间字典序等价于时间序，避免 Date 解析的时区陷阱。
- **Alternatives considered**: `new Date()` 解析（受时区影响，且非法值会静默变 NaN）；宽松正则（`2026-13-45T99:99` 会误通过）。

**R7 State Management 版本**
- **Decision**: 阶段 3 新增页面统一 V2（`@ComponentV2`/`@Local`/`@Param`），并重写脚手架 `Index.ets`；阶段 1 不动 UI。
- **Rationale**: 新代码用 V2 更清晰；避免同一 struct 内 V1/V2 混用报错。
- **Alternatives considered**: 沿用 V1（脚手架默认），但后续跨页面状态与派生值（冲突列表）用 V2 的 `@Computed` 更自然。

## Data Model

### 表 `schedule_items`（relationalStore）

| 列 | 类型 | 约束 | 业务字段 |
|---|---|---|---|
| `id` | INTEGER | PRIMARY KEY AUTOINCREMENT | `id: number` |
| `type` | TEXT | NOT NULL | `type: string`（会议/任务/提醒/活动） |
| `title` | TEXT | NOT NULL | `title: string`（1–20 字） |
| `start_time` | TEXT | NULL 允许 | `startTime: string \| null` |
| `end_time` | TEXT | NULL 允许 | `endTime: string \| null` |
| `location` | TEXT | NULL 允许 | `location: string \| null` |
| `priority` | TEXT | NOT NULL DEFAULT '中' | `priority: string`（高/中/低） |
| `confidence` | REAL | NOT NULL DEFAULT 0 | `confidence: number`（0–1） |
| `done` | INTEGER | NOT NULL DEFAULT 0 | `done: boolean`（0/1 互转） |
| `created_at` | TEXT | NOT NULL | `createdAt: string` |

- **映射规则**：`start_time ↔ startTime`、`end_time ↔ endTime`、`created_at ↔ createdAt`；`done` 在 `number(0|1) ↔ boolean` 间转换。映射集中在 `mapRowToItem(raw)` / `mapItemToValues(item)` 两个纯函数式方法内，其余代码只见业务对象。
- **索引**：`CREATE INDEX IF NOT EXISTS idx_schedule_start ON schedule_items(start_time)`。
- **排序**：`ORDER BY (start_time IS NULL), start_time ASC, id ASC`。
- **状态迁移**：`done` 0→1（勾选）、1→0（取消）；删除为物理删除；`createdAt` 写入时生成，不参与排序。

### 抽取结果（JSON Schema v2）

```text
ExtractionResult
├── version: 2                      (number, ===2)
├── items: ExtractionItem[]         (array)
└── warnings: string[]              (string[])
ExtractionItem 恰好 7 字段：
├── type: '会议'|'任务'|'提醒'|'活动'
├── title: string                   长度 1–20
├── startTime: string|null          null 或 YYYY-MM-DDTHH:mm
├── endTime: string|null            null 或 YYYY-MM-DDTHH:mm；非 null 时 >= startTime
├── location: string|null
├── priority: '高'|'中'|'低'
└── confidence: number              0–1 闭区间，且为有限数
```

校验返回 `{ ok: boolean; reason?: string }`；`reason` 为中文可读原因，含出错条目的下标（如 `items[1].confidence 超出 0-1`），便于测试断言与 UI 提示。

### 配置模型

```text
ProviderConfig { name: string; model: string; apiKey: string; endpoint: string }
AgentConfig    { active: 'primary'|'backup'; primary: ProviderConfig; backup: ProviderConfig; timeoutMs: number }
```

preferences 文件 `agent_config`，键为扁平化字符串（如 `primary.name`、`primary.apiKey`）；`apiKey` 默认 `''`，仅经 `getConfig/saveConfig` 读写，任何日志路径不得输出该字段。

### 迁移模型

- **JSON 通道**：`exportItemsJson(): string` → `{ schemaVersion: 1, exportedAt, items: [{type,title,startTime,endTime,location,priority,confidence,done}] }` 的可读缩进 JSON；`importItemsJson(json, 'merge'|'replace')` 逐条走同一校验规则，跳过非法条目并汇总。
- **快照通道**：`dumpDatabase(): Uint8Array` → `MAGIC('AIDB') + version(u16) + schemaSQL 长度 + schemaSQL + 行数 + 逐行长度前缀 JSON`；`restoreDatabase(data)` 校验 magic 与版本后先 `DELETE FROM` 再逐行插入，失败则回滚事务。

## Contracts & Interfaces

### `D:/huawei/AiWorker/entry/src/main/ets/common/prompt.ts`（纯 TS）

```text
export const PROMPT_VERSION: string = 'v2.0.0';
export const SYSTEM_PROMPT: string;                       // 抽取用 System Prompt v2
export function userPrompt(now: string, text: string): string;  // now 为 YYYY-MM-DDTHH:mm
export interface ExtractionItem { type: string; title: string; startTime: string | null; endTime: string | null; location: string | null; priority: string; confidence: number; }
export interface ExtractionResult { version: number; items: ExtractionItem[]; warnings: string[]; }
export const SCHEMA_V2: Record<string, Object>;            // JSON Schema 对象
export interface ValidationResult { ok: boolean; reason?: string; }
export function validateExtraction(obj: Object): ValidationResult;
export function isValidLocalDateTime(s: string): boolean;  // 供测试与复用
```

约束：`validateExtraction` 不得抛异常，任何非法输入返回 `{ok:false, reason}`；必须拒绝非对象、null、数组作为顶层。

### `D:/huawei/AiWorker/entry/src/main/ets/common/Database.ets`（`@kit.ArkData`）

```text
export interface ScheduleItem { id?: number; type: string; title: string; startTime: string | null; endTime: string | null; location: string | null; priority: string; confidence: number; done: boolean; createdAt: string; }
export async function initDb(context: Context): Promise<void>;
export async function insertItems(items: ScheduleItem[]): Promise<number[]>;   // 返回新 id
export async function queryAll(): Promise<ScheduleItem[]>;                     // 升序，null 排后
export async function updateDone(id: number, done: boolean): Promise<void>;
export async function deleteById(id: number): Promise<void>;
export function exportItemsJson(): Promise<string>;                            // 对象序列化路径
export async function importItemsJson(json: string, strategy: 'merge' | 'replace'): Promise<{ imported: number; skipped: number }>;
export async function dumpDatabase(): Promise<Uint8Array>;                     // 快照路径
export async function restoreDatabase(data: Uint8Array): Promise<void>;        // 快照路径
```

约束：`exportItemsJson/importItemsJson` 只走 `JSON.stringify/parse` + 业务对象；`dump/restore` 只走表结构 + 行级序列化，**禁止**调用前者；全部 SQL 使用参数绑定，禁止字符串拼接用户数据。

### `D:/huawei/AiWorker/entry/src/main/ets/common/Config.ets`（`@kit.ArkData`）

```text
export interface ProviderConfig { name: string; model: string; apiKey: string; endpoint: string; }
export interface AgentConfig { active: 'primary' | 'backup'; primary: ProviderConfig; backup: ProviderConfig; timeoutMs: number; }
export async function initConfig(context: Context): Promise<void>;
export async function getConfig(): Promise<AgentConfig>;     // 未初始化返回默认（apiKey 空）
export async function saveConfig(cfg: AgentConfig): Promise<void>;
export function maskApiKey(key: string): string;             // 仅用于 UI 回显，返回 '****' 形式
```

### `D:/huawei/AiWorker/entry/src/main/ets/common/AgenticCapabilities.ets`

```text
export type CapabilityId = 'intentDispatch' | 'xiaoYiAgent' | 'calendarWrite' | 'serviceCard' | 'voiceInput' | 'distributed';
export interface CapabilityResult { handled: boolean; degraded: boolean; message: string; payload?: Object; }
export interface AgenticCapability {
  id: CapabilityId;
  kitName: string;                // 例如 'Intents Kit'
  isEnabled(): boolean;           // 默认 false
  enable(): void;                 // 仅置内存开关（真实启用需按文件头步骤接 Kit）
  degrade(input: string): CapabilityResult;
}
export function listCapabilities(): AgenticCapability[];       // 顺序固定 6 项
export function getCapability(id: CapabilityId): AgenticCapability;
export function tryInvoke(id: CapabilityId, input: string): CapabilityResult;  // 开关关→降级
```

约束：本文件 import 仅限 `@kit.ArkUI`（如需要 `promptAction` 提示）或零 import；真实 Kit 的引用只允许出现在文件头注释与 README 的启用步骤中。

### `D:/huawei/AiWorker/entry/src/test/List.test.ets`

```text
import validatorTest from './Validator.test';
export default function testsuite() { validatorTest(); }
```

### 阶段 2–5 预留契约（本次不实现，仅登记）

- `service/LlmClient.ets`：`interface HttpTransport { post(url, headers, body): Promise<string> }`，真实实现 `HttpTransportImpl` 与测试用 `FakeHttpTransport`（依赖注入）。
- `service/ExtractionService.ets`：`extract(text, now): Promise<ExtractionResult>`，内含重试/主备切换/降级策略。
- `service/ConflictService.ets`：`detectConflicts(items): Conflict[]`、`suggestReschedule(items): ScheduleItem[]`（纯函数，可主机测）。
- `viewmodel/*`：V2 `@ObservedV2` 状态类 + `@Computed` 派生列表。

## Changelog

- 2026-12-17：初版。基于 `spec.md` 与阶段 1 提示词生成；确定纯 TS / 平台层分层、迁移双通道、能力层降级三件套、测试执行 fallback 顺序。
