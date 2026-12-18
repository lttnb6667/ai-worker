import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { initConfig } from '../common/Config';
import { initDb } from '../common/Database';
import { wireLlmDefaults } from '../common/LlmConfigBridge';

const DOMAIN: number = 0x0000;
const TAG: string = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    this.bootstrap(windowStage);
  }

  /**
   * 启动引导：initConfig -> initDb -> wireLlmDefaults -> loadContent。
   * 每一步独立 try/catch，任一步失败都不阻塞页面启动（失败时页面走降级路径）。
   */
  private async bootstrap(windowStage: window.WindowStage): Promise<void> {
    try {
      await initConfig(this.context);
      hilog.info(DOMAIN, TAG, '%{public}s', 'initConfig ok');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'initConfig failed: %{public}s', err.message ?? '');
    }

    try {
      await initDb(this.context);
      hilog.info(DOMAIN, TAG, '%{public}s', 'initDb ok');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'initDb failed: %{public}s', err.message ?? '');
    }

    try {
      await wireLlmDefaults();
      hilog.info(DOMAIN, TAG, '%{public}s', 'wireLlmDefaults ok（无 Key 时调用将走降级）');
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'wireLlmDefaults failed: %{public}s', err.message ?? '');
    }

    this.loadIndex(windowStage);
  }

  private loadIndex(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err) ?? '');
        return;
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
  }
}
