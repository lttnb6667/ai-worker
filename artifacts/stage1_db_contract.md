# 阶段 1 数据层契约（stage1_db_contract.md）

## 1. 表 `schedule_items` 列 ↔ 业务字段映射

建表 SQL（`entry/src/main/ets/common/Database.ets` 中 `CREATE_TABLE`）：

```
CREATE TABLE IF NOT EXISTS schedule_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type TEXT NOT NULL,
  title TEXT NOT NULL,
  start_time TEXT,
  end_time TEXT,
  location TEXT,
  priority TEXT NOT NULL DEFAULT '中',
  confidence REAL NOT NULL DEFAULT 0,
  done INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
)
```

| 列名 | SQL 类型 | 约束 | 业务字段（ScheduleItem） | 说明 |
|---|---|---|---|---|
| id | INTEGER | PRIMARY KEY AUTOINCREMENT | `id?: number` | 本地自增主键 |
| type | TEXT | NOT NULL | `type: string` | 会议/任务/提醒/活动 |
| title | TEXT | NOT NULL | `title: string` | 1–20 字 |
| start_time | TEXT | NULL 允许 | `startTime: string \| null` | `YYYY-MM-DDTHH:mm` |
| end_time | TEXT | NULL 允许 | `endTime: string \| null` | `YYYY-MM-DDTHH:mm` |
| location | TEXT | NULL 允许 | `location: string \| null` | 地点 |
| priority | TEXT | NOT NULL DEFAULT '中' | `priority: string` | 高/中/低 |
| confidence | REAL | NOT NULL DEFAULT 0 | `confidence: number` | 0–1 |
| done | INTEGER | NOT NULL DEFAULT 0 | `done: boolean` | 0/1 ↔ false/true |
| created_at | TEXT | NOT NULL | `createdAt: string` | 写入时生成 |

- 索引：`CREATE INDEX IF NOT EXISTS idx_schedule_start ON schedule_items(start_time);`
- 映射集中点：
  - `itemToValues(item: ScheduleItem)`：驼峰 → 下划线；`done` boolean → 0/1；`createdAt` 为空时以 `new Date().toISOString()` 补齐。
  - `rowToItem(rs: ResultSet)`：下划线 → 驼峰；`done` 0/1 → boolean；可空列用 `isColumnNull` 判定返回 `null`。

## 2. 排序子句

```
SELECT id, type, title, start_time, end_time, location, priority, confidence, done, created_at
FROM schedule_items
ORDER BY (start_time IS NULL), start_time ASC, id ASC
```

- `(start_time IS NULL)` 为 0（非空）排在 1（空）之前 → NULL 时间排最后。
- 其次按 `start_time` 升序、再按 `id` 升序，保证稳定顺序。

## 3. 两条迁移通道：调用链互斥证据

### 通道 A：JSON 对象序列化（人可读，业务字段）

- `exportItemsJson(): Promise<string>`
  - 调用链：`exportItemsJson → queryAll() → rowToItem()` → 组装 `ExportRow[]` → `JSON.stringify(payload, null, 2)`
  - 输出：`{ schemaVersion:1, exportedAt, items:[{type,title,startTime,endTime,location,priority,confidence,done}] }`
  - **不调用** `dumpDatabase` 的任何私有辅助（二进制写入函数）。
- `importItemsJson(json, 'merge'|'replace'): Promise<ImportResult>`
  - 调用链：`JSON.parse → (replace 时 DELETE) → 逐条 rawItemToExtraction → validateExtraction(同源门禁) → validatedRawToItem → insert`
  - **不调用** `restoreDatabase` 或任何二进制解析函数。

### 通道 B：整库二进制快照（机器格式）

- `dumpDatabase(): Promise<Uint8Array>`
  - 调用链：`querySql(全表) → rowToDumpRow → JSON.stringify 每行 → encodeUtf8 → 自组装字节缓冲（magic/version/schema/rows）`
  - 字节格式：`'AIDB'(4B) + version(u16 LE) + schemaSqlLen(u32 LE) + schemaSql(UTF-8) + rowCount(u32 LE) + 每行(rowLen u32 LE + rowJson UTF-8)`
  - **不调用** `exportItemsJson` / `queryAll` / `rowToItem` 等通道 A 函数；直接 `querySql` 取全部列。
- `restoreDatabase(data): Promise<void>`
  - 调用链：`校验 magic → 校验 version → 解析 schemaSql/rows → beginTransaction → 执行 schemaSql → DELETE → 逐行 insert → commit；异常 rollBack`
  - **不调用** `importItemsJson` / `validateExtraction` 等通道 A 函数。

### 互斥证据小结

| 通道 | 导出函数 | 独占调用链关键函数 | 是否复用对方函数 |
|---|---|---|---|
| A JSON | exportItemsJson / importItemsJson | queryAll、rowToItem、validateExtraction、itemToValues | 否 |
| B 快照 | dumpDatabase / restoreDatabase | querySql(直取)、编码/解码、beginTransaction/commit/rollBack | 否 |

两者仅共享最底层的 `getStore()` 与表名常量 `TABLE`，业务实现路径完全分离，满足 FR-011「两套机制实现隔离、不复用同一函数」。

## 4. 事务与回滚

- `restoreDatabase` 先 `beginTransaction()`，在本事务内 `DELETE FROM schedule_items` 后逐行 `insert`；任一步抛错 → `rollBack()` 并抛「恢复快照失败，已回滚」，避免半恢复状态。
- magic/version 不匹配时在事务开始前即抛错拒绝，杜绝脏写。
