import io
p = r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s = io.open(p, encoding='utf-8').read()
def rep(old, new, cnt=1):
    global s
    n = s.count(old)
    assert n == cnt, ('anchor %d != %d: %r' % (n, cnt, old[:80]))
    s = s.replace(old, new)

# 1) 新增日志滚动控制器（跟随现有 scroller 声明）
rep("  private scanScroller: Scroller = new Scroller();",
    "  private scanScroller: Scroller = new Scroller();\n  private logScroller: Scroller = new Scroller();")

# 2) 日志刷新后自动滚到底部
rep("""      this.logBuf = [];
      this.logs = arr;
    }, 100);""",
"""      this.logBuf = [];
      this.logs = arr;
      // 日志框固定高度后，自动滚到最新一行
      setTimeout(() => {
        try {
          this.logScroller.scrollEdge(Edge.Bottom);
        } catch (e) {
        }
      }, 30);
    }, 100);""")

# 3) CardLog 改为定高 + 内置滚动条
old_card = """  @Builder CardLog(fill: boolean) {
    Column() {
      this.CardTitle('运行日志', $r('sys.symbol.doc_text'))
      if (this.logs.length === 0) {
        Text('暂无日志')
          .fontSize(12)
          .fontColor(this.txt3())
          .margin({ top: 8 })
      } else {
        ForEach(this.logs, (line: string, index: number) => {
          Text(line)
            .fontSize(11)
            .fontColor(this.txt3())
            .width('100%')
            .margin({ top: 3 })
        }, (line: string, index: number) => index.toString() + '#' + line)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(fill ? 0 : 16)
    .backgroundBlurStyle(fill ? BlurStyle.NONE : this.cardBlurStyle(), { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
    .linearGradient({ angle: 145, colors: this.cardTintOr(fill) })
    .borderRadius(fill ? 0 : 16)
    .border({ width: fill ? 0 : 1, color: this.lineC() })
    .margin({ bottom: fill ? 0 : 12 })
  }"""
new_card = """  @Builder CardLog(fill: boolean, bodyH: number) {
    Column() {
      this.CardTitle('运行日志', $r('sys.symbol.doc_text'))
      if (this.logs.length === 0) {
        Text('暂无日志')
          .fontSize(12)
          .fontColor(this.txt3())
          .margin({ top: 8 })
      } else {
        // 定高 + 滚动条：日志再多也只在本区域内滚动，不再把整张卡片拉长
        Scroll(this.logScroller) {
          Column() {
            ForEach(this.logs, (line: string, index: number) => {
              Text(line)
                .fontSize(11)
                .fontColor(this.txt3())
                .width('100%')
                .margin({ top: 3 })
            }, (line: string, index: number) => index.toString() + '#' + line)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height(bodyH)
        .margin({ top: 6 })
        .scrollBar(BarState.Auto)
        .scrollBarWidth(3)
        .scrollBarColor(this.dark ? 'rgba(255,255,255,0.35)' : 'rgba(15,23,42,0.28)')
        .edgeEffect(EdgeEffect.None)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(fill ? 0 : 16)
    .backgroundBlurStyle(fill ? BlurStyle.NONE : this.cardBlurStyle(), { colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
    .linearGradient({ angle: 145, colors: this.cardTintOr(fill) })
    .borderRadius(fill ? 0 : 16)
    .border({ width: fill ? 0 : 1, color: this.lineC() })
    .margin({ bottom: fill ? 0 : 12 })
  }"""
rep(old_card, new_card)

# 4) 调用处传入固定内容高度（平板 430、手机 180）
rep("this.CardLog(true)", "this.CardLog(true, 430)")
rep("this.CardLog(false)", "this.CardLog(false, 180)")

io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('log card patched')
