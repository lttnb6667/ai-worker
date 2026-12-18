# 阶段 1 代码规范自查（stage1_lint_review.md）

范围：`entry/src/main/ets/common/` 下 `prompt.ts`、`Database.ets`、`Config.ets`、`AgenticCapabilities.ets`。

## 1. 禁用构造扫描（结果）

| 检查项 | 命令/方式 | 结果 |
|---|---|---|
| `any` | `\bany\b` 全文扫描 | 0 命中 |
| `unknown` | `\bunknown\b` 全文扫描 | 0 命中 |
| 索引签名 `[key: string]` / `[k: string]` | 正则扫描 | 0 命中（动态键统一用 `Record<string, Object>`） |
| `prompt.ts` 是否 import 任何 Kit | `^\s*import\b` 扫描 | 0 命中（零 import，纯 TS） |

## 2. 无类型对象字面量

- 所有对象字面量均有显式类型上下文：
  - `SCHEMA_V2`、各子 schema 节点：`Record<string, Object>`。
  - `ScheduleItem` / `ProviderConfig` / `AgentConfig` / `ExportPayload` / `DumpRow` / `CapabilityResult` 等：命名 `interface`。
  - `ValuesBucket`、`StoreConfig`、`preferences.Options`：SDK 命名类型。
- 动态 JSON 入口：`JSON.parse(...) as RawImportPayload` / `as DumpRow` 一次转换到命名原始模型后逐字段 `typeof` 归一化，未使用 `in` / `hasOwnProperty` / `Object.entries` / `obj[key]`（非 Record）。

## 3. 类型安全细节

- `prompt.ts::validateExtraction(obj: Object)`：内部 `const rec = obj as Record<string, Object>`，全部字段经 `typeof`/`Array.isArray`/`=== null` 归一化；整体包 `try/catch`，任何异常返回 `{ok:false, reason}`，**不抛出**。
- `title` 按字符数用 `for (const _ch of title)` 计数（非 `.length`）。
- 时间比较利用定长 16 字符 ISO 本地时间的字典序等价性（无 `new Date()` 时区陷阱）。
- `Database.ets`：SQL 全部参数绑定（`insert`/`ValuesBucket`/`RdbPredicates.equalTo`）；用户数据不拼接进 SQL 字符串（仅表名/固定语句拼接）。
- `Config.ets`：`apiKey` 仅经 preferences `get/put` 读写；`maskApiKey` 仅用于回显；**无任何 apiKey 日志输出**（文件内无 hilog/console）。

## 4. ArkTS / ArkUI 编译自检

- 运行 `hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug`。
- `CompileArkTS` 任务 **成功**（全部 main ets，含以下四个 common 文件，无 ArkTS 类型错误）。
- 唯一警告为脚手架既有的 `EntryAbility.ets:10:42 Function may throw exceptions`（非本次新增代码）。
- `PackageHap` 阶段因环境缺少 `java`（`spawn java ENOENT`）失败，属打包/签名环境问题，与源码类型检查无关；构建/部署验证由后续 Verification 阶段处理。原始输出见 `artifacts/stage1_selfcheck_build.txt`。

## 5. 结论

`entry/src/main/ets/common/` 四个文件 0 个 `any`/`unknown`/索引签名/无类型字面量；`prompt.ts` 零 Kit import；ArkTS 编译通过。
