import { describe, it, expect } from '@ohos/hypium';
import {
  MigrationItem,
  SnapshotRow,
  buildItemsJson,
  parseItemsJson,
  readJsonInfo,
  encodeSnapshot,
  decodeSnapshot,
  utf8Encode,
  utf8Decode,
  jsonMechanismTag,
  snapshotMechanismTag,
  SNAPSHOT_MAGIC,
  JSON_SCHEMA_VERSION
} from '../main/ets/common/MigrationTypes';

function item(title: string, type: string, start: string | null, end: string | null,
  priority: string, done: boolean, updateTime: string | null): MigrationItem {
  const it: MigrationItem = {
    type: type,
    title: title,
    startTime: start,
    endTime: end,
    location: '3号会议室',
    priority: priority,
    confidence: 0.9,
    done: done,
    updateTime: updateTime
  };
  return it;
}

function row(id: number, title: string, updateTime: string | null): SnapshotRow {
  const r: SnapshotRow = {
    id: id,
    type: '会议',
    title: title,
    startTime: '2026-12-17T15:00',
    endTime: '2026-12-17T16:30',
    location: '3号会议室',
    priority: '中',
    confidence: 0.92,
    done: 0,
    createdAt: '2026-12-16T21:00:00.000Z',
    updateTime: updateTime
  };
  return r;
}

export default function migrationTest() {
  describe('migrationTest', () => {

    it('S5-TC01_json_export_has_schema_and_items', 0, () => {
      const json = buildItemsJson([item('项目周会', '会议', '2026-12-17T15:00', '2026-12-17T16:30', '中', false, null)],
        '2026-12-17T09:00:00.000Z');
      const info = readJsonInfo(json);
      expect(info.schemaVersion).assertEqual(JSON_SCHEMA_VERSION);
      expect(info.itemCount).assertEqual(1);
      expect(json.indexOf('"schemaVersion"') >= 0).assertTrue();
      expect(json.indexOf('"exportedAt"') >= 0).assertTrue();
      expect(json.indexOf('"title"') >= 0).assertTrue();
      expect(json.indexOf('"updateTime"') >= 0).assertTrue();
    });

    it('S5-TC02_json_round_trip_all_fields', 0, () => {
      const src = item('项目周会', '会议', '2026-12-17T15:00', '2026-12-17T16:30', '高', true, '2026-12-17T10:00:00.000Z');
      const parsed = parseItemsJson(buildItemsJson([src], '2026-12-17T09:00:00.000Z'));
      expect(parsed.ok).assertTrue();
      expect(parsed.skipped).assertEqual(0);
      expect(parsed.items.length).assertEqual(1);
      const out = parsed.items[0];
      expect(out.type).assertEqual(src.type);
      expect(out.title).assertEqual(src.title);
      expect(out.startTime).assertEqual(src.startTime);
      expect(out.endTime).assertEqual(src.endTime);
      expect(out.location).assertEqual(src.location);
      expect(out.priority).assertEqual(src.priority);
      expect(out.confidence).assertEqual(src.confidence);
      expect(out.done).assertEqual(src.done);
      expect(out.updateTime).assertEqual(src.updateTime);
    });

    it('S5-TC03_json_round_trip_keeps_null_update_time', 0, () => {
      const parsed = parseItemsJson(buildItemsJson([item('买咖啡豆', '提醒', null, null, '低', false, null)], '2026-12-17T09:00:00.000Z'));
      expect(parsed.ok).assertTrue();
      expect(parsed.items[0].startTime === null).assertTrue();
      expect(parsed.items[0].updateTime === null).assertTrue();
    });

    it('S5-TC04_json_bad_text_rejected', 0, () => {
      const parsed = parseItemsJson('not a json at all');
      expect(parsed.ok).assertFalse();
      expect(parsed.items.length).assertEqual(0);
      expect(parsed.message.length > 0).assertTrue();
    });

    it('S5-TC05_json_missing_items_array_rejected', 0, () => {
      const parsed = parseItemsJson('{"schemaVersion":1,"exportedAt":"2026-12-17T09:00:00.000Z"}');
      expect(parsed.ok).assertFalse();
    });

    it('S5-TC06_json_invalid_item_skipped_valid_kept', 0, () => {
      const good = item('项目周会', '会议', '2026-12-17T15:00', '2026-12-17T16:30', '中', false, null);
      const bad = item('英文类型', 'meeting', '2026-12-17T15:00', '2026-12-17T16:00', '中', false, null);
      const parsed = parseItemsJson(buildItemsJson([good, bad], '2026-12-17T09:00:00.000Z'));
      expect(parsed.ok).assertTrue();
      expect(parsed.items.length).assertEqual(1);
      expect(parsed.skipped).assertEqual(1);
      expect(parsed.items[0].title).assertEqual('项目周会');
    });

    it('S5-TC07_json_title_over_20_skipped', 0, () => {
      const longTitle = '一二三四五六七八九十一二三四五六七八九十一';
      const parsed = parseItemsJson(buildItemsJson([item(longTitle, '任务', null, null, '中', false, null)],
        '2026-12-17T09:00:00.000Z'));
      expect(parsed.items.length).assertEqual(0);
      expect(parsed.skipped).assertEqual(1);
    });

    it('S5-TC08_snapshot_round_trip_all_fields', 0, () => {
      const src: SnapshotRow[] = [row(7, '项目周会', '2026-12-17T10:00:00.000Z'), row(9, '客户对齐会', null)];
      const bytes = encodeSnapshot('CREATE TABLE schedule_items (id INTEGER PRIMARY KEY);', src);
      const payload = decodeSnapshot(bytes);
      expect(payload.rows.length).assertEqual(2);
      expect(payload.schemaSql.indexOf('schedule_items') >= 0).assertTrue();
      for (let i = 0; i < src.length; i++) {
        expect(payload.rows[i].id).assertEqual(src[i].id);
        expect(payload.rows[i].type).assertEqual(src[i].type);
        expect(payload.rows[i].title).assertEqual(src[i].title);
        expect(payload.rows[i].startTime).assertEqual(src[i].startTime);
        expect(payload.rows[i].endTime).assertEqual(src[i].endTime);
        expect(payload.rows[i].location).assertEqual(src[i].location);
        expect(payload.rows[i].priority).assertEqual(src[i].priority);
        expect(payload.rows[i].confidence).assertEqual(src[i].confidence);
        expect(payload.rows[i].done).assertEqual(src[i].done);
        expect(payload.rows[i].createdAt).assertEqual(src[i].createdAt);
        expect(payload.rows[i].updateTime === src[i].updateTime).assertTrue();
      }
    });

    it('S5-TC09_snapshot_has_binary_magic_header', 0, () => {
      const bytes = encodeSnapshot('', []);
      expect(bytes.length).assertEqual(14);
      expect(String.fromCharCode(bytes[0], bytes[1], bytes[2], bytes[3])).assertEqual(SNAPSHOT_MAGIC);
      expect(bytes[4]).assertEqual(1);
    });

    it('S5-TC10_snapshot_bad_magic_throws', 0, () => {
      let thrown = false;
      try {
        decodeSnapshot(utf8Encode('{"schemaVersion":1,"items":[]}'));
      } catch (e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('S5-TC11_snapshot_truncated_throws', 0, () => {
      let thrown = false;
      try {
        decodeSnapshot(new Uint8Array(3));
      } catch (e) {
        thrown = true;
      }
      expect(thrown).assertTrue();
    });

    it('S5-TC12_two_mechanisms_are_distinct', 0, () => {
      expect(jsonMechanismTag() === snapshotMechanismTag()).assertFalse();
      const json = buildItemsJson([], '2026-12-17T09:00:00.000Z');
      expect(json.substring(0, 1)).assertEqual('{');
      const bytes = encodeSnapshot('sql', []);
      expect(bytes[0]).assertEqual(65);
      expect(bytes[1]).assertEqual(73);
      expect(json.indexOf('AIDB') < 0).assertTrue();
    });

    it('S5-TC13_utf8_codec_symmetric_with_chinese', 0, () => {
      const text = '项目周会 15:00–16:30 地点3号会议室';
      expect(utf8Decode(utf8Encode(text))).assertEqual(text);
    });
  });
}
