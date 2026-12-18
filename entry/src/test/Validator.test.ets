import { describe, it, expect } from '@ohos/hypium';
import { validateExtraction } from '../main/ets/common/prompt';

// 将 null 以 Object 类型传入校验函数（不改变运行期语义）
function asObject(v: Object | null): Object {
  return v as Object;
}

const NULL_VALUE: Object = asObject(null);

function makeItem(type: string, title: string, startTime: Object, endTime: Object,
  location: Object, priority: string, confidence: Object): Record<string, Object> {
  return {
    'type': type,
    'title': title,
    'startTime': startTime,
    'endTime': endTime,
    'location': location,
    'priority': priority,
    'confidence': confidence
  };
}

function makeResult(items: Object[]): Record<string, Object> {
  return { 'version': 2, 'items': items, 'warnings': [] as Object[] };
}

function validItem(): Record<string, Object> {
  return makeItem('会议', '项目周会', '2026-12-18T15:00', '2026-12-18T16:00', NULL_VALUE, '中', 0.9);
}

export default function validatorTest() {
  describe('ValidatorTest', () => {
    it('S1-TC01_valid_meeting_pass', 0, () => {
      const r = makeResult([validItem()]);
      expect(validateExtraction(r as Object).ok).assertTrue();
    });

    it('S1-TC02_valid_null_times_pass', 0, () => {
      const item = makeItem('任务', '写季度报告', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', 0.8);
      const r = makeResult([item]);
      expect(validateExtraction(r as Object).ok).assertTrue();
    });

    it('S1-TC03_extra_top_key_reject', 0, () => {
      const r = makeResult([validItem()]);
      r['raw'] = 'extra';
      expect(validateExtraction(r as Object).ok).assertFalse();
    });

    it('S1-TC04_version_not_2_reject', 0, () => {
      const r = makeResult([validItem()]);
      r['version'] = 1;
      expect(validateExtraction(r as Object).ok).assertFalse();
    });

    it('S1-TC05_missing_items_reject', 0, () => {
      const r: Record<string, Object> = { 'version': 2, 'warnings': [] as Object[] };
      expect(validateExtraction(r as Object).ok).assertFalse();
    });

    it('S1-TC06_item_missing_field_reject', 0, () => {
      const item: Record<string, Object> = {
        'type': '会议',
        'title': '周会',
        'startTime': '2026-12-18T15:00',
        'endTime': '2026-12-18T16:00',
        'location': NULL_VALUE,
        'priority': '中'
        // 缺少 confidence
      };
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC07_item_extra_field_reject', 0, () => {
      const item = validItem();
      item['extra'] = 'x';
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC08_english_type_reject', 0, () => {
      const item = makeItem('meeting', '周会', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC09_out_of_enum_type_reject', 0, () => {
      const item = makeItem('聚会', '周会', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC10_title_over_20_reject', 0, () => {
      const item = makeItem('任务', '一二三四五六七八九十一二三四五六七八九十一', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC11_empty_title_reject', 0, () => {
      const item = makeItem('任务', '', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC12_bad_startTime_format_reject', 0, () => {
      const item = makeItem('会议', '周会', '2026/12/18 15:00', NULL_VALUE, NULL_VALUE, '中', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC13_end_before_start_reject', 0, () => {
      const item = makeItem('会议', '周会', '2026-12-18T16:00', '2026-12-18T15:00', NULL_VALUE, '中', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC14_illegal_priority_reject', 0, () => {
      const item = makeItem('任务', '周报', NULL_VALUE, NULL_VALUE, NULL_VALUE, 'urgent', 0.9);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC15_confidence_negative_reject', 0, () => {
      const item = makeItem('任务', '周报', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', -0.1);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC16_confidence_over_1_reject', 0, () => {
      const item = makeItem('任务', '周报', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', 1.1);
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC17_confidence_string_reject', 0, () => {
      const item = makeItem('任务', '周报', NULL_VALUE, NULL_VALUE, NULL_VALUE, '中', '0.8');
      expect(validateExtraction(makeResult([item]) as Object).ok).assertFalse();
    });

    it('S1-TC18_warnings_non_string_item_reject', 0, () => {
      const r = makeResult([validItem()]);
      r['warnings'] = [1] as Object[];
      expect(validateExtraction(r as Object).ok).assertFalse();
    });

    it('S1-TC19_warnings_not_array_reject', 0, () => {
      const r = makeResult([validItem()]);
      r['warnings'] = 'not-array';
      expect(validateExtraction(r as Object).ok).assertFalse();
    });

    it('S1-TC20_top_null_reject', 0, () => {
      expect(validateExtraction(NULL_VALUE).ok).assertFalse();
    });

    it('S1-TC21_top_array_reject', 0, () => {
      expect(validateExtraction([] as Object).ok).assertFalse();
    });

    it('S1-TC22_item_not_object_reject', 0, () => {
      expect(validateExtraction(makeResult(['not-object'] as Object[]) as Object).ok).assertFalse();
    });

    // Part D golden 1：会议 15:00–16:30 / 3号会议室
    it('S1-TC23_golden_meeting_fields', 0, () => {
      const item = makeItem('会议', '项目周会', '2026-12-18T15:00', '2026-12-18T16:30', '3号会议室', '中', 0.95);
      const verdict = validateExtraction(makeResult([item]) as Object);
      expect(verdict.ok).assertTrue();
      expect(item['type']).assertEqual('会议');
      expect(item['startTime']).assertEqual('2026-12-18T15:00');
      expect(item['endTime']).assertEqual('2026-12-18T16:30');
      expect(item['location']).assertEqual('3号会议室');
    });

    // Part D golden 2：任务 / 高优先级 / null 时间
    it('S1-TC24_golden_task_priority', 0, () => {
      const item = makeItem('任务', '提交季度报告', NULL_VALUE, NULL_VALUE, NULL_VALUE, '高', 0.9);
      const verdict = validateExtraction(makeResult([item]) as Object);
      expect(verdict.ok).assertTrue();
      expect(item['type']).assertEqual('任务');
      expect(item['priority']).assertEqual('高');
      expect(item['startTime']).assertEqual(null);
    });
  });
}
