/*
 * Database.ets —— relationalStore DAO + 两条互不复用的迁移通道（JSON 对象序列化 / 整库二进制快照）
 * 依赖：@kit.ArkData（relationalStore）、./MigrationTypes（纯逻辑编解码）
 */

import { relationalStore } from '@kit.ArkData';
import { validateExtraction } from './prompt';
import { SnapshotRow, SnapshotPayload, encodeSnapshot, decodeSnapshot } from './MigrationTypes';

export interface ScheduleItem {
  id?: number;
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location: string | null;
  priority: string;
  confidence: number;
  done: boolean;
  createdAt: string;
  updateTime: string | null;
}

const DB_NAME: string = 'aiworker.db';
const TABLE: string = 'schedule_items';

const CREATE_TABLE: string =
  'CREATE TABLE IF NOT EXISTS schedule_items (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'type TEXT NOT NULL, ' +
    'title TEXT NOT NULL, ' +
    'start_time TEXT, ' +
    'end_time TEXT, ' +
    'location TEXT, ' +
    'priority TEXT NOT NULL DEFAULT \'中\', ' +
    'confidence REAL NOT NULL DEFAULT 0, ' +
    'done INTEGER NOT NULL DEFAULT 0, ' +
    'created_at TEXT NOT NULL, ' +
    'update_time TEXT' +
  ')';

/** 旧库（阶段3，10 列）无损迁移：追加 update_time 列，NULL 表示从未修改 */
const ADD_UPDATE_TIME_COLUMN: string =
  'ALTER TABLE schedule_items ADD COLUMN update_time TEXT';

const CREATE_INDEX: string =
  'CREATE INDEX IF NOT EXISTS idx_schedule_start ON schedule_items(start_time)';

const SCHEMA_SQL: string = CREATE_TABLE + ';\n' + CREATE_INDEX + ';';

const STORE_CONFIG: relationalStore.StoreConfig = {
  name: DB_NAME,
  securityLevel: relationalStore.SecurityLevel.S1
};

let store: relationalStore.RdbStore | null = null;

function getStore(): relationalStore.RdbStore {
  if (store === null) {
    throw new Error('数据库未初始化，请先调用 initDb(context)');
  }
  return store;
}

export async function initDb(context: Context): Promise<void> {
  if (store !== null) {
    return;
  }
  const s = await relationalStore.getRdbStore(context, STORE_CONFIG);
  await s.executeSql(CREATE_TABLE);
  await ensureUpdateTimeColumn(s);
  await s.executeSql(CREATE_INDEX);
  store = s;
}

/**
 * 幂等迁移：PRAGMA table_info 检查列是否存在，缺失才 ALTER TABLE ADD COLUMN。
 * 旧表已有数据不受影响；重复调用不报错。
 */
async function ensureUpdateTimeColumn(s: relationalStore.RdbStore): Promise<void> {
  const rs = await s.querySql('PRAGMA table_info(' + TABLE + ')');
  let found = false;
  try {
    const nameIdx = rs.getColumnIndex('name');
    while (rs.goToNextRow()) {
      if (!rs.isColumnNull(nameIdx) && rs.getString(nameIdx) === 'update_time') {
        found = true;
        break;
      }
    }
  } finally {
    rs.close();
  }
  if (!found) {
    await s.executeSql(ADD_UPDATE_TIME_COLUMN);
  }
}

/* ---------- 列 ↔ 驼峰映射（集中实现） ---------- */

function itemToValues(item: ScheduleItem): relationalStore.ValuesBucket {
  const createdAt: string = item.createdAt.length > 0 ? item.createdAt : new Date().toISOString();
  const values: relationalStore.ValuesBucket = {
    'type': item.type,
    'title': item.title,
    'start_time': item.startTime,
    'end_time': item.endTime,
    'location': item.location,
    'priority': item.priority,
    'confidence': item.confidence,
    'done': item.done ? 1 : 0,
    'created_at': createdAt,
    'update_time': item.updateTime
  };
  return values;
}

function rowToItem(rs: relationalStore.ResultSet): ScheduleItem {
  const idIdx = rs.getColumnIndex('id');
  const typeIdx = rs.getColumnIndex('type');
  const titleIdx = rs.getColumnIndex('title');
  const startIdx = rs.getColumnIndex('start_time');
  const endIdx = rs.getColumnIndex('end_time');
  const locIdx = rs.getColumnIndex('location');
  const prioIdx = rs.getColumnIndex('priority');
  const confIdx = rs.getColumnIndex('confidence');
  const doneIdx = rs.getColumnIndex('done');
  const createdIdx = rs.getColumnIndex('created_at');
  const updateIdx = rs.getColumnIndex('update_time');

  const item: ScheduleItem = {
    id: rs.getLong(idIdx),
    type: rs.getString(typeIdx),
    title: rs.getString(titleIdx),
    startTime: rs.isColumnNull(startIdx) ? null : rs.getString(startIdx),
    endTime: rs.isColumnNull(endIdx) ? null : rs.getString(endIdx),
    location: rs.isColumnNull(locIdx) ? null : rs.getString(locIdx),
    priority: rs.getString(prioIdx),
    confidence: rs.getDouble(confIdx),
    done: rs.getLong(doneIdx) === 1,
    createdAt: rs.getString(createdIdx),
    updateTime: updateIdx < 0 || rs.isColumnNull(updateIdx) ? null : rs.getString(updateIdx)
  };
  return item;
}

/* ---------- DAO ---------- */

export async function insertItems(items: ScheduleItem[]): Promise<number[]> {
  const s = getStore();
  const ids: number[] = [];
  for (let i = 0; i < items.length; i++) {
    const rowId = await s.insert(TABLE, itemToValues(items[i]));
    ids.push(rowId);
  }
  return ids;
}

export async function queryAll(): Promise<ScheduleItem[]> {
  const s = getStore();
  const sql = 'SELECT id, type, title, start_time, end_time, location, priority, confidence, done, created_at, update_time ' +
    'FROM schedule_items ORDER BY (start_time IS NULL), start_time ASC, id ASC';
  const rs = await s.querySql(sql);
  const result: ScheduleItem[] = [];
  try {
    while (rs.goToNextRow()) {
      result.push(rowToItem(rs));
    }
  } finally {
    rs.close();
  }
  return result;
}

export async function updateDone(id: number, done: boolean): Promise<void> {
  const s = getStore();
  const pred = new relationalStore.RdbPredicates(TABLE);
  pred.equalTo('id', id);
  const values: relationalStore.ValuesBucket = {
    'done': done ? 1 : 0,
    'update_time': new Date().toISOString()
  };
  await s.update(values, pred);
}

/**
 * 一键应用重排：同时写入新的 start_time / end_time 与 update_time（当前 ISO 时间）。
 */
export async function updateItemTime(id: number, startTime: string | null, endTime: string | null): Promise<void> {
  const s = getStore();
  const pred = new relationalStore.RdbPredicates(TABLE);
  pred.equalTo('id', id);
  const values: relationalStore.ValuesBucket = {
    'start_time': startTime,
    'end_time': endTime,
    'update_time': new Date().toISOString()
  };
  await s.update(values, pred);
}

export async function deleteById(id: number): Promise<void> {
  const s = getStore();
  const pred = new relationalStore.RdbPredicates(TABLE);
  pred.equalTo('id', id);
  await s.delete(pred);
}

/* ============================================================
 * 通道 A：JSON 对象序列化（人可读，业务字段）
 * ============================================================ */

interface ExportRow {
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location: string | null;
  priority: string;
  confidence: number;
  done: boolean;
  updateTime: string | null;
}

interface ExportPayload {
  schemaVersion: number;
  exportedAt: string;
  items: ExportRow[];
}

interface RawImportItem {
  type?: string;
  title?: string;
  startTime?: string | null;
  endTime?: string | null;
  location?: string | null;
  priority?: string;
  confidence?: number;
  done?: boolean;
  updateTime?: string | null;
}

interface RawImportPayload {
  items?: RawImportItem[];
}

export interface ImportResult {
  imported: number;
  skipped: number;
}

export interface DumpResultInfo {
  rows: number;
  bytes: number;
}

export async function exportItemsJson(): Promise<string> {
  const items = await queryAll();
  const rows: ExportRow[] = [];
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    const row: ExportRow = {
      type: it.type,
      title: it.title,
      startTime: it.startTime,
      endTime: it.endTime,
      location: it.location,
      priority: it.priority,
      confidence: it.confidence,
      done: it.done,
      updateTime: it.updateTime
    };
    rows.push(row);
  }
  const payload: ExportPayload = {
    schemaVersion: 1,
    exportedAt: new Date().toISOString(),
    items: rows
  };
  return JSON.stringify(payload, null, 2);
}

function rawItemToExtraction(raw: RawImportItem): Object {
  const item: Record<string, Object | null> = {
    'type': typeof raw.type === 'string' ? raw.type as string : '',
    'title': typeof raw.title === 'string' ? raw.title as string : '',
    'startTime': typeof raw.startTime === 'string' ? raw.startTime as string : null,
    'endTime': typeof raw.endTime === 'string' ? raw.endTime as string : null,
    'location': typeof raw.location === 'string' ? raw.location as string : null,
    'priority': typeof raw.priority === 'string' ? raw.priority as string : '',
    'confidence': typeof raw.confidence === 'number' ? raw.confidence as number : -1
  };
  return item as Object;
}

function validatedRawToItem(raw: RawImportItem): ScheduleItem {
  const item: ScheduleItem = {
    type: raw.type as string,
    title: raw.title as string,
    startTime: typeof raw.startTime === 'string' ? raw.startTime as string : null,
    endTime: typeof raw.endTime === 'string' ? raw.endTime as string : null,
    location: typeof raw.location === 'string' ? raw.location as string : null,
    priority: raw.priority as string,
    confidence: raw.confidence as number,
    done: raw.done === true,
    createdAt: new Date().toISOString(),
    updateTime: typeof raw.updateTime === 'string' ? raw.updateTime as string : null
  };
  return item;
}

export async function importItemsJson(json: string, strategy: 'merge' | 'replace'): Promise<ImportResult> {
  const s = getStore();
  let imported = 0;
  let skipped = 0;
  let payload: RawImportPayload | null = null;
  try {
    payload = JSON.parse(json) as RawImportPayload;
  } catch (e) {
    return { imported: 0, skipped: 0 };
  }
  if (strategy === 'replace') {
    await s.executeSql('DELETE FROM ' + TABLE);
  }
  if (payload === null || payload.items === undefined || !Array.isArray(payload.items)) {
    return { imported: 0, skipped: 0 };
  }
  const rawItems = payload.items as RawImportItem[];
  for (let i = 0; i < rawItems.length; i++) {
    const raw = rawItems[i];
    const extractionObj = rawItemToExtraction(raw);
    const top: Record<string, Object> = {
      'version': 2,
      'items': [extractionObj] as Object[],
      'warnings': [] as string[]
    };
    // 同源校验：逐条复用 prompt.ts 的 validateExtraction 门禁
    const verdict = validateExtraction(top as Object);
    if (!verdict.ok) {
      skipped += 1;
      continue;
    }
    await s.insert(TABLE, itemToValues(validatedRawToItem(raw)));
    imported += 1;
  }
  const result: ImportResult = { imported: imported, skipped: skipped };
  return result;
}

/* ============================================================
 * 通道 B：整库二进制快照（机器格式，与通道 A 实现完全隔离）
 * 格式：'AIDB'(4B) + version(u16 LE) + schemaSqlLen(u32 LE) + schemaSql(UTF-8)
 *       + rowCount(u32 LE) + 每行(rowLen u32 LE + rowJson UTF-8)
 * ============================================================ */

export async function dumpDatabase(): Promise<Uint8Array> {
  const s = getStore();
  const sql = 'SELECT id, type, title, start_time, end_time, location, priority, confidence, done, created_at, update_time ' +
    'FROM schedule_items ORDER BY id ASC';
  const rs = await s.querySql(sql);
  const rows: SnapshotRow[] = [];
  try {
    while (rs.goToNextRow()) {
      const row: SnapshotRow = {
        id: rs.getLong(rs.getColumnIndex('id')),
        type: rs.getString(rs.getColumnIndex('type')),
        title: rs.getString(rs.getColumnIndex('title')),
        startTime: rs.isColumnNull(rs.getColumnIndex('start_time')) ? null : rs.getString(rs.getColumnIndex('start_time')),
        endTime: rs.isColumnNull(rs.getColumnIndex('end_time')) ? null : rs.getString(rs.getColumnIndex('end_time')),
        location: rs.isColumnNull(rs.getColumnIndex('location')) ? null : rs.getString(rs.getColumnIndex('location')),
        priority: rs.getString(rs.getColumnIndex('priority')),
        confidence: rs.getDouble(rs.getColumnIndex('confidence')),
        done: rs.getLong(rs.getColumnIndex('done')),
        createdAt: rs.getString(rs.getColumnIndex('created_at')),
        updateTime: rs.getColumnIndex('update_time') < 0 ||
          rs.isColumnNull(rs.getColumnIndex('update_time'))
          ? null : rs.getString(rs.getColumnIndex('update_time'))
      };
      rows.push(row);
    }
  } finally {
    rs.close();
  }
  return encodeSnapshot(SCHEMA_SQL, rows);
}

export async function restoreDatabase(data: Uint8Array): Promise<void> {
  const s = getStore();
  const payload: SnapshotPayload = decodeSnapshot(data);
  const schemaSql: string = payload.schemaSql;
  const rows: SnapshotRow[] = payload.rows;

  s.beginTransaction();
  try {
    if (schemaSql.length > 0) {
      const statements = schemaSql.split(';');
      for (let i = 0; i < statements.length; i++) {
        const stmt = statements[i].trim();
        if (stmt.length > 0) {
          await s.executeSql(stmt);
        }
      }
    }
    await s.executeSql('DELETE FROM ' + TABLE);
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      const values: relationalStore.ValuesBucket = {
        'id': row.id,
        'type': row.type,
        'title': row.title,
        'start_time': row.startTime,
        'end_time': row.endTime,
        'location': row.location,
        'priority': row.priority,
        'confidence': row.confidence,
        'done': row.done,
        'created_at': row.createdAt,
        'update_time': row.updateTime
      };
      await s.insert(TABLE, values);
    }
    s.commit();
  } catch (e) {
    s.rollBack();
    throw new Error('恢复快照失败，已回滚');
  }
}
