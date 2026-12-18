# 阶段3 报告：主页面 UI 与输入生成

## 1. 准入检查
✅成立：阶段2 v3（49 例单测全过，artifacts/stage2_v3_fusion_test_output.txt）；预置数据已在 Index.ets 内定义并走真实 insertItems；模拟器 Mate 90 Pro 在线，devecocli/hdc 可用。

## 2. 代码改动清单
| 文件 | 改动 |
| --- | --- |
| entry/src/main/ets/pages/Index.ets | 审阅并保留可用半成品（日期头部、冲突条占位、输入区+隐私提示、四态渲染、结果卡片、列表/时间轴 Tab 占位、设置占位、控件 id）；补全/校正 build 链路；`MIN_LOADING_MS` 600 → 1500（保证 loading 态可被感知与自动化观测，防重复点击） |
| entry/src/main/ets/entryability/EntryAbility.ets | 审阅确认：onWindowStageCreate → bootstrap（initConfig / initDb / wireLlmDefaults 各自 try-catch）→ loadContent('pages/Index')，与阶段3要求一致，未改动 |
| common/*（阶段1/2） | 未改动 |

## 3. 冒烟 + 用例统计
冒烟（安装启动 + 首页结构）：通过。
计划 7 / 执行 7 / 通过 7 / 失败 0 / blocked 0，通过率 7/7 = 100%。

## 4. 验收标准逐条结论
| 验收项 | 结论 |
| --- | --- |
| [A7-1] ArkTS 0 error + build 成功 | ✅pass |
| [A7-1] 模拟器端到端：start → device list → run → layout 断言 input_area/generate_btn/隐私提示 → screenshot | ✅pass（stage3_home.png） |
| [A7-2] 结果卡片展示会议（15:00–16:30 / 3号会议室） | ✅pass（stage3_result_card.png） |
| [A7-2][A7-3] 卡片展示任务类型与「高」优先级 | ✅pass（stage3_task_card.png） |
| 空输入禁用 / loading 态实测 | ✅pass（stage3_loading.png + stage3_empty_layout.json） |
| [A7-7] 错误文案 + 输入保留 | ✅pass（stage3_error.png） |
| 原始输出存 artifacts/stage3_test_output.txt | ✅pass |
| 真实云端抽取 | ⚠need-key（设置页配置 API Key 后实测） |

## 5. 需求追溯矩阵
见 artifacts/stage3_tests.md §3（S3-TC01 ~ S3-TC07）。

## 6. 缺陷清单
- BUG-S3-01（P3，已修复并回归）：截图工具不覆盖已存在文件 / hdc snapshot 仅收 .jpeg → 改为 hdc 抓 jpeg 转 PNG。
- BUG-S3-02（P3，已修复并回归）：loading 最短 600ms 短于 CLI 命令耗时 → 提到 1500ms 并改用 hdc uitest dumpLayout（756ms）抓取。
- 无未关闭 P0/P1。

## 7. 测试环境
devecocli 1.3.4；targetSdkVersion 26.0.1 / compatibleSdkVersion 6.1.1(24)；模拟器 Mate 90 Pro（127.0.0.1:5555，HarmonyOS 7.0.0(26.0.1)，1280x2832）；bundle com.aiworker.agenda 1.0.0；最终构建 BUILD SUCCESSFUL in 3 s 467 ms。

## 8. 证据
- artifacts/stage3_test_output.txt（全部命令原始输出 + 结论汇总）
- artifacts/stage3_build_output.txt、artifacts/stage3_run_output.txt、artifacts/stage3_emulator_start.txt
- artifacts/stage3_home.png、stage3_result_card.png、stage3_task_card.png、stage3_loading.png、stage3_error.png
- artifacts/stage3_loading_layout.json、stage3_error_layout.json、stage3_empty_layout.json、stage3_layout_input.txt

## 9. 准出结论
同时满足 6 条准出标准（用例全执行、P0/P1 全通过、冒烟通过、缺陷状态明确、证据齐全、报告已出），阶段3 通过。
