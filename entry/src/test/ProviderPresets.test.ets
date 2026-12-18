/*
 * ProviderPresets 阶段6 单测：厂商预设 / 旧配置识别 / 模型下拉项 / backupEnabled 映射 / 402 余额不足。
 * 用例 ID S6-TCxx，关联需求编号见各 it 注释；全部使用假 HTTP 客户端，不发起真实网络请求。
 */

import { describe, it, expect } from '@ohos/hypium';
import {
  KIND_GLM,
  KIND_QWEN,
  KIND_DEEPSEEK,
  KIND_CUSTOM,
  GLM_PRESET,
  QWEN_PRESET,
  DEEPSEEK_PRESET,
  CUSTOM_PRESET,
  CUSTOM_OPTION_LABEL,
  ProviderPreset,
  ProviderSeed,
  presetForKind,
  modelsForKind,
  defaultModelForKind,
  hintForKind,
  seedForKind,
  detectProviderKind,
  resolveModelChoice,
  isCustomModel,
  modelOptionLabels
} from '../main/ets/common/ProviderPresets';
import {
  extractSchedule,
  resolveModel,
  LlmConfig,
  LlmProviderConfig,
  LlmDeps,
  LlmHttpClient,
  LlmHttpRequest,
  LlmHttpResponse,
  FALLBACK_MESSAGE,
  INSUFFICIENT_BALANCE_MESSAGE
} from '../main/ets/common/LlmService';
import { mapConfig } from '../main/ets/common/LlmConfigBridge';
import { AgentConfig, ProviderConfig } from '../main/ets/common/Config';

interface FakeReply {
  mode: string;
  statusCode: number;
  body: string;
}

class FakeHttpClient implements LlmHttpClient {
  requests: LlmHttpRequest[] = [];
  private replies: FakeReply[] = [];

  enqueue(fake: FakeReply): void {
    this.replies.push(fake);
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
      throw new Error('simulated network error');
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
  const choice: Record<string, Object> = { 'message': message, 'finish_reason': 'stop' };
  const root: Record<string, Object> = { 'choices': [choice] as Object[] };
  return JSON.stringify(root);
}

function extractionContent(title: string): string {
  return '{"version":2,"items":[{"type":"任务","title":"' + title +
    '","startTime":null,"endTime":null,"location":null,"priority":"中","confidence":0.8}],"warnings":[]}';
}

function provider(name: string, model: string, apiKey: string, endpoint: string): LlmProviderConfig {
  const p: LlmProviderConfig = { name: name, model: model, apiKey: apiKey, endpoint: endpoint };
  return p;
}

function makeLlmConfig(primaryKey: string, backupKey: string): LlmConfig {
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
    totalTimeoutMs: 8000
  };
  return deps;
}

function configProvider(name: string, model: string, apiKey: string, endpoint: string): ProviderConfig {
  const p: ProviderConfig = { name: name, model: model, apiKey: apiKey, endpoint: endpoint };
  return p;
}

function makeAgentConfig(backupEnabled: boolean): AgentConfig {
  const cfg: AgentConfig = {
    active: 'primary',
    primary: configProvider('glm', 'glm-4.7-flash', 'key-primary',
      'https://open.bigmodel.cn/api/paas/v4/chat/completions'),
    backup: configProvider('qwen', 'qwen-flash', 'key-backup',
      'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions'),
    timeoutMs: 20000,
    backupEnabled: backupEnabled
  };
  return cfg;
}

export default function providerPresetsTest() {
  describe('ProviderPresetsStage6', () => {

    it('S6-TC01_glm_preset_values', 0, () => {
      const p: ProviderPreset = presetForKind(KIND_GLM);
      expect(p.name).assertEqual('glm');
      expect(p.endpoint).assertEqual('https://open.bigmodel.cn/api/paas/v4/chat/completions');
      expect(p.defaultModel).assertEqual('glm-4.7-flash');
      expect(p.models.length).assertEqual(3);
      expect(p.models[0]).assertEqual('glm-4.7-flash');
      expect(p.models.indexOf('glm-4-flash-250414') >= 0).assertTrue();
      expect(p.models.indexOf('glm-4-plus') >= 0).assertTrue();
      expect(hintForKind(KIND_GLM).length > 0).assertTrue();
      expect(GLM_PRESET.kind).assertEqual(KIND_GLM);
    });

    it('S6-TC02_qwen_preset_values', 0, () => {
      const p: ProviderPreset = presetForKind(KIND_QWEN);
      expect(p.name).assertEqual('qwen');
      expect(p.endpoint).assertEqual('https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
      expect(p.defaultModel).assertEqual('qwen-flash');
      expect(p.models.length).assertEqual(4);
      expect(p.models[0]).assertEqual('qwen-flash');
      expect(p.models.indexOf('qwen-plus') >= 0).assertTrue();
      expect(p.models.indexOf('qwen-max') >= 0).assertTrue();
      expect(p.models.indexOf('qwen-turbo') >= 0).assertTrue();
      expect(QWEN_PRESET.kind).assertEqual(KIND_QWEN);
    });

    it('S6-TC03_deepseek_preset_no_deprecated_models', 0, () => {
      const p: ProviderPreset = presetForKind(KIND_DEEPSEEK);
      expect(p.name).assertEqual('deepseek');
      expect(p.endpoint).assertEqual('https://api.deepseek.com/chat/completions');
      expect(p.defaultModel).assertEqual('deepseek-flash');
      expect(p.models.length).assertEqual(2);
      expect(p.models[0]).assertEqual('deepseek-flash');
      expect(p.models[1]).assertEqual('deepseek-v4-pro');
      expect(p.models.indexOf('deepseek-chat') < 0).assertTrue();
      expect(p.models.indexOf('deepseek-reasoner') < 0).assertTrue();
      expect(hintForKind(KIND_DEEPSEEK).indexOf('402') >= 0).assertTrue();
      expect(hintForKind(KIND_DEEPSEEK).indexOf('余额不足') >= 0).assertTrue();
      expect(hintForKind(KIND_DEEPSEEK).indexOf('无免费额度') >= 0).assertTrue();
      expect(DEEPSEEK_PRESET.kind).assertEqual(KIND_DEEPSEEK);
    });

    it('S6-TC04_custom_preset_values', 0, () => {
      const p: ProviderPreset = presetForKind(KIND_CUSTOM);
      expect(p.name).assertEqual('custom');
      expect(p.endpoint).assertEqual('');
      expect(p.models.length).assertEqual(0);
      expect(hintForKind(KIND_CUSTOM).indexOf('OpenAI 兼容') >= 0).assertTrue();
      expect(CUSTOM_PRESET.kind).assertEqual(KIND_CUSTOM);
    });

    it('S6-TC05_detect_by_endpoint_domain_variants', 0, () => {
      expect(detectProviderKind('xxx', 'https://open.bigmodel.cn/api/paas/v4/chat/completions',
        KIND_QWEN)).assertEqual(KIND_GLM);
      expect(detectProviderKind('xxx', 'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
        KIND_GLM)).assertEqual(KIND_QWEN);
      expect(detectProviderKind('xxx', 'https://api.deepseek.com/v1/chat/completions',
        KIND_GLM)).assertEqual(KIND_DEEPSEEK);
      expect(detectProviderKind('xxx', 'https://api.deepseek.com/chat/completions',
        KIND_GLM)).assertEqual(KIND_DEEPSEEK);
      expect(detectProviderKind('xxx', 'https://api.deepseek.com/v1', KIND_GLM)).assertEqual(KIND_DEEPSEEK);
    });

    it('S6-TC06_detect_by_name_keyword', 0, () => {
      expect(detectProviderKind('glm', '', KIND_QWEN)).assertEqual(KIND_GLM);
      expect(detectProviderKind('zhipu', '', KIND_QWEN)).assertEqual(KIND_GLM);
      expect(detectProviderKind('qwen', '', KIND_GLM)).assertEqual(KIND_QWEN);
      expect(detectProviderKind('dashscope', '', KIND_GLM)).assertEqual(KIND_QWEN);
      expect(detectProviderKind('deepseek', '', KIND_GLM)).assertEqual(KIND_DEEPSEEK);
      expect(detectProviderKind('DeepSeek-V4', '', KIND_GLM)).assertEqual(KIND_DEEPSEEK);
    });

    it('S6-TC07_detect_custom_and_unknown', 0, () => {
      expect(detectProviderKind('custom', 'https://my.host/v1/chat/completions', KIND_GLM))
        .assertEqual(KIND_CUSTOM);
      expect(detectProviderKind('custom', '', KIND_GLM)).assertEqual(KIND_CUSTOM);
      expect(detectProviderKind('my-provider', 'https://my.host/v1/chat/completions', KIND_GLM))
        .assertEqual(KIND_CUSTOM);
    });

    it('S6-TC08_detect_empty_config_fallback', 0, () => {
      expect(detectProviderKind('', '', KIND_GLM)).assertEqual(KIND_GLM);
      expect(detectProviderKind('', '', KIND_QWEN)).assertEqual(KIND_QWEN);
    });

    it('S6-TC09_seed_for_kind_autofill', 0, () => {
      const glm: ProviderSeed = seedForKind(KIND_GLM);
      expect(glm.name).assertEqual('glm');
      expect(glm.endpoint).assertEqual('https://open.bigmodel.cn/api/paas/v4/chat/completions');
      expect(glm.model).assertEqual('glm-4.7-flash');
      const qwen: ProviderSeed = seedForKind(KIND_QWEN);
      expect(qwen.name).assertEqual('qwen');
      expect(qwen.model).assertEqual('qwen-flash');
      const ds: ProviderSeed = seedForKind(KIND_DEEPSEEK);
      expect(ds.name).assertEqual('deepseek');
      expect(ds.endpoint.indexOf('api.deepseek.com') >= 0).assertTrue();
      expect(ds.model).assertEqual('deepseek-flash');
      expect(ds.hint.indexOf('402') >= 0).assertTrue();
      const custom: ProviderSeed = seedForKind(KIND_CUSTOM);
      expect(custom.name).assertEqual('custom');
      expect(custom.model).assertEqual('');
    });

    it('S6-TC10_model_choice_index_and_custom_keeps_value', 0, () => {
      expect(resolveModelChoice(KIND_GLM, 'glm-4.7-flash')).assertEqual(0);
      expect(resolveModelChoice(KIND_GLM, 'glm-4-plus')).assertEqual(2);
      expect(resolveModelChoice(KIND_QWEN, 'qwen-max')).assertEqual(2);
      expect(resolveModelChoice(KIND_DEEPSEEK, 'deepseek-v4-pro')).assertEqual(1);
      expect(resolveModelChoice(KIND_GLM, 'my-private-model')).assertEqual(3);
      expect(isCustomModel(KIND_GLM, 'my-private-model')).assertTrue();
      expect(isCustomModel(KIND_GLM, 'glm-4-plus')).assertFalse();
      expect(resolveModelChoice(KIND_GLM, '')).assertEqual(0);
      expect(resolveModelChoice(KIND_CUSTOM, 'any-model')).assertEqual(0);
      const labels: string[] = modelOptionLabels(KIND_DEEPSEEK);
      expect(labels.length).assertEqual(3);
      expect(labels[2]).assertEqual(CUSTOM_OPTION_LABEL);
      expect(modelsForKind(KIND_QWEN).length).assertEqual(4);
      expect(defaultModelForKind(KIND_DEEPSEEK)).assertEqual('deepseek-flash');
    });

    it('S6-TC11_resolve_model_deepseek_and_regression', 0, () => {
      expect(resolveModel(KIND_DEEPSEEK, '')).assertEqual('deepseek-flash');
      expect(resolveModel('DeepSeek', '')).assertEqual('deepseek-flash');
      expect(resolveModel(KIND_GLM, '')).assertEqual('glm-4.7-flash');
      expect(resolveModel(KIND_QWEN, '')).assertEqual('qwen-flash');
      expect(resolveModel(KIND_DEEPSEEK, 'deepseek-v4-pro')).assertEqual('deepseek-v4-pro');
    });

    it('S6-TC12_backup_disabled_maps_empty_backup', 0, () => {
      const cfg: LlmConfig = mapConfig(makeAgentConfig(false));
      expect(cfg.backup.name).assertEqual('');
      expect(cfg.backup.model).assertEqual('');
      expect(cfg.backup.apiKey).assertEqual('');
      expect(cfg.backup.endpoint).assertEqual('');
      expect(cfg.primary.name).assertEqual('glm');
    });

    it('S6-TC13_backup_enabled_maps_defaults', 0, () => {
      const cfg: LlmConfig = mapConfig(makeAgentConfig(true));
      expect(cfg.backup.name).assertEqual('qwen');
      expect(cfg.backup.model).assertEqual('qwen-flash');
      expect(cfg.backup.apiKey).assertEqual('key-backup');
      expect(cfg.backup.endpoint.indexOf('dashscope.aliyuncs.com') >= 0).assertTrue();
    });

    it('S6-TC14_http_402_no_retry_balance_message', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(402));
      fake.enqueue(failReply(402));
      const r = await extractSchedule('明天开会',
        makeDeps(fake, makeLlmConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(INSUFFICIENT_BALANCE_MESSAGE);
      expect(r.message === FALLBACK_MESSAGE).assertFalse();
      expect(fake.requests.length).assertEqual(2);
      expect(recorder.delays.length).assertEqual(0);
      expect(fake.requests[1].url).assertEqual(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions');
    });

    it('S6-TC15_http_402_primary_then_backup_success', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(failReply(402));
      fake.enqueue(okReply(envelope(extractionContent('交报告'))));
      const r = await extractSchedule('交报告',
        makeDeps(fake, makeLlmConfig('key-primary', 'key-backup'), recorder));
      expect(r.ok).assertTrue();
      expect(fake.requests.length).assertEqual(2);
      expect(recorder.delays.length).assertEqual(0);
    });

    it('S6-TC16_backup_disabled_no_request_to_empty_slot', 0, async () => {
      const fake = new FakeHttpClient();
      const recorder = new SleepRecorder();
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      fake.enqueue(throwReply());
      const cfg: LlmConfig = mapConfig(makeAgentConfig(false));
      const r = await extractSchedule('明天开会', makeDeps(fake, cfg, recorder));
      expect(r.ok).assertFalse();
      expect(r.message).assertEqual(FALLBACK_MESSAGE);
      expect(fake.requests.length).assertEqual(3);
    });
  });
}
