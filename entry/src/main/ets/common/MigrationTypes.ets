/*
 * MigrationTypes.ets —— 两套数据迁移的“纯逻辑核心”（不依赖任何 Kit，可在本地单测直接引用）
 *
 * 通道 A：JSON 对象序列化（人类可读、可编辑、跨机器）；每条记录 9 个业务字段，
 *         导入时复用 prompt.ts 的 validateExtraction 门禁（Part C 同源校验）。
 * 通道 B：AIDB 二进制快照（机器原样恢复）；包含建表 SQL + 全部行 + 自增 id + 时间戳。
 *
 * 两条通道的序列化实现完全不同：A 走 JSON.stringify/parse，B 走自研二进制编码。
 * Database.ets 的 dump/restore 直接复用本文件的 encodeSnapshot/decodeSnapshot。
 */

import { validateExtraction } from './prompt';

/* ============================ 通道 A：JSON ============================ */

export const JSON_SCHEMA_VERSION: number = 1;

export interface MigrationItem {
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

export interface JsonPayloadInfo {
  schemaVersion: number;
  exportedAt: string;
  itemCount: number;
}

export interface JsonParseResult {
  ok: boolean;
  items: MigrationItem[];
  skipped: number;
  message: string;
}

interface RawJsonItem {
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

interface RawJsonPayload {
  schemaVersion?: number;
  exportedAt?: string;
  items?: RawJsonItem[];
}

function itemToRaw(item: MigrationItem): RawJsonItem {
  const raw: RawJsonItem = {
    type: item.type,
    title: item.title,
    startTime: item.startTime,
    endTime: item.endTime,
    location: item.location,
    priority: item.priority,
    confidence: item.confidence,
    done: item.done,
    updateTime: item.updateTime
  };
  return raw;
}

interface ExportEnvelope {
  schemaVersion: number;
  exportedAt: string;
  items: RawJsonItem[];
}

/** 生成人类可读的 JSON（2 空格缩进）；导出内容不含 id，由目标库重新分配。 */
export function buildItemsJson(items: MigrationItem[], exportedAt: string): string {
  const raws: RawJsonItem[] = [];
  for (let i = 0; i < items.length; i++) {
    raws.push(itemToRaw(items[i]));
  }
  const envelope: ExportEnvelope = {
    schemaVersion: JSON_SCHEMA_VERSION,
    exportedAt: exportedAt,
    items: raws
  };
  return JSON.stringify(envelope, null, 2);
}

/** 读取 JSON 头部信息（不校验明细），用于导入前预览。 */
export function readJsonInfo(json: string): JsonPayloadInfo {
  const payload = JSON.parse(json) as RawJsonPayload;
  const items: RawJsonItem[] = payload.items === undefined ? [] : payload.items as RawJsonItem[];
  const info: JsonPayloadInfo = {
    schemaVersion: typeof payload.schemaVersion === 'number' ? payload.schemaVersion as number : 0,
    exportedAt: typeof payload.exportedAt === 'string' ? payload.exportedAt as string : '',
    itemCount: items.length
  };
  return info;
}

function toFreshMigrationItem(raw: RawJsonItem): MigrationItem {
  const item: MigrationItem = {
    type: raw.type as string,
    title: raw.title as string,
    startTime: typeof raw.startTime === 'string' ? raw.startTime as string : null,
    endTime: typeof raw.endTime === 'string' ? raw.endTime as string : null,
    location: typeof raw.location === 'string' ? raw.location as string : null,
    priority: raw.priority as string,
    confidence: raw.confidence as number,
    done: raw.done === true,
    updateTime: typeof raw.updateTime === 'string' ? raw.updateTime as string : null
  };
  return item;
}

function toValidationObject(raw: RawJsonItem): Object {
  const rec: Record<string, Object | null> = {
    'type': typeof raw.type === 'string' ? raw.type as string : '',
    'title': typeof raw.title === 'string' ? raw.title as string : '',
    'startTime': typeof raw.startTime === 'string' ? raw.startTime as string : null,
    'endTime': typeof raw.endTime === 'string' ? raw.endTime as string : null,
    'location': typeof raw.location === 'string' ? raw.location as string : null,
    'priority': typeof raw.priority === 'string' ? raw.priority as string : '',
    'confidence': typeof raw.confidence === 'number' ? raw.confidence as number : -1
  };
  return rec as Object;
}

/** 解析并逐条按 Part C 门禁校验；非法条目计入 skipped，不阻断其余条目。 */
export function parseItemsJson(json: string): JsonParseResult {
  let payload: RawJsonPayload | null = null;
  try {
    payload = JSON.parse(json) as RawJsonPayload;
  } catch (e) {
    const bad: JsonParseResult = { ok: false, items: [], skipped: 0, message: 'JSON 解析失败，请检查文件格式' };
    return bad;
  }
  if (payload === null || payload.items === undefined || !Array.isArray(payload.items)) {
    const bad: JsonParseResult = { ok: false, items: [], skipped: 0, message: '文件缺少 items 数组' };
    return bad;
  }
  const raws = payload.items as RawJsonItem[];
  const items: MigrationItem[] = [];
  let skipped = 0;
  for (let i = 0; i < raws.length; i++) {
    const raw = raws[i];
    const top: Record<string, Object> = {
      'version': 2,
      'items': [toValidationObject(raw)] as Object[],
      'warnings': [] as string[]
    };
    const verdict = validateExtraction(top as Object);
    if (!verdict.ok) {
      skipped += 1;
      continue;
    }
    items.push(toFreshMigrationItem(raw));
  }
  const result: JsonParseResult = {
    ok: true,
    items: items,
    skipped: skipped,
    message: skipped > 0 ? '已跳过 ' + skipped + ' 条不合规记录' : ''
  };
  return result;
}

/* ============================ 通道 B：AIDB 快照 ============================ */

export const SNAPSHOT_MAGIC: string = 'AIDB';
export const SNAPSHOT_VERSION: number = 1;

const MAGIC_0: number = 65;
const MAGIC_1: number = 73;
const MAGIC_2: number = 68;
const MAGIC_3: number = 66;

export interface SnapshotRow {
  id: number;
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location: string | null;
  priority: string;
  confidence: number;
  done: number;
  createdAt: string;
  updateTime: string | null;
}

export interface SnapshotPayload {
  schemaSql: string;
  rows: SnapshotRow[];
}

interface SnapshotRowJson {
  id: number;
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location: string | null;
  priority: string;
  confidence: number;
  done: number;
  createdAt: string;
  updateTime: string | null;
}

/** 手写 UTF-8 编码（避免依赖 Kit，保证本地单测可运行）。 */
export function utf8Encode(text: string): Uint8Array {
  const bytes: number[] = [];
  let i = 0;
  while (i < text.length) {
    let code: number = text.charCodeAt(i);
    i += 1;
    if (code >= 0xD800 && code <= 0xDBFF && i < text.length) {
      const low: number = text.charCodeAt(i);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
        i += 1;
      }
    }
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6));
      bytes.push(0x80 | (code & 0x3F));
    } else if (code < 0x10000) {
      bytes.push(0xE0 | (code >> 12));
      bytes.push(0x80 | ((code >> 6) & 0x3F));
      bytes.push(0x80 | (code & 0x3F));
    } else {
      bytes.push(0xF0 | (code >> 18));
      bytes.push(0x80 | ((code >> 12) & 0x3F));
      bytes.push(0x80 | ((code >> 6) & 0x3F));
      bytes.push(0x80 | (code & 0x3F));
    }
  }
  const out = new Uint8Array(bytes.length);
  for (let k = 0; k < bytes.length; k++) {
    out[k] = bytes[k];
  }
  return out;
}

/** 手写 UTF-8 解码，与 utf8Encode 对称。 */
export function utf8Decode(bytes: Uint8Array): string {
  let out: string = '';
  let i = 0;
  while (i < bytes.length) {
    const b0: number = bytes[i];
    let code: number = 0;
    let extra: number = 0;
    if (b0 < 0x80) {
      code = b0;
      i += 1;
    } else if ((b0 & 0xE0) === 0xC0) {
      code = b0 & 0x1F;
      extra = 1;
      i += 1;
    } else if ((b0 & 0xF0) === 0xE0) {
      code = b0 & 0x0F;
      extra = 2;
      i += 1;
    } else {
      code = b0 & 0x07;
      extra = 3;
      i += 1;
    }
    for (let k = 0; k < extra; k++) {
      if (i >= bytes.length) {
        break;
      }
      code = (code << 6) | (bytes[i] & 0x3F);
      i += 1;
    }
    if (code > 0xFFFF) {
      const v: number = code - 0x10000;
      out += String.fromCharCode(0xD800 + (v >> 10));
      out += String.fromCharCode(0xDC00 + (v & 0x3FF));
    } else {
      out += String.fromCharCode(code);
    }
  }
  return out;
}

function writeU16LE(target: Uint8Array, offset: number, value: number): number {
  target[offset] = value & 0xff;
  target[offset + 1] = (value >> 8) & 0xff;
  return offset + 2;
}

function writeU32LE(target: Uint8Array, offset: number, value: number): number {
  target[offset] = value & 0xff;
  target[offset + 1] = (value >> 8) & 0xff;
  target[offset + 2] = (value >> 16) & 0xff;
  target[offset + 3] = (value >>> 24) & 0xff;
  return offset + 4;
}

function readU16LE(source: Uint8Array, offset: number): number {
  return (source[offset] & 0xff) | ((source[offset + 1] & 0xff) << 8);
}

function readU32LE(source: Uint8Array, offset: number): number {
  return ((source[offset] & 0xff) | ((source[offset + 1] & 0xff) << 8) |
    ((source[offset + 2] & 0xff) << 16) | ((source[offset + 3] & 0xff) << 24)) >>> 0;
}

function rowToJson(row: SnapshotRow): SnapshotRowJson {
  const json: SnapshotRowJson = {
    id: row.id,
    type: row.type,
    title: row.title,
    startTime: row.startTime,
    endTime: row.endTime,
    location: row.location,
    priority: row.priority,
    confidence: row.confidence,
    done: row.done,
    createdAt: row.createdAt,
    updateTime: row.updateTime
  };
  return json;
}

/**
 * 快照编码：'AIDB'(4B) + version(u16 LE) + schemaLen(u32 LE) + schemaSql(UTF-8)
 *          + rowCount(u32 LE) + 每行(rowLen u32 LE + rowJson UTF-8)
 */
export function encodeSnapshot(schemaSql: string, rows: SnapshotRow[]): Uint8Array {
  const schemaBytes: Uint8Array = utf8Encode(schemaSql);
  const rowBytes: Uint8Array[] = [];
  for (let i = 0; i < rows.length; i++) {
    rowBytes.push(utf8Encode(JSON.stringify(rowToJson(rows[i]))));
  }
  let total: number = 4 + 2 + 4 + schemaBytes.length + 4;
  for (let i = 0; i < rowBytes.length; i++) {
    total += 4 + rowBytes[i].length;
  }
  const out = new Uint8Array(total);
  let off: number = 0;
  out[off] = MAGIC_0;
  out[off + 1] = MAGIC_1;
  out[off + 2] = MAGIC_2;
  out[off + 3] = MAGIC_3;
  off += 4;
  off = writeU16LE(out, off, SNAPSHOT_VERSION);
  off = writeU32LE(out, off, schemaBytes.length);
  out.set(schemaBytes, off);
  off += schemaBytes.length;
  off = writeU32LE(out, off, rowBytes.length);
  for (let i = 0; i < rowBytes.length; i++) {
    off = writeU32LE(out, off, rowBytes[i].length);
    out.set(rowBytes[i], off);
    off += rowBytes[i].length;
  }
  return out;
}

/** 快照解码；magic / 版本 / 长度异常时抛错，由调用方兜底提示。 */
export function decodeSnapshot(data: Uint8Array): SnapshotPayload {
  if (data.length < 14) {
    throw new Error('快照数据过短，无法解析');
  }
  if (data[0] !== MAGIC_0 || data[1] !== MAGIC_1 || data[2] !== MAGIC_2 || data[3] !== MAGIC_3) {
    throw new Error('快照 magic 校验失败（非 AIDB 文件）');
  }
  let off: number = 4;
  const version: number = readU16LE(data, off);
  off += 2;
  if (version !== SNAPSHOT_VERSION) {
    throw new Error('快照版本不支持：' + version);
  }
  const schemaLen: number = readU32LE(data, off);
  off += 4;
  if (off + schemaLen > data.length) {
    throw new Error('快照结构损坏：schema 长度越界');
  }
  const schemaSql: string = utf8Decode(data.slice(off, off + schemaLen));
  off += schemaLen;
  if (off + 4 > data.length) {
    throw new Error('快照结构损坏：缺少行数');
  }
  const rowCount: number = readU32LE(data, off);
  off += 4;

  const rows: SnapshotRow[] = [];
  for (let i = 0; i < rowCount; i++) {
    if (off + 4 > data.length) {
      throw new Error('快照行数据截断');
    }
    const rowLen: number = readU32LE(data, off);
    off += 4;
    if (off + rowLen > data.length) {
      throw new Error('快照行数据截断');
    }
    const rowJson: string = utf8Decode(data.slice(off, off + rowLen));
    off += rowLen;
    rows.push(JSON.parse(rowJson) as SnapshotRow);
  }
  const payload: SnapshotPayload = { schemaSql: schemaSql, rows: rows };
  return payload;
}

/** 供“两套机制不同”断言使用：返回各自底层实现的标识。 */
export function jsonMechanismTag(): string {
  return 'json:' + JSON_SCHEMA_VERSION;
}

export function snapshotMechanismTag(): string {
  return 'binary:' + SNAPSHOT_MAGIC + ':' + SNAPSHOT_VERSION;
}
