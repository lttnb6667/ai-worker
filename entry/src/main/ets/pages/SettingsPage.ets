/*
 * SettingsPage.ets —— 阶段5：模型服务设置 + 两套独立数据迁移
 * 1) 主/备 Provider 表单（名称/模型/API Key/endpoint），getConfig 回填，saveConfig 保存。
 * 2) 区块A：JSON 导出/导入（可读可编辑，适合人手动搬运、跨设备/跨机器）。
 * 3) 区块B：整库快照备份/恢复（原样完整恢复，适合同版本灾备；恢复需二次确认）。
 * Picker 走 DocumentViewPicker（免文件权限）；模拟器可打开“演示模式”直接在应用沙箱读写。
 */

import { router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { getConfig, saveConfig, AgentConfig, ProviderConfig } from '../common/Config';
import { wireLlmDefaults } from '../common/LlmConfigBridge';
import {
  exportJsonToPickedFile,
  importJsonFromPickedFile,
  JsonExportOutcome,
  JsonImportOutcome
} from '../common/JsonMigrationService';
import {
  exportSnapshotToPickedFile,
  restoreSnapshotFromPickedFile,
  SnapshotExportOutcome,
  SnapshotRestoreOutcome
} from '../common/DbDumpService';
import { setMockDirectory, clearMockDirectory, getLastSavedPath } from '../common/FilePickerHelper';
import { ConfigField } from '../components/ConfigField';
import { ProviderKindSelector } from '../components/ProviderKindSelector';
import {
  KIND_GLM,
  KIND_QWEN,
  ProviderSeed,
  seedForKind,
  detectProviderKind,
  modelsForKind,
  resolveModelChoice,
  hintForKind,
  labelForKind,
  modelOptionLabels
} from '../common/ProviderPresets';

const DOMAIN: number = 0x0000;
const TAG: string = 'SettingsPage';

@Entry
@Component
struct SettingsPage {
  @State primaryName: string = '';
  @State primaryModel: string = '';
  @State primaryKey: string = '';
  @State primaryEndpoint: string = '';
  @State backupName: string = '';
  @State backupModel: string = '';
  @State backupKey: string = '';
  @State backupEndpoint: string = '';
  @State primaryKind: string = KIND_GLM;
  @State backupKind: string = KIND_QWEN;
  @State primaryOptions: SelectOption[] = [];
  @State backupOptions: SelectOption[] = [];
  @State primaryModelIndex: number = 0;
  @State backupModelIndex: number = 0;
  @State backupEnabled: boolean = true;
  @State saving: boolean = false;
  @State mockMode: boolean = false;
  @State jsonStatus: string = '';
  @State snapshotStatus: string = '';
  @State busy: boolean = false;

  aboutToAppear(): void {
    this.loadConfig();
  }

  onPageHide(): void {
    if (this.mockMode) {
      clearMockDirectory();
    }
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message, duration: 3000 });
  }

  private async loadConfig(): Promise<void> {
    try {
      const cfg: AgentConfig = await getConfig();
      this.backupEnabled = cfg.backupEnabled;
      this.primaryKind = detectProviderKind(cfg.primary.name, cfg.primary.endpoint, KIND_GLM);
      this.backupKind = detectProviderKind(cfg.backup.name, cfg.backup.endpoint, KIND_QWEN);
      this.primaryName = cfg.primary.name;
      this.primaryModel = cfg.primary.model;
      this.primaryKey = cfg.primary.apiKey;
      this.primaryEndpoint = cfg.primary.endpoint;
      this.backupName = cfg.backup.name;
      this.backupModel = cfg.backup.model;
      this.backupKey = cfg.backup.apiKey;
      this.backupEndpoint = cfg.backup.endpoint;
      if (this.primaryName.trim().length === 0 && this.primaryModel.trim().length === 0 &&
        this.primaryEndpoint.trim().length === 0) {
        const seed: ProviderSeed = seedForKind(this.primaryKind);
        this.primaryName = seed.name;
        this.primaryEndpoint = seed.endpoint;
        this.primaryModel = seed.model;
      }
      if (this.backupName.trim().length === 0 && this.backupModel.trim().length === 0 &&
        this.backupEndpoint.trim().length === 0) {
        const seed: ProviderSeed = seedForKind(this.backupKind);
        this.backupName = seed.name;
        this.backupEndpoint = seed.endpoint;
        this.backupModel = seed.model;
      }
      this.refreshPrimaryOptions();
      this.refreshBackupOptions();
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'loadConfig failed: %{public}s', err.message ?? '');
      this.toast('读取配置失败');
    }
  }

  private buildOptions(kind: string): SelectOption[] {
    const labels: string[] = modelOptionLabels(kind);
    const opts: SelectOption[] = [];
    for (let i = 0; i < labels.length; i++) {
      const opt: SelectOption = { value: labels[i] };
      opts.push(opt);
    }
    return opts;
  }

  private refreshPrimaryOptions(): void {
    this.primaryOptions = this.buildOptions(this.primaryKind);
    this.primaryModelIndex = resolveModelChoice(this.primaryKind, this.primaryModel);
  }

  private refreshBackupOptions(): void {
    this.backupOptions = this.buildOptions(this.backupKind);
    this.backupModelIndex = resolveModelChoice(this.backupKind, this.backupModel);
  }

  private onPickPrimaryKind(kind: string): void {
    if (kind === this.primaryKind) {
      return;
    }
    const seed: ProviderSeed = seedForKind(kind);
    this.primaryKind = kind;
    this.primaryName = seed.name;
    this.primaryEndpoint = seed.endpoint;
    this.primaryModel = seed.model;
    this.primaryKey = '';
    this.refreshPrimaryOptions();
    this.toast('已切换厂商并清空 API Key，请重新填写');
  }

  private onPickBackupKind(kind: string): void {
    if (kind === this.backupKind) {
      return;
    }
    const seed: ProviderSeed = seedForKind(kind);
    this.backupKind = kind;
    this.backupName = seed.name;
    this.backupEndpoint = seed.endpoint;
    this.backupModel = seed.model;
    this.backupKey = '';
    this.refreshBackupOptions();
    this.toast('已切换厂商并清空 API Key，请重新填写');
  }

  private onPrimaryModelSelect(index: number): void {
    const models: string[] = modelsForKind(this.primaryKind);
    this.primaryModelIndex = index;
    if (index < models.length) {
      this.primaryModel = models[index];
    }
  }

  private onBackupModelSelect(index: number): void {
    const models: string[] = modelsForKind(this.backupKind);
    this.backupModelIndex = index;
    if (index < models.length) {
      this.backupModel = models[index];
    }
  }

  private onPrimaryModelInput(v: string): void {
    this.primaryModel = v;
    this.primaryModelIndex = resolveModelChoice(this.primaryKind, v);
  }

  private onBackupModelInput(v: string): void {
    this.backupModel = v;
    this.backupModelIndex = resolveModelChoice(this.backupKind, v);
  }

  private async onSave(): Promise<void> {
    if (this.saving) {
      return;
    }
    const primary: ProviderConfig = {
      name: this.primaryName.trim(),
      model: this.primaryModel.trim(),
      apiKey: this.primaryKey.trim(),
      endpoint: this.primaryEndpoint.trim()
    };
    const backup: ProviderConfig = {
      name: this.backupName.trim(),
      model: this.backupModel.trim(),
      apiKey: this.backupKey.trim(),
      endpoint: this.backupEndpoint.trim()
    };
    const cfg: AgentConfig = {
      active: 'primary',
      primary: primary,
      backup: backup,
      timeoutMs: 20000,
      backupEnabled: this.backupEnabled
    };
    this.saving = true;
    try {
      await saveConfig(cfg);
      await wireLlmDefaults();
      this.toast('设置已保存');
      router.back();
    } catch (error) {
      const err = error as Error;
      hilog.error(DOMAIN, TAG, 'saveConfig failed: %{public}s', err.message ?? '');
      this.toast('保存失败，请稍后重试');
    } finally {
      this.saving = false;
    }
  }

  private context(): Context {
    return getContext(this);
  }

  private onToggleMock(isOn: boolean): void {
    this.mockMode = isOn;
    if (isOn) {
      const ctx = this.context();
      setMockDirectory(ctx.filesDir);
    } else {
      clearMockDirectory();
    }
  }

  private async onExportJson(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.jsonStatus = '正在导出…';
    try {
      const stamp: string = new Date().toISOString().substring(0, 10);
      const outcome: JsonExportOutcome =
        await exportJsonToPickedFile(this.context(), 'schedule-export-' + stamp + '.json');
      this.jsonStatus = '已导出 ' + outcome.count + ' 条，' + outcome.bytes + ' 字节\n' + outcome.path;
      this.toast('JSON 导出成功');
    } catch (error) {
      const err = error as Error;
      this.jsonStatus = '导出失败：' + (err.message ?? '未知错误');
      this.toast('导出失败');
    } finally {
      this.busy = false;
    }
  }

  private async doImportJson(strategy: 'merge' | 'replace'): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.jsonStatus = '正在导入…';
    try {
      const outcome: JsonImportOutcome = await importJsonFromPickedFile(this.context(), strategy);
      const mode: string = strategy === 'replace' ? '覆盖' : '合并';
      this.jsonStatus = mode + '导入完成：成功 ' + outcome.imported + ' 条，跳过 ' + outcome.skipped + ' 条';
      this.toast('JSON 导入完成');
    } catch (error) {
      const err = error as Error;
      this.jsonStatus = '导入失败：' + (err.message ?? '未知错误');
      this.toast('导入失败');
    } finally {
      this.busy = false;
    }
  }

  private async onExportSnapshot(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.snapshotStatus = '正在备份…';
    try {
      const stamp: string = new Date().toISOString().substring(0, 10);
      const outcome: SnapshotExportOutcome =
        await exportSnapshotToPickedFile(this.context(), 'agenda-snapshot-' + stamp + '.aidb');
      this.snapshotStatus = '快照已生成：' + outcome.count + ' 条，' + outcome.sizeText + '\n' + outcome.path;
      this.toast('整库备份成功');
    } catch (error) {
      const err = error as Error;
      this.snapshotStatus = '备份失败：' + (err.message ?? '未知错误');
      this.toast('备份失败');
    } finally {
      this.busy = false;
    }
  }

  private async doRestoreSnapshot(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.snapshotStatus = '正在恢复…';
    try {
      const outcome: SnapshotRestoreOutcome = await restoreSnapshotFromPickedFile(this.context());
      this.snapshotStatus = '恢复完成：当前库 ' + outcome.restored + ' 条\n' + outcome.path;
      this.toast('整库恢复成功');
    } catch (error) {
      const err = error as Error;
      this.snapshotStatus = '恢复失败：' + (err.message ?? '未知错误');
      this.toast('恢复失败');
    } finally {
      this.busy = false;
    }
  }

  private confirmRestore(): void {
    AlertDialog.show({
      title: '确认恢复整库快照？',
      message: '恢复会用快照内容覆盖当前全部日程数据（表结构与记录），且不可撤销。建议先导出 JSON 或做一次备份。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '覆盖并恢复',
        fontColor: '#B91C1C',
        action: () => {
          this.doRestoreSnapshot();
        }
      }
    });
  }

  @Builder
  SectionTitle(title: string, subtitle: string, titleId: string) {
    Column() {
      Text(title)
        .id(titleId)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor('#1F1F1F')
        .width('100%')
      Text(subtitle)
        .fontSize(11)
        .fontColor('#8A8F98')
        .width('100%')
        .margin({ top: 4 })
    }
    .width('100%')
    .margin({ top: 8, bottom: 12 })
  }

  @Builder
  ActionButton(label: string, btnId: string, primary: boolean, onTap: () => void) {
    Button(label)
      .id(btnId)
      .height(38)
      .fontSize(13)
      .fontColor(primary ? '#FFFFFF' : '#1A73E8')
      .backgroundColor(primary ? '#1A73E8' : '#E8F0FE')
      .enabled(!this.busy)
      .opacity(this.busy ? 0.5 : 1)
      .onClick(() => {
        onTap();
      })
  }

  build() {
    Column() {
      Row() {
        Text('返回')
          .id('settings_back')
          .fontSize(14)
          .fontColor('#1A73E8')
          .padding({ right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            router.back();
          })
        Text('设置')
          .id('settings_title')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor('#1F1F1F')
        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 8 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column() {
          this.SectionTitle('模型服务配置', 'API Key 仅保存在本机偏好设置中，不会写入源码或日志', 'provider_section_title')

          Text('主 Provider（' + labelForKind(this.primaryKind) + '）')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#374151')
            .width('100%')
            .margin({ bottom: 8 })
          ProviderKindSelector({
            slot: 'primary',
            selectedKind: this.primaryKind,
            onPick: (kind: string) => {
              this.onPickPrimaryKind(kind);
            }
          })
          ConfigField({
            label: '名称',
            value: this.primaryName,
            fieldId: 'provider_primary_name',
            isSecret: false,
            onValueChange: (v: string) => {
              this.primaryName = v;
            }
          })
          Column() {
            Text('模型（预置下拉，可手填自定义）')
              .fontSize(12)
              .fontColor('#6B7280')
              .width('100%')
              .margin({ bottom: 4 })
            Select(this.primaryOptions)
              .id('provider_primary_model_select')
              .selected(this.primaryModelIndex)
              .value(this.primaryModel)
              .width('100%')
              .height(38)
              .font({ size: 13 })
              .backgroundColor('#F9FAFB')
              .onSelect((index: number, value: string) => {
                this.onPrimaryModelSelect(index);
              })
          }
          .width('100%')
          .margin({ bottom: 10 })
          ConfigField({
            label: '模型名（自定义…时手填）',
            value: this.primaryModel,
            fieldId: 'provider_primary_model',
            isSecret: false,
            onValueChange: (v: string) => {
              this.onPrimaryModelInput(v);
            }
          })
          ConfigField({
            label: 'API Key',
            value: this.primaryKey,
            fieldId: 'provider_primary_key',
            isSecret: true,
            onValueChange: (v: string) => {
              this.primaryKey = v;
            }
          })
          ConfigField({
            label: 'Endpoint',
            value: this.primaryEndpoint,
            fieldId: 'provider_primary_endpoint',
            isSecret: false,
            onValueChange: (v: string) => {
              this.primaryEndpoint = v;
            }
          })
          Text(hintForKind(this.primaryKind))
            .id('provider_primary_hint')
            .fontSize(10)
            .fontColor('#8A8F98')
            .width('100%')
            .margin({ bottom: 10 })

          Row() {
            Column() {
              Text('启用备用 Provider')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#374151')
                .width('100%')
              Text('默认开启；关闭后主 Provider 失败不再切备用')
                .fontSize(10)
                .fontColor('#8A8F98')
                .width('100%')
                .margin({ top: 2 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.backupEnabled })
              .id('backup_enabled_toggle')
              .onChange((isOn: boolean) => {
                this.backupEnabled = isOn;
              })
          }
          .width('100%')
          .margin({ top: 6, bottom: 8 })
          .alignItems(VerticalAlign.Center)

          if (this.backupEnabled) {
            Text('备用 Provider（' + labelForKind(this.backupKind) + '）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#374151')
              .width('100%')
              .margin({ top: 2, bottom: 8 })
            ProviderKindSelector({
              slot: 'backup',
              selectedKind: this.backupKind,
              onPick: (kind: string) => {
                this.onPickBackupKind(kind);
              }
            })
            ConfigField({
              label: '名称',
              value: this.backupName,
              fieldId: 'provider_backup_name',
              isSecret: false,
              onValueChange: (v: string) => {
                this.backupName = v;
              }
            })
            Column() {
              Text('模型（预置下拉，可手填自定义）')
                .fontSize(12)
                .fontColor('#6B7280')
                .width('100%')
                .margin({ bottom: 4 })
              Select(this.backupOptions)
                .id('provider_backup_model_select')
                .selected(this.backupModelIndex)
                .value(this.backupModel)
                .width('100%')
                .height(38)
                .font({ size: 13 })
                .backgroundColor('#F9FAFB')
                .onSelect((index: number, value: string) => {
                  this.onBackupModelSelect(index);
                })
            }
            .width('100%')
            .margin({ bottom: 10 })
            ConfigField({
              label: '模型名（自定义…时手填）',
              value: this.backupModel,
              fieldId: 'provider_backup_model',
              isSecret: false,
              onValueChange: (v: string) => {
                this.onBackupModelInput(v);
              }
            })
            ConfigField({
              label: 'API Key',
              value: this.backupKey,
              fieldId: 'provider_backup_key',
              isSecret: true,
              onValueChange: (v: string) => {
                this.backupKey = v;
              }
            })
            ConfigField({
              label: 'Endpoint',
              value: this.backupEndpoint,
              fieldId: 'provider_backup_endpoint',
              isSecret: false,
              onValueChange: (v: string) => {
                this.backupEndpoint = v;
              }
            })
            Text(hintForKind(this.backupKind))
              .id('provider_backup_hint')
              .fontSize(10)
              .fontColor('#8A8F98')
              .width('100%')
              .margin({ bottom: 10 })
          }

          Row() {
            Blank()
            Button(this.saving ? '保存中…' : '保存设置')
              .id('save_settings_btn')
              .height(40)
              .fontSize(14)
              .fontColor('#FFFFFF')
              .backgroundColor('#1A73E8')
              .enabled(!this.saving)
              .onClick(() => {
                this.onSave();
              })
          }
          .width('100%')

          Divider().margin({ top: 16, bottom: 16 })

          this.SectionTitle('导出 / 导入数据（JSON）',
            '可读可编辑，适合人手动搬运、跨设备/跨机器；导入按 Schema 校验，可合并或覆盖',
            'json_section_title')
          Row({ space: 8 }) {
            this.ActionButton('导出 JSON', 'json_export_btn', true, () => {
              this.onExportJson();
            })
            this.ActionButton('导入（合并）', 'json_import_merge_btn', false, () => {
              this.doImportJson('merge');
            })
            this.ActionButton('导入（覆盖）', 'json_import_replace_btn', false, () => {
              this.doImportJson('replace');
            })
          }
          .width('100%')

          Text(this.jsonStatus.length > 0 ? this.jsonStatus : '尚未操作')
            .id('json_status_text')
            .fontSize(11)
            .fontColor('#4B5563')
            .width('100%')
            .margin({ top: 8 })

          Divider().margin({ top: 16, bottom: 16 })

          this.SectionTitle('整库备份 / 恢复（快照）',
            '原样完整恢复，适合同版本灾备；恢复会覆盖当前数据，需二次确认',
            'snapshot_section_title')
          Row({ space: 8 }) {
            this.ActionButton('备份快照', 'snapshot_export_btn', true, () => {
              this.onExportSnapshot();
            })
            this.ActionButton('恢复快照', 'snapshot_restore_btn', false, () => {
              this.confirmRestore();
            })
          }
          .width('100%')

          Text(this.snapshotStatus.length > 0 ? this.snapshotStatus : '尚未操作')
            .id('snapshot_status_text')
            .fontSize(11)
            .fontColor('#4B5563')
            .width('100%')
            .margin({ top: 8 })

          Divider().margin({ top: 16, bottom: 16 })

          Row() {
            Column() {
              Text('演示模式（使用应用沙箱文件）')
                .fontSize(13)
                .fontColor('#374151')
                .width('100%')
              Text('开启后不弹系统文件选择器，导出/导入都在应用沙箱内完成，便于模拟器演示')
                .fontSize(10)
                .fontColor('#8A8F98')
                .width('100%')
                .margin({ top: 2 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.mockMode })
              .id('mock_toggle')
              .onChange((isOn: boolean) => {
                this.onToggleMock(isOn);
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.mockMode ? '演示文件目录：' + getLastSavedPath() : '')
            .fontSize(10)
            .fontColor('#9CA3AF')
            .width('100%')
            .margin({ top: 6, bottom: 24 })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .id('settings_page')
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFF')
  }
}
