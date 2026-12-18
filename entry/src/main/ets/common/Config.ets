/*
 * Config.ets —— 使用 preferences 持久化主/备 ProviderConfig 与 AgentConfig
 * 依赖：@kit.ArkData（preferences）
 * 安全约束：apiKey 仅经 preferences 读写，任何日志路径不得输出该字段。
 */

import { preferences } from '@kit.ArkData';

export interface ProviderConfig {
  name: string;
  model: string;
  apiKey: string;
  endpoint: string;
}

export interface AgentConfig {
  active: 'primary' | 'backup';
  primary: ProviderConfig;
  backup: ProviderConfig;
  timeoutMs: number;
  /** 是否启用备用 Provider（关闭后主 Provider 失败不再切备用；默认开启） */
  backupEnabled: boolean;
}

const PREF_NAME: string = 'agent_config';

const KEY_ACTIVE: string = 'active';
const KEY_PRIMARY_NAME: string = 'primary.name';
const KEY_PRIMARY_MODEL: string = 'primary.model';
const KEY_PRIMARY_APIKEY: string = 'primary.apiKey';
const KEY_PRIMARY_ENDPOINT: string = 'primary.endpoint';
const KEY_BACKUP_NAME: string = 'backup.name';
const KEY_BACKUP_MODEL: string = 'backup.model';
const KEY_BACKUP_APIKEY: string = 'backup.apiKey';
const KEY_BACKUP_ENDPOINT: string = 'backup.endpoint';
const KEY_TIMEOUT: string = 'timeoutMs';
const KEY_BACKUP_ENABLED: string = 'backupEnabled';

const DEFAULT_TIMEOUT_MS: number = 20000;

let store: preferences.Preferences | null = null;

function emptyProvider(): ProviderConfig {
  return { name: '', model: '', apiKey: '', endpoint: '' };
}

function defaultConfig(): AgentConfig {
  return {
    active: 'primary',
    primary: emptyProvider(),
    backup: emptyProvider(),
    timeoutMs: DEFAULT_TIMEOUT_MS,
    backupEnabled: true
  };
}

export async function initConfig(context: Context): Promise<void> {
  if (store !== null) {
    return;
  }
  const options: preferences.Options = { name: PREF_NAME };
  store = await preferences.getPreferences(context, options);
}

export async function getConfig(): Promise<AgentConfig> {
  if (store === null) {
    return defaultConfig();
  }
  const s = store;
  const activeRaw = await s.get(KEY_ACTIVE, 'primary');
  const active: 'primary' | 'backup' = (activeRaw as string) === 'backup' ? 'backup' : 'primary';

  const primary: ProviderConfig = {
    name: await s.get(KEY_PRIMARY_NAME, '') as string,
    model: await s.get(KEY_PRIMARY_MODEL, '') as string,
    apiKey: await s.get(KEY_PRIMARY_APIKEY, '') as string,
    endpoint: await s.get(KEY_PRIMARY_ENDPOINT, '') as string
  };
  const backup: ProviderConfig = {
    name: await s.get(KEY_BACKUP_NAME, '') as string,
    model: await s.get(KEY_BACKUP_MODEL, '') as string,
    apiKey: await s.get(KEY_BACKUP_APIKEY, '') as string,
    endpoint: await s.get(KEY_BACKUP_ENDPOINT, '') as string
  };
  const timeoutRaw = await s.get(KEY_TIMEOUT, DEFAULT_TIMEOUT_MS);
  let timeoutMs: number = DEFAULT_TIMEOUT_MS;
  if (typeof timeoutRaw === 'number') {
    timeoutMs = timeoutRaw as number;
  } else if (typeof timeoutRaw === 'string') {
    const parsed = parseInt(timeoutRaw as string, 10);
    if (!Number.isNaN(parsed)) {
      timeoutMs = parsed;
    }
  }

  const backupEnabledRaw = await s.get(KEY_BACKUP_ENABLED, true);
  let backupEnabled: boolean = true;
  if (typeof backupEnabledRaw === 'boolean') {
    backupEnabled = backupEnabledRaw as boolean;
  } else if (typeof backupEnabledRaw === 'string') {
    backupEnabled = (backupEnabledRaw as string) !== 'false';
  } else if (typeof backupEnabledRaw === 'number') {
    backupEnabled = (backupEnabledRaw as number) !== 0;
  }

  const cfg: AgentConfig = {
    active: active,
    primary: primary,
    backup: backup,
    timeoutMs: timeoutMs,
    backupEnabled: backupEnabled
  };
  return cfg;
}

export async function saveConfig(cfg: AgentConfig): Promise<void> {
  if (store === null) {
    throw new Error('配置未初始化，请先调用 initConfig(context)');
  }
  const s = store;
  await s.put(KEY_ACTIVE, cfg.active);
  await s.put(KEY_PRIMARY_NAME, cfg.primary.name);
  await s.put(KEY_PRIMARY_MODEL, cfg.primary.model);
  await s.put(KEY_PRIMARY_APIKEY, cfg.primary.apiKey);
  await s.put(KEY_PRIMARY_ENDPOINT, cfg.primary.endpoint);
  await s.put(KEY_BACKUP_NAME, cfg.backup.name);
  await s.put(KEY_BACKUP_MODEL, cfg.backup.model);
  await s.put(KEY_BACKUP_APIKEY, cfg.backup.apiKey);
  await s.put(KEY_BACKUP_ENDPOINT, cfg.backup.endpoint);
  await s.put(KEY_TIMEOUT, cfg.timeoutMs);
  await s.put(KEY_BACKUP_ENABLED, cfg.backupEnabled);
  await s.flush();
}

/**
 * 仅用于 UI 回显的脱敏。空串返回空串；过短返回 '****'；否则 'sk-***' + 末 4 位。
 */
export function maskApiKey(key: string): string {
  if (key.length === 0) {
    return '';
  }
  if (key.length < 8) {
    return '****';
  }
  return 'sk-***' + key.substring(key.length - 4);
}
