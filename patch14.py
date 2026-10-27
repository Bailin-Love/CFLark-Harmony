import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()

# state
old="  @State libIdx: number = 0;"
new="  @State libIdx: number = 0;\n  @State srcIdx: number = 0;"
assert s.count(old)==1
s=s.replace(old,new)

# replace mode chips row with source Select
start=s.index("      Row() {\n        Text(this.mode === ScanMode.OFFICIAL ? '官方 IP 段' : '自定义')")
end=s.index("      .width('100%')\n      .margin({ top: 10 })\n", start)+len("      .width('100%')\n      .margin({ top: 10 })\n")
newblock = """      Row() {
        Text('来源')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(110)
        Select([{ value: 'CF 官方 IP 段' }, { value: '社区 IPv6 段库' },
          { value: '社区 IPv4 段库' }, { value: '自定义（文件 / 链接）' }])
          .selected(this.srcIdx)
          .value(['CF 官方 IP 段', '社区 IPv6 段库', '社区 IPv4 段库', '自定义（文件 / 链接）'][this.srcIdx])
          .font({ size: 12, weight: FontWeight.Medium })
          .optionFont({ size: 12 })
          .fontColor(this.txt())
          .selectedOptionFont({ size: 12, weight: FontWeight.Medium })
          .backgroundColor(this.inputBg())
          .borderRadius(9)
          .layoutWeight(1)
          .onSelect((index: number) => {
            this.applySource(index);
          })
      }
      .width('100%')
      .margin({ top: 10 })
"""
s = s[:start] + newblock + s[end:]

# remove 优选库 select row, keep URL row
lib_start=s.index("        Row() {\n          Text('优选库')")
lib_end=s.index("        Row() {\n          TextInput({ text: this.importUrl", lib_start)
s = s[:lib_start] + s[lib_end:]

# add applySource method before importIpUrl
anchor="  importIpUrl(): void {"
method = """  applySource(idx: number): void {
    this.srcIdx = idx;
    if (idx === 0) {
      this.mode = ScanMode.OFFICIAL;
      this.scheduleScanSave();
      return;
    }
    this.mode = ScanMode.CUSTOM;
    if (idx === 1) {
      this.ipVersion = IpVersion.V6;
      this.importUrl = LIB_SOURCES[2].url;
      if (this.customText.trim().length === 0) {
        this.importIpUrl();
      }
    } else if (idx === 2) {
      this.ipVersion = IpVersion.V4;
      this.importUrl = LIB_SOURCES[3].url;
      if (this.customText.trim().length === 0) {
        this.importIpUrl();
      }
    }
    this.scheduleScanSave();
  }

  importIpUrl(): void {"""
assert s.count(anchor)==1
s=s.replace(anchor, method)
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('source select patched')
