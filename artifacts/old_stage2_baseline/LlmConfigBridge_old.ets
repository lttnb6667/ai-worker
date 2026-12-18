/*
 * LlmConfigBridge.ets —— 将 Config.ets 的 preferences 配置桥接为 LlmService 的依赖。
 * 作用：LlmService 核心不 import 任何 Kit；真实运行由 App 启动时调用 wireLlmDefaults() 注入。
 * 安全：apiKey 只在此处从 preferences 读出并放入请求头，绝不打印。
 */

import { getConfig, AgentConfig, ProviderConfig } from './Config';
import { LlmConfig, LlmProviderConfig, LlmDeps, setDefaultDeps } from './LlmService';
import { NodeHttpClient } from './HttpNodeClient';

function mapProvider(src: ProviderConfig): LlmProviderConfig {
  const out: LlmProviderConfig = {
    name: src.name,
    model: src.model,
    apiKey: src.apiKey,
    endpoint: src.endpoint
  };
  return out;
}

function mapConfig(src: AgentConfig): LlmConfig {
  const out: LlmConfig = {
    active: src.active,
    primary: mapProvider(src.primary),
    backup: mapProvider(src.backup)
  };
  return out;
}

export async function wireLlmDefaults(): Promise<void> {
  const cfg = await getConfig();
  const deps: LlmDeps = {
    httpClient: new NodeHttpClient(),
    config: mapConfig(cfg)
  };
  setDefaultDeps(deps);
}
