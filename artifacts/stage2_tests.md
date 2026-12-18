# 阶段2 测试报告（云端 LLM 调用服务）

## 1. 测试摘要
- 范围：`LlmService.ets` 抽取链路（HTTP 注入、重试/修复、主备切换、降级）、`stripCodeFence`、`resolveEndpoint`、请求参数与鉴权头；module.json5 INTERNET 权限。
- 版本：PROMPT_VERSION v2.0.0；代码版本 = 工程当前工作区（阶段2 完成后）。
- 环境：HarmonyOS SDK targetSdkVersion 26.0.1 / compatibleSdkVersion 6.1.1(24)；DevEco 内置 hvigorw；主机侧本地单测（无需设备）；devecocli 1.3.4；node v22.23.4。
- 构建：`devecocli build` → BUILD SUCCESSFUL (exitCode=0)，证据 `artifacts/stage2_build_output.txt`。
- 测试命令（总纲指定，原样执行）：
  `hvigorw test --mode module -p module=entry@default -p product=default -p buildMode=debug`
- 原始输出：`artifacts/stage2_test_output.txt`。

## 2. 用例执行统计
| 项 | 数值 |
|---|---|
| 计划用例 | 17（S2-TC01 ~ S2-TC17） |
| 实际执行 | 17 |
| 通过 | 17 |
| 失败 | 0 |
| blocked | 0 |
| 通过率 | 17/17 = 100% |
| 全量回归（含阶段1） | 42/42 通过（Tests run: 42, Failure: 0, Error: 0, Pass: 42, Ignore: 0） |

执行顺序：冒烟（S2-TC01 一次成功抽取）→ P0（TC03/04/05/06/07/16 重试与降级）→ P1（TC08/09/10/15/17）→ P2（TC11/12）→ A7 就地验收（TC13/TC14/TC16）→ 全量回归 42 条。

## 3. 需求追溯矩阵
| 需求/A7 | 用例ID | 结果 | 证据 |
|---|---|---|---|
| FR-LLM 成功抽取 | S2-TC01 | ✅pass | stage2_test_output.txt |
| FR-LLM 去 Markdown 围栏 | S2-TC02、S2-TC12 | ✅pass | 同上 |
| FR-LLM 解析失败重试+REPAIR_TEMPLATE | S2-TC03、S2-TC05 | ✅pass | 同上 |
| FR-LLM 主备切换 | S2-TC04、S2-TC17 | ✅pass | 同上 |
| FR-LLM 全失败降级 | S2-TC05、S2-TC06 | ✅pass | 同上 |
| FR-LLM 缺 apiKey 不空转 | S2-TC07、S2-TC08 | ✅pass | 同上 |
| FR-LLM 8 秒超时 | S2-TC09 | ✅pass | 同上 |
| FR-LLM 参数/鉴权头 | S2-TC10 | ✅pass | 同上 |
| FR-LLM endpoint 默认映射 | S2-TC11 | ✅pass | 同上 |
| A7-2 抽取字段（会议/15:00-16:30/3号会议室） | S2-TC13 | ✅pass（UI 展示待阶段3） | 同上 |
| A7-3 抽取字段（任务/优先级高） | S2-TC14 | ✅pass | 同上 |
| A7-7 降级 + inputText 保留 | S2-TC16 | ✅pass（UI 输入保留待阶段3） | 同上 |
| A7-1 构建成功 | build | ✅pass | stage2_build_output.txt |
| A7-8 无真实 AI Kit import | grep | ✅pass | stage2_grep.txt 1b |
| A7-9 无硬编码密钥 / 日志不泄露 Key | grep | ✅pass | stage2_grep.txt 2、3b |
| FR-LLM 真实云端联调 | — | ⚠️need-key | 需配置 API Key 后实测 |

## 4. 缺陷清单
| 缺陷ID | 标题 | 等级 | 状态 | 说明 |
|---|---|---|---|---|
| 无 | — | — | — | 本阶段未发现缺陷；首次运行即 42/42 通过 |

## 5. 未解决项与剩余风险
- 真实云端 LLM 联调未执行：⚠️need-key。验证方法：DevEco 中打开应用 → 设置页填 provider 名称/模型/API Key/endpoint → 首页输入「明天下午3点在3号会议室开项目周会，大概一个半小时」→ 观察是否生成会议卡片（需阶段3 UI + 阶段5 设置页）。
- `HttpNodeClient.ets` 的 http 调用仅有静态检查，未在设备上真实发请求；属于同上 need-key 范围。
- ArkTS 编译告警「Function may throw exceptions」为既有风格告警（阶段1 同款），不影响构建。

## 6. 准出结论
满足 6 条准出标准：17/17 用例 100% 执行、P0/P1 全通过、冒烟通过、无未关闭缺陷、证据齐全（原始输出/grep/构建日志）、测试报告已产出 → **阶段2 判定通过**；真实云端调用按规则单列为 ⚠️need-key。
