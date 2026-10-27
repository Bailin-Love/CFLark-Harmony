import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()

dlg = '''@CustomDialog
struct CustomImportDialog {
  controller?: CustomDialogController;
  initialUrl: string = '';
  initialText: string = '';
  onUrl: (u: string) => void = () => {};
  onFile: () => void = () => {};
  onSave: (t: string) => void = () => {};
  @State mode: number = 0;
  @State url: string = '';
  @State draft: string = '';

  aboutToAppear(): void {
    this.url = this.initialUrl;
    this.draft = this.initialText;
  }

  @Builder Btn(label: string, primary: boolean, act: () => void) {
    Text(label)
      .fontSize(13)
      .fontColor(primary ? '#FFFFFF' : '#333333')
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(38)
      .backgroundColor(primary ? '#B98A94' : '#E9EAEE')
      .borderRadius(10)
      .onClick(act)
  }

  build() {
    Column() {
      Row() {
        Text('自定义导入')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor('#111111')
        Blank()
        Text('关闭')
          .fontSize(12)
          .fontColor('#666666')
          .onClick(() => { if (this.controller) { this.controller.close(); } })
      }
      .width('100%')

      if (this.mode === 0) {
        Text('选择导入方式：来源需要一行一个地址或 CIDR，可用 # 注释。')
          .fontSize(11)
          .fontColor('#777777')
          .width('100%')
          .margin({ top: 10 })
        Column() {
          this.Btn('链接导入', true, () => { this.mode = 1; })
          this.Btn('文件导入', false, () => {
            this.onFile();
            if (this.controller) { this.controller.close(); }
          })
          this.Btn('文本粘贴 / 编辑', false, () => { this.mode = 2; })
        }
        .width('100%')
        .margin({ top: 12 })
        .space(8)
      } else if (this.mode === 1) {
        Text('链接导入')
          .fontSize(13)
          .fontColor('#333333')
          .width('100%')
          .margin({ top: 12 })
        TextInput({ text: this.url, placeholder: 'https://example.com/ips-v6' })
          .width('100%')
          .height(38)
          .fontSize(12)
          .backgroundColor('#F1F2F5')
          .borderRadius(9)
          .margin({ top: 8 })
          .onChange((v: string) => { this.url = v; })
        Row() {
          this.Btn('返回', false, () => { this.mode = 0; })
          this.Btn('拉取导入', true, () => {
            this.onUrl(this.url.trim());
            if (this.controller) { this.controller.close(); }
          })
        }
        .width('100%')
        .margin({ top: 12 })
      } else {
        Text('文本粘贴 / 编辑')
          .fontSize(13)
          .fontColor('#333333')
          .width('100%')
          .margin({ top: 12 })
        TextArea({ text: this.draft, placeholder: '每行一个：1.2.3.4 / 1.2.3.4:8443 / [2001:db8::1]:443 / CIDR' })
          .width('100%')
          .height(180)
          .fontSize(12)
          .backgroundColor('#F1F2F5')
          .borderRadius(9)
          .margin({ top: 8 })
          .onChange((v: string) => { this.draft = v; })
        Row() {
          this.Btn('清空', false, () => { this.draft = ''; })
          this.Btn('保存并启用', true, () => {
            this.onSave(this.draft);
            if (this.controller) { this.controller.close(); }
          })
        }
        .width('100%')
        .margin({ top: 12 })
      }
    }
    .width('90%')
    .padding(18)
    .backgroundColor('#FFFFFF')
    .borderRadius(18)
    .alignItems(HorizontalAlign.Start)
  }
}

@Entry'''

assert s.count('@Entry')==1
s=s.replace('@Entry', dlg, 1)

field_anchor = '  @State srcIdx: number = 0;'
assert s.count(field_anchor)==1
field = '''  @State srcIdx: number = 0;
  importDlg: CustomDialogController = new CustomDialogController({
    builder: CustomImportDialog({
      initialUrl: this.importUrl,
      initialText: this.customText,
      onUrl: (u: string) => {
        this.importUrl = u;
        this.importIpUrl();
      },
      onFile: () => { this.importIpFile(); },
      onSave: (t: string) => {
        this.customText = t.trim();
        this.mode = ScanMode.CUSTOM;
        this.srcIdx = 3;
        this.scheduleScanSave();
        this.toast(this.customText.length > 0 ? '已保存自定义来源' : '自定义来源已清空');
      }
    }),
    autoCancel: true,
    customStyle: true
  });'''
s=s.replace(field_anchor, field)
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('dialog added')
