/*
 * ProviderPresets.ets —— 厂商预设纯逻辑（零 Kit 依赖，供设置页与单测复用）
 * 职责：
 *  1) 4 个厂商（glm / qwen / deepseek / custom）的预设 name / endpoint / 模型列表 / 默认模型 / 提示文案；
 *  2) detectProviderKind：按 endpoint 域名 -> name 关键字 -> name='custom' -> 兜底，识别旧配置属于哪个厂商；
 *  3) seedForKind：切换厂商时自动填充的值；resolveModelChoice：模型下拉当前项（-1 类语义用 index 表达）。
 * 说明：模型名迭代快，预置列表只作快捷项，UI 始终允许手填（自定义…）。
 * 注意：不预置已下线的 deepseek-chat / deepseek-reasoner。
 */

export const KIND_GLM: string = 'glm';
export const KIND_QWEN: string = 'qwen';
export const KIND_DEEPSEEK: string = 'deepseek';
export const KIND_CUSTOM: string = 'custom';

export const CUSTOM_OPTION_LABEL: string = '自定义…';

export interface ProviderPreset {
  kind: string;
  label: string;
  name: string;
  endpoint: string;
  defaultModel: string;
  models: string[];
  hint: string;
}

export interface ProviderSeed {
  name: string;
  endpoint: string;
  model: string;
  hint: string;
}

export const GLM_PRESET: ProviderPreset = {
  kind: KIND_GLM,
  label: '智谱 GLM',
  name: 'glm',
  endpoint: 'https://open.bigmodel.cn/api/paas/v4/chat/completions',
  defaultModel: 'glm-4.7-flash',
  models: ['glm-4.7-flash', 'glm-4-flash-250414', 'glm-4-plus'],
  hint: '智谱 GLM：实名即可使用免费模型，国内直连；模型名以官方控制台为准。'
};

export const QWEN_PRESET: ProviderPreset = {
  kind: KIND_QWEN,
  label: '通义千问',
  name: 'qwen',
  endpoint: 'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
  defaultModel: 'qwen-flash',
  models: ['qwen-flash', 'qwen-plus', 'qwen-max', 'qwen-turbo'],
  hint: '通义千问：DashScope 兼容模式，按量计费，新用户有免费额度；模型名以官方控制台为准。'
};

export const DEEPSEEK_PRESET: ProviderPreset = {
  kind: KIND_DEEPSEEK,
  label: 'DeepSeek',
  name: 'deepseek',
  endpoint: 'https://api.deepseek.com/chat/completions',
  defaultModel: 'deepseek-flash',
  models: ['deepseek-flash', 'deepseek-v4-pro'],
  hint: 'DeepSeek：按量付费、无免费额度；余额不足会返回 402，请及时充值；模型名以官方控制台为准。'
};

export const CUSTOM_PRESET: ProviderPreset = {
  kind: KIND_CUSTOM,
  label: '自定义',
  name: 'custom',
  endpoint: '',
  defaultModel: '',
  models: [],
  hint: '自定义：任意 OpenAI 兼容端点；模型名按服务商文档填写。'
};

export function allPresets(): ProviderPreset[] {
  const list: ProviderPreset[] = [GLM_PRESET, QWEN_PRESET, DEEPSEEK_PRESET, CUSTOM_PRESET];
  return list;
}

export function presetForKind(kind: string): ProviderPreset {
  if (kind === KIND_QWEN) {
    return QWEN_PRESET;
  }
  if (kind === KIND_DEEPSEEK) {
    return DEEPSEEK_PRESET;
  }
  if (kind === KIND_CUSTOM) {
    return CUSTOM_PRESET;
  }
  return GLM_PRESET;
}

export function modelsForKind(kind: string): string[] {
  return presetForKind(kind).models;
}

export function defaultModelForKind(kind: string): string {
  return presetForKind(kind).defaultModel;
}

export function hintForKind(kind: string): string {
  return presetForKind(kind).hint;
}

export function labelForKind(kind: string): string {
  return presetForKind(kind).label;
}

/** 切换厂商时自动填充该槽位的 name / endpoint / 默认模型 / 提示。API Key 由调用方清空。 */
export function seedForKind(kind: string): ProviderSeed {
  const p: ProviderPreset = presetForKind(kind);
  const seed: ProviderSeed = {
    name: p.name,
    endpoint: p.endpoint,
    model: p.defaultModel,
    hint: p.hint
  };
  return seed;
}

function endpointContains(endpoint: string, needle: string): boolean {
  return endpoint.indexOf(needle) >= 0;
}

function endpointKind(endpoint: string): string {
  const ep: string = endpoint.toLowerCase();
  if (endpointContains(ep, 'bigmodel.cn') || endpointContains(ep, 'bigmodel')) {
    return KIND_GLM;
  }
  if (endpointContains(ep, 'dashscope.aliyuncs.com') || endpointContains(ep, 'dashscope')) {
    return KIND_QWEN;
  }
  if (endpointContains(ep, 'api.deepseek.com') || endpointContains(ep, 'deepseek.com') ||
    endpointContains(ep, 'deepseek')) {
    return KIND_DEEPSEEK;
  }
  return '';
}

function nameKind(name: string): string {
  const n: string = name.toLowerCase().trim();
  if (n.length === 0) {
    return '';
  }
  if (n === KIND_CUSTOM) {
    return KIND_CUSTOM;
  }
  if (n.indexOf('glm') >= 0 || n.indexOf('zhipu') >= 0 || n.indexOf('bigmodel') >= 0) {
    return KIND_GLM;
  }
  if (n.indexOf('qwen') >= 0 || n.indexOf('dashscope') >= 0) {
    return KIND_QWEN;
  }
  if (n.indexOf('deepseek') >= 0) {
    return KIND_DEEPSEEK;
  }
  return '';
}

/**
 * 旧配置厂商识别：域名（兼容 /v1 变体与带路径写法）-> name 关键字 -> name='custom'
 * -> endpoint 非空但未知判定为自定义 -> 全空回退 fallbackKind（主 GLM / 备 Qwen）。
 */
export function detectProviderKind(name: string, endpoint: string, fallbackKind: string): string {
  const safeName: string = name !== undefined && name !== null ? name : '';
  const safeEndpoint: string = endpoint !== undefined && endpoint !== null ? endpoint : '';
  const byEndpoint: string = endpointKind(safeEndpoint);
  if (byEndpoint.length > 0) {
    return byEndpoint;
  }
  const byName: string = nameKind(safeName);
  if (byName.length > 0) {
    return byName;
  }
  if (safeEndpoint.trim().length > 0) {
    return KIND_CUSTOM;
  }
  if (safeName.trim().length > 0) {
    return KIND_CUSTOM;
  }
  return presetForKind(fallbackKind).kind;
}

/**
 * 模型下拉当前选中 index（对应 modelsForKind 的顺序）：
 *  - 模型为空：预置列表存在返回 0（默认模型），自定义厂商返回 0；
 *  - 命中预置：返回该下标；
 *  - 未命中预置（手填/旧配置）：返回 models.length，即「自定义…」项的位置。
 */
export function resolveModelChoice(kind: string, model: string): number {
  const models: string[] = modelsForKind(kind);
  const m: string = model !== undefined && model !== null ? model.trim() : '';
  if (m.length > 0) {
    for (let i = 0; i < models.length; i++) {
      if (models[i] === m) {
        return i;
      }
    }
    return models.length;
  }
  return 0;
}

/** 模型是否为自定义（不在预置列表、且非空）。 */
export function isCustomModel(kind: string, model: string): boolean {
  const models: string[] = modelsForKind(kind);
  const m: string = model !== undefined && model !== null ? model.trim() : '';
  if (m.length === 0) {
    return false;
  }
  for (let i = 0; i < models.length; i++) {
    if (models[i] === m) {
      return false;
    }
  }
  return true;
}

/** 下拉选项文案：预置模型 + 末尾「自定义…」；自定义厂商只有「自定义…」。 */
export function modelOptionLabels(kind: string): string[] {
  const models: string[] = modelsForKind(kind);
  const labels: string[] = [];
  for (let i = 0; i < models.length; i++) {
    labels.push(models[i]);
  }
  labels.push(CUSTOM_OPTION_LABEL);
  return labels;
}
