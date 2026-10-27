import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
old = '''  @Builder Btn(label: string, primary: boolean, act: () => void) {
    Text(label)
      .fontSize(13)
      .fontColor(primary ? '#FFFFFF' : '#333333')
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(38)'''
new = '''  @Builder Btn(label: string, primary: boolean, w: string, act: () => void) {
    Text(label)
      .fontSize(13)
      .fontColor(primary ? '#FFFFFF' : '#333333')
      .textAlign(TextAlign.Center)
      .width(w)
      .height(38)'''
assert s.count(old)==1
s=s.replace(old,new)
s=s.replace("this.Btn('链接导入', true, () => { this.mode = 1; })","this.Btn('链接导入', true, '100%', () => { this.mode = 1; })")
s=s.replace("this.Btn('文件导入', false, () => {","this.Btn('文件导入', false, '100%', () => {")
s=s.replace("this.Btn('文本粘贴 / 编辑', false, () => { this.mode = 2; })","this.Btn('文本粘贴 / 编辑', false, '100%', () => { this.mode = 2; })")
s=s.replace("this.Btn('返回', false, () => { this.mode = 0; })","this.Btn('返回', false, '48%', () => { this.mode = 0; })")
s=s.replace("this.Btn('拉取导入', true, () => {","this.Btn('拉取导入', true, '48%', () => {")
s=s.replace("this.Btn('清空', false, () => { this.draft = ''; })","this.Btn('清空', false, '48%', () => { this.draft = ''; })")
s=s.replace("this.Btn('保存并启用', true, () => {","this.Btn('保存并启用', true, '48%', () => {")
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('btn width fixed')
