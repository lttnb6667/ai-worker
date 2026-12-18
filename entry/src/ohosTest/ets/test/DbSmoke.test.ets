import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import {
  initDb,
  insertItems,
  queryAll,
  updateDone,
  deleteById,
  exportItemsJson,
  importItemsJson,
  dumpDatabase,
  restoreDatabase,
  ScheduleItem
} from '../../../main/ets/common/Database';

const CLEAR_JSON: string = '{"items":[]}';

export default function dbSmokeTest() {
  describe('DbSmokeTest', () => {
    it('S1_DB_smoke', 0, async () => {
      const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await initDb(context);
      // 清空表，保证冒烟从空库开始
      await importItemsJson(CLEAR_JSON, 'replace');

      const items: ScheduleItem[] = [
        {
          type: '会议', title: '项目周会', startTime: '2026-12-18T15:00', endTime: '2026-12-18T16:30',
          location: '3号会议室', priority: '中', confidence: 0.95, done: false, createdAt: '2026-12-17T10:00'
        },
        {
          type: '任务', title: '提交季度报告', startTime: null, endTime: null,
          location: null, priority: '高', confidence: 0.9, done: false, createdAt: '2026-12-17T10:00'
        }
      ];
      const ids = await insertItems(items);
      expect(ids.length).assertEqual(2);

      // queryAll：非空时间在前，null 时间排后
      let all = await queryAll();
      expect(all.length).assertEqual(2);
      expect(all[0].title).assertEqual('项目周会');
      expect(all[1].startTime).assertEqual(null);

      // updateDone
      const firstId = all[0].id as number;
      await updateDone(firstId, true);
      all = await queryAll();
      expect(all[0].done).assertTrue();

      // deleteById（删除 null 时间那条）
      const secondId = all[1].id as number;
      await deleteById(secondId);
      all = await queryAll();
      expect(all.length).assertEqual(1);

      // exportItemsJson 可解析
      const json = await exportItemsJson();
      const parsed: Record<string, Object> = JSON.parse(json) as Record<string, Object>;
      expect(parsed['schemaVersion']).assertEqual(1);
      expect((parsed['items'] as Object[]).length).assertEqual(1);

      // dump / restore 往返：行数一致
      const snapshot = await dumpDatabase();
      await importItemsJson(CLEAR_JSON, 'replace');
      const afterClear = await queryAll();
      expect(afterClear.length).assertEqual(0);
      await restoreDatabase(snapshot);
      const afterRestore = await queryAll();
      expect(afterRestore.length).assertEqual(1);
      expect(afterRestore[0].title).assertEqual('项目周会');
    });
  });
}
