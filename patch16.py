import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()

# 1) 移除内联 URL/文件/textarea，替换为单个「自定义导入」按钮
start = s.index("      if (this.srcIdx >= 1) {\n        Row() {\n          TextInput({ text: this.importUrl")
endmark = "            this.scheduleScanSave();\n          })\n      }\n    }\n    .width('100%')\n    .padding(16)"
end = s.index(endmark)
newblock = """      if (this.srcIdx >= 1) {
        Row() {
          Text(this.srcIdx === 3 ? '自定义导入' : '更新来源')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .backgroundColor(this.accent())
            .borderRadius(9)
            .onClick(() => {
              if (this.srcIdx === 3 && this.customText.trim().length === 0) {
                this.toast('自定义为空，请添加来源');
              }
              this.importDlg.open();
            })
          Text(this.sourceBrief())
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ left: 10 })
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .margin({ top: 10 })
      }
    }
    .width('100%')
    .padding(16)"""
s = s[:start] + newblock + s[end+len(endmark)-len("    .width('100%')\n    .padding(16)"):]

# 2) 新增 sourceBrief()
anchor = "  /** 从链接导入自定义 IP 列表（优选库） */\n  applySource(idx: number): void {"
assert s.count(anchor)==1
helper = """  sourceBrief(): string {
    if (this.srcIdx === 0) {
      return '内置官方段库';
    }
    if (this.srcIdx === 3) {
      const n: number = this.customText.split('\\n').filter((l: string) => l.trim().length > 0).length;
      return n > 0 ? ('自定义：' + n.toString() + ' 行') : '自定义：未添加来源';
    }
    const n2: number = this.customText.split('\\n').filter((l: string) => l.trim().length > 0).length;
    return (this.srcIdx === 1 ? '社区 IPv6 段库' : '社区 IPv4 段库') + (n2 > 0 ? ('：' + n2.toString() + ' 行') : '');
  }

  /** 从链接导入自定义 IP 列表（优选库） */
  applySource(idx: number): void {"""
s = s.replace(anchor, helper)

# 3) 选择「自定义」且为空时提示并打开导入弹窗
old = """    } else if (idx === 2) {
      this.ipVersion = IpVersion.V4;
      this.importUrl = LIB_SOURCES[3].url;
      if (this.customText.trim().length === 0) {
        this.importIpUrl();
      }
    }
    this.scheduleScanSave();"""
new = """    } else if (idx === 2) {
      this.ipVersion = IpVersion.V4;
      this.importUrl = LIB_SOURCES[3].url;
      if (this.customText.trim().length === 0) {
        this.importIpUrl();
      }
    } else if (idx === 3) {
      this.ipVersion = this.ipVersion;
      if (this.customText.trim().length === 0) {
        this.toast('自定义为空，请添加来源');
        this.importDlg.open();
      }
    }
    this.scheduleScanSave();"""
assert s.count(old)==1
s = s.replace(old,new)

io.open(p,'w',encoding='utf-8',newline='').write(s)
print('inline import UI removed')
