import { describe, it, expect } from '@ohos/hypium';
import {
  NotifyItem,
  NotifyContent,
  NotifierPort,
  NotifierCore,
  notificationIdFor,
  buildScheduleNotification,
  NOTIFY_ID_BASE,
  NOTIFY_DENIED_TIP
} from '../main/ets/common/NotifyFormat';

class FakeNotifierPort implements NotifierPort {
  enabled: boolean = true;
  requestResult: boolean = true;
  requestThrows: boolean = false;
  publishThrows: boolean = false;
  cancelThrows: boolean = false;
  requestCalls: number = 0;
  publishCalls: number = 0;
  cancelCalls: number = 0;
  lastPublishId: number = -1;
  lastItemId: number = -1;
  lastContent: NotifyContent | null = null;
  cancelled: number[] = [];

  async isEnabled(): Promise<boolean> {
    return this.enabled;
  }

  async requestEnable(): Promise<boolean> {
    this.requestCalls = this.requestCalls + 1;
    if (this.requestThrows) {
      throw new Error('request denied');
    }
    return this.requestResult;
  }

  async publish(id: number, content: NotifyContent, itemId: number): Promise<void> {
    if (this.publishThrows) {
      throw new Error('publish failed');
    }
    this.publishCalls = this.publishCalls + 1;
    this.lastPublishId = id;
    this.lastItemId = itemId;
    this.lastContent = content;
  }

  async cancel(id: number): Promise<void> {
    if (this.cancelThrows) {
      throw new Error('cancel failed');
    }
    this.cancelCalls = this.cancelCalls + 1;
    this.cancelled.push(id);
  }
}

function itemOf(id: number, title: string, start: string | null, end: string | null,
  location: string | null): NotifyItem {
  const item: NotifyItem = {
    id: id,
    title: title,
    startTime: start,
    endTime: end,
    location: location
  };
  return item;
}

const NOW: Date = new Date(2026, 11, 16, 21, 0, 0);

export default function notifierTest() {
  describe('notifierTest', () => {

    it('S8-TC01_notification_id_base', 0, () => {
      expect(NOTIFY_ID_BASE).assertEqual(100000);
      expect(notificationIdFor(1)).assertEqual(100001);
    });

    it('S8-TC02_notification_id_distinct', 0, () => {
      expect(notificationIdFor(1) === notificationIdFor(2)).assertFalse();
      expect(notificationIdFor(42)).assertEqual(100042);
    });

    it('S8-TC03_build_today_range', 0, () => {
      const item = itemOf(1, '项目周会', '2026-12-16T15:00', '2026-12-16T16:30', null);
      const content = buildScheduleNotification(item, NOW);
      expect(content.title).assertEqual('项目周会');
      expect(content.text).assertEqual('今天 15:00–16:30');
    });

    it('S8-TC04_build_tomorrow_prefix', 0, () => {
      const item = itemOf(2, '评审会', '2026-12-17T09:00', '2026-12-17T10:00', '2号会议室');
      const content = buildScheduleNotification(item, NOW);
      expect(content.text).assertEqual('明天 09:00–10:00 · 2号会议室');
    });

    it('S8-TC05_build_other_day_mm_dd', 0, () => {
      const item = itemOf(3, '年度复盘', '2026-12-20T14:00', '2026-12-20T15:00', null);
      const content = buildScheduleNotification(item, NOW);
      expect(content.text).assertEqual('12-20 14:00–15:00');
    });

    it('S8-TC06_build_missing_end', 0, () => {
      const item = itemOf(4, '交周报', '2026-12-16T09:00', null, null);
      const content = buildScheduleNotification(item, NOW);
      expect(content.text).assertEqual('今天 09:00');
    });

    it('S8-TC07_build_missing_start', 0, () => {
      const item = itemOf(5, '买咖啡豆', null, null, null);
      const content = buildScheduleNotification(item, NOW);
      expect(content.text).assertEqual('时间未定');
    });

    it('S8-TC08_build_location_optional', 0, () => {
      const withLoc = itemOf(6, '客户会', '2026-12-16T15:00', '2026-12-16T16:00', '线上');
      expect(buildScheduleNotification(withLoc, NOW).text).assertEqual('今天 15:00–16:00 · 线上');
      const noLoc = itemOf(7, '客户会', '2026-12-16T15:00', '2026-12-16T16:00', null);
      expect(buildScheduleNotification(noLoc, NOW).text).assertEqual('今天 15:00–16:00');
      expect(buildScheduleNotification(noLoc, NOW).title).assertEqual('客户会');
    });

    it('S8-TC09_ensure_permission_already_enabled', 0, async () => {
      const port = new FakeNotifierPort();
      const core = new NotifierCore(port);
      expect(await core.ensurePermission()).assertTrue();
      expect(port.requestCalls).assertEqual(0);
    });

    it('S8-TC10_ensure_permission_request_granted', 0, async () => {
      const port = new FakeNotifierPort();
      port.enabled = false;
      port.requestResult = true;
      const core = new NotifierCore(port);
      expect(await core.ensurePermission()).assertTrue();
      expect(port.requestCalls).assertEqual(1);
    });

    it('S8-TC11_ensure_permission_denied_and_throw', 0, async () => {
      const deniedPort = new FakeNotifierPort();
      deniedPort.enabled = false;
      deniedPort.requestResult = false;
      const deniedCore = new NotifierCore(deniedPort);
      expect(await deniedCore.ensurePermission()).assertFalse();

      const throwPort = new FakeNotifierPort();
      throwPort.enabled = false;
      throwPort.requestThrows = true;
      const throwCore = new NotifierCore(throwPort);
      expect(await throwCore.ensurePermission()).assertFalse();
      expect(NOTIFY_DENIED_TIP.length > 0).assertTrue();
    });

    it('S8-TC12_notify_permission_denied_no_publish', 0, async () => {
      const port = new FakeNotifierPort();
      port.enabled = false;
      port.requestResult = false;
      const core = new NotifierCore(port);
      const ok = await core.notify(itemOf(8, '周会', '2026-12-16T15:00', '2026-12-16T16:00', null), NOW);
      expect(ok).assertFalse();
      expect(port.publishCalls).assertEqual(0);
    });

    it('S8-TC13_notify_success_publish_once', 0, async () => {
      const port = new FakeNotifierPort();
      const core = new NotifierCore(port);
      const item = itemOf(9, '项目周会', '2026-12-16T15:00', '2026-12-16T16:30', '3号会议室');
      const ok = await core.notify(item, NOW);
      expect(ok).assertTrue();
      expect(port.publishCalls).assertEqual(1);
      expect(port.lastPublishId).assertEqual(100009);
      expect(port.lastItemId).assertEqual(9);
      const expected = buildScheduleNotification(item, NOW);
      expect(port.lastContent !== null).assertTrue();
      const content = port.lastContent as NotifyContent;
      expect(content.title).assertEqual(expected.title);
      expect(content.text).assertEqual(expected.text);
    });

    it('S8-TC14_notify_publish_throws', 0, async () => {
      const port = new FakeNotifierPort();
      port.publishThrows = true;
      const core = new NotifierCore(port);
      const ok = await core.notify(itemOf(10, '周会', '2026-12-16T15:00', null, null), NOW);
      expect(ok).assertFalse();
      expect(port.publishCalls).assertEqual(0);
    });

    it('S8-TC15_notify_missing_id', 0, async () => {
      const port = new FakeNotifierPort();
      const core = new NotifierCore(port);
      const item: NotifyItem = {
        title: '无 ID 日程',
        startTime: '2026-12-16T15:00',
        endTime: null,
        location: null
      };
      const ok = await core.notify(item, NOW);
      expect(ok).assertFalse();
      expect(port.publishCalls).assertEqual(0);
    });

    it('S8-TC16_cancel_maps_id', 0, async () => {
      const port = new FakeNotifierPort();
      const core = new NotifierCore(port);
      await core.cancel(11);
      expect(port.cancelCalls).assertEqual(1);
      expect(port.cancelled[0]).assertEqual(100011);
    });

    it('S8-TC17_cancel_all_owned_only_published', 0, async () => {
      const port = new FakeNotifierPort();
      const core = new NotifierCore(port);
      await core.notify(itemOf(21, 'A', '2026-12-16T09:00', null, null), NOW);
      await core.notify(itemOf(22, 'B', '2026-12-16T10:00', null, null), NOW);
      expect(port.publishCalls).assertEqual(2);

      await core.cancelAllOwned();
      expect(port.cancelCalls).assertEqual(2);
      expect(port.cancelled.includes(100021)).assertTrue();
      expect(port.cancelled.includes(100022)).assertTrue();
      expect(port.cancelled.includes(100023)).assertFalse();

      await core.cancelAllOwned();
      expect(port.cancelCalls).assertEqual(2);
    });

    it('S8-TC18_cancel_all_swallows_error', 0, async () => {
      const port = new FakeNotifierPort();
      const core = new NotifierCore(port);
      await core.notify(itemOf(31, 'C', '2026-12-16T11:00', null, null), NOW);
      port.cancelThrows = true;
      await core.cancelAllOwned();
      await core.cancel(31);
      expect(port.publishCalls).assertEqual(1);
    });
  });
}
