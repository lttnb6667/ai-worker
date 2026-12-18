/*
 * Index.ets —— 主页面（阶段4）
 * 结构：日期头部 → 冲突提示条 → 重排建议 → 输入区（TextArea + 隐私提示 + 生成按钮）
 *       → 四态状态区 → Tab（列表五分组 / 时间轴）
 * 阶段5 预留：设置入口跳转。
 */

import { hilog } from '@kit.PerformanceAnalysisKit';
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  insertItems,
  queryAll,
  updateDone,
  deleteById,
  updateItemTime,
  ScheduleItem
} from '../common/Database';
import {
  extractSchedule,
  ExtractionResult,
  ScheduleItemDraft,
  FALLBACK_MESSAGE
} from '../common/LlmService';
import {
  AlgoItem,
  ConflictGroup,
  detectConflicts,
  findSlot,
  endTimeFor,
  reorderSuggestion,
  formatDateOnly,
  minutesOfDay,
  DEFAULT_DURATION_MINUTES
} from '../common/ScheduleAlgo';
import { ScheduleList } from '../components/ScheduleList';
import { TimelineView } from '../components/TimelineView';
import { notifySchedule, cancelSchedule, cancelAllOwned, NOTIFY_DENIED_TIP } from '../common/Notifier';
import { NotifyItem } from '../common/NotifyFormat';

const DOMAIN: number = 0x0000;
const TAG: string = 'Index';
const MIN_LOADING_MS: number = 1500;

const WEEKDAYS: string[] = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

function formatChineseDate(d: Date): string {
  return d.getFullYear() + '年' + (d.getMonth() + 1) + '月' + d.getDate() + '日 ' + WEEKDAYS[d.getDay()];
}

function delay(ms: number): Promise<void> {
  const p = new Promise<void>((resolve: () => void) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
  return p;
}

function dateOffset(days: number): string {
  const d = new Date();
  d.setDate(d.getDate() + days);
  return formatDateOnly(d);
}

function draftToItem(d: ScheduleItemDraft): ScheduleItem {
  const item: ScheduleItem = {
    type: d.type,
    title: d.title,
    startTime: d.startTime,
    endTime: d.endTime,
    location: d.location,
    priority: d.priority,
    confidence: d.confidence,
    done: false,
    createdAt: new Date().toISOString(),
    updateTime: null
  };
  return item;
}

function makeItem(type: string, title: string, startTime: string | null, endTime: string | null,
  location: string | null, priority: string, confidence: number, done: boolean): ScheduleItem {
  const item: ScheduleItem = {
    type: type,
    title: title,
    startTime: startTime,
    endTime: endTime,
    location: location,
    priority: priority,
    confidence: confidence,
    done: done,
    createdAt: new Date().toISOString(),
    updateTime: null
  };
  return item;
}

function algoOf(item: ScheduleItem): AlgoItem {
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

@Entry
@Component
struct Index {
  @State todayText: string = '';
  @State inputText: string = '';
  @State loading: boolean = false;
  @State errorMessage: string = '';
  @State cards: ScheduleItem[] = [];
  @State activeTab: number = 0;
  @State seeded: boolean = false;
  @State conflicts: ConflictGroup[] = [];
  @State conflictIds: number[] = [];
  @State timelineDate: string = formatDateOnly(new Date());
  @State listRev: number = 0;

  aboutToAppear(): void {
    this.todayText = formatChineseDate(new Date());
    this.reloadCards();
  }

  onPageShow(): void {
    this.reloadCards();
  }

  aboutToDisappear(): void {
    this.releaseNotifications();
  }

  private async releaseNotifications(): Promise<void> {
    hilog.info(DOMAIN, TAG, '%{public}s', 'aboutToDisappear: releaseNotifications start');
    try {
      await cancelAllOwned();
      hilog.info(DOMAIN, TAG, '%{public}s', 'aboutToDisappear: cancelAllOwned done');
    } catch (error) {
      const err = error as Error;
      hilog.warn(DOMAIN, TAG, 'cancelAllOwned failed: %{public}s', err.message ?? '');
    }
  }

  /* ---------------- 数据 ---------------- */

  private async reloadCards(): Promise<void> {
    try {
      const rows = await queryAll();
      this.cards = rows;
      this.listRev = this.listRev + 1;
      this.recomputeConflicts();
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'queryAll failed: %{public}s', err.message ?? '');
    }
  }

  private recomputeConflicts(): void {
    const algos: AlgoItem[] = [];
    for (let i = 0; i < this.cards.length; i++) {
      const it = this.cards[i];
      if (!it.done) {
        algos.push(algoOf(it));
      }
    }
    const groups = detectConflicts(algos);
    this.conflicts = groups;
    const ids: number[] = [];
    for (let i = 0; i < groups.length; i++) {
      for (let j = 0; j < groups[i].items.length; j++) {
        ids.push(groups[i].items[j].id);
      }
    }
    this.conflictIds = ids;

    const todayStr = formatDateOnly(new Date());
    this.timelineDate = todayStr;
    if (!this.hasTimedItemOn(todayStr)) {
      let earliest = '';
      for (let i = 0; i < this.cards.length; i++) {
        const s = this.cards[i].startTime;
        if (s !== null && s.length >= 16) {
          const day = s.substring(0, 10);
          if (earliest === '' || day < earliest) {
            earliest = day;
          }
        }
      }
      if (earliest !== '') {
        this.timelineDate = earliest;
      }
    }
  }

  private hasTimedItemOn(day: string): boolean {
    for (let i = 0; i < this.cards.length; i++) {
      const s = this.cards[i].startTime;
      if (s !== null && s.substring(0, 10) === day) {
        return true;
      }
    }
    return false;
  }

  private canGenerate(): boolean {
    return this.inputText.trim().length > 0 && !this.loading;
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private async onGenerate(): Promise<void> {
    const text: string = this.inputText.trim();
    if (text.length === 0 || this.loading) {
      return;
    }
    this.loading = true;
    this.errorMessage = '';

    const startedAt: number = Date.now();
    let result: ExtractionResult | null = null;
    try {
      result = await extractSchedule(text);
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'extractSchedule failed: %{public}s', err.message ?? '');
      result = null;
    }

    const elapsed: number = Date.now() - startedAt;
    if (elapsed < MIN_LOADING_MS) {
      await delay(MIN_LOADING_MS - elapsed);
    }
    this.loading = false;

    if (result === null) {
      this.errorMessage = FALLBACK_MESSAGE;
      this.inputText = text;
      return;
    }
    if (!result.ok) {
      this.errorMessage = result.message !== undefined ? result.message : FALLBACK_MESSAGE;
      this.inputText = result.inputText.length > 0 ? result.inputText : text;
      return;
    }

    const items: ScheduleItem[] = [];
    for (let i = 0; i < result.items.length; i++) {
      items.push(draftToItem(result.items[i]));
    }
    try {
      await insertItems(items);
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'insertItems failed: %{public}s', err.message ?? '');
      this.errorMessage = '日程保存失败，请稍后重试';
      return;
    }
    this.inputText = '';
    this.activeTab = 0;
    await this.reloadCards();
  }

  /* ---------------- 示例数据（端到端点验用，幂等） ---------------- */

  private async insertIfMissing(items: ScheduleItem[]): Promise<number> {
    let added = 0;
    for (let i = 0; i < items.length; i++) {
      const candidate = items[i];
      let exists = false;
      for (let j = 0; j < this.cards.length; j++) {
        const cur = this.cards[j];
        if (cur.title === candidate.title && cur.startTime === candidate.startTime) {
          exists = true;
          break;
        }
      }
      if (!exists) {
        await insertItems([candidate]);
        added += 1;
      }
    }
    return added;
  }

  private async onSeedDemo(): Promise<void> {
    const today = dateOffset(0);
    const items: ScheduleItem[] = [
      makeItem('会议', '需求澄清会', today + 'T10:00', today + 'T11:00', '5号会议室', '中', 0.9, false),
      makeItem('会议', '明日评审会', dateOffset(1) + 'T10:00', dateOffset(1) + 'T11:00', '2号会议室', '中', 0.9, false),
      makeItem('任务', '周报整理', dateOffset(3) + 'T09:00', dateOffset(3) + 'T10:00', null, '中', 0.85, false),
      makeItem('任务', '年度复盘', dateOffset(20) + 'T09:00', null, null, '低', 0.8, false),
      makeItem('任务', '提交周报', today + 'T09:00', null, null, '高', 0.9, true),
      makeItem('提醒', '买咖啡豆', null, null, null, '低', 0.7, false)
    ];
    try {
      const added = await this.insertIfMissing(items);
      this.seeded = true;
      await this.reloadCards();
      this.toast(added > 0 ? '已载入示例数据 ' + added + ' 条' : '示例数据已存在');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'seed demo failed: %{public}s', err.message ?? '');
      this.toast('示例数据写入失败');
    }
  }

  private async onSeedConflict(): Promise<void> {
    const today = dateOffset(0);
    const items: ScheduleItem[] = [
      makeItem('会议', '项目周会', today + 'T14:00', today + 'T15:30', '3号会议室', '中', 0.92, false),
      makeItem('会议', '客户对齐会', today + 'T15:00', today + 'T16:00', '线上', '高', 0.9, false)
    ];
    try {
      await this.insertIfMissing(items);
      await this.reloadCards();
      this.toast(this.conflicts.length > 0 ? '已载入冲突示例：' + this.conflicts.length + ' 组冲突' : '已载入冲突示例');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'seed conflict failed: %{public}s', err.message ?? '');
      this.toast('冲突示例写入失败');
    }
  }

  private async onToggle(id: number, done: boolean): Promise<void> {
    const optimistic: ScheduleItem[] = [];
    for (let i = 0; i < this.cards.length; i++) {
      const cur = this.cards[i];
      if (cur.id === id) {
        const next: ScheduleItem = {
          id: cur.id,
          type: cur.type,
          title: cur.title,
          startTime: cur.startTime,
          endTime: cur.endTime,
          location: cur.location,
          priority: cur.priority,
          confidence: cur.confidence,
          done: done,
          createdAt: cur.createdAt,
          updateTime: cur.updateTime
        };
        optimistic.push(next);
      } else {
        optimistic.push(cur);
      }
    }
    this.cards = optimistic;
    this.recomputeConflicts();
    try {
      await updateDone(id, done);
      await this.reloadCards();
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'updateDone failed: %{public}s', err.message ?? '');
      this.toast('更新状态失败');
    }
    if (done) {
      try {
        await cancelSchedule(id);
      } catch (error) {
        const err = error as Error;
        hilog.warn(DOMAIN, TAG, 'cancelSchedule on done failed: %{public}s', err.message ?? '');
      }
    }
  }

  private async onDelete(id: number): Promise<void> {
    try {
      await deleteById(id);
      await this.reloadCards();
      this.toast('已删除');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'deleteById failed: %{public}s', err.message ?? '');
      this.toast('删除失败');
      return;
    }
    try {
      await cancelSchedule(id);
    } catch (error) {
      const err = error as Error;
      hilog.warn(DOMAIN, TAG, 'cancelSchedule on delete failed: %{public}s', err.message ?? '');
    }
  }

  private async onRemind(item: ScheduleItem): Promise<void> {
    if (item.id === undefined) {
      this.toast('日程缺少 ID，无法提醒');
      return;
    }
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const notifyItem: NotifyItem = {
        id: item.id,
        title: item.title,
        startTime: item.startTime,
        endTime: item.endTime,
        location: item.location
      };
      const ok = await notifySchedule(notifyItem, ctx);
      if (ok) {
        this.toast('提醒已发送');
        hilog.info(DOMAIN, TAG, 'notify sent for item %{public}d', item.id);
      } else {
        this.toast(NOTIFY_DENIED_TIP);
        hilog.warn(DOMAIN, TAG, 'notify denied for item %{public}d', item.id);
      }
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'notifySchedule failed: %{public}s', err.message ?? '');
      this.toast(NOTIFY_DENIED_TIP);
    }
  }

  private async applyReorder(group: ConflictGroup): Promise<void> {
    const moving = group.moving;
    const start = moving.startTime;
    if (start === null) {
      this.toast('该日程缺少开始时间，无法重排');
      return;
    }
    const day = start.substring(0, 10);
    let duration = DEFAULT_DURATION_MINUTES;
    if (moving.endTime !== null) {
      const diff = minutesOfDay(moving.endTime) - minutesOfDay(start);
      if (diff > 0) {
        duration = diff;
      }
    }
    const algos: AlgoItem[] = [];
    for (let i = 0; i < this.cards.length; i++) {
      algos.push(algoOf(this.cards[i]));
    }
    const slot = findSlot(algos, day, duration, moving.id);
    if (slot === null) {
      this.toast('当天已无可用空档，请手动调整');
      return;
    }
    try {
      await updateItemTime(moving.id, slot, endTimeFor(slot, duration));
      await this.reloadCards();
      this.toast('已应用重排建议');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'updateItemTime failed: %{public}s', err.message ?? '');
      this.toast('应用重排失败');
    }
  }

  /* ---------------- 展示格式化 ---------------- */

  private statusHint(): string {
    if (this.loading) {
      return '正在解析中…';
    }
    if (this.errorMessage.length > 0) {
      return this.errorMessage;
    }
    if (this.cards.length === 0) {
      return '还没有日程，试试用一句话添加';
    }
    return '已生成 ' + this.cards.length + ' 条日程';
  }

  private conflictSummary(): string {
    if (this.conflicts.length === 0) {
      return '暂无时间冲突';
    }
    return '有 ' + this.conflicts.length + ' 组日程冲突';
  }

  /* ---------------- UI ---------------- */

  @Builder
  HeaderBar() {
    Row() {
      Column() {
        Text('智能日程')
          .id('page_title')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor('#1F1F1F')
        Text(this.todayText)
          .id('date_header')
          .fontSize(13)
          .fontColor('#6B7280')
          .margin({ top: 4 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('设置')
        .id('settings_entry')
        .fontSize(14)
        .fontColor('#1A73E8')
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .onClick(() => {
          router.pushUrl({ url: 'pages/SettingsPage' }).catch((error: Error) => {
            hilog.error(DOMAIN, TAG, 'pushUrl SettingsPage failed: %{public}s', error.message ?? '');
          });
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 16, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ConflictBar() {
    Row() {
      Text(this.conflicts.length === 0 ? '日程状态' : '冲突提示')
        .fontSize(12)
        .fontColor('#B45309')
        .fontWeight(FontWeight.Medium)
      Text(this.conflictSummary())
        .id('conflict_banner_text')
        .fontSize(12)
        .fontColor('#92400E')
        .margin({ left: 8 })
      Blank()
      Text('载入冲突示例')
        .id('seed_conflict_btn')
        .fontSize(11)
        .fontColor('#B45309')
        .decoration({ type: TextDecorationType.Underline, color: '#B45309' })
        .onClick(() => {
          this.onSeedConflict();
        })
    }
    .id('conflict_banner')
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 8 })
    .backgroundColor(this.conflicts.length === 0 ? '#F3F4F6' : '#FEF3C7')
  }

  @Builder
  ConflictCard(group: ConflictGroup, index: number) {
    Column() {
      Text(reorderSuggestion(group, this.allAlgos()))
        .id('reorder_suggestion_' + index)
        .fontSize(12)
        .fontColor('#7C2D12')
        .width('100%')
      Row() {
        Blank()
        Button('一键应用')
          .id('apply_btn_' + index)
          .height(30)
          .fontSize(12)
          .fontColor('#FFFFFF')
          .backgroundColor('#D97706')
          .onClick(() => {
            this.applyReorder(group);
          })
      }
      .width('100%')
      .margin({ top: 8 })
    }
    .id('reorder_card_' + index)
    .width('100%')
    .padding(12)
    .backgroundColor('#FFFBEB')
    .borderRadius(10)
    .border({ width: 1, color: '#FDE68A' })
    .margin({ bottom: 8 })
  }

  private allAlgos(): AlgoItem[] {
    const algos: AlgoItem[] = [];
    for (let i = 0; i < this.cards.length; i++) {
      algos.push(algoOf(this.cards[i]));
    }
    return algos;
  }

  @Builder
  ReorderPane() {
    if (this.conflicts.length > 0) {
      Column() {
        ForEach(this.conflicts, (group: ConflictGroup, index: number) => {
          this.ConflictCard(group, index)
        }, (group: ConflictGroup) => 'cg_' + group.moving.id)
      }
      .id('reorder_pane')
      .width('100%')
      .padding({ left: 16, right: 16 })
      .margin({ top: 8 })
    }
  }

  @Builder
  InputCard() {
    Column() {
      TextArea({ text: this.inputText, placeholder: '例如：明天下午3点在3号会议室开项目周会，大概一个半小时' })
        .id('input_area')
        .height(96)
        .fontSize(15)
        .placeholderColor('#9CA3AF')
        .backgroundColor('#FFFFFF')
        .borderRadius(12)
        .padding(12)
        .onChange((value: string) => {
          this.inputText = value;
        })

      Row() {
        Text('内容将发送到云端模型进行解析')
          .id('privacy_tip')
          .fontSize(11)
          .fontColor('#8A8F98')
          .layoutWeight(1)

        Button(this.loading ? '解析中…' : '生成日程')
          .id('generate_btn')
          .height(38)
          .fontSize(14)
          .fontColor('#FFFFFF')
          .backgroundColor('#1A73E8')
          .enabled(this.canGenerate())
          .opacity(this.canGenerate() ? 1 : 0.4)
          .onClick(() => {
            this.onGenerate();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: 10 })
    }
    .width('100%')
    .padding(16)
    .backgroundColor('#F2F4F7')
    .borderRadius(16)
  }

  @Builder
  StatusArea() {
    Column() {
      if (this.loading) {
        Row() {
          LoadingProgress()
            .id('loading_indicator')
            .width(24)
            .height(24)
            .color('#1A73E8')
          Text('正在解析中…')
            .id('loading_text')
            .fontSize(13)
            .fontColor('#4B5563')
            .margin({ left: 10 })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 12, bottom: 12 })
      } else if (this.errorMessage.length > 0) {
        Row() {
          Text('!')
            .fontSize(13)
            .fontColor('#B91C1C')
            .width(18)
            .height(18)
            .textAlign(TextAlign.Center)
            .borderRadius(9)
            .backgroundColor('#FEE2E2')
          Text(this.errorMessage)
            .id('error_text')
            .fontSize(13)
            .fontColor('#B91C1C')
            .margin({ left: 8 })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .backgroundColor('#FEF2F2')
        .borderRadius(10)
        .margin({ top: 10 })
      } else {
        Text(this.statusHint())
          .id('status_text')
          .fontSize(12)
          .fontColor('#6B7280')
          .width('100%')
          .margin({ top: 10 })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16 })
  }

  @Builder
  ListPane() {
    Column() {
      ForEach([this.listRev], (rev: number) => {
        ScheduleList({
          items: this.cards,
          conflictIds: this.conflictIds,
          onToggle: (id: number, done: boolean) => {
            this.onToggle(id, done);
          },
          onDelete: (id: number) => {
            this.onDelete(id);
          },
          onRemind: (item: ScheduleItem) => {
            this.onRemind(item);
          }
        })
          .id('result_list')
          .layoutWeight(1)
      }, (rev: number) => 'list_rev_' + rev)

      Text('载入示例数据')
        .id('seed_btn')
        .fontSize(12)
        .fontColor('#9CA3AF')
        .decoration({ type: TextDecorationType.Underline, color: '#9CA3AF' })
        .margin({ top: 4, bottom: 12 })
        .onClick(() => {
          this.onSeedDemo();
        })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  TimelinePane() {
    ForEach([this.listRev], (rev: number) => {
      TimelineView({ items: this.cards, dateStr: this.timelineDate })
        .width('100%')
        .height('100%')
    }, (rev: number) => 'timeline_rev_' + rev)
  }

  @Builder
  TabLabel(label: string, index: number) {
    Text(label)
      .id(index === 0 ? 'tab_list' : 'tab_timeline')
      .fontSize(14)
      .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.activeTab === index ? '#1A73E8' : '#6B7280')
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: 10, bottom: 10 })
  }

  @Builder
  MainTabs() {
    Tabs({ barPosition: BarPosition.Start, index: this.activeTab }) {
      TabContent() {
        this.ListPane()
      }
      .tabBar(this.TabLabel('列表', 0))

      TabContent() {
        this.TimelinePane()
      }
      .tabBar(this.TabLabel('时间轴', 1))
    }
    .id('main_tabs')
    .barMode(BarMode.Fixed)
    .width('100%')
    .layoutWeight(1)
    .onChange((index: number) => {
      this.activeTab = index;
    })
  }

  build() {
    Column() {
      this.HeaderBar()
      this.ConflictBar()
      this.ReorderPane()
      Column() {
        this.InputCard()
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      this.StatusArea()
      this.MainTabs()
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }
}
