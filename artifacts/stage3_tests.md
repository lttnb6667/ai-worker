# 阶段3 主页面 UI 与输入生成 —— 测试报告（tests.md）

## 1. 测试摘要

| 项 | 内容 |
| --- | --- |
| 范围 | 主页面 Index.ets（日期头部 / 冲突条占位 / 输入区 / 四态 / 列表-时间轴 Tab 占位）+ EntryAbility 启动引导 |
| 版本 | app 1.0.0 (versionCode 1000000), bundle com.aiworker.agenda |
| SDK/API | targetSdkVersion 26.0.1，compatibleSdkVersion 6.1.1(24)，runtimeOS HarmonyOS |
| 设备 | 模拟器 Mate 90 Pro，serial 127.0.0.1:5555，HarmonyOS 7.0.0(26.0.1)，phone，1280x2832 |
| 工具 | devecocli 1.3.4（build / run / device / ui layout / ui click / ui text / ui swipe）、hdc（snapshot_display / uitest dumpLayout） |
| 构建号 | devecocli build → BUILD SUCCESSFUL（3 s 467 ms，最终构建） |
| 原始输出 | artifacts/stage3_test_output.txt、artifacts/stage3_build_output.txt、artifacts/stage3_run_output.txt |

准入检查：✅成立
- 阶段2 v3 基线 49 例单测全过（artifacts/stage2_v3_fusion_test_output.txt）；
- 预置数据（A7-2 会议、A7-3 任务）已在 Index.ets 中定义并走真实 insertItems 入库；
- 模拟器 Mate 90 Pro 启动成功，`devecocli device list` 在线；devecocli/hdc 可用。

## 2. 用例执行统计

计划 7 例 / 执行 7 例 / 通过 7 例 / 失败 0 / blocked 0，通过率 7/7 = 100%。

冒烟测试（TC3-01 首页结构 + 安装启动）：通过。

## 3. 需求追溯矩阵

| A7/规格 | 用例ID | 步骤 | 预期 | 结果 | 证据 |
| --- | --- | --- | --- | --- | --- |
| A7-1 | S3-TC01 | 启动后 `devecocli ui layout --mode full` | 存在 input_area、generate_btn、privacy_tip 文本「内容将发送到云端模型进行解析」、conflict_banner、main_tabs | ✅pass | stage3_home.png；stage3_test_output.txt [TC3-01] |
| A7-1 | S3-TC07 | `devecocli check arkts` + `devecocli build` | 0 error，BUILD SUCCESSFUL | ✅pass | stage3_build_output.txt |
| A7-2 | S3-TC02 | 预置会议经 insertItems 入库后刷新 | 卡片显示 类型=会议 / 标题=项目周会 / 时间=2026-12-18 15:00 – 16:30 / 地点=3号会议室 | ✅pass | stage3_result_card.png；[TC3-02] |
| A7-3 | S3-TC03 | 预置任务经 insertItems 入库后刷新 | 卡片显示 类型=任务 / 优先级 高 / 标题=提交季度报告 | ✅pass | stage3_task_card.png；[TC3-03] |
| 规格「空输入禁用」 | S3-TC04 | 输入为空时点击 generate_btn，随后 uitest dumpLayout | 无 loading_indicator、无 error_text，页面不变化（未发起请求） | ✅pass | stage3_empty_layout.json；[TC3-04] |
| 规格「loading 防重复点击」 | S3-TC05 | 输入文本 → 点击生成 → 立即 snapshot + dumpLayout | loading_indicator、"正在解析中"、按钮"解析中…"出现，无 error_text | ✅pass | stage3_loading.png、stage3_loading_layout.json；[TC3-05] |
| A7-7 | S3-TC06 | 无 Key 时点击生成（降级） | error_text 显示「未配置 API Key，请先在设置页填写」，input_area 原文保留 | ✅pass | stage3_error.png、stage3_error_layout.json；[TC3-06] |
| A7-2/A7-3 真实云端抽取 | — | 需配置 API Key | 云端真实返回并入库 | ⚠need-key | 说明见 §5 |

## 4. 缺陷清单

| ID | 等级 | 标题 | 复现 | 实际 | 状态 |
| --- | --- | --- | --- | --- | --- |
| BUG-S3-01 | P3 | 截图工具链：`devecocli ui screenshot` 目标文件已存在时报错不覆盖；`hdc shell snapshot_display` 仅接受 .jpeg 后缀 | 重复截同一路径 / 传 .png 路径 | 截图失败 | 已修复（改为 hdc 抓 .jpeg 后转 PNG 落盘，见 stage3_test_output.txt） |
| BUG-S3-02 | P3 | loading 态最短展示 600ms 短于单次 CLI 命令耗时（click≈2.5s、layout≈3.3s），自动化难以抓取 | 点击后立即 dumpLayout | 抓不到 loading 节点 | 已修复（MIN_LOADING_MS 600→1500，改用 hdc uitest dumpLayout，756ms，成功抓到） |

无未关闭 P0/P1 缺陷。

## 5. 未解决项与剩余风险

- ⚠need-key：`extractSchedule` 的真实云端调用（含「点击生成 → 解析成功 → insertItems 入库 → 卡片展示」全链路）需在设置页配置 API Key 后实测。当前无 Key 时只能走降级（NO_KEY_MESSAGE），本阶段以预置数据 + 降级路径完成 UI 点验，不宣称云端链路已通过。
- 设置入口、时间轴 Tab、冲突提示条为阶段4/5 占位，点击设置仅 toast 提示。

## 6. 准出结论

满足准出标准：用例 100% 执行；P0/P1 全通过；冒烟通过；缺陷全部关闭；证据齐全（layout JSON + 截图 + 原始命令输出）。阶段3 判定通过。
