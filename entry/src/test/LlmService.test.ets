/*
 * LlmService 阶段2 v2 单测：主 GLM / 备 Qwen，错误分类重试，可注入退避，8 秒总超时。
 * 用例 ID 与 A7 追溯见各 it 名称；全部使用假 HTTP 客户端，不发起真实网络请求。
 */

import { describe, it, expect } from '@ohos/hypium';
import {
  extractSchedule,
  stripCodeFence,
  resolveEndpoint,
  resolveModel,
  backoffDelayMs,
  LlmConfig,
  LlmProviderConfig,
  LlmDeps,
  LlmPolicy,
  DEFAULT_LLM_POLICY,
  LlmHttpClient,
  LlmHttpRequest,
  LlmHttpResponse,
  REQUEST_TIMEOUT_MS,
  TOTAL_TIMEOUT_MS,
  MAX_RETRIES,
  BACKOFF_SCHEDULE_MS,
  TEMPERATURE,
  TOP_P,
  MAX_TOKENS,
  MIN_TOKENS,
  MAX_TOKENS_LIMIT,
  FALLBACK_MESSAGE,
  NO_KEY_MESSAGE
} from '../main/ets/common/LlmService';

interface FakeReply {
  mode: string;
  statusCode: number;
  body: string;
  delayMs: number;
}

interface ParsedMessage {
  role?: string;
  content?: string;
}

interface ParsedBody {
  model?: string;
  messages?: ParsedMessage[];
  temperature?: number;
  top_p?: number;
  max_tokens?: number;
  response_format?: Record<string, Object>;
  stream?: boolean;
}

class FakeHttpClient implements LlmHttpClient {
  requests: LlmHttpRequest[] = [];
  private replies: FakeReply[] = [];

  enqueue(fake: FakeReply): void {
    this.replies.push(fake);
  }

  remaining(): number {
    return this.replies.length;
  }

  async send(request: LlmHttpRequest): Promise<LlmHttpResponse> {
    this.requests.push(request);
    if (this.replies.length === 0) {
      throw new Error('fake client out of replies');
    }
    const fake = this.replies.shift();
    if (fake === undefined) {
      throw new Error('fake client out of replies');
    }
    if (fake.mode === 'throw') {
      throw new Error('simulated network timeout');
    }
    if (fake.mode === 'slow') {
      await new Promise<void>((resolve: () => void) => {
        setTimeout(resolve, fake.delayMs);
      });
    }
    const response: LlmHttpResponse = { statusCode: fake.statusCode, body: fake.body };
    return response;
  }
}

function okReply(body: string): FakeReply {
  const fake: FakeReply = { mode: 'ok', statusCode: 200, body: body, delayMs: 0 };
  return fake;
}

function emptyContentReply(): FakeReply {
  return okReply(envelope(''));
}

function failReply(statusCode: number): FakeReply {
  const fake: FakeReply = { mode: 'ok', statusCode: statusCode, body: '{"error":"boom"}', delayMs: 0 };
  return fake;
}

function throwReply(): FakeReply {
  const fake: FakeReply = { mode: 'throw', statusCode: 0, body: '', delayMs: 0 };
  return fake;
}

function slowReply(delayMs: number): FakeReply {
  const fake: FakeReply = {
    mode: 'slow',
    statusCode: 200,
    body: envelope(extractionContent('任务', '慢请求', null, null, null, '低', 0.5)),
    delayMs: delayMs
  };
  return fake;
}

function envelope(content: string): string {
  const message: Record<string, Object> = { 'role': 'assistant', 'content': content };
  const choice: Record<string, Object> = { 'message': message, 'finish_reason': 'stop' };
  const root: Record<string, Object> = { 'choices': [choice] as Object[] };
  return JSON.stringify(root);
}

function extractionContent(type: string, title: string, start: string | null, end: string | null,
  location: string | null, priority: string, confidence: number): string {
  const s = start === null ? 'null' : '"' + start + '"';
  const e = end === null ? 'null' : '"' + end + '"';
  const l = location === null ? 'null' : '"' + location + '"';
  return '{"version":2,"items":[{"type":"' + type + '","title":"' + title + '","startTime":' + s +
    ',"endTime":' + e + ',"location":' + l + ',"priority":"' + priority + '","confidence":' + confidence +
    '}],"warnings":[]}';
}

function provider(name: string, model: string, apiKey: string, endpoint: string): LlmProviderConfig {
  const p: LlmProviderConfig = { name: name, model: model, apiKey: apiKey, endpoint: endpoint };
  return p;
}

function makeConfig(primaryKey: string, backupKey: string): LlmConfig {
  const cfg: LlmConfig = {
    active: 'primary',
    primary: provider('glm', 'glm-4.7-flash', primaryKey,
      'https://open.bigmodel.cn/api/paas/v4/chat/completions'),
    backup: provider('qwen', 'qwen-flash', backupKey,
      'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions')
  };
  return cfg;
}

class SleepRecorder {
  delays: number[] = [];

  fn = (ms: number): Promise<void> => {
    this.delays.push(ms);
    return Promise.resolve();
  };
}

function makeDeps(fake: FakeHttpClient, cfg: LlmConfig, recorder: SleepRecorder): LlmDeps {
  const deps: LlmDeps = {
    httpClient: fake,
    config: cfg,
    sleepFn: recorder.fn,
    totalTimeoutMs: TOTAL_TIMEOUT_MS
  };
  return deps;
}

function parseBody(request: LlmHttpRequest): ParsedBody {
  return JSON.parse(request.body) as ParsedBody;
}

function messageCount(request: LlmHttpRequest): number {
  const body = parseBody(request);
  const messages = body.messages;
  if (messages === undefined) {
    return 0;
  }
  return messages.length;
}

function containsRepair(request: LlmHttpRequest): boolean {
  return request.body.indexOf('上一次输出不符合') >= 0;
}

const BAD_STRUCTURE: string =
  '{"version":2,"items":[{"type":"meeting","title":"x","startTime":null,' +
  '"endTime":null,"location":null,"priority":"高","confidence":0.5}],"warnings":[]}';

export default function llmServiceTest() {
  describe('LlmServiceStage2V2', () => {

    it('S2-TC01_success_parse_and_validate', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope(extractionContent('会议', '项目周会', '2026-12-17T15:00',
        '2026-12-17T16:30', '3号会议室', '中', 0.95))));
      const r = await extractSchedule('明天下午3点在3号会议室开项目周会',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(r.items.length).assertEqual(1);
      expect(r.items[0].title).assertEqual('项目周会');
      expect(fake.requests.length).assertEqual(1);
      expect(recorder.delays.length).assertEqual(0);
    });

    it('S2-TC02_markdown_fence_stripped', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      const inner = extractionContent('任务', '写季度报告', null, null, null, '高', 0.8);
      fake.enqueue(okReply(envelope('```json\n' + inner + '\n```')));
      const r = await extractSchedule('写季度报告',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(r.items[0].priority).assertEqual('高');
      expect(fake.requests.length).assertEqual(1);
    });

    it('S2-TC03_empty_content_repair_retry_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(emptyContentReply());
      fake.enqueue(okReply(envelope(extractionContent('提醒', '吃药', null, null, null, '中', 0.7))));
      const r = await extractSchedule('提醒我吃药',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(containsRepair(fake.requests[1])).assertTrue();
      expect(messageCount(fake.requests[1])).assertEqual(3);
    });

    it('S2-TC04_empty_content_twice_then_backup_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(emptyContentReply());
      fake.enqueue(emptyContentReply());
      fake.enqueue(okReply(envelope(extractionContent('任务', '交周报', null, null, null, '中', 0.7))));
      const r = await extractSchedule('交周报',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(3);
      expect(fake.requests[2].url).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(fake.requests[2].headers['Authorization']).assertEqual('Bearer key-backup');
    });

    it('S2-TC05_json_parse_fail_retry_with_repair_then_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope('这不是 JSON')));
      fake.enqueue(okReply(envelope(extractionContent('活动', '团建', '2026-12-20T10:00',
        '2026-12-20T12:00', null, '低', 0.6))));
      const r = await extractSchedule('周六团建',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(containsRepair(fake.requests[1])).assertTrue();
    });

    it('S2-TC06_validation_fail_retry_with_repair', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope(BAD_STRUCTURE)));
      fake.enqueue(okReply(envelope(extractionContent('任务', '读书', null, null, null, '低', 0.6))));
      const r = await extractSchedule('读书',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(containsRepair(fake.requests[1])).assertTrue();
    });

    it('S2-TC07_parse_fail_twice_then_backup_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope('oops-1')));
      fake.enqueue(okReply(envelope('oops-2')));
      fake.enqueue(okReply(envelope(extractionContent('活动', '看展', null, null, null, '低', 0.6))));
      const r = await extractSchedule('看展',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(3);
      expect(fake.requests[2].url).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(containsRepair(fake.requests[2])).assertFalse();
    });

    it('S2-TC08_network_error_backoff_500_1000_then_backup', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      fake.enqueue(okReply(envelope(extractionContent('会议', '晨会', '2026-12-18T09:00',
        '2026-12-18T09:30', null, '中', 0.8))));
      const r = await extractSchedule('明早9点晨会',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(4);
      expect(recorder.delays.length).assertEqual(2);
      expect(recorder.delays[0]).assertEqual(500);
      expect(recorder.delays[1]).assertEqual(1000);
    });

    it('S2-TC09_http_429_retry_with_backoff_then_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(429));
      fake.enqueue(failReply(429));
      fake.enqueue(okReply(envelope(extractionContent('任务', '修 bug', null, null, null, '高', 0.9))));
      const r = await extractSchedule('修 bug',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(3);
      expect(recorder.delays[0]).assertEqual(500);
      expect(recorder.delays[1]).assertEqual(1000);
    });

    it('S2-TC10_http_503_retry_exhausted_then_backup_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(503));
      fake.enqueue(failReply(503));
      fake.enqueue(failReply(503));
      fake.enqueue(okReply(envelope(extractionContent('会议', '周会', '2026-12-18T10:00',
        '2026-12-18T11:00', null, '中', 0.8))));
      const r = await extractSchedule('周会',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(4);
      expect(fake.requests[3].url).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
    });

    it('S2-TC11_http_401_no_retry_switch_backup', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(401));
      fake.enqueue(okReply(envelope(extractionContent('任务', '交材料', null, null, null, '中', 0.7))));
      const r = await extractSchedule('交材料',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(recorder.delays.length).assertEqual(0);
      expect(fake.requests[1].url).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
    });

    it('S2-TC12_http_400_no_retry_switch_backup', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(400));
      fake.enqueue(okReply(envelope(extractionContent('提醒', '还书', null, null, null, '低', 0.6))));
      const r = await extractSchedule('还书',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(recorder.delays.length).assertEqual(0);
    });

    it('S2-TC13_all_providers_fail_fallback_keeps_input', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      const text = '明天开会';
      const r = await extractSchedule(text,
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(FALLBACK_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(fake.requests.length).assertEqual(6);
      expect(recorder.delays.length).assertEqual(4);
    });

    it('S2-TC14_missing_api_key_no_spin', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      const text = '明天开会';
      const r = await extractSchedule(text,
        makeDeps(fake, makeConfig('', ''), recorder));
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(NO_KEY_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(fake.requests.length).assertEqual(0);
      expect(recorder.delays.length).assertEqual(0);
    });

    it('S2-TC15_total_timeout_protection_8s_configurable', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(slowReply(3000));
      const deps = makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder);
      deps.totalTimeoutMs = 60;
      const text = '一条很慢的请求';
      const started = Date.now();
      const r = await extractSchedule(text, deps);
      const elapsed = Date.now() - started;
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(FALLBACK_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(elapsed < 1500).assertTrue();
      expect(TOTAL_TIMEOUT_MS).assertEqual(8000);
    });

    it('S2-TC16_endpoint_default_mapping_glm_qwen', 0, () => {
      expect(resolveEndpoint('glm', '')).assertEqual(
        'https://open.bigmodel.cn/api/paas/v4/chat/completions');
      expect(resolveEndpoint('zhipu', '')).assertEqual(
        'https://open.bigmodel.cn/api/paas/v4/chat/completions');
      expect(resolveEndpoint('qwen', '')).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(resolveEndpoint('dashscope', '')).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(resolveEndpoint('custom', 'https://my.host/v1/chat/completions')).assertEqual(
        'https://my.host/v1/chat/completions');
      expect(resolveModel('glm', '')).assertEqual('glm-4.7-flash');
      expect(resolveModel('qwen', '')).assertEqual('qwen-flash');
    });

    it('S2-TC17_request_params_and_bearer_from_config', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope(extractionContent('任务', '看书', null, null, null, '低', 0.5))));
      await extractSchedule('看书',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      const req = fake.requests[0];
      const body = parseBody(req);
      expect(req.headers['Authorization']).assertEqual('Bearer key-primary');
      expect(req.headers['Content-Type']).assertEqual('application/json');
      expect(req.connectTimeout).assertEqual(8000);
      expect(req.readTimeout).assertEqual(8000);
      expect(REQUEST_TIMEOUT_MS).assertEqual(8000);
      expect(TEMPERATURE).assertEqual(0.1);
      expect(TOP_P).assertEqual(0.95);
      expect(MAX_TOKENS >= MIN_TOKENS).assertTrue();
      expect(MAX_TOKENS <= MAX_TOKENS_LIMIT).assertTrue();
      expect(body.temperature).assertEqual(TEMPERATURE);
      expect(body.top_p).assertEqual(TOP_P);
      expect(body.max_tokens).assertEqual(MAX_TOKENS);
      expect(body.model).assertEqual('glm-4.7-flash');
      expect(body.stream).assertFalse();
      const format = body.response_format;
      expect(format !== undefined).assertTrue();
      if (format !== undefined) {
        expect(format['type'] as string).assertEqual('json_object');
      }
      const messages = body.messages;
      expect(messages !== undefined).assertTrue();
      if (messages !== undefined) {
        expect(messages[0].role).assertEqual('system');
        expect((messages[0].content as string).indexOf('json') >= 0 ||
          (messages[0].content as string).indexOf('JSON') >= 0).assertTrue();
      }
    });

    it('S2-TC18_backoff_schedule_500_1000_2000_and_max_retries', 0, () => {
      expect(BACKOFF_SCHEDULE_MS.length).assertEqual(3);
      expect(backoffDelayMs(0)).assertEqual(500);
      expect(backoffDelayMs(1)).assertEqual(1000);
      expect(backoffDelayMs(2)).assertEqual(2000);
      expect(MAX_RETRIES).assertEqual(2);
    });

    it('S2-TC19_A7_2_golden_meeting_extracted', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope(extractionContent('会议', '项目周会', '2026-12-17T15:00',
        '2026-12-17T16:30', '3号会议室', '中', 0.95))));
      const r = await extractSchedule('明天下午3点在3号会议室开项目周会，大概一个半小时',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(r.items[0].type).assertEqual('会议');
      expect(r.items[0].title).assertEqual('项目周会');
      expect(r.items[0].startTime).assertEqual('2026-12-17T15:00');
      expect(r.items[0].endTime).assertEqual('2026-12-17T16:30');
      expect(r.items[0].location).assertEqual('3号会议室');
    });

    it('S2-TC20_A7_3_golden_task_high_priority', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope(extractionContent('任务', '季度报告', '2026-12-19T23:59',
        null, null, '高', 0.9))));
      const r = await extractSchedule('周五前把季度报告交了，挺急的',
        makeDeps(fake, makeConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(r.items[0].type).assertEqual('任务');
      expect(r.items[0].priority).assertEqual('高');
    });

    it('S2-TC21_primary_no_key_backup_has_key_uses_backup', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(okReply(envelope(extractionContent('任务', '交报告', null, null, null, '高', 0.8))));
      const r = await extractSchedule('交报告',
        makeDeps(fake, makeConfig('', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(1);
      expect(fake.requests[0].url).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(fake.requests[0].body.indexOf('qwen-flash') >= 0).assertTrue();
    });

    it('S2-TC22_strip_code_fence_variants', 0, () => {
      expect(stripCodeFence('```json\n{"a":1}\n```')).assertEqual('{"a":1}');
      expect(stripCodeFence('```\n{"a":2}\n```')).assertEqual('{"a":2}');
      expect(stripCodeFence('  {"a":3}  ')).assertEqual('{"a":3}');
    });

    it('S2-TC23_v3_custom_policy_changes_request_params', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('会议', '周会', null, null, null, '中', 0.9))));
      const recorder = new SleepRecorder();
      const custom: LlmPolicy = {
        requestTimeoutMs: 3000,
        totalTimeoutMs: 8000,
        maxRetries: 2,
        backoffScheduleMs: [10, 20, 40],
        temperature: 0.2,
        topP: 0.7,
        maxTokens: 512,
        responseFormatType: 'json_object'
      };
      const deps: LlmDeps = makeDeps(fake, makeConfig('key-primary', ''), recorder);
      deps.policy = custom;
      const r = await extractSchedule('开周会', deps);
      expect(r.ok).assertTrue();
      const body = parseBody(fake.requests[0]);
      expect(body.temperature).assertEqual(0.2);
      expect(body.top_p).assertEqual(0.7);
      expect(body.max_tokens).assertEqual(512);
      expect(fake.requests[0].connectTimeout).assertEqual(3000);
    });

    it('S2-TC24_v3_backoff_uses_custom_schedule', 0, () => {
      const custom: LlmPolicy = {
        requestTimeoutMs: 8000,
        totalTimeoutMs: 8000,
        maxRetries: 2,
        backoffScheduleMs: [10, 20, 40],
        temperature: 0.1,
        topP: 0.95,
        maxTokens: 1024,
        responseFormatType: 'json_object'
      };
      expect(backoffDelayMs(0, custom)).assertEqual(10);
      expect(backoffDelayMs(1, custom)).assertEqual(20);
      expect(backoffDelayMs(2, custom)).assertEqual(40);
      expect(backoffDelayMs(9, custom)).assertEqual(40);
      expect(backoffDelayMs(0)).assertEqual(BACKOFF_SCHEDULE_MS[0]);
      expect(DEFAULT_LLM_POLICY.maxRetries).assertEqual(MAX_RETRIES);
    });
  });
}
