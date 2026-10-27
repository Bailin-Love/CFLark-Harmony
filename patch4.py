import io
p = r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s = io.open(p, encoding='utf-8').read()

def rep(old, new, cnt=1):
    global s
    n = s.count(old)
    assert n == cnt, ('anchor %d != %d for %r' % (n, cnt, old[:70]))
    s = s.replace(old, new)

# 1) import PrecheckResult
rep("import { Scanner, ScanHooks, CancellationToken } from '../core/Scanner';",
    "import { Scanner, ScanHooks, CancellationToken, PrecheckResult } from '../core/Scanner';")

# 2) state fields after regionCode
rep("  @State regionCode: string = '';",
    """  @State regionCode: string = '';
  // 质量预检（第一轮通过后、正式测速前）
  @State precheckActive: boolean = false;
  @State precheckDone: boolean = false;
  @State pcChecked: number = 0;
  @State pcQualified: number = 0;
  @State pcTarget: number = 0;
  @State pcExhausted: boolean = false;
  @State pcMsg: string = '';""")

# 3) startScan tail flow
start = s.index("      this.results = list;\n      this.scanning = false;\n      this.phaseText = '第一轮完成';")
end = s.index("    }).catch((e: BusinessError) => {\n      this.scanning = false;\n      this.phaseText = '出错';")
new_tail = """      this.results = list;
      this.phaseText = '第一轮完成';
      this.splitResults(list);
      if (this.pingList.length === 0) {
        // 一个都没通过：明确告诉用户，而不是给一片空白
        const v6: boolean = c.ipVersion === IpVersion.V6;
        const lowCount: number = list.filter((x: Candidate) => x.remark === '合格速度不达标').length;
        this.phaseText = v6 ? 'IPv6 无可用节点' : '没有可用节点';
        this.addLog(v6
          ? (lowCount > 0
            ? '第一轮没有通过的节点：其中 ' + lowCount.toString() +
              ' 个因合格速度未达标被淘汰，可调低「合格速度」；若仍无结果，请检查网络是否支持 IPv6。'
            : '第一轮没有通过的节点。若当前网络不支持 IPv6，或该网段不可达，都会是这个结果。')
          : (lowCount > 0
            ? '第一轮没有通过的节点：其中 ' + lowCount.toString() +
              ' 个因合格速度未达标被淘汰，可调低「合格速度」或设为 0；其余请检查网络连接或调高「延迟上限」。'
            : '第一轮没有通过的节点。请检查网络连接，或调高「延迟上限」。'));
        this.toast(lowCount > 0
          ? ('没有可用节点：' + lowCount.toString() + ' 个低于合格速度门槛')
          : (v6 ? '当前网络可能不支持 IPv6，未发现可用节点' : '没有可用节点，请检查网络或调高延迟上限'));
        this.scanning = false;
        this.curTab = 1;
        AppBackground.release('scan');
        return;
      }
      const scope: number = c.speedScope;
      if (!c.enableSpeed) {
        this.addLog('第一轮筛选完成（测速已关闭），可在「筛选」页查看地区分布');
        this.scanning = false;
        this.curTab = 1;
        AppBackground.release('scan');
        return;
      }
      this.curTab = 1;
      if (scope === SpeedScope.REGION) {
        this.addLog('第一轮筛选完成：请填地区码后点「开始测速」，程序会先做质量预检再正式测速');
        this.scanning = false;
        AppBackground.release('scan');
        return;
      }
      this.addLog('第一轮筛选完成，开始质量预检（三种测速范围都先预检再测速）');
      this.runPrecheck(gen, c, myToken).catch((e: BusinessError) => {
        this.scanning = false;
        this.phaseText = '预检出错';
        AppBackground.release('scan');
        this.addLog('质量预检异常：' + e.message);
      });
"""
s = s[:start] + new_tail + s[end:]

# 4) insert precheck methods before startSpeedTest
anchor = "  startSpeedTest(): void {"
assert s.count(anchor) == 1
methods = """  /** 第一轮结束后：对通过节点做质量预检；达标足够才进正式测速 */
  private async runPrecheck(gen: number, c: ScanConfig, myToken: CancellationToken): Promise<void> {
    this.precheckActive = true;
    this.precheckDone = false;
    this.pcChecked = 0;
    this.pcQualified = 0;
    this.pcTarget = 0;
    this.pcExhausted = false;
    this.pcMsg = '正在按延迟从低到高检测合格速度…';
    this.phaseText = '质量预检';
    const alive = (): boolean => gen === this.scanGen && !myToken.isCancelled();
    const hooks: ScanHooks = new ScanHooks();
    hooks.onPhase = (phase: number, text: string) => {
      if (alive()) {
        this.phaseText = text;
      }
    };
    hooks.onLog = (msg: string) => {
      if (alive()) {
        this.addLog(msg);
      }
    };
    hooks.onProgress = (done: number, total: number, passed: number, failed: number) => {
      if (!alive()) {
        return;
      }
      this.doneRaw = done;
      this.totalRaw = total;
      this.scheduleProgressSync();
    };
    hooks.onPrecheckStart = (target: number, candidates: number) => {
      if (!alive()) {
        return;
      }
      this.pcTarget = target;
      this.pcMsg = '候选 ' + candidates.toString() + ' 个，目标达标 ' + target.toString() + ' 个';
    };
    hooks.onPrecheckTick = (checked: number, qualified: number, inflight: number, target: number) => {
      if (!alive()) {
        return;
      }
      this.pcChecked = checked;
      this.pcQualified = qualified;
      this.pcTarget = target;
      this.pcMsg = '检测 ' + checked.toString() + ' · 合格 ' + qualified.toString() +
        ' · 在测 ' + inflight.toString() + ' · 目标 ' + target.toString();
    };
    hooks.onPrecheckDone = (qualified: number, checked: number, exhausted: boolean, target: number) => {
      if (!alive()) {
        return;
      }
      this.pcQualified = qualified;
      this.pcChecked = checked;
      this.pcExhausted = exhausted;
      this.pcTarget = target;
      this.precheckDone = true;
    };
    try {
      const res: PrecheckResult = await Scanner.stagePrecheck(c, this.pingList.slice(), hooks, myToken);
      if (!alive()) {
        return;
      }
      this.precheckActive = false;
      this.precheckDone = true;
      this.scanning = false;
      if (res.cancelled) {
        this.phaseText = '已停止';
        this.pcMsg = '预检已取消';
        this.addLog('已停止：质量预检未完成');
        AppBackground.release('scan');
        return;
      }
      if (res.list.length === 0) {
        this.pcMsg = '预检后没有达标节点';
        this.phaseText = '预检完成：0 个达标';
        this.addLog('质量预检结束：检测 ' + res.checked.toString() + ' 个，0 个达标；可调低「合格速度」或检查网络');
        this.curTab = 1;
        AppBackground.release('scan');
        return;
      }
      // 筛选页只展示「第一轮通过且具备测速资格」的节点
      this.pingList = res.list.slice();
      this.buildGroups(this.pingList);
      this.speedList = [];
      this.speedStates = [];
      this.addLog('质量预检完成：检测 ' + res.checked.toString() + ' 个，达标 ' +
        res.list.length.toString() + ' 个，开始正式测速');
      this.startHeartbeat(gen);
      AppBackground.release('scan');
      this.startSpeedTest(res.list);
    } catch (e) {
      if (!alive()) {
        return;
      }
      this.precheckActive = false;
      this.scanning = false;
      this.phaseText = '预检出错';
      this.addLog('质量预检异常：' + (e as BusinessError).message);
      AppBackground.release('scan');
    }
  }

  /** 筛选页「开始测速」：没预检过就先预检，预检过就直接测速 */
  onStartSpeedClick(): void {
    if (this.scanning) {
      return;
    }
    if (this.pingList.length === 0) {
      this.toast('请先在「扫描」页完成第一轮筛选');
      return;
    }
    if (!this.precheckDone) {
      this.scanGen++;
      const gen: number = this.scanGen;
      this.token = new CancellationToken();
      const myToken: CancellationToken = this.token;
      this.clearScanTimers();
      this.scanning = true;
      AppBackground.hold('scan');
      this.startHeartbeat(gen);
      this.runPrecheck(gen, this.buildConfig(), myToken).catch((e: BusinessError) => {
        this.scanning = false;
        this.phaseText = '预检出错';
        AppBackground.release('scan');
        this.addLog('质量预检异常：' + e.message);
      });
      return;
    }
    this.startSpeedTest();
  }

  startSpeedTest(targets?: Candidate[]): void {"""
s = s.replace(anchor, methods)

# 5) startSpeedTest base pool
rep("""    if (this.pingList.length === 0) {
      this.toast('请先在「扫描」页完成第一轮筛选');
      return;
    }
    const c: ScanConfig = this.buildConfig();""",
"""    const base: Candidate[] = (targets !== undefined && targets.length > 0) ? targets : this.pingList;
    if (base.length === 0) {
      this.toast('请先在「扫描」页完成第一轮筛选');
      return;
    }
    this.precheckActive = false;
    const c: ScanConfig = this.buildConfig();""")
rep("    Scanner.runSpeed(c, this.pingList, hooks, myToken).then(() => {",
    "    Scanner.runSpeed(c, base, hooks, myToken).then(() => {")

# 6) PingPage button + status
rep("""          Text('开始测速')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
            .width(88)
            .height(34)
            .backgroundColor(this.accent())
            .borderRadius(9)
            .onClick(() => {
              this.startSpeedTest();
            })""",
"""          Text(this.precheckActive ? '预检中…' : '开始测速')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
            .width(this.precheckActive ? 74 : 88)
            .height(34)
            .backgroundColor(this.precheckActive ? this.soft() : this.accent())
            .borderRadius(9)
            .onClick(() => {
              this.onStartSpeedClick();
            })""")
rep("""        .width('100%')
        .margin({ bottom: 10 })

        Row() {
          Text('地区码')""",
"""        .width('100%')
        .margin({ bottom: 10 })

        if (this.precheckActive || (this.precheckDone && this.pcMsg.length > 0)) {
          Row() {
            Text(this.precheckActive ? '质量预检中' : '质量预检')
              .fontSize(12)
              .fontColor(this.accent())
            Blank()
            Text('检测 ' + this.pcChecked.toString() + ' · 合格 ' + this.pcQualified.toString() +
              ' / 目标 ' + this.pcTarget.toString())
              .fontSize(11)
              .fontColor(this.txt3())
          }
          .width('100%')
          .margin({ bottom: 6 })

          if (this.pcMsg.length > 0) {
            Text(this.pcMsg)
              .fontSize(10)
              .fontColor(this.txt3())
              .margin({ bottom: 10 })
          }
        }

        Row() {
          Text('地区码')""")

# 7) region code invalidates precheck
rep("""            .onChange((v: string) => {
              this.regionCode = v.toUpperCase();
            })""",
"""            .onChange((v: string) => {
              this.regionCode = v.toUpperCase();
              // 地区码变了：上一轮的预检结论作废，点「开始测速」会先重新预检
              this.precheckDone = false;
            })""")

# 8) SpeedPage re-test -> onStartSpeedClick
rep("""          Text(this.scanning ? '测速进行中…' : '重新测速')""",
"""          Text(this.scanning ? '测速进行中…' : '重新测速')""")
rep("""            .onClick(() => {
              this.startSpeedTest();
            })
        }
        .width('100%')
        .margin({ bottom: 10 })

        if (this.speedList.length === 0) {""",
"""            .onClick(() => {
              this.onStartSpeedClick();
            })
        }
        .width('100%')
        .margin({ bottom: 10 })

        if (this.speedList.length === 0) {""")

io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('index ok')
