/*
 * LlmService.ets —— 云端 LLM 抽取服务（纯逻辑核心，零 HarmonyOS Kit 依赖，便于单测注入假 HTTP 客户端）
 * 版本：融合 v3 = 13:24 调研版生产级重试机制 + 集中式 LlmPolicy 策略配置（参数收敛，可整体注入）
 * 链路：SYSTEM_PROMPT + userPrompt(now,text) -> HTTP POST -> choices[0].message.content
 *      -> 去 Markdown 围栏 -> JSON.parse -> validateExtraction -> ScheduleItemDraft[]
 * Provider：主 GLM（bigmodel.cn，glm-4.7-flash）/ 备 Qwen（DashScope，qwen-flash），均走 OpenAI 兼容协议。
 * 重试：
 *   网络异常、HTTP 429/5xx -> 同 provider 最多重试 2 次，指数退避 500/1000/2000ms（可注入 sleepFn）
 *   HTTP 400/401/403/404/422 -> 不重试，直接判失败并切备用 provider
 *   空 content / JSON 解析失败 / 校验失败 -> 追加 REPAIR_TEMPLATE 重试 1 次，仍失败切备用
 *   整链路另有 8 秒总超时保护（Promise.race），超时返回降级文案并保留输入
 * 安全：
 *   apiKey 只从注入的 LlmConfig 读取，绝不写入日志、错误信息或返回值。
 */

import { SYSTEM_PROMPT, userPrompt, validateExtraction, ExtractionItem } from './prompt';

export const PROMPT_VERSION: string = 'v2.0.0';

/* ---------- 集中式策略配置（融合 v3：参数集中 + 生产级重试机制） ---------- */

/**
 * 把散落的重试/退避/超时/请求参数收敛为单一策略对象。
 * 通过 deps.policy 注入可整体替换；未注入时用 DEFAULT_LLM_POLICY，行为与 v2 完全一致。
 */
export interface LlmPolicy {
  requestTimeoutMs: number;
  totalTimeoutMs: number;
  maxRetries: number;
  backoffScheduleMs: number[];
  temperature: number;
  topP: number;
  maxTokens: number;
  responseFormatType: string;
}

export const DEFAULT_LLM_POLICY: LlmPolicy = {
  requestTimeoutMs: 8000,
  totalTimeoutMs: 8000,
  maxRetries: 2,
  backoffScheduleMs: [500, 1000, 2000],
  temperature: 0.1,
  topP: 0.95,
  maxTokens: 1024,
  responseFormatType: 'json_object'
};

/* 以下导出常量从 DEFAULT_LLM_POLICY 派生，保持 v2 的外部接口与单测兼容 */
export const REQUEST_TIMEOUT_MS: number = DEFAULT_LLM_POLICY.requestTimeoutMs;
export const TOTAL_TIMEOUT_MS: number = DEFAULT_LLM_POLICY.totalTimeoutMs;
export const MAX_RETRIES: number = DEFAULT_LLM_POLICY.maxRetries;
export const BACKOFF_SCHEDULE_MS: number[] = DEFAULT_LLM_POLICY.backoffScheduleMs;
export const TEMPERATURE: number = DEFAULT_LLM_POLICY.temperature;
export const TOP_P: number = DEFAULT_LLM_POLICY.topP;
export const MAX_TOKENS: number = DEFAULT_LLM_POLICY.maxTokens;
export const MIN_TOKENS: number = 512;
export const MAX_TOKENS_LIMIT: number = 1024;

/* ---------- 默认 Provider（技术选型既定结论） ---------- */

export const DEFAULT_PRIMARY_NAME: string = 'glm';
export const DEFAULT_PRIMARY_MODEL: string = 'glm-4.7-flash';
export const DEFAULT_PRIMARY_ENDPOINT: string = 'https://open.bigmodel.cn/api/paas/v4/chat/completions';

export const DEFAULT_BACKUP_NAME: string = 'qwen';
export const DEFAULT_BACKUP_MODEL: string = 'qwen-flash';
export const DEFAULT_BACKUP_ENDPOINT: string =
  'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions';

export const DEFAULT_DEEPSEEK_NAME: string = 'deepseek';
export const DEFAULT_DEEPSEEK_MODEL: string = 'deepseek-flash';
export const DEFAULT_DEEPSEEK_ENDPOINT: string = 'https://api.deepseek.com/chat/completions';

/* ---------- 返回文案 ---------- */

export const FALLBACK_MESSAGE: string = '网络/服务暂不可用，请稍后重试';
export const NO_KEY_MESSAGE: string = '未配置 API Key，请先在设置页填写';
export const NOT_WIRED_MESSAGE: string = 'LLM 服务未初始化，请先注入 HTTP 客户端与配置';
export const TIMEOUT_MESSAGE: string = FALLBACK_MESSAGE;
export const INSUFFICIENT_BALANCE_MESSAGE: string = '模型服务余额不足，请检查账户或切换 Provider';

export const REPAIR_TEMPLATE: string =
  '上一次输出不符合 v2 结构要求。请严格只返回一个 JSON 对象（json），不要 Markdown 代码围栏或任何解释文字：' +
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
  /** 退避延迟函数，可注入；默认真实等待。单测注入空实现以避免真实等待。 */
  sleepFn?: (ms: number) => Promise<void>;
  /** 整链路总超时（毫秒），默认 8000；可注入更小值以便单测。优先级高于 policy.totalTimeoutMs。 */
  totalTimeoutMs?: number;
  /** 集中式策略；注入后整体覆盖默认重试/退避/请求参数。 */
  policy?: LlmPolicy;
}

/* ---------- 协议模型（外部 JSON 一律先落到命名模型） ---------- */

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

/* ---------- 默认依赖注册（App 侧启动时注入真实实现） ---------- */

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
 * 第 retryIndex 次重试前的退避时长：0->500, 1->1000, 2->2000，超出取末位。
 */
export function backoffDelayMs(retryIndex: number, policy?: LlmPolicy): number {
  const schedule: number[] = policy !== undefined ? policy.backoffScheduleMs : BACKOFF_SCHEDULE_MS;
  if (schedule.length === 0) {
    return 0;
  }
  if (retryIndex < 0) {
    return schedule[0];
  }
  if (retryIndex >= schedule.length) {
    return schedule[schedule.length - 1];
  }
  return schedule[retryIndex];
}

function defaultSleep(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => {
    setTimeout(resolve, ms);
  });
}

/**
 * endpoint 为空时按 provider 名称给 OpenAI 兼容默认地址。
 * 默认主 glm / 备 qwen 的地址与技术选型既定结论一致。
 */
export function resolveEndpoint(providerName: string, endpoint: string): string {
  if (endpoint !== undefined && endpoint !== null && endpoint.length > 0) {
    return endpoint;
  }
  const name = providerName.toLowerCase();
  if (name.indexOf('qwen') >= 0 || name.indexOf('dashscope') >= 0) {
    return DEFAULT_BACKUP_ENDPOINT;
  }
  if (name.indexOf('glm') >= 0 || name.indexOf('zhipu') >= 0 || name.indexOf('bigmodel') >= 0) {
    return DEFAULT_PRIMARY_ENDPOINT;
  }
  if (name.indexOf('deepseek') >= 0) {
    return DEFAULT_DEEPSEEK_ENDPOINT;
  }
  if (name.indexOf('moonshot') >= 0 || name.indexOf('kimi') >= 0) {
    return 'https://api.moonshot.cn/v1/chat/completions';
  }
  return DEFAULT_PRIMARY_ENDPOINT;
}

/**
 * model 为空时按 provider 名称给默认模型。
 */
export function resolveModel(providerName: string, model: string): string {
  if (model !== undefined && model !== null && model.length > 0) {
    return model;
  }
  const name = providerName.toLowerCase();
  if (name.indexOf('qwen') >= 0 || name.indexOf('dashscope') >= 0) {
    return DEFAULT_BACKUP_MODEL;
  }
  if (name.indexOf('glm') >= 0 || name.indexOf('zhipu') >= 0 || name.indexOf('bigmodel') >= 0) {
    return DEFAULT_PRIMARY_MODEL;
  }
  if (name.indexOf('deepseek') >= 0) {
    return DEFAULT_DEEPSEEK_MODEL;
  }
  return DEFAULT_PRIMARY_MODEL;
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

/* ---------- 请求构造 ---------- */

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

function buildRequest(cfg: LlmProviderConfig, text: string, now: string, repair: boolean,
  policy: LlmPolicy): LlmHttpRequest {
  const model: string = resolveModel(cfg.name, cfg.model);
  const format: ResponseFormat = { type: policy.responseFormatType };
  const body: ChatRequestBody = {
    model: model,
    messages: buildMessages(text, now, repair),
    temperature: policy.temperature,
    top_p: policy.topP,
    max_tokens: policy.maxTokens,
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
    connectTimeout: policy.requestTimeoutMs,
    readTimeout: policy.requestTimeoutMs
  };
  return request;
}

/* ---------- 响应解析 ---------- */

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

/* ---------- 错误分类 ---------- */

function isRetryableStatus(code: number): boolean {
  return code === 429 || code >= 500;
}

/** 400/401/403/404/422 等客户端错误：不重试，直接切备用。 */
function isNonRetryableClientError(code: number): boolean {
  return code === 400 || code === 401 || code === 403 || code === 404 || code === 422;
}

/**
 * 单 provider 执行：
 *  - 网络异常 / 429 / 5xx：最多重试 MAX_RETRIES 次，退避 backoffDelayMs(0..)
 *  - 400/401/403/404/422：立即返回 fatal，不重试
 *  - 空 content / JSON 解析失败 / 校验失败：追加 REPAIR_TEMPLATE 重试 1 次
 */
async function tryProvider(client: LlmHttpClient, cfg: LlmProviderConfig, text: string, now: string,
  sleep: (ms: number) => Promise<void>, policy: LlmPolicy): Promise<AttemptOutcome> {
  const apiKey = cfg.apiKey !== undefined && cfg.apiKey !== null ? cfg.apiKey.trim() : '';
  if (apiKey.length === 0) {
    return emptyOutcome('no-key', 'apiKey 为空', '');
  }
  let retryIndex: number = 0;
  let repairUsed: boolean = false;
  let repairNext: boolean = false;
  let lastRaw: string = '';
  let lastReason: string = '';

  while (true) {
    const request = buildRequest(cfg, text, now, repairNext, policy);
    let response: LlmHttpResponse | null = null;
    let networkError: boolean = false;
    try {
      response = await client.send(request);
    } catch (e) {
      networkError = true;
    }

    if (networkError || response === null) {
      lastReason = '网络请求异常或超时';
      if (retryIndex < policy.maxRetries) {
        await sleep(backoffDelayMs(retryIndex, policy));
        retryIndex += 1;
        repairNext = false;
        continue;
      }
      return emptyOutcome('retryable-failed', lastReason, lastRaw);
    }

    const body: string = response.body !== undefined && response.body !== null ? response.body : '';
    const code: number = response.statusCode;
    if (code < 200 || code >= 300) {
      if (body.length > 0) {
        lastRaw = body;
      }
      lastReason = 'HTTP 状态码 ' + code;
      if (code === 402) {
        return emptyOutcome('insufficient-balance', 'HTTP 402 余额不足', lastRaw);
      }
      if (isNonRetryableClientError(code)) {
        return emptyOutcome('fatal', lastReason, lastRaw);
      }
      if (isRetryableStatus(code)) {
        if (retryIndex < policy.maxRetries) {
          await sleep(backoffDelayMs(retryIndex, policy));
          retryIndex += 1;
          repairNext = false;
          continue;
        }
        return emptyOutcome('retryable-failed', lastReason, lastRaw);
      }
      return emptyOutcome('fatal', lastReason, lastRaw);
    }

    if (body.length > 0) {
      lastRaw = body;
    }
    const content = extractContent(body);
    if (content === null) {
      lastReason = '响应 content 为空（finish_reason=stop）';
    } else {
      const jsonText = stripCodeFence(content);
      let parsed: Object | null = null;
      let parseOk: boolean = true;
      try {
        parsed = JSON.parse(jsonText) as Object;
      } catch (e) {
        parseOk = false;
      }
      if (!parseOk || parsed === null) {
        lastReason = 'JSON 解析失败';
      } else {
        const verdict = validateExtraction(parsed);
        if (verdict.ok) {
          const outcome: AttemptOutcome = {
            kind: 'success',
            items: toDrafts(parsed as ExtractionPayload),
            raw: content,
            reason: ''
          };
          return outcome;
        }
        lastReason = verdict.reason !== undefined ? verdict.reason : '校验失败';
      }
    }

    if (!repairUsed) {
      repairUsed = true;
      repairNext = true;
      continue;
    }
    return emptyOutcome('quality-failed', lastReason, lastRaw);
  }
}

function providerOrder(config: LlmConfig): LlmProviderConfig[] {
  if (config.active === 'backup') {
    return [config.backup, config.primary];
  }
  return [config.primary, config.backup];
}

/* ---------- 整链路总超时保护 ---------- */

function raceWithTimeout(work: Promise<ExtractionResult>, ms: number): Promise<ExtractionResult | null> {
  if (ms <= 0) {
    return work.then<ExtractionResult | null>((r: ExtractionResult) => r);
  }
  return new Promise<ExtractionResult | null>((resolve: (v: ExtractionResult | null) => void) => {
    let settled: boolean = false;
    const timer = setTimeout(() => {
      if (!settled) {
        settled = true;
        resolve(null);
      }
    }, ms);
    work.then((r: ExtractionResult) => {
      if (!settled) {
        settled = true;
        clearTimeout(timer);
        resolve(r);
      }
    }).catch((e: Error) => {
      if (!settled) {
        settled = true;
        clearTimeout(timer);
        resolve(null);
      }
    });
  });
}

/* ---------- 主链路 ---------- */

async function runChain(inputText: string, deps: LlmDeps, policy: LlmPolicy): Promise<ExtractionResult> {
  const order = providerOrder(deps.config);
  const now: string = formatLocalDateTime(new Date());
  const sleep: (ms: number) => Promise<void> =
    deps.sleepFn !== undefined ? deps.sleepFn : defaultSleep;

  let attemptedWithKey: boolean = false;
  let sawInsufficientBalance: boolean = false;
  let lastRaw: string = '';

  for (let i = 0; i < order.length; i++) {
    const outcome = await tryProvider(deps.httpClient, order[i], inputText, now, sleep, policy);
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
    if (outcome.kind === 'insufficient-balance') {
      sawInsufficientBalance = true;
    }
    if (outcome.raw.length > 0) {
      lastRaw = outcome.raw;
    }
  }

  let message: string = NO_KEY_MESSAGE;
  if (attemptedWithKey) {
    message = sawInsufficientBalance ? INSUFFICIENT_BALANCE_MESSAGE : FALLBACK_MESSAGE;
  }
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
 * 抽取入口。deps 未传时使用 setDefaultDeps 注入的实现。
 * 整链路 8 秒总超时；超时返回降级文案并原样保留 inputText。
 */
export async function extractSchedule(inputText: string, deps?: LlmDeps): Promise<ExtractionResult> {
  const resolved: LlmDeps | null = deps !== undefined ? deps : defaultDeps;
  if (resolved === null) {
    const notWired: ExtractionResult = { ok: false, items: [], message: NOT_WIRED_MESSAGE, inputText: inputText };
    return notWired;
  }
  const policy: LlmPolicy = resolved.policy !== undefined ? resolved.policy : DEFAULT_LLM_POLICY;
  const timeoutMs: number = resolved.totalTimeoutMs !== undefined
    ? resolved.totalTimeoutMs
    : policy.totalTimeoutMs;
  const raced = await raceWithTimeout(runChain(inputText, resolved, policy), timeoutMs);
  if (raced === null) {
    const timedOut: ExtractionResult = {
      ok: false,
      items: [],
      message: TIMEOUT_MESSAGE,
      inputText: inputText
    };
    return timedOut;
  }
  return raced;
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
