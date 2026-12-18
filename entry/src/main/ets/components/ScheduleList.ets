/*
 * ScheduleList.ets —— 五分组日程列表（今天/明天/本周/未来/已完成）
 * 能力：组内 start_time 升序、null 排后；勾选完成；删除；冲突项高亮。
 */

import { ScheduleItem } from '../common/Database';
import {
  AlgoItem,
  ScheduleGroup,
  bucketOf,
  BUCKET_TODAY,
  BUCKET_TOMORROW,
  BUCKET_WEEK,
  BUCKET_FUTURE,
  BUCKET_DONE
} from '../common/ScheduleAlgo';

const GROUP_ORDER: string[] = [BUCKET_TODAY, BUCKET_TOMORROW, BUCKET_WEEK, BUCKET_FUTURE, BUCKET_DONE];

function toAlgo(item: ScheduleItem): AlgoItem {
  const algo: AlgoItem = {
    id: item.id === undefined ? 0 : item.id,
    type: item.type,
    title: item.title,
    startTime: item.startTime,
    endTime: item.endTime,
    done: item.done
  };
  return algo;
}

function rangeText(item: ScheduleItem): string {
  const start: string | null = item.startTime;
  const end: string | null = item.endTime;
  if (start === null) {
    return '时间未定';
  }
  const pretty = start.replace('T', ' ');
  if (end === null) {
    return pretty;
  }
  const sameDay = start.substring(0, 10) === end.substring(0, 10);
  return pretty + ' – ' + (sameDay ? end.substring(11, 16) : end.replace('T', ' '));
}

@Component
export struct ScheduleList {
  @Prop items: ScheduleItem[] = [];
  @Prop conflictIds: number[] = [];
  onToggle: (id: number, done: boolean) => void = () => {};
  onDelete: (id: number) => void = () => {};
  onRemind: (item: ScheduleItem) => void = () => {};

  private groups(): ScheduleGroup[] {
    const now = new Date();
    const result: ScheduleGroup[] = [];
    for (let i = 0; i < GROUP_ORDER.length; i++) {
      const label = GROUP_ORDER[i];
      const bucket: AlgoItem[] = [];
      for (let j = 0; j < this.items.length; j++) {
        const algo = toAlgo(this.items[j]);
        if (bucketOf(algo, now) === label) {
          bucket.push(algo);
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

  private originalOf(id: number): ScheduleItem {
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.id === id) {
        return it;
      }
    }
    return this.items[0];
  }

  private isConflict(id: number): boolean {
    return this.conflictIds.includes(id);
  }

  private typeColor(type: string): string {
    if (type === '会议') {
      return '#1A73E8';
    }
    if (type === '活动') {
      return '#188038';
    }
    if (type === '提醒') {
      return '#E8710A';
    }
    return '#8430CE';
  }

  private priorityColor(priority: string): string {
    if (priority === '高') {
      return '#D93025';
    }
    if (priority === '低') {
      return '#5F6368';
    }
    return '#E8710A';
  }

  @Builder
  ItemRow(algo: AlgoItem) {
    Row() {
      Checkbox({ name: 'done_' + algo.id })
        .id('toggle_' + algo.id)
        .select(algo.done)
        .selectedColor('#1A73E8')
        .width(22)
        .height(22)
        .onChange((value: boolean) => {
          this.onToggle(algo.id, value);
        })

      Column() {
        Row() {
          Text(algo.type)
            .fontSize(10)
            .fontColor('#FFFFFF')
            .backgroundColor(this.typeColor(algo.type))
            .borderRadius(5)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })

          if (this.isConflict(algo.id)) {
            Text('时间冲突')
              .id('conflict_tag_' + algo.id)
              .fontSize(10)
              .fontColor('#B91C1C')
              .backgroundColor('#FEE2E2')
              .borderRadius(5)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .margin({ left: 6 })
          }
          Blank()
          Text(this.originalOf(algo.id).priority)
            .fontSize(11)
            .fontColor(this.priorityColor(this.originalOf(algo.id).priority))
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')

        Text(algo.title)
          .id('list_title_' + algo.id)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(algo.done ? '#9CA3AF' : '#1F1F1F')
          .decoration({ type: algo.done ? TextDecorationType.LineThrough : TextDecorationType.None,
            color: '#9CA3AF' })
          .width('100%')
          .margin({ top: 5 })

        Text(rangeText(this.originalOf(algo.id)))
          .id('list_time_' + algo.id)
          .fontSize(12)
          .fontColor('#374151')
          .width('100%')
          .margin({ top: 4 })

        if (this.originalOf(algo.id).location !== null) {
          Text('地点：' + (this.originalOf(algo.id).location as string))
            .fontSize(12)
            .fontColor('#6B7280')
            .width('100%')
            .margin({ top: 2 })
        }

        if (this.originalOf(algo.id).updateTime !== null) {
          Text('已调整 · ' + (this.originalOf(algo.id).updateTime as string).substring(5, 16).replace('T', ' '))
            .id('list_updated_' + algo.id)
            .fontSize(10)
            .fontColor('#1A73E8')
            .width('100%')
            .margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .margin({ left: 10 })

      Text('提醒我')
        .id('remind_' + algo.id)
        .fontSize(12)
        .fontColor('#1A73E8')
        .padding({ left: 6, right: 4, top: 10, bottom: 10 })
        .onClick(() => {
          this.onRemind(this.originalOf(algo.id));
        })

      Text('删除')
        .id('delete_' + algo.id)
        .fontSize(12)
        .fontColor('#9CA3AF')
        .padding({ left: 8, right: 4, top: 10, bottom: 10 })
        .onClick(() => {
          this.onDelete(algo.id);
        })
    }
    .id('list_item_' + algo.id)
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(12)
    .backgroundColor(this.isConflict(algo.id) ? '#FFF5F5' : '#FFFFFF')
    .borderRadius(12)
    .border({ width: this.isConflict(algo.id) ? 2 : 1,
      color: this.isConflict(algo.id) ? '#D93025' : '#EDEFF2' })
    .margin({ bottom: 8 })
  }

  @Builder
  GroupBlock(group: ScheduleGroup) {
    Column() {
      Row() {
        Text(group.label)
          .id('group_' + group.label)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor('#1F1F1F')
        Text(group.items.length + ' 条')
          .fontSize(11)
          .fontColor('#9CA3AF')
          .margin({ left: 8 })
      }
      .width('100%')
      .padding({ top: 6, bottom: 8 })

      ForEach(group.items, (algo: AlgoItem) => {
        this.ItemRow(algo)
      }, (algo: AlgoItem) => 'row_' + algo.id)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Scroll() {
      Column() {
        if (this.items.length === 0) {
          Text('还没有日程，试试用一句话添加')
            .id('empty_state')
            .fontSize(14)
            .fontColor('#9CA3AF')
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 40 })
        } else {
          ForEach(this.groups(), (group: ScheduleGroup) => {
            this.GroupBlock(group)
          }, (group: ScheduleGroup) => 'group_' + group.label)
        }
        Blank().height(24)
      }
      .id('list_root')
      .width('100%')
      .padding({ left: 16, right: 16, top: 4 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
  }
}
