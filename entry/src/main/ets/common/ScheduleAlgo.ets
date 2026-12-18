/*
 * ScheduleAlgo.ets —— 纯逻辑算法层（无 UI / 无数据库依赖，便于本地单测）
 * 覆盖：时间重叠判定、冲突分组、空档查找、时长推算、重排建议、列表五分组。
 */

export interface AlgoItem {
  id: number;
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  done: boolean;
}

export interface ConflictGroup {
  items: AlgoItem[];
  moving: AlgoItem;
}

export interface ScheduleGroup {
  label: string;
  items: AlgoItem[];
}

export const BUCKET_TODAY: string = '今天';
export const BUCKET_TOMORROW: string = '明天';
export const BUCKET_WEEK: string = '本周';
export const BUCKET_FUTURE: string = '未来';
export const BUCKET_DONE: string = '已完成';

export const DAY_START_MINUTES: number = 8 * 60;
export const DAY_END_MINUTES: number = 22 * 60;
export const SLOT_STEP_MINUTES: number = 15;
export const SLOT_GAP_MINUTES: number = 15;
export const DEFAULT_DURATION_MINUTES: number = 60;

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

export function isBusyType(type: string): boolean {
  return type === '会议' || type === '活动';
}

function isValidTime(s: string | null): boolean {
  return s !== null && s.length >= 16;
}

/** YYYY-MM-DDTHH:mm → 当日分钟数；非法返回 -1 */
export function minutesOfDay(s: string): number {
  if (s.length < 16) {
    return -1;
  }
  const hh = Number.parseInt(s.substring(11, 13));
  const mm = Number.parseInt(s.substring(14, 16));
  if (Number.isNaN(hh) || Number.isNaN(mm)) {
    return -1;
  }
  return hh * 60 + mm;
}

export function minutesToTime(dateStr: string, minutes: number): string {
  const hh = Math.floor(minutes / 60);
  const mm = minutes % 60;
  return dateStr + 'T' + pad2(hh) + ':' + pad2(mm);
}

export function formatDateOnly(d: Date): string {
  return d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
}

function shortTime(s: string): string {
  return s.length >= 16 ? s.substring(11, 16) : s;
}

/**
 * 时间重叠：仅「会议/活动」参与，且两端时间齐全；
 * 严格相交判定 a.start < b.end && b.start < a.end（首尾相接不算冲突）。
 */
export function overlap(a: AlgoItem, b: AlgoItem): boolean {
  if (!isBusyType(a.type) || !isBusyType(b.type)) {
    return false;
  }
  if (!isValidTime(a.startTime) || !isValidTime(a.endTime) ||
    !isValidTime(b.startTime) || !isValidTime(b.endTime)) {
    return false;
  }
  const aStart = a.startTime as string;
  const aEnd = a.endTime as string;
  const bStart = b.startTime as string;
  const bEnd = b.endTime as string;
  return aStart < bEnd && bStart < aEnd;
}

function startOf(item: AlgoItem): string {
  return item.startTime === null ? '' : item.startTime;
}

function durationMinutesOf(item: AlgoItem): number {
  if (!isValidTime(item.startTime) || !isValidTime(item.endTime)) {
    return DEFAULT_DURATION_MINUTES;
  }
  const diff = minutesOfDay(item.endTime as string) - minutesOfDay(item.startTime as string);
  return diff > 0 ? diff : DEFAULT_DURATION_MINUTES;
}

/** 冲突分组：按时间排序后做连通分量合并；moving 取组内开始最晚者。 */
export function detectConflicts(items: AlgoItem[]): ConflictGroup[] {
  const timed: AlgoItem[] = [];
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    if (isBusyType(it.type) && isValidTime(it.startTime) && isValidTime(it.endTime)) {
      timed.push(it);
    }
  }
  timed.sort((a: AlgoItem, b: AlgoItem): number => {
    if (startOf(a) === startOf(b)) {
      return a.id - b.id;
    }
    return startOf(a) < startOf(b) ? -1 : 1;
  });

  const used: boolean[] = [];
  for (let i = 0; i < timed.length; i++) {
    used.push(false);
  }
  const result: ConflictGroup[] = [];
  for (let i = 0; i < timed.length; i++) {
    if (used[i]) {
      continue;
    }
    used[i] = true;
    const group: AlgoItem[] = [timed[i]];
    let changed = true;
    while (changed) {
      changed = false;
      for (let j = 0; j < timed.length; j++) {
        if (used[j]) {
          continue;
        }
        let hits = false;
        for (let k = 0; k < group.length; k++) {
          if (overlap(group[k], timed[j])) {
            hits = true;
            break;
          }
        }
        if (hits) {
          used[j] = true;
          group.push(timed[j]);
          changed = true;
        }
      }
    }
    if (group.length >= 2) {
      let moving: AlgoItem = group[0];
      for (let k = 1; k < group.length; k++) {
        const cur = group[k];
        if (startOf(cur) > startOf(moving) ||
          (startOf(cur) === startOf(moving) && cur.id > moving.id)) {
          moving = cur;
        }
      }
      result.push({ items: group, moving: moving });
    }
  }
  return result;
}

/**
 * 在指定日期 08:00-22:00 内按 15 分钟步长找最早空档：
 * 与原时长一致，且与其他已占用时段前后间隔 >= 15 分钟。找不到返回 null（不跨天）。
 */
export function findSlot(items: AlgoItem[], dateStr: string, durationMinutes: number,
  excludeId?: number): string | null {
  if (durationMinutes <= 0 || durationMinutes > DAY_END_MINUTES - DAY_START_MINUTES) {
    return null;
  }
  const busyStart: number[] = [];
  const busyEnd: number[] = [];
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    if (excludeId !== undefined && it.id === excludeId) {
      continue;
    }
    if (!isValidTime(it.startTime) || !isValidTime(it.endTime)) {
      continue;
    }
    const s = it.startTime as string;
    if (s.substring(0, 10) !== dateStr) {
      continue;
    }
    const bs = minutesOfDay(s);
    const be = minutesOfDay(it.endTime as string);
    if (bs < 0 || be <= bs) {
      continue;
    }
    busyStart.push(bs);
    busyEnd.push(be);
  }

  const lastStart = DAY_END_MINUTES - durationMinutes;
  for (let cand = DAY_START_MINUTES; cand <= lastStart; cand += SLOT_STEP_MINUTES) {
    const candEnd = cand + durationMinutes;
    let free = true;
    for (let i = 0; i < busyStart.length; i++) {
      const bs = busyStart[i] - SLOT_GAP_MINUTES;
      const be = busyEnd[i] + SLOT_GAP_MINUTES;
      if (cand < be && bs < candEnd) {
        free = false;
        break;
      }
    }
    if (free) {
      return minutesToTime(dateStr, cand);
    }
  }
  return null;
}

/** 由开始时间与时长推算结束时间；start 为 null 返回 null。 */
export function endTimeFor(startTime: string | null, durationMinutes: number): string | null {
  if (!isValidTime(startTime)) {
    return null;
  }
  const start = startTime as string;
  const dateStr = start.substring(0, 10);
  const startMinutes = minutesOfDay(start);
  if (startMinutes < 0) {
    return null;
  }
  return minutesToTime(dateStr, startMinutes + durationMinutes);
}

/** 中文重排建议：包含冲突标题与建议时间段。allItems 缺省时使用冲突组自身。 */
export function reorderSuggestion(group: ConflictGroup, allItems?: AlgoItem[]): string {
  const moving = group.moving;
  const movingStart = moving.startTime as string;
  const movingEnd = moving.endTime as string;
  const dateStr = movingStart.substring(0, 10);
  const duration = durationMinutesOf(moving);
  const pool: AlgoItem[] = allItems === undefined ? group.items : allItems;
  const slot = findSlot(pool, dateStr, duration, moving.id);

  let others = '';
  for (let i = 0; i < group.items.length; i++) {
    const it = group.items[i];
    if (it.id === moving.id) {
      continue;
    }
    others = others.length === 0 ? it.title : others + '、' + it.title;
  }

  if (slot === null) {
    return '建议将「' + moving.title + '」（' + shortTime(movingStart) + '–' + shortTime(movingEnd) +
      '）调整到当天其他空档，当前 08:00-22:00 已无可容纳 ' + duration + ' 分钟的空档，请手动调整。';
  }
  const newEnd = endTimeFor(slot, duration) as string;
  return '建议将「' + moving.title + '」（' + shortTime(movingStart) + '–' + shortTime(movingEnd) +
    '）调整到 ' + shortTime(slot) + '–' + shortTime(newEnd) + '，避开与「' + others + '」的时间冲突。';
}

function addDays(base: Date, days: number): Date {
  const d = new Date(base.getTime());
  d.setDate(d.getDate() + days);
  return d;
}

function datePartOf(item: AlgoItem): string {
  if (!isValidTime(item.startTime)) {
    return '';
  }
  return (item.startTime as string).substring(0, 10);
}

/** 列表五分组：今天 / 明天 / 本周 / 未来 / 已完成（无时间项归入未来）。 */
export function bucketOf(item: AlgoItem, now: Date): string {
  if (item.done) {
    return BUCKET_DONE;
  }
  const dateStr = datePartOf(item);
  const todayStr = formatDateOnly(now);
  if (dateStr.length === 0) {
    return BUCKET_FUTURE;
  }
  if (dateStr === todayStr) {
    return BUCKET_TODAY;
  }
  if (dateStr === formatDateOnly(addDays(now, 1))) {
    return BUCKET_TOMORROW;
  }
  const daysToSunday = (7 - now.getDay()) % 7;
  const sundayStr = formatDateOnly(addDays(now, daysToSunday));
  if (dateStr > formatDateOnly(addDays(now, 1)) && dateStr <= sundayStr) {
    return BUCKET_WEEK;
  }
  return BUCKET_FUTURE;
}

/** 按五分组返回（空组不返回），组内 start_time 升序、null 排后。 */
export function groupItems(items: AlgoItem[], now: Date): ScheduleGroup[] {
  const labels: string[] = [BUCKET_TODAY, BUCKET_TOMORROW, BUCKET_WEEK, BUCKET_FUTURE, BUCKET_DONE];
  const result: ScheduleGroup[] = [];
  for (let i = 0; i < labels.length; i++) {
    const label = labels[i];
    const bucket: AlgoItem[] = [];
    for (let j = 0; j < items.length; j++) {
      if (bucketOf(items[j], now) === label) {
        bucket.push(items[j]);
      }
    }
    bucket.sort((a: AlgoItem, b: AlgoItem): number => {
      const as = a.startTime;
      const bs = b.startTime;
      if (as === null && bs === null) {
        return a.id - b.id;
      }
      if (as === null) {
        return 1;
      }
      if (bs === null) {
        return -1;
      }
      if (as === bs) {
        return a.id - b.id;
      }
      return as < bs ? -1 : 1;
    });
    if (bucket.length > 0) {
      result.push({ label: label, items: bucket });
    }
  }
  return result;
}
