/*
 * Notifier.ets —— NotificationKit 薄适配层（唯一 import 系统 Kit 的地方）
 * 对应 Kit：NotificationKit（notificationManager）+ AbilityKit（wantAgent / common）
 * 能力：本地通知的权限申请、发布、取消；权限申请走运行时授权，不需要 manifest 权限声明。
 * 注意：本文件不 import Database.ets，参数只收 NotifyItem；纯逻辑在 NotifyFormat.ets。
 */

import { notificationManager } from '@kit.NotificationKit';
import { wantAgent, common, WantAgent } from '@kit.AbilityKit';
import {
  NotifyItem,
  NotifyContent,
  NotifierPort,
  NotifierCore,
  notificationIdFor,
  NOTIFY_DENIED_TIP
} from './NotifyFormat';

const ENTRY_ABILITY_NAME: string = 'EntryAbility';

class SystemNotifierPort implements NotifierPort {
  private ctx: common.UIAbilityContext;

  constructor(ctx: common.UIAbilityContext) {
    this.ctx = ctx;
  }

  async isEnabled(): Promise<boolean> {
    return await notificationManager.isNotificationEnabled();
  }

  async requestEnable(): Promise<boolean> {
    try {
      await notificationManager.requestEnableNotification(this.ctx);
      return true;
    } catch (error) {
      return false;
    }
  }

  async publish(id: number, content: NotifyContent, itemId: number): Promise<void> {
    const request: notificationManager.NotificationRequest = {
      id: id,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: content.title,
          text: content.text
        }
      },
      wantAgent: await this.buildWantAgent(itemId)
    };
    await notificationManager.publish(request);
  }

  async cancel(id: number): Promise<void> {
    await notificationManager.cancel(id);
  }

  private async buildWantAgent(itemId: number): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: this.ctx.abilityInfo.bundleName,
          abilityName: ENTRY_ABILITY_NAME
        }
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: itemId,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    return await wantAgent.getWantAgent(info);
  }
}

let core: NotifierCore | null = null;

function coreOf(ctx: common.UIAbilityContext): NotifierCore {
  if (core === null) {
    core = new NotifierCore(new SystemNotifierPort(ctx));
  }
  return core;
}

export async function ensurePermission(ctx: common.UIAbilityContext): Promise<boolean> {
  try {
    return await coreOf(ctx).ensurePermission();
  } catch (error) {
    return false;
  }
}

export async function notifySchedule(item: NotifyItem, ctx: common.UIAbilityContext): Promise<boolean> {
  try {
    return await coreOf(ctx).notify(item, new Date());
  } catch (error) {
    return false;
  }
}

export async function cancelSchedule(itemId: number): Promise<void> {
  const current = core;
  if (current === null) {
    return;
  }
  await current.cancel(itemId);
}

export async function cancelAllOwned(): Promise<void> {
  const current = core;
  if (current === null) {
    return;
  }
  await current.cancelAllOwned();
}

export { NOTIFY_DENIED_TIP, notificationIdFor };
