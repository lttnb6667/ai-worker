/*
 * LlmConfigBridge.ets —— 将 Config.ets 的 preferences 配置桥接为 LlmService 的依赖。
 * 作用：LlmService 核心不 import 任何 Kit；真实运行由 App 启动时调用 wireLlmDefaults() 注入。
 * 技术选型：主 GLM（bigmodel.cn/glm-4.7-flash）、备 Qwen（DashScope/qwen-flash）。
 * 安全：apiKey 只在此处从 preferences 读出并放入请求头，绝不打印。
 */

import { getConfig, AgentConfig, ProviderConfig } from './Config';
import {
  LlmConfig,
  LlmProviderConfig,
  LlmDeps,
  setDefaultDeps,
  resolveEndpoint,
  resolveModel,
  TOTAL_TIMEOUT_MS,
  DEFAULT_PRIMARY_NAME,
  DEFAULT_PRIMARY_MODEL,
  DEFAULT_BACKUP_NAME,
  DEFAULT_BACKUP_MODEL
} from './LlmService';
import { NodeHttpClient } from './HttpNodeClient';

function mapProvider(src: ProviderConfig, fallbackName: string, fallbackModel: string): LlmProviderConfig {
  const name: string = src.name.length > 0 ? src.name : fallbackName;
  const out: LlmProviderConfig = {
    name: name,
    model: resolveModel(name, src.model),
    apiKey: src.apiKey,
    endpoint: resolveEndpoint(name, src.endpoint)
  };
  return out;
}

function emptyProvider(): LlmProviderConfig {
  const out: LlmProviderConfig = { name: '', model: '', apiKey: '', endpoint: '' };
  return out;
}

/**
 * 配置 -> LlmService 依赖。导出以便单测直接验证。
 * backupEnabled=false 时备用槽位必须全空（不能走 mapProvider 的默认兜底，
 * 否则空 backup 会被填成默认 qwen，主失败仍会发起备用请求）。
 */
export function mapConfig(src: AgentConfig): LlmConfig {
  const backup: LlmProviderConfig = src.backupEnabled === false
    ? emptyProvider()
    : mapProvider(src.backup, DEFAULT_BACKUP_NAME, DEFAULT_BACKUP_MODEL);
  const cfg: LlmConfig = {
    active: src.active,
    primary: mapProvider(src.primary, DEFAULT_PRIMARY_NAME, DEFAULT_PRIMARY_MODEL),
    backup: backup
  };
  return cfg;
}

export async function wireLlmDefaults(): Promise<void> {
  const cfg = await getConfig();
  const deps: LlmDeps = {
    httpClient: new NodeHttpClient(),
    config: mapConfig(cfg),
    totalTimeoutMs: TOTAL_TIMEOUT_MS
  };
  setDefaultDeps(deps);
}
