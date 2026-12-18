/*
 * LlmService.ets —— 云端 LLM 抽取服务（纯逻辑核心，零 HarmonyOS Kit 依赖，便于主机侧单测注入假 HTTP 客户端）
 * 链路：
 *   SYSTEM_PROMPT + userPrompt(now,text) -> HTTP POST -> choices[0].message.content
 *   -> 去 Markdown 围栏 -> JSON.parse -> validateExtraction -> ScheduleItemDraft[]
 * 失败策略：
 *   同 provider 首次失败 -> 追加 REPAIR_TEMPLATE 重试 1 次 -> 仍失败切备用 provider -> 全失败降级
 * 安全约束：
 *   1) apiKey 只从注入的 LlmConfig 读取，绝不写入日志或错误信息；
 *   2) 请求头 Authorization: Bearer <apiKey>，日志中不输出该头。
 * 说明：真实网络实现见 HttpNodeClient.ets（@kit.NetworkKit），配置桥接见 LlmConfigBridge.ets。
 */

import { SYSTEM_PROMPT, userPrompt, validateExtraction, ExtractionItem } from './prompt';

export const PROMPT_VERSION: string = 'v2.0.0';
export const REQUEST_TIMEOUT_MS: number = 8000;
export const FALLBACK_MESSAGE: string = '网络/服务暂不可用，请稍后重试';
export const NO_KEY_MESSAGE: string = '未配置 API Key，请先在设置页填写';
export const NOT_WIRED_MESSAGE: string = 'LLM 服务未初始化，请先注入 HTTP 客户端与配置';

export const TEMPERATURE: number = 0.1;
export const TOP_P: number = 1;
export const MAX_TOKENS: number = 800;

export const REPAIR_TEMPLATE: string =
  '上一次输出不符合 v2 结构要求。请严格只返回一个 JSON 对象，不要 Markdown 代码围栏或任何解释文字：' +
  '顶层恰好包含 version、items、warnings 三个键，version 必须等于 2；' +
  'items 每个元素恰好包含 7 个字段 type、title、startTime、endTime、location、priority、confidence；' +
  'type 仅限 会议/任务/提醒/活动，priority 仅限 高/中/低，' +
  '时间格式必须为 YYYY-MM-DDTHH:mm 或 null，title 长度 1-20，confidence 取值 0-1。';

/* ---------- 业务模型 ---------- */

export interface ScheduleItemDraft {
  type: string;
  title: string;
  startTime: string | null;
  endTime: string | null;
  location: string | null;
  priority: string;
  confidence: number;
}

export interface ExtractionResult {
  ok: boolean;
  items: ScheduleItemDraft[];
  raw?: string;
  message?: string;
  inputText: string;
}

/* ---------- 可注入依赖 ---------- */

export interface LlmProviderConfig {
  name: string;
  model: string;
  apiKey: string;
  endpoint: string;
}

export interface LlmConfig {
  active: string;
  primary: LlmProviderConfig;
  backup: LlmProviderConfig;
}

export interface LlmHttpRequest {
  url: string;
  headers: Record<string, string>;
  body: string;
  connectTimeout: number;
  readTimeout: number;
}

export interface LlmHttpResponse {
  statusCode: number;
  body: string;
}

export interface LlmHttpClient {
  send(request: LlmHttpRequest): Promise<LlmHttpResponse>;
}

export interface LlmDeps {
  httpClient: LlmHttpClient;
  config: LlmConfig;
}

/* ---------- 协议模型（外部 JSON 一律先落到命名模型再使用） ---------- */

interface ChatMessage {
  role: string;
  content: string;
}

interface ResponseFormat {
  type: string;
}

interface ChatRequestBody {
  model: string;
  messages: ChatMessage[];
  temperature: number;
  top_p: number;
  max_tokens: number;
  response_format: ResponseFormat;
  stream: boolean;
}

interface ChatChoiceMessage {
  content?: string;
}

interface ChatChoice {
  message?: ChatChoiceMessage;
}

interface ChatCompletionEnvelope {
  choices?: ChatChoice[];
}

interface ExtractionPayload {
  items: ExtractionItem[];
}

interface AttemptOutcome {
  kind: string;
  items: ScheduleItemDraft[];
  raw: string;
  reason: string;
}

/* ---------- 默认依赖注册（App 侧在启动时注入真实实现） ---------- */

let defaultDeps: LlmDeps | null = null;

export function setDefaultDeps(deps: LlmDeps): void {
  defaultDeps = deps;
}

export function clearDefaultDeps(): void {
  defaultDeps = null;
}

/* ---------- 工具函数（导出以便单测直接验证） ---------- */

function pad2(n: number): string {
  return n < 10 ? '0' + n : '' + n;
}

export function formatLocalDateTime(d: Date): string {
  return d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) +
    'T' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
}

/**
 * endpoint 为空时按 provider 名称给 OpenAI 兼容默认地址。
 */
export function resolveEndpoint(providerName: string, endpoint: string): string {
  if (endpoint.length > 0) {
    return endpoint;
  }
  const name = providerName.toLowerCase();
  if (name.indexOf('deepseek') >= 0) {
    return 'https://api.deepseek.com/chat/completions';
  }
  if (name.indexOf('qwen') >= 0 || name.indexOf('dashscope') >= 0) {
    return 'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions';
  }
  if (name.indexOf('moonshot') >= 0 || name.indexOf('kimi') >= 0) {
    return 'https://api.moonshot.cn/v1/chat/completions';
  }
  if (name.indexOf('glm') >= 0 || name.indexOf('zhipu') >= 0) {
    return 'https://open.bigmodel.cn/api/paas/v4/chat/completions';
  }
  return 'https://api.openai.com/v1/chat/completions';
}

/**
 * 剥离 ```json ... ``` 或 ``` ... ``` 围栏；无围栏时仅 trim。
 */
export function stripCodeFence(text: string): string {
  let s = text.trim();
  if (s.length >= 3 && s.substring(0, 3) === '```') {
    const firstNewline = s.indexOf('\n');
    if (firstNewline >= 0) {
      s = s.substring(firstNewline + 1);
    } else {
      s = s.substring(3);
    }
    const trimmed = s.trim();
    if (trimmed.length >= 3 && trimmed.substring(trimmed.length - 3) === '```') {
      s = trimmed.substring(0, trimmed.length - 3);
    }
  }
  return s.trim();
}

function buildMessages(text: string, now: string, repair: boolean): ChatMessage[] {
  const messages: ChatMessage[] = [];
  const sys: ChatMessage = { role: 'system', content: SYSTEM_PROMPT };
  const user: ChatMessage = { role: 'user', content: userPrompt(now, text) };
  messages.push(sys);
  messages.push(user);
  if (repair) {
    const fix: ChatMessage = { role: 'user', content: REPAIR_TEMPLATE };
    messages.push(fix);
  }
  return messages;
}

function buildRequest(cfg: LlmProviderConfig, text: string, now: string, repair: boolean): LlmHttpRequest {
  const model: string = cfg.model.length > 0 ? cfg.model : 'gpt-4o-mini';
  const format: ResponseFormat = { type: 'json_object' };
  const body: ChatRequestBody = {
    model: model,
    messages: buildMessages(text, now, repair),
    temperature: TEMPERATURE,
    top_p: TOP_P,
    max_tokens: MAX_TOKENS,
    response_format: format,
    stream: false
  };
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer ' + cfg.apiKey
  };
  const request: LlmHttpRequest = {
    url: resolveEndpoint(cfg.name, cfg.endpoint),
    headers: headers,
    body: JSON.stringify(body),
    connectTimeout: REQUEST_TIMEOUT_MS,
    readTimeout: REQUEST_TIMEOUT_MS
  };
  return request;
}

function extractContent(body: string): string | null {
  let parsed: ChatCompletionEnvelope | null = null;
  try {
    parsed = JSON.parse(body) as ChatCompletionEnvelope;
  } catch (e) {
    return null;
  }
  if (parsed === null) {
    return null;
  }
  const choices = parsed.choices;
  if (choices === undefined || !Array.isArray(choices) || choices.length === 0) {
    return null;
  }
  const message = choices[0].message;
  if (message === undefined || message === null) {
    return null;
  }
  const content = message.content;
  if (content === undefined || content === null || content.length === 0) {
    return null;
  }
  return content;
}

function toDrafts(payload: ExtractionPayload): ScheduleItemDraft[] {
  const drafts: ScheduleItemDraft[] = [];
  const items = payload.items;
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    const draft: ScheduleItemDraft = {
      type: it.type,
      title: it.title,
      startTime: it.startTime,
      endTime: it.endTime,
      location: it.location,
      priority: it.priority,
      confidence: it.confidence
    };
    drafts.push(draft);
  }
  return drafts;
}

function emptyOutcome(kind: string, reason: string, raw: string): AttemptOutcome {
  const outcome: AttemptOutcome = { kind: kind, items: [], raw: raw, reason: reason };
  return outcome;
}

/**
 * 对单个 provider 执行「首次 + 修复重试 1 次」。apiKey 为空时直接返回 no-key，不发起任何请求。
 */
async function tryProvider(client: LlmHttpClient, cfg: LlmProviderConfig, text: string,
  now: string): Promise<AttemptOutcome> {
  if (cfg.apiKey.length === 0) {
    return emptyOutcome('no-key', 'apiKey 为空', '');
  }
  let lastRaw: string = '';
  let lastReason: string = '';
  for (let attempt = 0; attempt < 2; attempt++) {
    const repair: boolean = attempt === 1;
    const request = buildRequest(cfg, text, now, repair);
    let response: LlmHttpResponse | null = null;
    try {
      response = await client.send(request);
    } catch (e) {
      lastReason = '网络请求异常或超时';
      continue;
    }
    if (response === null) {
      lastReason = '无响应';
      continue;
    }
    lastRaw = response.body;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      lastReason = 'HTTP 状态码 ' + response.statusCode;
      continue;
    }
    const content = extractContent(response.body);
    if (content === null) {
      lastReason = '响应缺少 choices[0].message.content';
      continue;
    }
    const jsonText = stripCodeFence(content);
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(jsonText) as Object;
    } catch (e) {
      lastReason = 'JSON 解析失败';
      continue;
    }
    if (parsed === null) {
      lastReason = 'JSON 解析结果为空';
      continue;
    }
    const verdict = validateExtraction(parsed);
    if (!verdict.ok) {
      lastReason = verdict.reason !== undefined ? verdict.reason : '校验失败';
      continue;
    }
    const outcome: AttemptOutcome = {
      kind: 'success',
      items: toDrafts(parsed as ExtractionPayload),
      raw: content,
      reason: ''
    };
    return outcome;
  }
  return emptyOutcome('failed', lastReason, lastRaw);
}

function providerOrder(config: LlmConfig): LlmProviderConfig[] {
  if (config.active === 'backup') {
    return [config.backup, config.primary];
  }
  return [config.primary, config.backup];
}

/**
 * 抽取入口。deps 未传时使用 setDefaultDeps 注入的实现。
 */
export async function extractSchedule(inputText: string, deps?: LlmDeps): Promise<ExtractionResult> {
  const resolved: LlmDeps | null = deps !== undefined ? deps : defaultDeps;
  if (resolved === null) {
    const notWired: ExtractionResult = { ok: false, items: [], message: NOT_WIRED_MESSAGE, inputText: inputText };
    return notWired;
  }
  const client = resolved.httpClient;
  const order = providerOrder(resolved.config);
  const now: string = formatLocalDateTime(new Date());

  let attemptedWithKey: boolean = false;
  let lastRaw: string = '';

  for (let i = 0; i < order.length; i++) {
    const outcome = await tryProvider(client, order[i], inputText, now);
    if (outcome.kind === 'success') {
      const okResult: ExtractionResult = {
        ok: true,
        items: outcome.items,
        raw: outcome.raw,
        inputText: inputText
      };
      return okResult;
    }
    if (outcome.kind === 'no-key') {
      continue;
    }
    attemptedWithKey = true;
    if (outcome.raw.length > 0) {
      lastRaw = outcome.raw;
    }
  }

  const message: string = attemptedWithKey ? FALLBACK_MESSAGE : NO_KEY_MESSAGE;
  const failed: ExtractionResult = {
    ok: false,
    items: [],
    message: message,
    inputText: inputText
  };
  if (lastRaw.length > 0) {
    failed.raw = lastRaw;
  }
  return failed;
}

/**
 * 供上层诊断使用：返回最近一次失败原因（不含 apiKey）。
 */
export function summarizeFailure(result: ExtractionResult): string {
  if (result.ok) {
    return 'ok';
  }
  return result.message !== undefined ? result.message : 'unknown';
}
