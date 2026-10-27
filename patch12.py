import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
old_state="  @State importUrl: string = 'https://www.cloudflare.com/ips-v6/';"
new_state="  @State importUrl: string = 'https://www.cloudflare.com/ips-v6/';\n  @State libIdx: number = 0;"
assert s.count(old_state)==1
s=s.replace(old_state,new_state)
start=s.index("        Text('内置优选库（第三方持续维护）')")
anchor="        Row() {\n          TextInput({ text: this.importUrl, placeholder: '也可手动粘贴链接（txt，每行一个地址或 CIDR）' })"
end=s.index(anchor, start)
compact = """        Row() {
          Text('优选库')
            .fontSize(11)
            .fontColor(this.txt3())
            .width(48)
          Select([{ value: LIB_SOURCES[0].label }, { value: LIB_SOURCES[1].label },
            { value: LIB_SOURCES[2].label }, { value: LIB_SOURCES[3].label }])
            .selected(this.libIdx)
            .value(LIB_SOURCES[this.libIdx].label)
            .font({ size: 11, weight: FontWeight.Medium })
            .optionFont({ size: 12 })
            .fontColor(this.txt2())
            .selectedOptionFont({ size: 12, weight: FontWeight.Medium })
            .backgroundColor(this.soft())
            .borderRadius(9)
            .layoutWeight(1)
            .onSelect((index: number) => {
              this.libIdx = index;
              this.importUrl = LIB_SOURCES[index].url;
            })
          Text('拉取导入')
            .fontSize(12)
            .fontColor(this.accent())
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .backgroundColor(this.soft())
            .borderRadius(9)
            .margin({ left: 8 })
            .onClick(() => { this.importIpUrl(); })
        }
        .width('100%')
        .margin({ top: 10 })

"""
s = s[:start] + compact + s[end:]
s = s.replace("          Text('拉取导入')\n            .fontSize(12)", "          Text('导入')\n            .fontSize(12)", 1)
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('compact select patched')
