/*
 * ProviderKindSelector.ets —— 厂商选择按钮组（主/备 Provider 复用）
 * @Prop selectedKind 保证切换后高亮刷新；onPick 回调由父组件处理填充/清 Key/toast。
 */

@Component
export struct ProviderKindSelector {
  @Prop slot: string = 'primary';
  @Prop selectedKind: string = 'glm';
  onPick: (kind: string) => void = () => {
  };

  @Builder
  KindButton(label: string, kind: string, btnId: string) {
    Button(label)
      .id(btnId)
      .type(ButtonType.Capsule)
      .height(30)
      .fontSize(11)
      .padding({ left: 4, right: 4 })
      .layoutWeight(1)
      .fontColor(this.selectedKind === kind ? '#FFFFFF' : '#1A73E8')
      .backgroundColor(this.selectedKind === kind ? '#1A73E8' : '#E8F0FE')
      .onClick(() => {
        this.onPick(kind);
      })
  }

  build() {
    Row({ space: 6 }) {
      this.KindButton('智谱 GLM', 'glm', 'provider_' + this.slot + '_kind_glm')
      this.KindButton('通义千问', 'qwen', 'provider_' + this.slot + '_kind_qwen')
      this.KindButton('DeepSeek', 'deepseek', 'provider_' + this.slot + '_kind_deepseek')
      this.KindButton('自定义', 'custom', 'provider_' + this.slot + '_kind_custom')
    }
    .width('100%')
    .margin({ bottom: 8 })
  }
}
