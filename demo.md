# 5 分钟演示脚本（模拟器：Mate 90 Pro）

> 目标：一次连贯演示「输入 → 抽取/降级 → 入库 → 列表/时间轴 → 冲突重排 → 设置 → 导出导入」。
> 截图序列：`artifacts/stage5_flow_01_home.jpeg` … `stage5_flow_12_settings_saved.jpeg`。

## 0–1 分钟：痛点与一句话输入

1. 启动 App，首页显示日期头部、输入框、隐私提示「内容将发送到云端模型进行解析」、列表/时间轴 Tab。
2. 输入：「明天下午3点在3号会议室开项目周会，大概一个半小时」。
3. 若未配置 Key：点「生成日程」后展示「未配置 API Key，请先在设置页填写」，**输入内容保留**（降级路径，A7-7）。
   - 证据：`stage5_flow_02_degrade.jpeg`

## 1–2 分钟：周会卡片 15:00–16:30 / 地点 3 号会议室

1. 配置 Key 后（或在阶段2/3 已用假客户端验证）生成成功会入库并展示卡片：类型「会议」、标题「项目周会」、时间 `2026-12-17 15:00 – 16:30`、地点「3号会议室」（A7-2）。
   - 历史证据：`artifacts/stage3_result_card.png`

## 2–3 分钟：任务 + 高优先级

1. 输入「周五前把季度报告交了，挺急的」→ 卡片类型「任务」、优先级「高」（A7-3）。
   - 历史证据：`artifacts/stage3_task_card.png`

## 3–4 分钟：冲突高亮 + 重排 + 一键应用

1. 顶部「载入冲突示例」：写入 14:00–15:30「项目周会」与 15:00–16:00「客户对齐会」。
2. 顶部提示条变为「有 1 组日程冲突」，两条卡片高亮，出现重排建议卡（含标题与新时间段）。
   - 证据：`stage5_flow_03_conflict.jpeg`（`artifacts/stage4_conflict.png`）
3. 点「一键应用」→ 时间改为空档（如 12:30–13:30），冲突提示变为「暂无时间冲突」。
   - 证据：`stage5_flow_04_reorder.jpeg`（`artifacts/stage4_reorder.png`）

## 4–5 分钟：列表分组 / 勾选 / 删除 / 时间轴 / 设置 / 数据迁移

1. 「列表」Tab：今天 / 明天 / 本周 / 未来 / 已完成五分组；勾选完成移入「已完成」；删除后条目数减少（A7-5）。
   - 证据：`artifacts/stage4_list.png`、`stage4_list_week.png`、`stage4_list_done.png`
2. 「时间轴」Tab：00:00–24:00 每小时刻度，会议按真实时段画块、任务/提醒打点、无时间项列「时间未定」（A7-6）。
   - 证据：`stage5_flow_05_timeline.jpeg`、`artifacts/stage4_timeline.png`
3. 右上角「设置」→ 主/备 Provider 表单（API Key 为密码框）。填名称/模型后保存，返回首页；再次进入可看到回填值（preferences 持久化）。
   - 证据：`stage5_flow_06_settings.jpeg`、`stage5_flow_12_settings_saved.jpeg`
4. 数据迁移（两个独立区块）：
   - 打开底部「演示模式」，点「导出 JSON」→ 提示「已导出 9 条，2478 字节」+ 沙箱路径。
   - 点「备份快照」→ 提示「快照已生成：9 条，2476 字节」。
   - 点「导入（合并）」→ 提示「合并导入完成：成功 9 条，跳过 0 条」（库内变为 18 条）。
   - 点「恢复快照」→ 二次确认弹窗（提示会覆盖当前全部数据）→ 确认后「恢复完成：当前库 9 条」。
   - 证据：`stage5_flow_07_export_json.jpeg`、`stage5_flow_08_snapshot.jpeg`、`stage5_flow_09_import_merge.jpeg`、`stage5_flow_10_restore_confirm.jpeg`、`stage5_flow_11_restore_done.jpeg`

## 5–6 分钟：点亮提醒（本地通知）

1. 首页列表任意卡片右侧点「提醒我」→ 首次出现系统通知授权弹窗 → 点「允许」→ toast「提醒已发送」，通知中心出现该日程通知（标题=日程标题，正文=时间段 + 地点）。
   - 证据：`artifacts/stage8_permission_dialog.png`、`artifacts/stage8_notification_center.png`
2. 若点「不允许」或系统已关闭通知 → toast「未开启通知权限，请在系统设置中开启」，应用不崩溃，列表/勾选/删除仍正常。
   - 证据：`artifacts/stage8_permission_denied.png`
3. 勾选该日程完成或删除 → 通知中心对应通知被取消（通知列表变「没有通知」）。
   - 证据：`artifacts/stage8_cancelled.png`、`artifacts/stage8_layout_after_cancel.txt`
4. 点击通知可回到 App 首页（wantAgent 指向 `EntryAbility`）。

## 收尾

- 首页仍显示「已生成 9 条日程」，重启 App 数据不丢（preferences + relationalStore 持久化）。
- 单测 122/122 通过（stage6 基线 104 + 阶段8 通知 18），证据见 `artifacts/stage8_test_output.txt` 与 `tests.md`。
