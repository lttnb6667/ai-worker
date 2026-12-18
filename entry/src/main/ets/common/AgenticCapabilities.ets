/*
 * AgenticCapabilities.ets —— 6 项 Agentic 能力层（接口 + 内存开关默认 false + 默认降级实现）
 * 本文件不 import 任何真实端侧 Kit；真实 Kit 适配代码一律不写入，仅在此注释登记启用路径。
 *
 * ============================ 能力清单（逐项） ============================
 *
 * 1) intentDispatch —— 意图分发
 *    - 对应 Kit：Intents Kit（@kit.Intents）
 *    - 启用前提：设备支持系统意图框架；应用在 module.json5 声明意图相关能力；企业/系统授权。
 *    - 开启步骤：引入 @kit.Intents 依赖 → 在 module.json5 配置 intent 能力 → 打开本能力开关 intentDispatch。
 *    - 降级原因：当前未接入 Intents Kit，统一走应用内输入解析（degrade 返回 handled=false）。
 *
 * 2) xiaoYiAgent —— 小艺 Agent 协同
 *    - 对应 Kit：AgentFramework / 小艺 Agent 能力（@kit.AgentFramework）
 *    - 启用前提：接入小艺智能体平台、具备相应开发者资质与真实凭据。
 *    - 开启步骤：申请 Agent 接入资质 → 配置 Agent ID 与回调 → 打开 xiaoYiAgent 开关。
 *    - 降级原因：当前无小艺 Agent 资质与凭据，降级为应用内本地生成。
 *
 * 3) calendarWrite —— 系统日历写入
 *    - 对应 Kit：CalendarKit（@kit.CalendarKit）
 *    - 启用前提：申请日历读写权限（ohos.permission.READ_CALENDAR / WRITE_CALENDAR）并经用户授权。
 *    - 开启步骤：module.json5 声明日历权限 → 运行时请求授权 → 打开 calendarWrite 开关。
 *    - 降级原因：当前未申请日历权限，降级为仅写应用内 relationalStore 时间轴。
 *
 * 4) serviceCard —— 服务卡片
 *    - 对应 Kit：FormKit（@kit.FormKit）
 *    - 启用前提：应用具备卡片能力配置（form_config）、卡片模板资源。
 *    - 开启步骤：新增卡片配置与卡片页面 → 发布卡片 → 打开 serviceCard 开关。
 *    - 降级原因：当前未配置卡片模板，降级为普通应用内页面展示。
 *
 * 5) voiceInput —— 语音输入
 *    - 对应 Kit：CoreSpeechKit（@kit.CoreSpeech）
 *    - 启用前提：麦克风权限（ohos.permission.MICROPHONE）与设备语音能力。
 *    - 开启步骤：声明并申请麦克风权限 → 初始化语音识别 → 打开 voiceInput 开关。
 *    - 降级原因：当前未接入语音识别，降级为文本键盘输入。
 *
 * 6) distributed —— 多设备协同
 *    - 对应 Kit：Distributed 能力（@kit.Distributed* / 分布式数据）
 *    - 启用前提：多设备登录同一账号、分布式权限与组网可用。
 *    - 开启步骤：声明分布式相关权限 → 建立设备组网 → 打开 distributed 开关。
 *    - 降级原因：当前不依赖多设备组网，降级为本机本地存储。
 *
 * ========================================================================
 */

export type CapabilityId =
  'intentDispatch' | 'xiaoYiAgent' | 'calendarWrite' | 'serviceCard' | 'voiceInput' | 'distributed';

export interface CapabilityResult {
  handled: boolean;
  degraded: boolean;
  message: string;
}

export interface AgenticCapability {
  id: CapabilityId;
  kitName: string;
  isEnabled(): boolean;
  enable(): void;
  disable(): void;
  degrade(input: string): CapabilityResult;
}

class BaseCapability implements AgenticCapability {
  public id: CapabilityId;
  public kitName: string;
  private enabled: boolean = false;

  constructor(id: CapabilityId, kitName: string) {
    this.id = id;
    this.kitName = kitName;
  }

  isEnabled(): boolean {
    return this.enabled;
  }

  enable(): void {
    this.enabled = true;
  }

  disable(): void {
    this.enabled = false;
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '能力未启用，已降级' };
  }
}

class IntentDispatchCapability extends BaseCapability {
  constructor() {
    super('intentDispatch', 'Intents Kit');
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '意图分发未启用，已降级为应用内输入解析' };
  }
}

class XiaoYiAgentCapability extends BaseCapability {
  constructor() {
    super('xiaoYiAgent', 'AgentFramework / 小艺 Agent');
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '小艺 Agent 未启用，已降级为应用内本地生成' };
  }
}

class CalendarWriteCapability extends BaseCapability {
  constructor() {
    super('calendarWrite', 'CalendarKit');
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '系统日历写入未启用，已降级为仅写应用内时间轴' };
  }
}

class ServiceCardCapability extends BaseCapability {
  constructor() {
    super('serviceCard', 'FormKit');
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '服务卡片未启用，已降级为应用内页面展示' };
  }
}

class VoiceInputCapability extends BaseCapability {
  constructor() {
    super('voiceInput', 'CoreSpeechKit');
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '语音输入未启用，已降级为文本键盘输入' };
  }
}

class DistributedCapability extends BaseCapability {
  constructor() {
    super('distributed', 'Distributed Kit');
  }

  degrade(input: string): CapabilityResult {
    return { handled: false, degraded: true, message: '多设备协同未启用，已降级为本机本地存储' };
  }
}

const CAPABILITIES: AgenticCapability[] = [
  new IntentDispatchCapability(),
  new XiaoYiAgentCapability(),
  new CalendarWriteCapability(),
  new ServiceCardCapability(),
  new VoiceInputCapability(),
  new DistributedCapability()
];

export function listCapabilities(): AgenticCapability[] {
  return CAPABILITIES;
}

export function getCapability(id: CapabilityId): AgenticCapability {
  for (let i = 0; i < CAPABILITIES.length; i++) {
    if (CAPABILITIES[i].id === id) {
      return CAPABILITIES[i];
    }
  }
  return CAPABILITIES[0];
}

export function tryInvoke(id: CapabilityId, input: string): CapabilityResult {
  const cap = getCapability(id);
  if (!cap.isEnabled()) {
    return cap.degrade(input);
  }
  return { handled: false, degraded: true, message: '未接入真实 Kit' };
}
