import { describe, it, expect } from '@ohos/hypium';
import {
  extractSchedule,
  stripCodeFence,
  resolveEndpoint,
  LlmConfig,
  LlmProviderConfig,
  LlmDeps,
  LlmHttpClient,
  LlmHttpRequest,
  LlmHttpResponse,
  REQUEST_TIMEOUT_MS,
  FALLBACK_MESSAGE,
  NO_KEY_MESSAGE
} from '../main/ets/common/LlmService';

interface FakeReply {
  mode: string;
  statusCode: number;
  body: string;
}

interface ParsedBody {
  model?: string;
  messages?: Record<string, Object>[];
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
    const response: LlmHttpResponse = { statusCode: fake.statusCode, body: fake.body };
    return response;
  }
}

function okReply(body: string): FakeReply {
  const fake: FakeReply = { mode: 'ok', statusCode: 200, body: body };
  return fake;
}

function failReply(statusCode: number): FakeReply {
  const fake: FakeReply = { mode: 'ok', statusCode: statusCode, body: '{"error":"boom"}' };
  return fake;
}

function throwReply(): FakeReply {
  const fake: FakeReply = { mode: 'throw', statusCode: 0, body: '' };
  return fake;
}

function envelope(content: string): string {
  const message: Record<string, Object> = { 'role': 'assistant', 'content': content };
  const choice: Record<string, Object> = { 'message': message };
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

function provider(name: string, apiKey: string, endpoint: string): LlmProviderConfig {
  const p: LlmProviderConfig = { name: name, model: 'test-model', apiKey: apiKey, endpoint: endpoint };
  return p;
}

function makeConfig(primaryKey: string, backupKey: string): LlmConfig {
  const cfg: LlmConfig = {
    active: 'primary',
    primary: provider('openai', primaryKey, 'https://primary.example/v1/chat/completions'),
    backup: provider('deepseek', backupKey, 'https://backup.example/v1/chat/completions')
  };
  return cfg;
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

export default function llmServiceTest() {
  describe('LlmServiceTest', () => {
    it('S2-TC01_success_extract_and_validate', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('会议', '项目周会', '2026-12-18T15:00',
        '2026-12-18T16:00', '3号会议室', '中', 0.9))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('明天下午3点开会', deps);
      expect(r.ok).assertTrue();
      expect(r.items.length).assertEqual(1);
      expect(r.items[0].title).assertEqual('项目周会');
      expect(fake.requests.length).assertEqual(1);
    });

    it('S2-TC02_markdown_fence_stripped', 0, async () => {
      const fake = new FakeHttpClient();
      const inner = extractionContent('任务', '写季度报告', null, null, null, '高', 0.8);
      fake.enqueue(okReply(envelope('```json\n' + inner + '\n```')));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('写季度报告', deps);
      expect(r.ok).assertTrue();
      expect(r.items[0].priority).assertEqual('高');
      expect(fake.requests.length).assertEqual(1);
    });

    it('S2-TC03_json_parse_fail_retry_with_repair_then_success', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope('这不是 JSON')));
      fake.enqueue(okReply(envelope(extractionContent('提醒', '吃药', null, null, null, '中', 0.7))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('提醒我吃药', deps);
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(containsRepair(fake.requests[1])).assertTrue();
      expect(messageCount(fake.requests[1])).assertEqual(3);
    });

    it('S2-TC04_parse_fail_twice_then_backup_success', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope('oops-1')));
      fake.enqueue(okReply(envelope('oops-2')));
      fake.enqueue(okReply(envelope(extractionContent('活动', '团建', '2026-12-20T10:00',
        '2026-12-20T12:00', null, '低', 0.6))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('周六团建', deps);
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(3);
      expect(fake.requests[2].url).assertEqual('https://backup.example/v1/chat/completions');
      expect(fake.requests[2].headers['Authorization']).assertEqual('Bearer sk-backup');
    });

    it('S2-TC05_validation_fail_retry_then_backup_fail_fallback', 0, async () => {
      const fake = new FakeHttpClient();
      const bad = '{"version":2,"items":[{"type":"meeting","title":"x","startTime":null,' +
        '"endTime":null,"location":null,"priority":"高","confidence":0.5}],"warnings":[]}';
      fake.enqueue(okReply(envelope(bad)));
      fake.enqueue(okReply(envelope(bad)));
      fake.enqueue(okReply(envelope(bad)));
      fake.enqueue(okReply(envelope(bad)));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const text = '随便一句';
      const r = await extractSchedule(text, deps);
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(FALLBACK_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(fake.requests.length).assertEqual(4);
      expect(containsRepair(fake.requests[1])).assertTrue();
      expect(containsRepair(fake.requests[3])).assertTrue();
    });

    it('S2-TC06_all_providers_http_500_fallback', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      fake.enqueue(failReply(500));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const text = '明天开会';
      const r = await extractSchedule(text, deps);
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(FALLBACK_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(fake.requests.length).assertEqual(4);
    });

    it('S2-TC07_missing_api_key_no_retry', 0, async () => {
      const fake = new FakeHttpClient();
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('', '') };
      const text = '明天开会';
      const r = await extractSchedule(text, deps);
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(NO_KEY_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(fake.requests.length).assertEqual(0);
    });

    it('S2-TC08_primary_no_key_backup_has_key_uses_backup', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('任务', '交报告', null, null, null, '高', 0.8))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('', 'sk-backup') };
      const r = await extractSchedule('交报告', deps);
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(1);
      expect(fake.requests[0].url).assertEqual('https://backup.example/v1/chat/completions');
    });

    it('S2-TC09_timeout_8s_configured', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('任务', '看书', null, null, null, '低', 0.5))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      await extractSchedule('看书', deps);
      expect(REQUEST_TIMEOUT_MS).assertEqual(8000);
      expect(fake.requests[0].connectTimeout).assertEqual(8000);
      expect(fake.requests[0].readTimeout).assertEqual(8000);
    });

    it('S2-TC10_request_params_and_bearer_header', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('任务', '看书', null, null, null, '低', 0.5))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      await extractSchedule('看书', deps);
      const req = fake.requests[0];
      const body = parseBody(req);
      expect(req.headers['Authorization']).assertEqual('Bearer sk-primary');
      expect(req.headers['Content-Type']).assertEqual('application/json');
      expect(body.temperature).assertEqual(0.1);
      expect(body.top_p).assertEqual(1);
      expect(body.max_tokens).assertEqual(800);
      expect((body.max_tokens as number) >= 600).assertTrue();
      const format = body.response_format;
      expect(format !== undefined).assertTrue();
      if (format !== undefined) {
        expect(format['type'] as string).assertEqual('json_object');
      }
      expect(body.stream).assertFalse();
      expect(body.model).assertEqual('test-model');
    });

    it('S2-TC11_endpoint_default_mapping', 0, () => {
      expect(resolveEndpoint('deepseek', '')).assertEqual('https://api.deepseek.com/chat/completions');
      expect(resolveEndpoint('OpenAI', '')).assertEqual('https://api.openai.com/v1/chat/completions');
      expect(resolveEndpoint('qwen', '')).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(resolveEndpoint('kimi', '')).assertEqual('https://api.moonshot.cn/v1/chat/completions');
      expect(resolveEndpoint('custom', 'https://my.host/v1/chat/completions')).assertEqual(
        'https://my.host/v1/chat/completions');
    });

    it('S2-TC12_strip_code_fence_variants', 0, () => {
      expect(stripCodeFence('```json\n{"a":1}\n```')).assertEqual('{"a":1}');
      expect(stripCodeFence('```\n{"a":2}\n```')).assertEqual('{"a":2}');
      expect(stripCodeFence('  {"a":3}  ')).assertEqual('{"a":3}');
    });

    it('S2-TC13_a7_2_golden_meeting_extracted', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('会议', '项目周会', '2026-12-17T15:00',
        '2026-12-17T16:30', '3号会议室', '中', 0.95))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('明天下午3点在3号会议室开项目周会，大概一个半小时', deps);
      expect(r.ok).assertTrue();
      expect(r.items[0].type).assertEqual('会议');
      expect(r.items[0].title).assertEqual('项目周会');
      expect(r.items[0].startTime).assertEqual('2026-12-17T15:00');
      expect(r.items[0].endTime).assertEqual('2026-12-17T16:30');
      expect(r.items[0].location).assertEqual('3号会议室');
    });

    it('S2-TC14_a7_3_golden_task_high_priority', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('任务', '季度报告', '2026-12-19T23:59',
        null, null, '高', 0.9))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('周五前把季度报告交了，挺急的', deps);
      expect(r.ok).assertTrue();
      expect(r.items[0].type).assertEqual('任务');
      expect(r.items[0].priority).assertEqual('高');
    });

    it('S2-TC15_active_backup_tried_first', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(okReply(envelope(extractionContent('提醒', '交水电费', null, null, null, '中', 0.7))));
      const cfg = makeConfig('sk-primary', 'sk-backup');
      cfg.active = 'backup';
      const deps: LlmDeps = { httpClient: fake, config: cfg };
      const r = await extractSchedule('提醒交水电费', deps);
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(1);
      expect(fake.requests[0].url).assertEqual('https://backup.example/v1/chat/completions');
    });

    it('S2-TC16_a7_7_network_timeout_fallback_keeps_input', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const text = '明天下午3点开会';
      const r = await extractSchedule(text, deps);
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(FALLBACK_MESSAGE);
      expect(r.inputText).assertEqual(text);
      expect(fake.requests.length).assertEqual(4);
    });

    it('S2-TC17_http_error_then_backup_success', 0, async () => {
      const fake = new FakeHttpClient();
      fake.enqueue(failReply(503));
      fake.enqueue(failReply(503));
      fake.enqueue(okReply(envelope(extractionContent('会议', '周会', '2026-12-18T10:00',
        '2026-12-18T11:00', null, '中', 0.8))));
      const deps: LlmDeps = { httpClient: fake, config: makeConfig('sk-primary', 'sk-backup') };
      const r = await extractSchedule('周会', deps);
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(3);
      expect(fake.requests[2].url).assertEqual('https://backup.example/v1/chat/completions');
    });
  });
}
