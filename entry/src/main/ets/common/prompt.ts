/*
 * prompt.ts —— 纯 TypeScript 常量与纯校验逻辑（零 HarmonyOS Kit 依赖，可在主机侧本地单测直接运行）
 * 版本：v2.0.0
 */

export const PROMPT_VERSION: string = 'v2.0.0';

/**
 * 抽取用 System Prompt v2。
 * 约束与 validateExtraction 门禁保持一一对应；真实联调时以官方 Part B 为准（need-key）。
 */
export const SYSTEM_PROMPT: string =
  '你是「智能待办与日程编排 Agent」的信息抽取器。请把用户的自然语言句子抽取为结构化日程条目。\n' +
  '【角色】你是严谨的中文日程信息抽取助手，只负责把用户话语转换为规整的 JSON，不做多余解释。\n' +
  '【可抽取类型】type 只能取以下四种之一：会议、任务、提醒、活动。\n' +
  '【时间格式】所有时间必须为 YYYY-MM-DDTHH:mm，表示 Asia/Shanghai 本地时间，不带时区后缀与秒。' +
  '若无法从语句确定某个时间，则该字段用 null。\n' +
  '【标题】title 为 1-20 个字符，简洁概括条目核心内容，不得为空，不得超过 20 字。\n' +
  '【优先级】priority 只能取：高、中、低。\n' +
  '【置信度】confidence 为 0 到 1 之间的数字（含端点），表示抽取把握程度。\n' +
  '【输出要求】只输出一个 JSON 对象，不要输出 Markdown 代码围栏或任何解释性文字。\n' +
  '【顶层结构】顶层只允许且必须包含 version、items、warnings 三个键，且 version 恒等于 2。\n' +
  '【条目结构】items 为数组，每个元素恰好包含 7 个字段：' +
  'type、title、startTime、endTime、location、priority、confidence，不得缺少或新增字段。' +
  '其中 location 无法确定时用 null；startTime 与 endTime 无法确定时用 null；' +
  '若 startTime 与 endTime 均非 null，则 endTime 必须不早于 startTime。\n' +
  '【warnings】warnings 为字符串数组，用于说明抽取中的不确定点；无警告时输出空数组。';

/**
 * 拼接 User Prompt。now 为 YYYY-MM-DDTHH:mm 的当前时间参考。
 */
export function userPrompt(now: string, text: string): string {
  return '当前时间（Asia/Shanghai）：' + now + '\n' +
    '请从下面的用户语句中抽取日程条目，并严格按 v2 结构输出 JSON：\n' +
    '用户语句：' + text;
}

export interface ExtractionItem {
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location: string | null;
  priority: string;
  confidence: number;
}

export interface ExtractionResult {
  version: number;
  items: ExtractionItem[];
  warnings: string[];
}

export interface ValidationResult {
  ok: boolean;
  reason?: string;
}

const TOP_KEYS: string[] = ['version', 'items', 'warnings'];
const ITEM_KEYS: string[] = ['type', 'title', 'startTime', 'endTime', 'location', 'priority', 'confidence'];
const TYPE_ENUM: string[] = ['会议', '任务', '提醒', '活动'];
const PRIORITY_ENUM: string[] = ['高', '中', '低'];

function isIn(value: string, list: string[]): boolean {
  return list.indexOf(value) >= 0;
}

function isExactKeySet(keys: string[], expected: string[]): boolean {
  if (keys.length !== expected.length) {
    return false;
  }
  for (let i = 0; i < keys.length; i++) {
    if (!isIn(keys[i], expected)) {
      return false;
    }
  }
  return true;
}

/**
 * 校验定长本地时间字符串 YYYY-MM-DDTHH:mm。
 * 规则：长度 16；位置 4/7 为 '-'、10 为 'T'、13 为 ':'；其余为数字；月 01-12、日 01-31、时 00-23、分 00-59。
 */
export function isValidLocalDateTime(s: string): boolean {
  if (typeof s !== 'string' || s.length !== 16) {
    return false;
  }
  if (s.charAt(4) !== '-' || s.charAt(7) !== '-' || s.charAt(10) !== 'T' || s.charAt(13) !== ':') {
    return false;
  }
  const digitPositions: number[] = [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15];
  for (let i = 0; i < digitPositions.length; i++) {
    const code = s.charCodeAt(digitPositions[i]);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  const month = parseInt(s.substring(5, 7), 10);
  const day = parseInt(s.substring(8, 10), 10);
  const hour = parseInt(s.substring(11, 13), 10);
  const minute = parseInt(s.substring(14, 16), 10);
  if (month < 1 || month > 12) {
    return false;
  }
  if (day < 1 || day > 31) {
    return false;
  }
  if (hour < 0 || hour > 23) {
    return false;
  }
  if (minute < 0 || minute > 59) {
    return false;
  }
  return true;
}

function validateTimeField(value: Object, fieldName: string, index: number): ValidationResult {
  if (value === null) {
    return { ok: true };
  }
  if (typeof value !== 'string') {
    return { ok: false, reason: 'items[' + index + '].' + fieldName + ' 必须为字符串或 null' };
  }
  if (!isValidLocalDateTime(value as string)) {
    return { ok: false, reason: 'items[' + index + '].' + fieldName + ' 时间格式必须为 YYYY-MM-DDTHH:mm' };
  }
  return { ok: true };
}

/**
 * 全量门禁校验。绝不抛出异常：任何非法输入返回 { ok:false, reason }。
 */
export function validateExtraction(obj: Object): ValidationResult {
  try {
    if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
      return { ok: false, reason: '顶层必须是非 null 的普通对象（不能是 null 或数组）' };
    }
    const rec = obj as Record<string, Object>;
    const keys = Object.keys(rec);
    if (!isExactKeySet(keys, TOP_KEYS)) {
      return {
        ok: false,
        reason: '顶层键集合必须恰好为 version/items/warnings，实际为 [' + keys.join(',') + ']'
      };
    }

    const versionRaw = rec['version'];
    if (typeof versionRaw !== 'number') {
      return { ok: false, reason: 'version 必须为数字' };
    }
    if ((versionRaw as number) !== 2) {
      return { ok: false, reason: 'version 必须等于 2，实际为 ' + (versionRaw as number) };
    }

    const itemsRaw = rec['items'];
    if (!Array.isArray(itemsRaw)) {
      return { ok: false, reason: 'items 必须为数组' };
    }
    const items = itemsRaw as Object[];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (item === null || typeof item !== 'object' || Array.isArray(item)) {
        return { ok: false, reason: 'items[' + i + '] 必须为对象' };
      }
      const itemRec = item as Record<string, Object>;
      const itemKeys = Object.keys(itemRec);
      if (!isExactKeySet(itemKeys, ITEM_KEYS)) {
        return {
          ok: false,
          reason: 'items[' + i + '] 字段集合必须恰好为 7 个字段(type/title/startTime/endTime/location/priority/confidence)，实际为 [' +
            itemKeys.join(',') + ']'
        };
      }

      const typeRaw = itemRec['type'];
      if (typeof typeRaw !== 'string') {
        return { ok: false, reason: 'items[' + i + '].type 必须为字符串' };
      }
      if (!isIn(typeRaw as string, TYPE_ENUM)) {
        return { ok: false, reason: 'items[' + i + '].type 必须为 会议/任务/提醒/活动 之一' };
      }

      const titleRaw = itemRec['title'];
      if (typeof titleRaw !== 'string') {
        return { ok: false, reason: 'items[' + i + '].title 必须为字符串' };
      }
      let titleLen = 0;
      for (const _ch of titleRaw as string) {
        titleLen += 1;
      }
      if (titleLen < 1 || titleLen > 20) {
        return { ok: false, reason: 'items[' + i + '].title 长度必须为 1-20 个字符' };
      }

      const startRaw = itemRec['startTime'];
      const startCheck = validateTimeField(startRaw, 'startTime', i);
      if (!startCheck.ok) {
        return startCheck;
      }
      const endRaw = itemRec['endTime'];
      const endCheck = validateTimeField(endRaw, 'endTime', i);
      if (!endCheck.ok) {
        return endCheck;
      }
      if (startRaw !== null && endRaw !== null) {
        if ((endRaw as string) < (startRaw as string)) {
          return { ok: false, reason: 'items[' + i + '].endTime 不得早于 startTime' };
        }
      }

      const locationRaw = itemRec['location'];
      if (locationRaw !== null && typeof locationRaw !== 'string') {
        return { ok: false, reason: 'items[' + i + '].location 必须为字符串或 null' };
      }

      const priorityRaw = itemRec['priority'];
      if (typeof priorityRaw !== 'string') {
        return { ok: false, reason: 'items[' + i + '].priority 必须为字符串' };
      }
      if (!isIn(priorityRaw as string, PRIORITY_ENUM)) {
        return { ok: false, reason: 'items[' + i + '].priority 必须为 高/中/低 之一' };
      }

      const confidenceRaw = itemRec['confidence'];
      if (typeof confidenceRaw !== 'number') {
        return { ok: false, reason: 'items[' + i + '].confidence 必须为数字' };
      }
      const confidence = confidenceRaw as number;
      if (!Number.isFinite(confidence)) {
        return { ok: false, reason: 'items[' + i + '].confidence 必须为有限数字' };
      }
      if (confidence < 0 || confidence > 1) {
        return { ok: false, reason: 'items[' + i + '].confidence 超出 0-1 范围' };
      }
    }

    const warningsRaw = rec['warnings'];
    if (!Array.isArray(warningsRaw)) {
      return { ok: false, reason: 'warnings 必须为数组' };
    }
    const warnings = warningsRaw as Object[];
    for (let i = 0; i < warnings.length; i++) {
      if (typeof warnings[i] !== 'string') {
        return { ok: false, reason: 'warnings[' + i + '] 必须为字符串' };
      }
    }

    return { ok: true };
  } catch (e) {
    return { ok: false, reason: '校验过程中发生异常' };
  }
}

/* ---------- JSON Schema v2 ---------- */

const schemaStartTime: Record<string, Object> = { 'type': ['string', 'null'] };
const schemaEndTime: Record<string, Object> = { 'type': ['string', 'null'] };
const schemaLocation: Record<string, Object> = { 'type': ['string', 'null'] };
const schemaConfidence: Record<string, Object> = { 'type': 'number', 'minimum': 0, 'maximum': 1 };
const schemaType: Record<string, Object> = { 'type': 'string', 'enum': TYPE_ENUM };
const schemaPriority: Record<string, Object> = { 'type': 'string', 'enum': PRIORITY_ENUM };
const schemaTitle: Record<string, Object> = { 'type': 'string', 'minLength': 1, 'maxLength': 20 };

const schemaItemProperties: Record<string, Object> = {
  'type': schemaType,
  'title': schemaTitle,
  'startTime': schemaStartTime,
  'endTime': schemaEndTime,
  'location': schemaLocation,
  'priority': schemaPriority,
  'confidence': schemaConfidence
};

const schemaItemRequired: string[] = [
  'type', 'title', 'startTime', 'endTime', 'location', 'priority', 'confidence'
];

const schemaItem: Record<string, Object> = {
  'type': 'object',
  'additionalProperties': false,
  'required': schemaItemRequired,
  'properties': schemaItemProperties
};

const schemaItems: Record<string, Object> = {
  'type': 'array',
  'items': schemaItem
};

const schemaVersion: Record<string, Object> = {
  'type': 'number',
  'const': 2
};

const schemaWarnings: Record<string, Object> = {
  'type': 'array',
  'items': { 'type': 'string' } as Record<string, Object>
};

const schemaTopProperties: Record<string, Object> = {
  'version': schemaVersion,
  'items': schemaItems,
  'warnings': schemaWarnings
};

const schemaTopRequired: string[] = ['version', 'items', 'warnings'];

export const SCHEMA_V2: Record<string, Object> = {
  '$schema': 'https://json-schema.org/draft/2020-12/schema',
  'title': 'ExtractionResultV2',
  'type': 'object',
  'additionalProperties': false,
  'required': schemaTopRequired,
  'properties': schemaTopProperties
};
