/*
 * NotifyFormat.ets —— 本地通知的纯逻辑层（零 Kit 依赖，禁止 import Database / 任何 @kit.*）
 * 提供：最小 NotifyItem 结构、通知 id 映射、通知文案构建、NotifierPort 抽象、NotifierCore 编排。
 * 说明：本文件可在本地 host 单测直接运行，真实 notificationManager 适配见 Notifier.ets。
 */

export interface NotifyItem {
  id?: number;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location?: string | null;
}

export interface NotifyContent {
  title: string;
  text: string;
}

export interface NotifierPort {
  isEnabled(): Promise<boolean>;
  requestEnable(): Promise<boolean>;
  publish(id: number, content: NotifyContent, itemId: number): Promise<void>;
  cancel(id: number): Promise<void>;
}

export const NOTIFY_ID_BASE: number = 100000;

export const NOTIFY_DENIED_TIP: string = '未开启通知权限，请在系统设置中开启';

export function notificationIdFor(itemId: number): number {
  return NOTIFY_ID_BASE + itemId;
}

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

function dateKeyOf(d: Date): string {
  return d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
}

function tomorrowKeyOf(now: Date): string {
  const next = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
  return dateKeyOf(next);
}

function shortTimeOf(time: string): string {
  return time.length >= 16 ? time.substring(11, 16) : time;
}

function dayOf(time: string): string {
  return time.length >= 10 ? time.substring(0, 10) : time;
}

function dayPrefix(startDay: string, now: Date): string {
  if (startDay === dateKeyOf(now)) {
    return '今天';
  }
  if (startDay === tomorrowKeyOf(now)) {
    return '明天';
  }
  return startDay.length >= 10 ? startDay.substring(5, 10) : startDay;
}

function timeRangeText(item: NotifyItem, now: Date): string {
  const start: string | null = item.startTime;
  if (start === null) {
    return '时间未定';
  }
  const prefix = dayPrefix(dayOf(start), now);
  const startText = shortTimeOf(start);
  const end: string | null = item.endTime;
  if (end === null) {
    return prefix + ' ' + startText;
  }
  const endText = dayOf(end) === dayOf(start) ? shortTimeOf(end) : dayOf(end).substring(5, 10) + ' ' + shortTimeOf(end);
  return prefix + ' ' + startText + '–' + endText;
}

export function buildScheduleNotification(item: NotifyItem, now: Date): NotifyContent {
  let text = timeRangeText(item, now);
  const location = item.location;
  if (location !== undefined && location !== null && location.length > 0) {
    text = text + ' · ' + location;
  }
  const content: NotifyContent = {
    title: item.title,
    text: text
  };
  return content;
}

export class NotifierCore {
  private port: NotifierPort;
  private published: Set<number> = new Set<number>();

  constructor(port: NotifierPort) {
    this.port = port;
  }

  async ensurePermission(): Promise<boolean> {
    try {
      const enabled = await this.port.isEnabled();
      if (enabled) {
        return true;
      }
      return await this.port.requestEnable();
    } catch (error) {
      return false;
    }
  }

  async notify(item: NotifyItem, now?: Date): Promise<boolean> {
    const itemId = item.id;
    if (itemId === undefined) {
      return false;
    }
    const granted = await this.ensurePermission();
    if (!granted) {
      return false;
    }
    const notifyId = notificationIdFor(itemId);
    const content = buildScheduleNotification(item, now === undefined ? new Date() : now);
    try {
      await this.port.publish(notifyId, content, itemId);
      this.published.add(notifyId);
      return true;
    } catch (error) {
      return false;
    }
  }

  async cancel(itemId: number): Promise<void> {
    const notifyId = notificationIdFor(itemId);
    try {
      await this.port.cancel(notifyId);
    } catch (error) {
    }
    this.published.delete(notifyId);
  }

  async cancelAllOwned(): Promise<void> {
    const ids: number[] = [];
    this.published.forEach((id: number) => {
      ids.push(id);
    });
    for (let i = 0; i < ids.length; i++) {
      try {
        await this.port.cancel(ids[i]);
      } catch (error) {
      }
    }
    this.published.clear();
  }
}
