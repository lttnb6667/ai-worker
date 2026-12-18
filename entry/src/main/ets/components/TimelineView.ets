/*
 * TimelineView.ets —— 00:00-24:00 每小时刻度时间轴
 * 会议/活动按真实时段画块（缺 end 默认 60 分钟），任务/提醒画标记点，null 时间项列「时间未定」。
 */

import { ScheduleItem } from '../common/Database';
import { minutesOfDay, DEFAULT_DURATION_MINUTES } from '../common/ScheduleAlgo';

const HOUR_HEIGHT: number = 52;
const RULER_WIDTH: number = 52;

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

function hourLabel(hour: number): string {
  return pad2(hour) + ':00';
}

function shortTime(s: string | null): string {
  if (s === null || s.length < 16) {
    return '';
  }
  return s.substring(11, 16);
}

interface TimelineBlock {
  item: ScheduleItem;
  top: number;
  height: number;
  isBusy: boolean;
}

@Component
export struct TimelineView {
  @Prop items: ScheduleItem[] = [];
  @Prop dateStr: string = '';

  private blocks(): TimelineBlock[] {
    const result: TimelineBlock[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.startTime === null || it.startTime.substring(0, 10) !== this.dateStr) {
        continue;
      }
      const startMinutes = minutesOfDay(it.startTime);
      if (startMinutes < 0) {
        continue;
      }
      let duration = DEFAULT_DURATION_MINUTES;
      if (it.endTime !== null) {
        const endMinutes = minutesOfDay(it.endTime);
        if (endMinutes > startMinutes) {
          duration = endMinutes - startMinutes;
        }
      }
      const top = startMinutes / 60 * HOUR_HEIGHT;
      const height = Math.max(duration / 60 * HOUR_HEIGHT, 18);
      const isBusy = it.type === '会议' || it.type === '活动';
      result.push({ item: it, top: top, height: height, isBusy: isBusy });
    }
    return result;
  }

  private undated(): ScheduleItem[] {
    const result: ScheduleItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].startTime === null) {
        result.push(this.items[i]);
      }
    }
    return result;
  }

  private hours(): number[] {
    const arr: number[] = [];
    for (let h = 0; h < 24; h++) {
      arr.push(h);
    }
    return arr;
  }

  private blockColor(item: ScheduleItem): string {
    if (item.type === '会议') {
      return '#1A73E8';
    }
    if (item.type === '活动') {
      return '#188038';
    }
    if (item.type === '提醒') {
      return '#E8710A';
    }
    return '#8430CE';
  }

  @Builder
  HourRow(hour: number) {
    Row() {
      Text(hourLabel(hour))
        .id('hour_label_' + hour)
        .fontSize(11)
        .fontColor('#9CA3AF')
        .width(RULER_WIDTH)
        .textAlign(TextAlign.End)
        .padding({ right: 6 })
      Divider()
        .strokeWidth(1)
        .color('#EDEFF2')
        .layoutWeight(1)
    }
    .width('100%')
    .height(HOUR_HEIGHT)
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  BusyBlock(block: TimelineBlock) {
    Column() {
      Text(block.item.title)
        .id('timeline_block_' + block.item.id)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(shortTime(block.item.startTime) + '–' + shortTime(block.item.endTime))
        .fontSize(10)
        .fontColor('#FFFFFF')
        .opacity(0.9)
        .margin({ top: 1 })
    }
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 8, right: 8, top: 4 })
    .width('100%')
    .height(block.height)
    .backgroundColor(this.blockColor(block.item))
    .borderRadius(6)
    .opacity(block.item.done ? 0.45 : 0.92)
  }

  @Builder
  MarkerBlock(block: TimelineBlock) {
    Row() {
      Text('●')
        .fontSize(10)
        .fontColor(this.blockColor(block.item))
      Text(block.item.title)
        .id('timeline_marker_' + block.item.id)
        .fontSize(11)
        .fontColor('#374151')
        .margin({ left: 4 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(16)
  }

  @Builder
  DatedPane() {
    Scroll() {
      Column() {
        Text('时间轴 · ' + this.dateStr)
          .id('timeline_date')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor('#374151')
          .width('100%')
          .padding({ left: 16, top: 8, bottom: 6 })

        Stack({ alignContent: Alignment.TopStart }) {
          Column() {
            ForEach(this.hours(), (hour: number) => {
              this.HourRow(hour)
            }, (hour: number) => 'hour_' + hour)
          }
          .width('100%')

          ForEach(this.blocks(), (block: TimelineBlock) => {
            Column() {
              if (block.isBusy) {
                this.BusyBlock(block)
              } else {
                this.MarkerBlock(block)
              }
            }
            .width('100%')
            .padding({ left: RULER_WIDTH + 8, right: 16 })
            .offset({ x: 0, y: block.top })
          }, (block: TimelineBlock) => 'block_' + block.item.id)
        }
        .id('timeline_canvas')
        .width('100%')
        .height(HOUR_HEIGHT * 24)

        if (this.undated().length > 0) {
          Column() {
            Text('时间未定')
              .id('timeline_undated_title')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#6B7280')
              .width('100%')
              .margin({ top: 12, bottom: 6 })
            ForEach(this.undated(), (item: ScheduleItem) => {
              Text('· ' + item.title)
                .id('timeline_undated_' + item.id)
                .fontSize(12)
                .fontColor('#374151')
                .width('100%')
                .margin({ top: 3 })
            }, (item: ScheduleItem) => 'undated_' + item.id)
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
        }
        Blank().height(24)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .id('timeline_root')
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
  }

  build() {
    this.DatedPane()
  }
}
