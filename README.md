# 智能待办与日程编排 Agent（HarmonyOS NEXT）

一句话中文自然语言 → 云端大模型抽取为结构化日程 → 本地 relationalStore 存储 → 列表 / 时间轴展示 → 冲突检测与重排建议。

## 1. 技术栈

| 项目 | 选型 |
| --- | --- |
| 平台 | HarmonyOS NEXT（ArkTS + ArkUI 声明式 UI） |
| 应用标识 | `com.aiworker.agenda`（AppScope/app.json5，一经确定不再修改） |
| 本地存储 | `@kit.ArkData` relationalStore（`schedule_items`，11 列 + start_time 索引） |
| 配置存储 | `@kit.ArkData` preferences（Provider 名称/模型/API Key/endpoint） |
| 云端调用 | `@kit.NetworkKit` http，OpenAI Chat Completions 协议 |
| 主 Provider | 智谱 GLM，`https://open.bigmodel.cn/api/paas/v4/chat/completions`，`glm-4.7-flash` |
| 备 Provider | 阿里通义千问 DashScope，`https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions`，`qwen-flash` |
| 提示词/Schema | `PROMPT_VERSION = v2.0.0`，JSON Schema v2 为唯一契约（`common/prompt.ts`） |
| 测试 | `@ohos/hypium` 本地单测 + 模拟器 UI 点验 |

## 2. 目录结构

```
AppScope/app.json5                      bundleName = com.aiworker.agenda
entry/src/main/ets/
  common/
    prompt.ts                           SYSTEM_PROMPT / userPrompt / SCHEMA_V2 / validateExtraction
    Database.ets                        relationalStore DAO、update_time 迁移、JSON 导出导入、AIDB 快照
    Config.ets                          preferences：主/备 ProviderConfig + AgentConfig
    LlmService.ets                      主备切换、重试退避、8s 总超时、降级
    LlmConfigBridge.ets                 把 Config 注入 LlmService
    HttpNodeClient.ets                  @kit.NetworkKit HTTP 客户端
    ScheduleAlgo.ets                    冲突检测 / 找空档 / 重排建议 / 五分组
    AgenticCapabilities.ets             6 项 Agentic 能力：接口 + 开关 + 降级实现
    MigrationTypes.ets                  迁移纯逻辑：JSON 序列化 + AIDB 二进制编解码
    JsonMigrationService.ets            通道 A：JSON 导出/导入（对象序列化）
    DbDumpService.ets                   通道 B：整库快照备份/恢复（AIDB）
    FilePickerHelper.ets                DocumentViewPicker 封装（免文件权限，可演示模式）
  components/
    ScheduleList.ets                    今天/明天/本周/未来/已完成 五分组列表
    TimelineView.ets                    00:00–24:00 时间轴
    ConfigField.ets                     设置页表单字段（@Prop 回填）
  pages/
    Index.ets                           主页面（输入 / 四态 / 冲突条 / 重排 / 列表 / 时间轴）
    SettingsPage.ets                    设置页（Provider 表单 + 两套数据迁移）
  entryability/EntryAbility.ets         initConfig → initDb → wireLlmDefaults → loadContent
entry/src/test/                         Validator / LlmService / ScheduleAlgo / Migration / GoldenSet
```

## 3. 启动步骤

1. 用 DevEco Studio 打开工程根目录 `AiWorker`，等待同步（ohpm install）完成。
2. 选择模拟器（如 Mate 90 Pro）或真机，点击 Run，或在命令行使用 `devecocli run`。
3. 首次启动会自动建库（含 `update_time` 列的幂等迁移）。
4. 无 API Key 时：输入一句话点「生成日程」会提示「未配置 API Key，请先在设置页填写」，输入内容保留（降级路径）。
5. 无 Key 也可演示：点「载入示例数据」「载入冲突示例」直接写入预置日程，验证列表/时间轴/冲突重排。

## 4. Provider 配置方法

1. 首页右上角「设置」→「模型服务配置」。
2. **厂商选择按钮**：主/备各有一组「智谱 GLM / 通义千问 / DeepSeek / 自定义」按钮，选中后自动填入该槽位的名称、endpoint 与默认模型，并在下方显示厂商提示（DeepSeek 会提示按量付费、无免费额度、余额不足返回 402）。
3. **模型下拉 + 自定义**：模型为预置下拉（GLM 3 个、Qwen 4 个、DeepSeek 2 个），末尾「自定义…」可手填任意模型名；旧配置或手填模型不在预置列表时按「自定义」展示且原值保留。
4. **切换厂商清 Key**：切换厂商会清空该槽位 API Key，并 toast「已切换厂商并清空 API Key，请重新填写」，防止把 A 家 Key 发给 B 家。
5. **启用备用开关**：默认开启；关闭后隐藏备用表单，主 Provider 失败不再切备用（映射时 backup 全空），保存后重启仍保持。
6. **自定义厂商**：名称固定 `custom`，endpoint 与模型名可手填（任意 OpenAI 兼容端点）。
7. 点「保存设置」：写入 preferences 并重建 LlmService 依赖，返回首页即生效。旧配置按 endpoint 域名（bigmodel.cn / dashscope.aliyuncs.com / api.deepseek.com，含 `/v1` 变体）或名称关键字自动识别厂商；全空配置回退主 GLM、备 Qwen。
8. API Key 输入框为密码类型；仅存本机 preferences，不写源码、不写日志。
9. **402 余额不足**：DeepSeek 等返回 HTTP 402 时单独归类（不重试、可继续尝试备用），最终失败文案为「模型服务余额不足，请检查账户或切换 Provider」；429 限流与 401 Key 无效仍按原分类处理。

## 5. 隐私与限制

- 用户输入会发送到所配置的云端大模型进行解析（页面有隐私提示）。
- API Key 仅保存在本机 preferences；日志中不输出 Key / Authorization。
- 时间格式统一 `YYYY-MM-DDTHH:mm`（Asia/Shanghai，无时区后缀），字典序即时间序。
- 模拟器可完整运行；真实云端联调需自备 Key。跨设备文件导入依赖系统文件选择器，真机跨设备建议同一华为账号。

## 6. Agentic 能力清单与启用路径

全部能力默认关闭（flag = false），关闭时走应用内降级实现，主流程**不 import** 任何真实端侧 Kit，保证模拟器可编译运行。
代码位置：`entry/src/main/ets/common/AgenticCapabilities.ets`（文件头有逐项说明）。

| # | 能力 | 对应 Kit | 默认降级行为 | 启用前提 / 步骤 |
| --- | --- | --- | --- | --- |
| 1 | 意图分发 intentDispatch | Intents Kit | 应用内输入解析 | 设备支持意图框架 + module.json5 声明意图能力 → 打开开关 |
| 2 | 小艺 Agent xiaoYiAgent | AgentFramework / 小艺开放平台 | 应用内本地生成 | 申请 Agent 接入资质、配置 Agent ID → 打开开关 |
| 3 | 系统日历 calendarWrite | Calendar Kit | 仅写应用内时间轴 | 声明并申请 READ/WRITE_CALENDAR 权限 → 打开开关 |
| 4 | 服务卡片 serviceCard | Form Kit | 普通应用内页面 | 配置卡片模板 form_config、发布卡片 → 打开开关 |
| 5 | 语音输入 voiceInput | Core Speech Kit | 文本键盘输入 | 申请 MICROPHONE 权限、接入语音识别 → 打开开关 |
| 6 | 多设备协同 distributed | Distributed Data / 软总线 | 本机本地存储 | 同账号组网 + 分布式权限 → 打开开关 |

## 7. 两套数据迁移的使用场景区别

设置页中有两个**独立区块**，底层函数互不复用：

| 区块 | 用途 | 底层实现 | 文件 | 适合场景 |
| --- | --- | --- | --- | --- |
| 导出 / 导入数据（JSON） | 人要看、人要搬 | `Database.exportItemsJson` / `importItemsJson`（JSON.stringify/parse + Part C 校验，支持合并/覆盖） | `.json` | 手动查看、编辑、跨机器/跨设备搬运 |
| 整库备份 / 恢复（快照） | 机器要原样恢复 | `Database.dumpDatabase` / `restoreDatabase`（AIDB 二进制：建表 SQL + 全部行 + id + 时间戳，事务写入） | `.aidb` | 同版本灾备、换机字节级还原（恢复需二次确认，会覆盖当前数据） |

- Picker 使用 `DocumentViewPicker`，**免申请文件权限**。
- 模拟器演示可打开设置页底部「演示模式（使用应用沙箱文件）」，跳过系统文件选择器，在应用沙箱内完成导出/导入（含二次确认弹窗）。

## 8. 测试与证据

- 单测：`hvigorw test --mode module -p module=entry@default -p product=default -p buildMode=debug`
- 证据索引与测试报告：`tests.md`，原始输出与截图在 `artifacts/`。
- 演示脚本：`demo.md`。

## 9. 系统能力：本地通知 NotificationKit（权限申请 → 使用 → 释放）

- 能力选型：仅使用 **NotificationKit 本地通知**（`common/Notifier.ets` 薄适配 `notificationManager`），不引入 `reminderAgentManager` / BackgroundTasksKit 后台代理提醒。
- 权限申请：首次点击日程卡片「提醒我」时调用 `notificationManager.requestEnableNotification(ctx)` 弹出系统授权；已授权后 `isNotificationEnabled()` 为 true，不重复弹窗；拒绝/异常时返回 false 并 toast「未开启通知权限，请在系统设置中开启」，主流程不崩溃。
- 正确使用：`common/NotifyFormat.ets` 生成标题=日程标题、正文含时间段的文案（今天/明天/MM-DD/时间未定 + 地点），通知 id = `100000 + itemId`，`wantAgent` 点击回到 `EntryAbility` 首页。
- 正确释放：勾选完成或删除日程时取消对应通知；首页 `aboutToDisappear()` 中 `cancelAllOwned()` 仅取消本会话发布过的通知，不误清其它通知。
- 权限声明：运行时授权，`module.json5` 仍仅声明 `ohos.permission.INTERNET`，无清单权限变更。
- 零 Kit 拆分：`NotifyFormat.ets` 无任何 import，`Notifier.test.ets` 仅依赖 `NotifyFormat.ets`，保证本地 host 单测可运行。
- 证据：`artifacts/stage8_report.md`、`stage8_test_output.txt`、`stage8_permission_dialog.png`、`stage8_notification_center.png`、`stage8_permission_denied.png`、`stage8_cancelled.png`。
