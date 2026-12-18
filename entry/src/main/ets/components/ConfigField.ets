/*
 * ConfigField.ets —— 设置页表单字段（@Prop 接收父组件状态，getConfig 异步回填后可正确刷新）
 * 说明：@Builder 的按值参数在状态异步更新时不会刷新文本，故改用子组件 + @Prop。
 */

@Component
export struct ConfigField {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop fieldId: string = '';
  @Prop isSecret: boolean = false;
  onValueChange: (v: string) => void = () => {
  };

  build() {
    Column() {
      Text(this.label)
        .fontSize(12)
        .fontColor('#6B7280')
        .width('100%')
        .margin({ bottom: 4 })
      TextInput({ text: this.value })
        .id(this.fieldId)
        .type(this.isSecret ? InputType.Password : InputType.Normal)
        .height(40)
        .fontSize(14)
        .backgroundColor('#F9FAFB')
        .borderRadius(8)
        .padding({ left: 10, right: 10 })
        .onChange((v: string) => {
          this.onValueChange(v);
        })
    }
    .width('100%')
    .margin({ bottom: 10 })
  }
}
