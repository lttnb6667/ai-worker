import { describe, it, expect } from '@ohos/hypium';
import {
  AlgoItem,
  ConflictGroup,
  overlap,
  detectConflicts,
  findSlot,
  endTimeFor,
  reorderSuggestion,
  groupItems,
  bucketOf,
  ScheduleGroup
} from '../main/ets/common/ScheduleAlgo';

function makeItem(id: number, type: string, title: string, start: string | null, end: string | null,
  done: boolean): AlgoItem {
  const item: AlgoItem = {
    id: id,
    type: type,
    title: title,
    startTime: start,
    endTime: end,
    done: done
  };
  return item;
}

function meeting(id: number, title: string, start: string, end: string): AlgoItem {
  return makeItem(id, '会议', title, start, end, false);
}

export default function scheduleAlgoTest() {
  describe('scheduleAlgoTest', () => {

    it('S4-TC01_overlap_true', 0, () => {
      const a = meeting(1, '项目周会', '2026-12-17T14:00', '2026-12-17T15:30');
      const b = meeting(2, '客户对齐会', '2026-12-17T15:00', '2026-12-17T16:00');
      expect(overlap(a, b)).assertTrue();
    });

    it('S4-TC02_overlap_disjoint_false', 0, () => {
      const a = meeting(1, '项目周会', '2026-12-17T14:00', '2026-12-17T15:00');
      const b = meeting(2, '客户对齐会', '2026-12-17T15:00', '2026-12-17T16:00');
      expect(overlap(a, b)).assertFalse();
    });

    it('S4-TC03_overlap_missing_end_false', 0, () => {
      const a = makeItem(1, '会议', '无结束时间', '2026-12-17T14:00', null, false);
      const b = meeting(2, '客户对齐会', '2026-12-17T15:00', '2026-12-17T16:00');
      expect(overlap(a, b)).assertFalse();
    });

    it('S4-TC04_overlap_task_type_false', 0, () => {
      const t = makeItem(1, '任务', '写报告', '2026-12-17T14:00', '2026-12-17T16:00', false);
      const b = meeting(2, '客户对齐会', '2026-12-17T15:00', '2026-12-17T16:00');
      expect(overlap(t, b)).assertFalse();
    });

    it('S4-TC05_detect_conflicts_one_group_moving', 0, () => {
      const items: AlgoItem[] = [
        meeting(1, '项目周会', '2026-12-17T14:00', '2026-12-17T15:30'),
        meeting(2, '客户对齐会', '2026-12-17T15:00', '2026-12-17T16:00'),
        meeting(3, '晚间复盘', '2026-12-17T20:00', '2026-12-17T21:00')
      ];
      const groups = detectConflicts(items);
      expect(groups.length).assertEqual(1);
      expect(groups[0].items.length).assertEqual(2);
      expect(groups[0].moving.id).assertEqual(2);
    });

    it('S4-TC06_detect_conflicts_none', 0, () => {
      const items: AlgoItem[] = [
        meeting(1, '项目周会', '2026-12-17T09:00', '2026-12-17T10:00'),
        meeting(2, '客户对齐会', '2026-12-17T11:00', '2026-12-17T12:00')
      ];
      expect(detectConflicts(items).length).assertEqual(0);
    });

    it('S4-TC07_find_slot_skips_busy_morning', 0, () => {
      const items: AlgoItem[] = [
        meeting(1, '早会', '2026-12-17T08:00', '2026-12-17T10:00')
      ];
      const slot = findSlot(items, '2026-12-17', 60);
      expect(slot).assertEqual('2026-12-17T10:15');
    });

    it('S4-TC08_find_slot_full_day_null', 0, () => {
      const items: AlgoItem[] = [
        meeting(1, '全天占用', '2026-12-17T08:00', '2026-12-17T22:00')
      ];
      const slot = findSlot(items, '2026-12-17', 60);
      expect(slot).assertNull();
    });

    it('S4-TC09_find_slot_within_window', 0, () => {
      const items: AlgoItem[] = [
        meeting(1, '午间会', '2026-12-17T12:00', '2026-12-17T13:00')
      ];
      const slot: string | null = findSlot(items, '2026-12-17', 120);
      expect(slot !== null).assertTrue();
      const text: string = slot === null ? '' : slot;
      expect(text >= '2026-12-17T08:00').assertTrue();
      expect(text <= '2026-12-17T22:00').assertTrue();
      expect(text).assertEqual('2026-12-17T08:00');
    });

    it('S4-TC10_end_time_keeps_duration', 0, () => {
      expect(endTimeFor('2026-12-17T15:00', 90)).assertEqual('2026-12-17T16:30');
      expect(endTimeFor(null, 90)).assertNull();
    });

    it('S4-TC11_reorder_suggestion_text', 0, () => {
      const items: AlgoItem[] = [
        meeting(1, '项目周会', '2026-12-17T14:00', '2026-12-17T15:30'),
        meeting(2, '客户对齐会', '2026-12-17T15:00', '2026-12-17T16:00')
      ];
      const groups = detectConflicts(items);
      const text = reorderSuggestion(groups[0], items);
      expect(text).assertContain('客户对齐会');
      expect(text).assertContain('15:00');
      expect(text).assertContain('16:00');
    });

    it('S4-TC12_group_items_five_buckets', 0, () => {
      const now = new Date(2026, 11, 17, 12, 0, 0);
      const items: AlgoItem[] = [
        meeting(1, '今日会', '2026-12-17T10:00', '2026-12-17T11:00'),
        meeting(2, '明日会', '2026-12-18T10:00', '2026-12-18T11:00'),
        meeting(3, '本周会', '2026-12-20T10:00', '2026-12-20T11:00'),
        meeting(4, '未来会', '2027-01-10T10:00', '2027-01-10T11:00'),
        makeItem(5, '任务', '已完成任务', '2026-12-17T09:00', null, true)
      ];
      const groups: ScheduleGroup[] = groupItems(items, now);
      expect(groups.length).assertEqual(5);
      expect(groups[0].label).assertEqual('今天');
      expect(groups[1].label).assertEqual('明天');
      expect(groups[2].label).assertEqual('本周');
      expect(groups[3].label).assertEqual('未来');
      expect(groups[4].label).assertEqual('已完成');
    });

    it('S4-TC13_bucket_done_and_no_time', 0, () => {
      const now = new Date(2026, 11, 17, 12, 0, 0);
      const doneItem = makeItem(1, '任务', '已完成', '2026-12-17T09:00', null, true);
      const noTime = makeItem(2, '提醒', '买咖啡豆', null, null, false);
      expect(bucketOf(doneItem, now)).assertEqual('已完成');
      expect(bucketOf(noTime, now)).assertEqual('未来');
    });
  });
}
