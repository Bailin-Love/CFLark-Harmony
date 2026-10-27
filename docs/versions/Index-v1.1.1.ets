/**
 * CFLark 主页面（单页 + 底部两个页签）
 *
 * 壳层：Stack(渐变背景 + Tabs 撑满 + 顶部覆盖层 Header/ActionBar)
 *  - Tabs 用 barPosition End + barOverlap + barFloatingStyle 拿到系统「沉浸光感」的悬浮胶囊
 *  - 顶部覆盖层用 onAreaChange 测高，内容区按 headerH 让位
 *  - 结果列表必须用 Scroll + Column + ForEach（List 的 layoutWeight 在 TabContent 里撑不满）
 */
import { common, ConfigurationConstant, bundleManager } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { BarStyle } from '../entryability/EntryAbility';
import { Candidate, ScanConfig, ScanMode, IpVersion, Verdict, Stage, DomainInfo, SpeedScope } from '../core/Types';
import { ConfigStore, ThemeMode, UiConfig, defaultUiConfig, defaultScanConfig, PORT_OPTIONS, maxScanConcurrency, defaultScanConcurrency } from '../core/ConfigStore';
import { Scanner, ScanHooks, CancellationToken } from '../core/Scanner';
import { Ranker } from '../core/Ranker';
import { EdgeTunnel, EdgeTunnelConfig, defaultEdgeTunnelConfig } from '../core/EdgeTunnel';
import { Exporter, ExportFormat, defaultExportOptions } from '../core/Exporter';
import { Geo } from '../core/Geo';
import { DnsService } from '../core/DnsService';
import { FileSaver } from '../core/FileSaver';
import { picker } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';

interface RegionGroup {
  colo: string;
  city: string;
  count: number;
  minLatency: number;
  avgLatency: number;
  items: Candidate[];
}

const OK_C: string = '#10B981';
const WARN_C: string = '#F59E0B';
const BAD_C: string = '#F43F5E';
const PRIMARY: string = '#4F46E5';

@Entry
@Component
struct Index {
  @State dark: boolean = AppStorage.get<boolean>('initialDark') ?? true;
  /** 0=深色 1=浅色 2=跟随系统 */
  @State themeMode: number = ThemeMode.SYSTEM;
  @State curTab: number = 0;
  /** 当前页面的滚动偏移（任一页滚动时更新，用于「回到顶部」按钮与顶部渐变蒙版） */
  @State anyScrollY: number = 0;
  /** 全局沉浸光感总开关 */
  @State globalImmersion: boolean = true;
  /** 材质类型：0 自适应 / 1 沉浸 / 2 无材质 */
  @State matType: number = 0;
  /** 材质等级：0 自适应 / 1 精致 / 2 柔和 / 3 平滑 */
  @State matLevel: number = 0;
  /** 材质对象缓存（切换材质档位时不重复 new，避免卡顿） */
  private matCached: uiMaterial.Material = uiMaterial.Material.empty;
  private matCacheKey: string = '';
  /** 主题色：0 柠檬黄 1 奶油黄 2 鼠尾草绿 3 雾霾蓝 4 灰豆沙粉 5 清透炭黑 */
  @State themeColorIdx: number = 4;
  /** 背景图模糊程度 0~100 */
  @State bgBlurPct: number = 0;
  /** 背景图明亮程度 0~100（50 = 原亮度） */
  @State bgBrightPct: number = 50;
  /** 光感等级 0=弱 1=标准 2=强 3=极致 */
  @State glassLevel: number = 1;

  @State headerH: number = 0;
  @State netOk: boolean = true;
  @State winW: number = 0;
  @State winH: number = 0;
  @State pageOpacity: number = 0;
  /** 启动页：背景色按应用主题走，展示 650ms */
  @State pageScale: number = 0.94;
  /** 出口 IP（启动时探测，用来判断是否处于代理环境） */
  @State egressIp: string = '';
  /** 全屏模式下系统状态栏占用的高度（px），由 EntryAbility 写入 */
  @StorageProp('statusBarPx') statusBarPx: number = 0;
  @StorageProp('navBarPx') navBarPx: number = 0;
  private scanScroller: Scroller = new Scroller();
  private pingScroller: Scroller = new Scroller();
  private speedScroller: Scroller = new Scroller();
  private settingsScroller: Scroller = new Scroller();
  @State scanScrollY: number = 0;

  // 扫描状态
  @State scanning: boolean = false;
  @State phaseText: string = '就绪';
  @State done: number = 0;
  @State total: number = 0;
  @State passed: number = 0;
  @State failed: number = 0;
  @State logs: string[] = [];
  @State results: Candidate[] = [];
  /** 第一轮（ping + colo）通过的节点，按延迟升序 */
  @State pingList: Candidate[] = [];
  /** 参与测速的节点，按速度降序（最终结果页只显示这些） */
  @State speedList: Candidate[] = [];
  /** 与 speedList 同下标的测速状态：0=待测 1=测速中 2=完成 3=失败 */
  @State speedStates: number[] = [];
  /** 筛选页按地区分组 */
  @State groups: RegionGroup[] = [];
  /** 已展开的地区码 */
  @State expandedColos: string[] = [];

  // 配置
  @State mode: number = ScanMode.OFFICIAL;
  @State ipVersion: number = IpVersion.V4;
  @State port: number = 443;
  @State customText: string = '';
  @State sampleText: string = '2000';
  @State concurrencyText: string = defaultScanConcurrency().toString();
  @State latencyText: string = '220';
  @State bgPath: string = '';
  /** 底部胶囊拖动时的指尖 x（-1 表示未触摸） */
  @State pingText: string = '2';
  @State speedCountText: string = '10';
  @State speedRoundsText: string = '1';
  @State speedWindowText: string = '3000';
  @State enableSpeed: boolean = true;
  @State speedScope: number = SpeedScope.ALL;
  @State speedPerRegionText: string = '3';
  @State domain: string = '';
  @State regionCode: string = '';
  @State domainInfoText: string = '';
  @State resolving: boolean = false;
  @State testing: boolean = false;
  @State testInfo: string = '';
  /** 应用版本号，Header 上展示 */
  @State appVersion: string = '1.1.1';

  // ---------- edgetunnel 订阅上传 ----------
  @State etEnabled: boolean = false;
  @State etHost: string = '';
  @State etPassword: string = '';
  /** 0=覆盖 1=追加 */
  @State etMode: number = 0;
  @State etCustom: string = '';
  @State etPos: number = 0;
  @State etProxyOn: boolean = false;
  @State etProxyHost: string = '';
  @State etProxyPort: string = '7890';
  @State etProxyUser: string = '';
  @State etProxyPass: string = '';
  @State etStatus: string = '';
  @State etBusy: boolean = false;

  private token: CancellationToken = new CancellationToken();
  private cfg: ScanConfig = defaultScanConfig();
  private ctx: common.UIAbilityContext | undefined = undefined;

  /** 启动即检测网络：没网时明确提示，而不是让用户对着一片空白猜 */
  checkNetwork(): void {
    try {
      const net: connection.NetHandle = connection.getDefaultNetSync();
      if (net.netId === 0) {
        this.netOk = false;
        this.addLog('未检测到可用网络，请先连接 Wi-Fi 或移动数据');
      } else {
        this.netOk = true;
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.addLog('网络状态检测失败：' + err.message);
    }
  }
  /** 从 cloudflare trace 文本里取 ip= 那一行 */
  private traceIp(text: string): string {
    const lines: string[] = text.split('\n');
    for (let i = 0; i < lines.length; i++) {
      if (lines[i].indexOf('ip=') === 0) {
        return lines[i].substring(3).trim();
      }
    }
    return '';
  }

  /** 是否私有/保留地址（出现就说明流量经过了本机或内网代理） */
  private isPrivateIp(ip: string): boolean {
    if (ip.length === 0) {
      return false;
    }
    if (ip.indexOf('10.') === 0 || ip.indexOf('127.') === 0 || ip.indexOf('192.168.') === 0) {
      return true;
    }
    if (ip.indexOf('169.254.') === 0) {
      return true;
    }
    const parts: string[] = ip.split('.');
    if (parts.length >= 2) {
      const second: number = parseInt(parts[1], 10);
      if (ip.indexOf('172.') === 0 && second >= 16 && second <= 31) {
        return true;
      }
      if (ip.indexOf('100.') === 0 && second >= 64 && second <= 127) {
        return true;
      }
    }
    if (ip.indexOf('fd') === 0 || ip.indexOf('fe80') === 0 || ip === '::1') {
      return true;
    }
    return false;
  }

  /**
   * 探测网络运行环境。
   *
   * 通过 cloudflare 的 trace 接口拿出口 IP：如果拿到的是私有地址，说明流量走了本机/内网代理，
   * 这种情况下测出来的延迟和速度都不代表真实链路，先提醒用户关掉代理再测。
   * 同时把 warp 状态也带出来（cloudflare 的 WARP 会改出口路径，同样影响结果）。
   */
  checkProxyEnv(): void {
    const req = http.createHttp();
    req.request('https://www.cloudflare.com/cdn-cgi/trace', {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 6000,
      readTimeout: 6000
    }).then((resp: http.HttpResponse) => {
      req.destroy();
      if (resp.responseCode !== http.ResponseCode.OK) {
        return;
      }
      const text: string = typeof resp.result === 'string' ? resp.result as string : '';
      const ip: string = this.traceIp(text);
      this.egressIp = ip;
      const warpOn: boolean = text.indexOf('warp=on') >= 0;
      if (ip.length === 0) {
        return;
      }
      if (this.isPrivateIp(ip) || warpOn) {
        this.addLog('网络环境：出口 IP ' + ip + (warpOn ? '（WARP 已开启）' : '（私有地址）') +
          '，建议关闭代理后重新测速');
        setTimeout(() => {
          this.toast('检测到当前网络经过代理，测速结果会失真，建议先关闭代理');
        }, 700);
      } else {
        this.addLog('网络环境：出口 IP ' + ip);
      }
    }).catch((e: BusinessError) => {
      req.destroy();
      this.addLog('网络环境检测失败：' + e.message);
    });
  }

  aboutToAppear(): void {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName.length > 0) {
        this.appVersion = info.versionName;
      }
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      this.addLog('读取版本号失败：' + be.message);
    }
    this.ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;

    // EntryAbility 已在进程启动时同步读过主题偏好；拿不到才退回系统颜色
    const cached: boolean | undefined = AppStorage.get<boolean>('initialDark');
    this.dark = cached !== undefined ? cached : this.systemDark();
    this.checkNetwork();
    this.checkProxyEnv();
    ConfigStore.init(this.ctx).then(() => {
      this.themeMode = ConfigStore.theme();
      this.applyThemeMode();
      this.loadConfig();
      this.initEtConfig();
      this.glassLevel = ConfigStore.glassLevel();
   this.loadUi();
    }).catch((e: BusinessError) => {
      this.addLog('读取配置失败：' + e.message);
    });
    BarStyle.apply(this.dark);
    // 首帧：从 0.94 轻微放大到 1.0 同时淡入，做出「点击图标后快速展开到全屏」的感觉。
    // 不再有独立的启动页，冷启动全程只有系统启动窗口那一次图标 + 这一段展开动画。
    animateTo({ duration: 260, curve: Curve.FastOutSlowIn }, () => {
      this.pageOpacity = 1;
      this.pageScale = 1;
    });
    // 网络结论在首页出现后再给，避免盖住启动过程
    setTimeout(() => {
      if (!this.netOk) {
        this.toast('当前无网络连接，请先联网再开始优选');
      }
    }, 900);
  }

  /** 系统当前是否深色 */
  private systemDark(): boolean {
    try {
      const c: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      return c.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    } catch (e) {
      return true;
    }
  }

  /** 按 themeMode 计算实际 dark，并同步系统栏配色 */
  private applyThemeMode(): void {
    if (this.themeMode === ThemeMode.DARK) {
      this.dark = true;
    } else if (this.themeMode === ThemeMode.LIGHT) {
      this.dark = false;
    } else {
      this.dark = this.systemDark();
    }
    BarStyle.apply(this.dark);
    // 首帧：从 0.94 轻微放大到 1.0 同时淡入，做出「点击图标后快速展开到全屏」的感觉。
    // 不再有独立的启动页，冷启动全程只有系统启动窗口那一次图标 + 这一段展开动画。
    animateTo({ duration: 260, curve: Curve.FastOutSlowIn }, () => {
      this.pageOpacity = 1;
      this.pageScale = 1;
    });
    // 网络结论在首页出现后再给，避免盖住启动过程
    setTimeout(() => {
      if (!this.netOk) {
        this.toast('当前无网络连接，请先联网再开始优选');
      }
    }, 900);
  }

  /** 主题按钮文案 */
  private themeLabel(): string {
    if (this.themeMode === ThemeMode.DARK) {
      return '深色';
    }
    if (this.themeMode === ThemeMode.LIGHT) {
      return '浅色';
    }
    return '跟随系统';
  }

  loadConfig(): void {
    const c: ScanConfig = ConfigStore.load();
    this.cfg = c;
    this.mode = c.mode;
    this.ipVersion = c.ipVersion;
    this.port = c.port;
    this.customText = c.customText;
    this.sampleText = c.sampleCount.toString();
    this.concurrencyText = c.scanConcurrency.toString();
    this.latencyText = c.latencyLimitMs.toString();
    this.pingText = c.pingTimes.toString();
    this.speedCountText = c.speedCount.toString();
    this.speedRoundsText = c.speedRounds.toString();
    this.speedWindowText = c.speedWindowMs.toString();
    this.enableSpeed = c.enableSpeed;
    this.speedScope = c.speedScope;
    this.speedPerRegionText = c.speedPerRegion.toString();
    this.domain = c.domain;
    this.regionCode = c.regionCode;
    this.bgPath = ConfigStore.bgPath();
  }

  /** 选择一张本地图片作为应用背景（复制进沙箱，卸载前一直可用） */
  private async pickBackground(): Promise<void> {
    const ctx = this.ctx;
    if (ctx === undefined) {
      this.toast('应用上下文未就绪');
      return;
    }
    try {
      const ph: picker.PhotoViewPicker = new picker.PhotoViewPicker();
      const opt: picker.PhotoSelectOptions = new picker.PhotoSelectOptions();
      opt.MIMEType = picker.PhotoViewMIMETypes.IMAGE_TYPE;
      opt.maxSelectNumber = 1;
      const res: picker.PhotoSelectResult = await ph.select(opt);
      if (res.photoUris.length === 0) {
        return;
      }
      const dst: string = ctx.filesDir + '/bg_custom.jpg';
      const f = fileIo.openSync(res.photoUris[0], fileIo.OpenMode.READ_ONLY);
      fileIo.copyFileSync(f.fd, dst);
      fileIo.closeSync(f);
      this.bgPath = dst;
      await ConfigStore.saveBgPath(dst);
      this.addLog('已设置自定义背景图');
      this.toast('背景已更新');
    } catch (e) {
      const err = e as BusinessError;
      this.toast('选择背景失败：' + err.message);
    }
  }

  /** 恢复默认渐变背景 */
  private async clearBackground(): Promise<void> {
    this.bgPath = '';
    await ConfigStore.saveBgPath('');
    this.addLog('已恢复默认渐变背景');
    this.toast('已恢复默认背景');
  }
  intOf(s: string, def: number): number {
    const v: number = parseInt(s, 10);
    if (isNaN(v)) {
      return def;
    }
    return v;
  }

  buildConfig(): ScanConfig {
    const d: ScanConfig = defaultScanConfig();
    const c: ScanConfig = {
      mode: this.mode === ScanMode.CUSTOM ? ScanMode.CUSTOM : ScanMode.OFFICIAL,
      ipVersion: this.ipVersion === IpVersion.V6 ? IpVersion.V6 : IpVersion.V4,
      port: this.port,
      sampleCount: Math.max(1, this.intOf(this.sampleText, d.sampleCount)),
      customText: this.customText,
      pingTimes: Math.max(1, Math.min(5, this.intOf(this.pingText, d.pingTimes))),
      pingIntervalMs: d.pingIntervalMs,
      pingTimeoutMs: d.pingTimeoutMs,
      latencyLimitMs: Math.max(50, Math.min(1000, this.intOf(this.latencyText, d.latencyLimitMs))),
      scanConcurrency: Math.max(1, Math.min(maxScanConcurrency(), this.intOf(this.concurrencyText, d.scanConcurrency))),
      traceHost: d.traceHost,
      tracePath: d.tracePath,
      traceConcurrency: d.traceConcurrency,
      traceTimeoutMs: d.traceTimeoutMs,
      enableSpeed: this.enableSpeed,
      speedScope: this.speedScope,
      speedPerRegion: Math.max(1, Math.min(20, this.intOf(this.speedPerRegionText, d.speedPerRegion))),
      speedCount: Math.max(0, Math.min(999, this.intOf(this.speedCountText, d.speedCount))),
      speedRounds: Math.max(1, Math.min(3, this.intOf(this.speedRoundsText, d.speedRounds))),
      speedUrl: d.speedUrl,
      speedWindowMs: Math.max(1000, Math.min(10000, this.intOf(this.speedWindowText, d.speedWindowMs))),
      speedConcurrency: d.speedConcurrency,
      speedGapMs: d.speedGapMs,
      domain: DnsService.normalize(this.domain),
      regionCode: this.regionCode.trim().toUpperCase(),
      delayWeight: d.delayWeight,
      speedWeight: d.speedWeight,
      resultLimit: d.resultLimit
    };
    return c;
  }

  addLog(msg: string): void {
    const d: Date = new Date();
    const p = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
    const line: string = p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds()) + ' ' + msg;
    const arr: string[] = this.logs.slice();
    arr.push(line);
    if (arr.length > 200) {
      arr.shift();
    }
    this.logs = arr;
  }

  toast(msg: string): void {
    const opt: promptAction.ShowToastOptions = { message: msg, duration: 2200 };
    promptAction.showToast(opt);
  }

  doResolve(): void {
    const d: string = DnsService.normalize(this.domain);
    if (!DnsService.isValidDomain(d)) {
      this.domainInfoText = '请先填写有效域名，例如 cdn.example.com';
      return;
    }
    this.resolving = true;
    this.domainInfoText = '解析中…';
    DnsService.resolve(d).then((info: DomainInfo) => {
      this.resolving = false;
      if (info.ok) {
        let cf: number = 0;
        for (let i = 0; i < info.ips.length; i++) {
          this.addLog('解析到 ' + info.ips[i]);
        }
        this.domainInfoText = '解析到 ' + info.ips.length.toString() + ' 个地址';
      } else {
        this.domainInfoText = '解析失败：' + info.error;
      }
    }).catch((e: BusinessError) => {
      this.resolving = false;
      this.domainInfoText = '解析失败：' + e.message;
    });
  }

  startScan(): void {
    if (this.scanning) {
      return;
    }
    this.checkNetwork();
    if (!this.netOk) {
      this.toast('没有网络连接，无法开始扫描');
      return;
    }
    const c: ScanConfig = this.buildConfig();
    this.cfg = c;
    ConfigStore.save(c).then(() => {
      return;
    }).catch((e: BusinessError) => {
      this.addLog('保存配置失败：' + e.message);
    });
    this.token.reset();
    this.scanning = true;
    this.results = [];
    this.pingList = [];
    this.speedList = [];
    this.groups = [];
    this.done = 0;
    this.total = 0;
    this.passed = 0;
    this.failed = 0;
    this.logs = [];
    this.phaseText = '准备中';
    this.curTab = 0;

    const hooks: ScanHooks = new ScanHooks();
    hooks.onPhase = (phase: number, text: string) => {
      this.phaseText = text;
    };
    hooks.onProgress = (done: number, total: number, passed: number, failed: number) => {
      this.done = done;
      this.total = total;
      this.passed = passed;
      this.failed = failed;
    };
    hooks.onResult = (list: Candidate[]) => {
      this.results = list;
      this.splitResults(list);
    };
    hooks.onLog = (msg: string) => {
      this.addLog(msg);
    };

    Scanner.runPing(c, hooks, this.token).then((list: Candidate[]) => {
      // 用户中途点了「停止」：runPing 仍会正常返回已收集的结果，
      // 这里必须拦住，否则会继续走到「自动进入第二轮测速」。
      if (this.token.isCancelled()) {
        this.scanning = false;
        this.phaseText = '已停止';
        this.addLog('已停止：不再继续后续阶段');
        return;
      }
      this.results = list;
      this.scanning = false;
      this.phaseText = '第一轮完成';
      this.splitResults(list);
      if (this.pingList.length === 0) {
        // 一个都没通过：明确告诉用户，而不是给一片空白
        const v6: boolean = c.ipVersion === IpVersion.V6;
        this.phaseText = v6 ? 'IPv6 无可用节点' : '没有可用节点';
        this.addLog(v6
          ? '第一轮没有通过的节点。若当前网络不支持 IPv6，或该网段不可达，都会是这个结果。'
          : '第一轮没有通过的节点。请检查网络连接，或调高「延迟上限」。');
        this.toast(v6 ? '当前网络可能不支持 IPv6，未发现可用节点' : '没有可用节点，请检查网络或调高延迟上限');
        this.curTab = 1;
        return;
      }
      const scope: number = c.speedScope;
      if (!c.enableSpeed) {
        this.addLog('第一轮筛选完成（测速已关闭），可在「筛选」页查看地区分布');
        this.curTab = 1;
        return;
      }
      if (scope === SpeedScope.REGION) {
        // 地区测速需要用户先看地区码再决定，停在筛选页
        this.addLog('第一轮筛选完成，请填地区码后点「开始测速」，或在扫描页改选「完全测速 / 全部地区」');
        this.curTab = 1;
        return;
      }
      // 完全测速 / 全部地区：一气呵成，直接进入第二轮
      this.addLog('第一轮筛选完成，自动继续测速…');
      this.curTab = 2;
      this.startSpeedTest();
    }).catch((e: BusinessError) => {
      this.scanning = false;
      this.phaseText = '出错';
      this.addLog('扫描异常：' + e.message);
    });
  }

  /** 第二轮：只对第一轮通过的节点测速（可先填地区码缩小范围） */
  startSpeedTest(): void {
    if (this.scanning) {
      return;
    }
    if (this.pingList.length === 0) {
      this.toast('请先在「扫描」页完成第一轮筛选');
      return;
    }
    const c: ScanConfig = this.buildConfig();
    this.cfg = c;
    ConfigStore.save(c).then(() => {
      return;
    }).catch((e: BusinessError) => {
      this.addLog('保存配置失败：' + e.message);
    });
    this.token.reset();
    this.scanning = true;
    this.done = 0;
    this.total = 0;
    // 换地区/换模式重测时，必须清空上一轮的速度结果，否则会残留别的地区的节点
    this.speedList = [];
    this.phaseText = '准备测速';
    this.curTab = 2;

    const hooks: ScanHooks = new ScanHooks();
    hooks.onPhase = (phase: number, text: string) => {
      this.phaseText = text;
    };
    hooks.onProgress = (done: number, total: number, passed: number, failed: number) => {
      this.done = done;
      this.total = total;
    };
    hooks.onResult = (list: Candidate[]) => {
      this.results = list;
      this.splitResults(list);
    };
    hooks.onLog = (msg: string) => {
      this.addLog(msg);
    };
    // 测速页先把「全部待测节点」铺出来，再逐个把状态刷成测速中/完成；
    // 排序留到全部结束再做，避免列表在测速过程中不断上蹿下跳。
    hooks.onSpeedInit = (targets: Candidate[]) => {
      this.speedList = targets.slice();
      const st: number[] = [];
      for (let i = 0; i < targets.length; i++) {
        st.push(0);
      }
      this.speedStates = st;
    };
    hooks.onSpeedTick = (index: number, cand: Candidate, done: boolean) => {
      const st: number[] = this.speedStates.slice();
      if (index >= 0 && index < st.length) {
        st[index] = done ? (cand.speedOk ? 2 : 3) : 1;
      }
      this.speedStates = st;
      const list: Candidate[] = this.speedList.slice();
      if (index >= 0 && index < list.length) {
        list[index] = cand;
      }
      this.speedList = list;
    };

    Scanner.runSpeed(c, this.pingList, hooks, this.token).then(() => {
      if (this.token.isCancelled()) {
        // 被用户停止时也要复位 scanning，否则「重新测速」按钮会被
        // startSpeedTest 开头的 if (this.scanning) return 挡住，看起来像没反应。
        this.scanning = false;
        this.phaseText = '已停止';
        this.addLog('已停止测速');
        return;
      }
      this.scanning = false;
      this.phaseText = '测速完成';
      Ranker.apply(this.results, c);
      this.splitResults(this.results);
      this.addLog('第二轮测速完成，共 ' + this.speedList.length.toString() + ' 个节点');
      // 开了自动上传就把这批结果推到 edgetunnel 订阅
      if (this.etEnabled && this.etHost.trim().length > 0) {
        this.uploadEdgeTunnel(true);
      }
    }).catch((e: BusinessError) => {
      this.scanning = false;
      this.phaseText = '测速出错';
      this.addLog('测速异常：' + e.message);
    });
  }
  stopScan(): void {
    // 先取消令牌，再清状态：所有异步回调都会在入口处检查 isCancelled 并直接返回，
    // 避免「点了停止，页面却跳去测速页、后台还在跑」。
    this.token.cancel();
    this.scanning = false;
    this.phaseText = '已停止';
    this.addLog('用户停止了扫描');
  }

  async doExport(fmt: ExportFormat): Promise<void> {
    if (this.speedList.length === 0) {
      this.toast('还没有测速结果');
      return;
    }
    if (this.ctx === undefined || this.ctx === null) {
      this.toast('上下文未就绪');
      return;
    }
    const opt = defaultExportOptions();
    opt.format = fmt;
    opt.onlyQualified = false;
    let text: string = '';
    if (fmt === ExportFormat.CSV) {
      text = Exporter.toCsv(this.speedList, opt);
    } else {
      text = Exporter.toText(this.speedList, opt);
    }
    const name: string = Exporter.suggestFileName(fmt, this.cfg);
    try {
      const saved: string = await FileSaver.saveText(this.ctx, name, text);
      if (saved.length === 0) {
        this.toast('已取消保存');
        this.addLog('导出已取消');
        return;
      }
      this.toast('已保存：' + saved);
      this.addLog('导出 ' + name + ' → ' + saved);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.toast('保存失败：' + err.message);
      this.addLog('导出失败：' + err.message);
    }
  }
  // ---------- 主题色 ----------
  bg1(): string {
    return this.dark ? '#09090B' : '#F5F7FC';
  }

  bg2(): string {
    return this.dark ? '#111114' : '#E9EEFB';
  }

  cardBg(): string {
    const a: string = this.cardLevelAlpha().toFixed(2);
    return this.dark ? ('rgba(48,52,64,' + a + ')') : ('rgba(255,255,255,' + a + ')');
  }

  lineC(): string {
    return this.dark ? 'rgba(255,255,255,0.08)' : 'rgba(15,23,42,0.08)';
  }

  txt(): string {
    return this.dark ? '#FAFAFA' : '#0F172A';
  }

  txt2(): string {
    return this.dark ? '#A1A1AA' : '#475569';
  }

  txt3(): string {
    return this.dark ? '#8B8B95' : '#94A3B8';
  }

  soft(): string {
    return this.dark ? 'rgba(255,255,255,0.06)' : 'rgba(15,23,42,0.05)';
  }

  inputBg(): string {
    return this.dark ? 'rgba(255,255,255,0.06)' : 'rgba(15,23,42,0.04)';
  }

  coloText(c: Candidate): string {
    if (c.colo.length === 0) {
      return '未知地区';
    }
    return Geo.placeZh(c.colo.toUpperCase());
  }

  delayText(c: Candidate): string {
    const d: number = Ranker.delayOf(c);
    if (d < 0) {
      return '—';
    }
    return Math.round(d).toString() + ' ms';
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // 页面底色：有自定义背景图时用图片（objectFit Cover 自适应手机/平板/电脑），
      // 并在其上叠一层半透明蒙版保证文字可读；没设置时回落到渐变。
      if (this.bgPath.length > 0) {
        Image('file://' + this.bgPath)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(this.bgBlurPx())
          .brightness(this.bgBrightFactor())
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.dark ? 'rgba(9,9,11,0.62)' : 'rgba(245,247,252,0.72)')
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      } else {
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 160,
            colors: this.dark
              ? [['#0C0D12', 0.0], ['#171A24', 0.45], ['#202433', 1.0]]
              : [['#FFFFFF', 0.0], ['#FAFCFF', 0.55], ['#F1F5FC', 1.0]]
          })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      }

      // 正常流式布局：标题区在最顶上直接占位，不再用覆盖层遮罩
        // 顶层：标题层，与模糊条同一垂直位置，全程不做任何模糊
        Column() {
          Stack({ alignContent: Alignment.TopStart }) {

            // 标题文字画在模糊条之上，自身不模糊

            // 顶部渐变虚化：40 条 2.4vp 细条，半径 30→0.3 立方递减，无明显分界线
            Column() {
              Row() {
                Text('CFLark')
                  .fontSize(26)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.txt())
                Text('v' + this.appVersion)
                  .fontSize(12)
                  .fontColor(this.txt3())
                  .margin({ left: 8, top: 8 })
              }
              .alignItems(VerticalAlign.Bottom)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding({ left: 20, right: 20, top: px2vp(this.statusBarPx) + 10 })
          }
          .width('100%')
        }
        .width('100%')
        .position({ x: 0, y: 0 })

        .zIndex(3)


        Stack({ alignContent: Alignment.Top }) {
        Tabs({ index: this.curTab, barPosition: BarPosition.End }) {
          TabContent() {
            Column() {
              this.ScanPage()
            }
            .width('100%')
            .height('100%')
            .padding({ top: 8 })
          }.tabBar(this.TabItem('扫描', 0))

          TabContent() {
            Column() {
              this.PingPage()
            }
            .width('100%')
            .height('100%')
            .padding({ top: 8 })
          }.tabBar(this.TabItem('筛选', 1))

          TabContent() {
            Column() {
              this.SpeedPage()
            }
            .width('100%')
            .height('100%')
            .padding({ top: 8 })
          }.tabBar(this.TabItem('测速', 2))
    TabContent() {
      Column() {

        this.SettingsPage()
      }
      .width('100%')
      .height('100%')
      .padding({ top: 8 })
    }.tabBar(this.TabItem('设置', 3))
        }
        .width('100%')
        .height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .barHeight(0)
        .barBackgroundColor(Color.Transparent)
        .barBackgroundBlurStyle(BlurStyle.NONE)
        .backgroundColor(Color.Transparent)
        .scrollable(false)
        .onChange((index: number) => {
          if (index !== this.curTab) {
            this.anyScrollY = 0;
          }
          this.curTab = index;
        })


        // 顶部渐变虚化：48 层，层高 5.2vp / 步进 3.0vp（重叠 2.2vp）→ 每像素由 2~3 层不同半径叠加，消除条带接缝
        Stack({ alignContent: Alignment.TopStart }) {
          Row().width('100%').height(2.4).position({ x: 0, y: 0 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 1 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 2 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 3 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 4 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 5 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 6 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 7 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 8 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 9 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 10 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 11 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 12 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 13 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 14 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 15 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 16 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 17 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 18 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 19 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 20 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 21 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 22 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 23 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 24 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 25 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 26 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 27 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 28 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 29 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 30 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 31 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 32 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 33 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 34 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 35 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 36 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 37 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 38 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 39 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 40 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 41 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 42 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 43 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 44 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 45 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 46 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 47 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 48 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 49 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 50 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 51 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 52 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 53 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 54 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 55 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 56 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 57 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 58 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 59 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 60 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 61 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 62 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 63 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 64 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 65 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 66 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 67 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 68 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 69 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 70 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 71 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 72 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 73 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 74 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 75 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 76 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 77 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 78 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 79 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 80 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 81 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 82 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 83 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 84 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 85 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 86 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 87 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 88 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 89 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 90 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 91 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 92 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 93 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 94 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 95 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 96 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 97 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 98 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 99 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 100 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 101 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 102 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 103 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 104 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 105 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 106 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 107 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 108 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 109 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 110 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 111 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 112 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 113 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 114 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 115 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 116 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 117 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 118 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 119 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 120 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 121 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 122 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 123 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 124 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 125 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 126 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 127 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 128 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 129 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 130 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 131 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 132 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height(132.0)
        .zIndex(2)
        .hitTestBehavior(HitTestMode.None)
          // （顶部渐变层暂时移除，先确认列表滑动是否恢复）

        }
        .width('100%')
        .layoutWeight(1)
      .width('100%')
      .height('100%')
      // 已开全屏：背景由下层 Stack 铺满，这里把「标题 / 按钮 / 列表」整体压到状态栏下方，
      // 避免标题和状态栏时间、电池图标叠在一起。
    .padding({ top: 0 })
      .opacity(this.pageOpacity)
    .scale({ x: this.pageScale, y: this.pageScale })
      // 底部渐变虚化：36 层，层高 5.2vp / 步进 2.9vp（重叠 2.3vp），最底部最强、向上递减——与顶部共用同一套参数
      Stack({ alignContent: Alignment.TopStart }) {
          Row().width('100%').height(2.4).position({ x: 0, y: 0 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 1 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 2 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 3 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 4 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 5 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 6 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 7 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 8 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 9 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 10 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 11 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 12 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 13 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 14 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 15 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 16 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 17 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 18 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 19 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 20 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 21 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 22 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 23 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 24 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 25 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 26 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 27 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 28 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 29 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 30 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 31 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 32 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 33 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 34 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 35 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 36 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 37 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 38 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 39 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 40 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 41 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 42 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 43 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 44 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 45 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 46 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 47 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 48 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 49 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 50 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 51 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 52 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 53 }).backdropBlur(0.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 54 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 55 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 56 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 57 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 58 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 59 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 60 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 61 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 62 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 63 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 64 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 65 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 66 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 67 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 68 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 69 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 70 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 71 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 72 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 73 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 74 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 75 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 76 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 77 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 78 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 79 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 80 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 81 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 82 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 83 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 84 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 85 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 86 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 87 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 88 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 89 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 90 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 91 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 92 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 93 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 94 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 95 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 96 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 97 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 98 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 99 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 100 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 101 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 102 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 103 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 104 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 105 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
          Row().width('100%').height(2.4).position({ x: 0, y: 106 }).backdropBlur(32.5).hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height(106.7)

      .zIndex(2)
      .hitTestBehavior(HitTestMode.None)
      this.BottomNav()
      // 右下角「回到顶部」悬浮按钮：扫描 / 筛选 / 测速 / 设置 四个页面通用，
      // 当前页向下滚动超过一屏（420vp）后出现。
      if (this.anyScrollY > 420) {
        Stack() {
          Text('↑')
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
        }
        .width(46)
        .height(46)
        .borderRadius(23)
        .backgroundColor(this.dark ? 'rgba(39,39,46,0.92)' : 'rgba(255,255,255,0.94)')
        .border({ width: 1, color: this.lineC() })
        .shadow({ radius: 12, color: 'rgba(0,0,0,0.28)', offsetX: 0, offsetY: 4 })
        .margin({ right: 18, bottom: this.pageBottomPad() + 8 })
        .onClick(() => {
          if (this.curTab === 0) {
            this.scanScroller.scrollEdge(Edge.Top);
          } else if (this.curTab === 1) {
            this.pingScroller.scrollEdge(Edge.Top);
          } else if (this.curTab === 2) {
            this.speedScroller.scrollEdge(Edge.Top);
          } else {
            this.settingsScroller.scrollEdge(Edge.Top);
          }
          this.anyScrollY = 0;
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.dark ? '#0B0B12' : '#F5F7FC')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((oldV: Area, newV: Area) => {
      const w: number = newV.width as number;
      if (w > 0 && Math.abs(w - this.winW) > 1) {
        this.winW = w;
      }
    })
  }

  @Builder Header() {
    Column() {
      Text('CFLark')
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.txt())
      Text('Cloudflare 智能优选 · v' + this.appVersion)
        .fontSize(12)
        .fontColor(this.txt3())
        .margin({ top: 2 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: 20, right: 20 })
  }

  @Builder ActionBar() {
    Column() {

      // 状态文字 + 进度条放在按钮下方
      Row() {
        Text(this.total > 0 ? (this.done.toString() + '/' + this.total.toString()) : '')
          .fontSize(12)
          .fontColor(this.txt3())
      }
      .width('100%')
      .margin({ top: 10 })

      if (this.scanning || this.total > 0) {
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('100%')
            .height(9)
            .backgroundColor(this.soft())
            .borderRadius(3)
          Row()
            .width(((this.total > 0 ? this.done / this.total : 0) * 100).toFixed(1) + '%')
            .height(9)
            .linearGradient({
              angle: 90,
              colors: this.done >= this.total && this.total > 0
                ? [['#10B981', 0.0], ['#34D399', 1.0]]
                : [['#4F46E5', 0.0], ['#8B95FF', 1.0]]
            })
            .borderRadius(3)
        }
        .width('100%')
        .height(9)
        .margin({ top: 6 })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: 1600 })
    .padding({ left: 0, right: 0, top: 0, bottom: 14 })
  }
  /**
   * 光感等级 → 底部胶囊的系统毛玻璃材质。
   * 只在这 64vp 的小面积上用 BlurStyle —— 卡片之前用 COMPONENT_THICK 时，
   * 平板上的大卡片会被系统把材质自身的灰调放大成深灰，所以卡片保持手绘半透明。
   */


  /** 当前设备是否支持系统沉浸材质（不支持的设备自动退回手绘玻璃） */
  matSupported(): boolean {
    return uiMaterial.isImmersiveMaterialSupported();
  }

  /**
   * 材质等级：自适应 / 精致 / 柔和 / 平滑 → 系统沉浸材质厚度。
   * 自适应时读系统给本机的算力档位（getGlobalMaterialLevel）。
   */
  private styleOfLevel(): uiMaterial.ImmersiveStyle {
    if (this.matLevel === 1) {
      return uiMaterial.ImmersiveStyle.THICK;        // 精致
    }
    if (this.matLevel === 2) {
      return uiMaterial.ImmersiveStyle.THIN;         // 柔和
    }
    if (this.matLevel === 3) {
      return uiMaterial.ImmersiveStyle.ULTRA_THIN;   // 平滑
    }
    const lv: uiMaterial.MaterialLevel = uiMaterial.getGlobalMaterialLevel();
    if (lv === uiMaterial.MaterialLevel.EXQUISITE) {
      return uiMaterial.ImmersiveStyle.REGULAR;
    }
    if (lv === uiMaterial.MaterialLevel.GENTLE) {
      return uiMaterial.ImmersiveStyle.THIN;
    }
    return uiMaterial.ImmersiveStyle.ULTRA_THIN;
  }

  /** 材质类型/等级名称，用于设置页状态提示 */
  /** 胶囊底色：随「材质类型/材质等级」变化，使材质选项可见生效 */
  private barTint(): string {
    const a: number = (this.matType === 2 || !this.globalImmersion) ? 0.96 : (this.matLevel === 1 ? 0.84 : (this.matLevel === 2 ? 0.90 : 0.94));
    const s: string = a.toFixed(2);
    if (this.dark) {
      return 'rgba(30,32,40,' + s + ')';
    }
    return 'rgba(255,255,255,' + s + ')';
  }

  private matTypeName(): string {
    if (this.matType === 1) {
      return '沉浸';
    }
    if (this.matType === 2) {
      return '无材质';
    }
    return '自适应';
  }

  private matLevelName(): string {
    if (this.matLevel === 1) {
      return '精致';
    }
    if (this.matLevel === 2) {
      return '柔和';
    }
    if (this.matLevel === 3) {
      return '平滑';
    }
    return '自适应';
  }

  /**
   * 底部胶囊的系统沉浸材质。
   * 注意：这里刻意不使用 colorInvert，也不给白色 lightEffect —— 之前正是这两项
   * 让「等级越高、材质越厚」时反而整条导航越拉越白（浅色底 + 白色高光叠加）。
   * 现在改成带一点页面底色的深/浅中性 tint，厚度只影响通透度，不影响白度。
   */
  private tabBarMaterial(): uiMaterial.Material {
    // 缓存：避免每次 rebuild 都 new 一个材质对象（切档卡顿的主因）
    const key: string = (this.matSupported() ? '1' : '0') + '|' + (this.globalImmersion ? '1' : '0') + '|' +
      this.matType.toString() + '|' + this.matLevel.toString() + '|' + (this.dark ? '1' : '0');
    if (this.matCacheKey === key) {
      return this.matCached;
    }
    this.matCacheKey = key;
    if (!this.matSupported() || !this.globalImmersion || this.matType === 2) {
      this.matCached = uiMaterial.Material.empty;
      return this.matCached;
    }
    const opt: uiMaterial.ImmersiveOptions = {
      style: this.styleOfLevel(),
      materialColor: this.dark ? 'rgba(14,16,22,0.42)' : 'rgba(228,233,244,0.18)',
      applyShadow: true,
      interactive: true,
      lightEffect: { color: this.dark ? '#26FFFFFF' : '#33FFFFFF' }
    };
    this.matCached = new uiMaterial.ImmersiveMaterial(opt);
    return this.matCached;
  }

  /** 光感等级对卡片厚度的影响：等级越高卡片越实、阴影越深 */
  private cardLevelAlpha(): number {
    if (this.matLevel === 1) {
      return 0.62;
    }
    if (this.matLevel === 2) {
      return 0.52;
    }
    if (this.matLevel === 3) {
      return 0.34;
    }
    return 0.44;
  }

  private cardShadowR(): number {
    if (this.matLevel === 1) {
      return 18;
    }
    if (this.matLevel === 2) {
      return 13;
    }
    if (this.matLevel === 3) {
      return 6;
    }
    return 10;
  }

  /** 光感等级的名称，用于设置页状态提示 */
  private glassLevelName(): string {
    if (this.glassLevel === 0) {
      return '弱';
    }
    if (this.glassLevel === 1) {
      return '标准';
    }
    if (this.glassLevel === 2) {
      return '强';
    }
    return '极致';
  }

  /** 系统沉浸材质档位名称（对齐 uiMaterial.ImmersiveStyle） */
  private glassStyleName(): string {
    if (this.glassLevel === 0) {
      return 'Ultra Thin';
    }
    if (this.glassLevel === 1) {
      return 'Thin';
    }
    if (this.glassLevel === 2) {
      return 'Regular';
    }
    return 'Thick';
  }

  /** 底部胶囊宽度（vp） */
  private tabBarW(): number {
    if (this.winW >= 900) {
      return 460;
    }
    return this.winW > 240 ? Math.min(320, this.winW * 0.80) : 300;
  }




  /** 主题色（对齐参考项目的 6 套配色，默认灰豆沙粉） */
  private themeColorAt(idx: number): string {
    if (idx === 0) {
      return '#D8C24F'; // 柠檬黄
    }
    if (idx === 1) {
      return '#E8D2A6'; // 奶油黄
    }
    if (idx === 2) {
      return '#A6BFA1'; // 鼠尾草绿
    }
    if (idx === 3) {
      return '#93A9C9'; // 雾霾蓝
    }
    if (idx === 4) {
      return '#C9A3A6'; // 灰豆沙粉
    }
    return '#2E2E33';   // 清透炭黑
  }

  private themeColorName(idx: number): string {
    if (idx === 0) {
      return '柠檬黄';
    }
    if (idx === 1) {
      return '奶油黄';
    }
    if (idx === 2) {
      return '鼠尾草绿';
    }
    if (idx === 3) {
      return '雾霾蓝';
    }
    if (idx === 4) {
      return '灰豆沙粉';
    }
    return '清透炭黑';
  }

  /** 当前主题色：主按钮、选中 chip、滑块都用它 */
  accent(): string {
    return this.themeColorAt(this.themeColorIdx);
  }

  /** 系统材质档位名称（设置页提示用） */
  private styleName(): string {
    const s: uiMaterial.ImmersiveStyle = this.styleOfLevel();
    if (s === uiMaterial.ImmersiveStyle.ULTRA_THIN) {
      return 'Ultra Thin';
    }
    if (s === uiMaterial.ImmersiveStyle.THIN) {
      return 'Thin';
    }
    if (s === uiMaterial.ImmersiveStyle.REGULAR) {
      return 'Regular';
    }
    if (s === uiMaterial.ImmersiveStyle.THICK) {
      return 'Thick';
    }
    return 'Ultra Thick';
  }

  /** 背景图模糊半径（0~50vp） */
  private bgBlurPx(): number {
    return this.bgBlurPct / 100 * 50;
  }

  /** 背景图亮度系数：50% = 1.0 */
  private bgBrightFactor(): number {
    return this.bgBrightPct / 50;
  }

  loadUi(): void {
    const c: UiConfig = ConfigStore.ui();
    this.globalImmersion = c.globalImmersion;
    this.matType = c.matType;
    this.matLevel = c.matLevel;
    this.themeColorIdx = c.themeColor;
    this.bgBlurPct = c.bgBlur;
    this.bgBrightPct = c.bgBright;
  }

  saveUi(): void {
    const c: UiConfig = {
      globalImmersion: this.globalImmersion,
      matType: this.matType,
      matLevel: this.matLevel,
      themeColor: this.themeColorIdx,
      bgBlur: this.bgBlurPct,
      bgBright: this.bgBrightPct
    };
    ConfigStore.saveUi(c).catch((e: BusinessError) => {
      this.addLog('保存外观设置失败：' + e.message);
    });
  }

  setThemeMode(m: number): void {
    this.themeMode = m;
    this.applyThemeMode();
    ConfigStore.saveTheme(m).catch((e: BusinessError) => {
      this.addLog('保存主题失败：' + e.message);
    });
  }
  /** 底部悬浮导航：原生 Tabs（隐藏系统页签）作页面宿主，导航层只负责切页，不做拖动、不做柔光 */
  @Builder BottomNav() {
    Row() {
      Row() {
        this.NavItem(0)
        this.NavItem(1)
        this.NavItem(2)
        this.NavItem(3)
      }
      .width('100%')
      .constraintSize({ maxWidth: 360 })
      .height(62)
      .padding({ left: 6, right: 6, top: 6, bottom: 6 })
      .backgroundColor(this.dark ? '#1E2028' : '#FFFFFF')
      // 导航与标题一致：不使用材质模糊，保持纯底色（避免被底部虚化影响）
      .borderRadius(31)
      .border({ width: 1, color: this.dark ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.05)' })
      .shadow({ radius: 16, color: this.dark ? 'rgba(0,0,0,0.45)' : 'rgba(15,23,42,0.12)', offsetX: 0, offsetY: 6 })
    }
    .width('100%')
    .padding({ left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .margin({ bottom: px2vp(this.navBarPx) + 26 })
    .zIndex(10)
  }

  /** 单个页签：选中时只加一层淡色圆角底 + 主题色图标/文字，不做发光 */
  @Builder NavItem(index: number) {
    Column() {
      Column() {
        SymbolGlyph(this.tabIcon(index))
          .fontSize(20)
          .fontColor([this.curTab === index ? this.accent() : this.txt3()])
        Text(this.tabLabel(index))
          .fontSize(10)
          .margin({ top: 2 })
          .fontWeight(this.curTab === index ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.curTab === index ? this.accent() : this.txt3())
      }
      .width('100%')
      .height(46)
      .borderRadius(14)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.curTab === index ? this.accentSoft() : Color.Transparent)
      .animation({ duration: 180, curve: Curve.EaseOut })
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.switchTab(index);
    })
  }

  /** 切页统一入口：只改 curTab，不重启扫描、不动业务状态 */
  private switchTab(index: number): void {
    if (index === this.curTab) {
      return;
    }
    this.anyScrollY = 0;
    animateTo({ duration: 200, curve: Curve.EaseInOut }, () => {
      this.curTab = index;
    });
  }

  /** 导航栏宽度：手机取屏宽 - 48，平板/2in1 上限 360vp */
  private navBarW(): number {
    const w: number = this.winW > 0 ? this.winW : 360;
    return Math.min(360, w - 48);
  }

  /** 页面底部避让：导航 62 + 悬浮 12 + 系统手势区 + 16 余量（只加一次，避免双重留白） */
  private pageBottomPad(): number {
    return 62 + 26 + px2vp(this.navBarPx) + 16;
  }
  private tabLabel(index: number): string {
    if (index === 0) {
      return '扫描';
    }
    if (index === 1) {
      return '筛选';
    }
    if (index === 2) {
      return '测速';
    }
    return '设置';
  }

  /** 浅光版主题色：向白混合约 60%，用于选中图标/文字，保证是淡光而不是浓色 */
  private accentPale(): string {
    const idx: number = this.themeColorIdx;
    if (idx === 0) { return '#EFE7A6'; }
    if (idx === 1) { return '#F5EAD4'; }
    if (idx === 2) { return '#D6E3D4'; }
    if (idx === 3) { return '#CDD9E8'; }
    if (idx === 4) { return '#E7D6D7'; }
    return this.dark ? '#8A8A92' : '#6E6E76';
  }
  /** 选中态底色：主题色的极淡版本 */
  private accentSoft(): string {
    if (this.dark) {
      return 'rgba(255,255,255,0.10)';
    }
    return 'rgba(0,0,0,0.045)';
  }

  /**
   * 胶囊的系统毛玻璃厚度：由「材质类型 / 材质等级」共同决定。
   * 关闭全局沉浸光感、或材质类型选「无材质」时退化为纯半透明底色。
   */
  private barBlurStyle(): BlurStyle {
    if (!this.globalImmersion || this.matType === 2) {
      return BlurStyle.NONE;
    }
    const s: uiMaterial.ImmersiveStyle = this.styleOfLevel();
    if (s === uiMaterial.ImmersiveStyle.ULTRA_THIN) {
      return BlurStyle.BACKGROUND_THIN;
    }
    if (s === uiMaterial.ImmersiveStyle.THIN) {
      return BlurStyle.BACKGROUND_THIN;
    }
    if (s === uiMaterial.ImmersiveStyle.REGULAR) {
      return BlurStyle.BACKGROUND_REGULAR;
    }
    return BlurStyle.COMPONENT_THICK;
  }
  /** 底部页签图标（系统 Symbol） */
  private tabIcon(index: number): Resource {
    if (index === 0) {
      return $r('sys.symbol.wifi');
    }
    if (index === 1) {
      return $r('sys.symbol.line_3_horizontal');
    }
    if (index === 2) {
      return $r('sys.symbol.bolt');
    }
    return $r('sys.symbol.gearshape');
  }

  /** 底部玻璃胶囊里的单个页签 */
  @Builder TabItem(label: string, index: number) {
    Column() {
      SymbolGlyph(this.tabIcon(index))
        .fontSize(19)
        .fontColor([this.curTab === index ? (this.dark ? this.accent() : this.accentPale()) : this.txt3()])
        .margin({ bottom: 2 })
      Text(label)
        .fontSize(10)
        .maxLines(1)
        .width('100%')
        .textAlign(TextAlign.Center)
        .fontWeight(this.curTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.curTab === index ? (this.dark ? this.accent() : this.accentPale()) : this.txt3())
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder ScanPage() {
    Column() {
        // 顶部透明占位：约六行字符高度，纯透明，仅用于把下方卡片整体下移
      if (this.winW >= 900) {
        // 平板 / 电脑：左侧全是参数，右侧是「开始优选 + 进度条 + 运行日志」
        Row() {
          Scroll(this.scanScroller) {
            Column() {
              GridRow({
                columns: { sm: 12, md: 12, lg: 12 },
                gutter: { x: 14, y: 14 },
                breakpoints: { value: ['600vp', '900vp'], reference: BreakpointsReference.WindowSize }
              }) {
                GridCol({ span: { sm: 12, md: 12, lg: 12 } }) {
                  this.CardSource()
                }
                GridCol({ span: { sm: 12, md: 12, lg: 12 } }) {
                  this.CardPort()
                }
                GridCol({ span: { sm: 12, md: 12, lg: 12 } }) {
                  this.CardParam()
                }
                GridCol({ span: { sm: 12, md: 12, lg: 12 } }) {
                  this.CardSpeed()
                }

              }
              .width('100%')

              Column().height(104)
            }
            .width('100%')
            .padding({ left: 16, right: 6, top: 10 })
            .constraintSize({ maxWidth: 820 })
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onScroll(() => {
            this.scanScrollY = this.scanScroller.currentOffset().yOffset;
            this.anyScrollY = this.scanScrollY;
          })

          Column() {
            this.ActionBar()
            // 运行日志做成一整块面板：撑满右列剩余高度，内部自己滚动
            Column() {
              Scroll() {
                this.CardLog(true)
              }
              .width('100%')
              .layoutWeight(1)
              .align(Alignment.TopStart)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }
            .width('100%')
            .layoutWeight(1)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
            .padding({ left: 16, right: 16, top: 16, bottom: this.pageBottomPad() })
            .margin({ bottom: 16 })
          }
          .width(420)
          .height('100%')
          .padding({ left: 6, right: 16, top: 10 })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .constraintSize({ maxWidth: 1320 })
      } else {
        // 手机：单列，从上到下依次是 按钮 → 进度条 → 参数卡片 → 运行日志
        Scroll(this.scanScroller) {
          Column() {
            this.ActionBar()

            GridRow({
              columns: { sm: 12, md: 12, lg: 12 },
              gutter: { x: 14, y: 14 },
              breakpoints: { value: ['600vp', '900vp'], reference: BreakpointsReference.WindowSize }
            }) {
              GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
                this.CardSource()
              }
              GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
                this.CardPort()
              }
              GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
                this.CardParam()
              }
              GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
                this.CardSpeed()
              }

              GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
                this.CardLog(false)
              }
            }
            .width('100%')

            Column().height(104)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: px2vp(this.statusBarPx) + 66, bottom: this.pageBottomPad() })
          .constraintSize({ maxWidth: 1600 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onScroll(() => {
          this.scanScrollY = this.scanScroller.currentOffset().yOffset;
          this.anyScrollY = this.scanScrollY;
        })
      }
    }
    .width('100%')
    .height('100%')
  }
  @Builder CardTitle(title: string, icon: Resource) {
    Row() {
      SymbolGlyph(icon)
        .fontSize(16)
        .fontColor([this.txt2()])
        .margin({ right: 8 })
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.txt())
      Blank()
    }
    .width('100%')
  }

  @Builder FieldRow(label: string, value: string, onChange: (v: string) => void) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(this.txt2())
        .width(110)
      TextInput({ text: value })
        .layoutWeight(1)
        .height(40)
        .fontSize(13)
        .fontColor(this.txt())
        .backgroundColor(this.inputBg())
        .borderRadius(10)
        .onChange(onChange)
    }
    .width('100%')
    .margin({ top: 8 })
  }

  @Builder SegRow(label: string, items: string[], current: number, onPick: (i: number) => void) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(this.txt2())
        .width(110)
      Row() {
        ForEach(items, (item: string, index: number) => {
          Text(item)
            .fontSize(12)
            .fontColor(current === index ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(current === index ? this.accent() : this.soft())
            .borderRadius(9)
            .margin({ right: index === items.length - 1 ? 0 : 6 })
            .onClick(() => {
              onPick(index);
            })
        }, (item: string, index: number) => item + '#' + index.toString())
      }
      .layoutWeight(1)
    }
    .width('100%')
    .margin({ top: 8 })
  }

  @Builder CardSource() {
    Column() {
      this.CardTitle('候选来源', $r('sys.symbol.wifi'))
      // 开始优选：紧贴「候选来源」标题下方
      Row() {
        Text(this.scanning ? '停止' : '开始优选')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .width('100%')
          .height(48)
          .textAlign(TextAlign.Center)
          .backgroundColor(this.scanning ? BAD_C : this.accent())
          .borderRadius(14)
          .onClick(() => {
            if (this.scanning) {
              this.stopScan();
            } else {
              this.startScan();
            }
          })
      }
      .width('100%')
      .margin({ top: 20, bottom: 2 })
      Row() {
        Text(this.mode === ScanMode.OFFICIAL ? '官方 IP 段' : '自定义')
          .fontSize(12)
          .fontColor(this.txt2())
          .width(110)
        Row() {
          Text('官方 IP 段')
            .fontSize(12)
            .fontColor(this.mode === ScanMode.OFFICIAL ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.mode === ScanMode.OFFICIAL ? this.accent() : this.soft())
            .borderRadius(9)
            .onClick(() => {
              this.mode = ScanMode.OFFICIAL;
            })
          Text('自定义')
            .fontSize(12)
            .fontColor(this.mode === ScanMode.CUSTOM ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.mode === ScanMode.CUSTOM ? this.accent() : this.soft())
            .borderRadius(9)
            .margin({ left: 6 })
            .onClick(() => {
              this.mode = ScanMode.CUSTOM;
            })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 10 })

      Row() {
        Text('IP 版本')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(110)
        Row() {
          Text('IPv4')
            .fontSize(12)
            .fontColor(this.ipVersion === IpVersion.V4 ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.ipVersion === IpVersion.V4 ? this.accent() : this.soft())
            .borderRadius(9)
            .onClick(() => {
              this.ipVersion = IpVersion.V4;
            })
          Text('IPv6')
            .fontSize(12)
            .fontColor(this.ipVersion === IpVersion.V6 ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.ipVersion === IpVersion.V6 ? this.accent() : this.soft())
            .borderRadius(9)
            .margin({ left: 6 })
            .onClick(() => {
              this.ipVersion = IpVersion.V6;
            })
        }
        .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 8 })

      if (this.mode === ScanMode.CUSTOM) {
        Row() {
          Text('从文件导入（txt / csv，每行一个地址）')
            .fontSize(12)
            .fontColor(this.accent())
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(this.soft())
            .borderRadius(9)
            .onClick(() => {
              this.importIpFile();
            })
          Blank()
        }
        .width('100%')
        .margin({ top: 10 })

        TextArea({ text: this.customText, placeholder: '每行一个：1.2.3.4 / 1.2.3.4:8443 / [2001:db8::1]:443 / CIDR' })
          .width('100%')
          .height(90)
          .fontSize(12)
          .fontColor(this.txt())
          .backgroundColor(this.inputBg())
          .borderRadius(10)
          .margin({ top: 8 })
          .placeholderColor(this.txt3())
          .onChange((v: string) => {
            this.customText = v;
          })
      }
    }
    .width('100%')
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 12 })
  }

  @Builder CardPort() {
    Column() {
      this.CardTitle('端口', $r('sys.symbol.gearshape'))
      Row() {
        ForEach(PORT_OPTIONS, (p: number, index: number) => {
          Text(p.toString())
            .fontSize(12)
            .fontColor(this.port === p ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(36)
            .backgroundColor(this.port === p ? this.accent() : this.soft())
            .borderRadius(9)
            .margin({ right: index === PORT_OPTIONS.length - 1 ? 0 : 5 })
            .onClick(() => {
              this.port = p;
            })
        }, (p: number, index: number) => p.toString())
      }
      .width('100%')
      .margin({ top: 10 })
      Text('Cloudflare 只支持这几个 TLS 端口')
        .fontSize(11)
        .fontColor(this.txt3())
        .margin({ top: 8 })
    }
    .width('100%')
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 12 })
  }

  @Builder CardParam() {
    Column() {
      this.CardTitle('快速筛选参数', $r('sys.symbol.line_3_horizontal'))
      this.FieldRow('采样数', this.sampleText, (v: string) => {
        this.sampleText = v;
      })
      Row() {
        Text('并发线程')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(110)
        TextInput({ text: this.concurrencyText })
          .layoutWeight(1)
          .height(40)
          .fontSize(13)
          .fontColor(this.txt())
          .backgroundColor(this.inputBg())
          .borderRadius(10)
          .type(InputType.Number)
          .onChange((v: string) => {
            const lim: number = maxScanConcurrency();
            const n: number = parseInt(v);
            if (!isNaN(n) && n > lim) {
              this.concurrencyText = lim.toString();
              this.toast('并发上限为 ' + lim.toString() + '，已按上限执行');
            } else {
              this.concurrencyText = v;
            }
          })
      }
      .width('100%')
      .margin({ top: 8 })

      Text('并发上限 ' + maxScanConcurrency().toString() +
        '。超过 200 会自动改回 200；过高会导致设备发热卡死。')
        .fontSize(11)
        .fontColor(this.txt3())
        .margin({ top: 6 })
      this.FieldRow('延迟上限 ms', this.latencyText, (v: string) => {
        this.latencyText = v;
      })
      this.FieldRow('Ping 次数', this.pingText, (v: string) => {
        this.pingText = v;
      })
      Text('每个 IP 连 ' + this.pingText + ' 次 TCP 取最小值；最小值超过 ' + this.latencyText +
        'ms 的直接淘汰。参考 CloudFlareScan：ping 2 次、上限 220ms。')
        .fontSize(11)
        .fontColor(this.txt3())
        .margin({ top: 8 })
    }
    .width('100%')
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 12 })
  }

  @Builder CardSpeed() {
    Column() {
      Row() {
        Text('下载测速')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.txt())
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.enableSpeed })
          .selectedColor(this.accent())
          .onChange((on: boolean) => {
            this.enableSpeed = on;
          })
      }
      .width('100%')

      if (this.enableSpeed) {
        Text('测速范围')
          .fontSize(13)
          .fontColor(this.txt2())
          .width('100%')
          .margin({ top: 10 })

        Row() {
          Text('完全测速')
            .fontSize(12)
            .fontColor(this.speedScope === SpeedScope.ALL ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.speedScope === SpeedScope.ALL ? this.accent() : this.soft())
            .borderRadius(9)
            .onClick(() => {
              this.speedScope = SpeedScope.ALL;
            })
          Text('地区测速')
            .fontSize(12)
            .fontColor(this.speedScope === SpeedScope.REGION ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.speedScope === SpeedScope.REGION ? this.accent() : this.soft())
            .borderRadius(9)
            .margin({ left: 6 })
            .onClick(() => {
              this.speedScope = SpeedScope.REGION;
            })
          Text('全部地区')
            .fontSize(12)
            .fontColor(this.speedScope === SpeedScope.PER_REGION ? '#FFFFFF' : this.txt2())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.speedScope === SpeedScope.PER_REGION ? this.accent() : this.soft())
            .borderRadius(9)
            .margin({ left: 6 })
            .onClick(() => {
              this.speedScope = SpeedScope.PER_REGION;
            })
        }
        .width('100%')
        .margin({ top: 8 })

        if (this.speedScope === SpeedScope.ALL) {
          this.FieldRow('测速地址数', this.speedCountText, (v: string) => {
            this.speedCountText = v;
          })
          Text('第一轮通过的地址按延迟从低到高排序，只测前 N 个（默认 10，范围 1~99）。')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 8 })
        }

        if (this.speedScope === SpeedScope.REGION) {
          this.FieldRow('测速地址数', this.speedCountText, (v: string) => {
            this.speedCountText = v;
          })
          Row() {
            Text('地区码')
              .fontSize(13)
              .fontColor(this.txt2())
              .width(110)
            TextInput({ text: this.regionCode, placeholder: '例如 HKG / LAX / NRT' })
              .layoutWeight(1)
              .height(40)
              .fontSize(13)
              .fontColor(this.txt())
              .backgroundColor(this.inputBg())
              .borderRadius(10)
              .placeholderColor(this.txt3())
              .onChange((v: string) => {
                this.regionCode = v;
              })
          }
          .width('100%')
          .margin({ top: 8 })
          Text('只测这个地区，同样按延迟从低到高取前 N 个（HKG / LAX / NRT 这类三字码）。')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 8 })
        }

        if (this.speedScope === SpeedScope.PER_REGION) {
          this.FieldRow('每地区数量', this.speedPerRegionText, (v: string) => {
            this.speedPerRegionText = v;
          })
          Text('按 colo 分组，每个地区各取延迟最低的前几个测速，覆盖所有地区。')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 8 })
        }

        Row() {
          Text('每地址次数')
            .fontSize(13)
            .fontColor(this.txt2())
            .width(110)
          TextInput({ text: this.speedRoundsText })
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(this.txt())
            .backgroundColor(this.inputBg())
            .borderRadius(10)
            .onChange((v: string) => {
              this.speedRoundsText = v;
            })
        }
        .width('100%')
        .margin({ top: 8 })

        Row() {
          Text('窗口 ms')
            .fontSize(13)
            .fontColor(this.txt2())
            .width(110)
          TextInput({ text: this.speedWindowText })
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(this.txt())
            .backgroundColor(this.inputBg())
            .borderRadius(10)
            .onChange((v: string) => {
              this.speedWindowText = v;
            })
        }
        .width('100%')
        .margin({ top: 8 })

        Text('每个地址测 ' + this.speedRoundsText + ' 次取平均，单次下载窗口 ' + this.speedWindowText +
          'ms（CloudFlareScan 用 3 秒）。建议次数不超过 10，否则总耗时很长。')
          .fontSize(11)
          .fontColor(this.txt3())
          .margin({ top: 8 })
      }

      Divider().color(this.lineC()).margin({ top: 12, bottom: 4 })

      Row() {
        Text('测速域名（可选）')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(110)
        TextInput({ text: this.domain, placeholder: 'cdn.example.com' })
          .layoutWeight(1)
          .height(40)
          .fontSize(13)
          .fontColor(this.txt())
          .backgroundColor(this.inputBg())
          .borderRadius(10)
          .placeholderColor(this.txt3())
          .onChange((v: string) => {
            this.domain = v;
          })
      }
      .width('100%')
      .margin({ top: 8 })

      Row() {
        Text('解析测试')
          .fontSize(12)
          .fontColor(this.accent())
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor(this.soft())
          .borderRadius(9)
          .onClick(() => {
            this.doResolve();
          })
        Text(this.domainInfoText)
          .fontSize(11)
          .fontColor(this.txt3())
          .margin({ left: 10 })
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 10 })

      Text('域名只在测速阶段作为 Host / SNI 使用；留空则用 speed.cloudflare.com。')
        .fontSize(11)
        .fontColor(this.txt3())
        .margin({ top: 8 })
    }
    .width('100%')
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 12 })
  }
  @Builder ThemeChip(label: string, idx: number) {
    Text(label)
      .fontSize(13)
      .fontColor(this.themeMode === idx ? '#FFFFFF' : this.txt2())
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(38)
      .borderRadius(9)
      .backgroundColor(this.themeMode === idx ? this.accent() : this.soft())
      .onClick(() => {
        this.themeMode = idx;
        this.applyThemeMode();
        ConfigStore.saveTheme(idx).catch((e: BusinessError) => {
          this.addLog('保存主题失败：' + e.message);
        });
      })
  }

  /** 选项 chip 的选中判定：在 Builder 内部读取状态，保证点按后高亮即时刷新 */
  private chipSel(group: string, idx: number): boolean {
    if (group === 'matType') {
      return this.matType === idx;
    }
    if (group === 'matLevel') {
      return this.matLevel === idx;
    }
    return this.themeMode === idx;
  }

  /** 选项 chip（group + idx 由 Builder 内部换算选中态） */
  @Builder OptChip(label: string, group: string, idx: number, onTap: () => void) {
    Text(label)
      .fontSize(13)
      .fontColor(this.chipSel(group, idx) ? Color.White : this.txt2())
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(38)
      .borderRadius(10)
      .backgroundColor(this.chipSel(group, idx) ? this.accent() : (this.dark ? '#1AFFFFFF' : '#10000000'))
      .onClick(() => {
        onTap();
      })
  }

  /** 滑块当前值：在 Builder 内部读取，拖动时百分比与位置即时刷新 */
  private pctVal(key: string): number {
    return key === 'blur' ? this.bgBlurPct : this.bgBrightPct;
  }

  /** 一行滑块（标题 + 百分比 + Slider），用于背景图模糊 / 明亮程度 */
  @Builder PctSliderRow(label: string, key: string) {
    Column({ space: 6 }) {
      Row() {
        Text(label)
          .fontSize(14)
          .fontColor(this.txt())
          .layoutWeight(1)
        Text(Math.round(this.pctVal(key)).toString() + '%')
          .fontSize(12)
          .fontColor(this.txt3())
      }
      .width('100%')

      Slider({ value: this.pctVal(key), min: 0, max: 100, step: 1 })
        .width('100%')
        .selectedColor(this.accent())
        .trackColor(this.dark ? '#22FFFFFF' : '#14000000')
        .blockColor(this.accent())
        .enabled(this.bgPath.length > 0)
        .opacity(this.bgPath.length > 0 ? 1 : 0.4)
        .onChange((v: number) => {
          if (key === 'blur') {
            this.bgBlurPct = v;
          } else {
            this.bgBrightPct = v;
          }
          this.saveUi();
        })
    }
    .width('100%')
    .margin({ top: 14 })
  }

  /** 外观 · 材质：全局沉浸光感 / 材质类型 / 材质等级 */
  @Builder CardAppearanceMaterial() {
    Column() {
      this.CardTitle('材质', $r('sys.symbol.paintbrush'))
      Row() {
        Column() {
          Text('全局沉浸光感')
            .fontSize(14)
            .fontColor(this.txt())
          Text('关闭后底部导航胶囊不再使用系统沉浸材质')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.globalImmersion })
          .onChange((on: boolean) => {
            this.globalImmersion = on;
            this.saveUi();
          })
      }
      .width('100%')
      .margin({ top: 12 })

      Text('材质类型')
        .fontSize(12)
        .fontColor(this.txt3())
        .width('100%')
        .margin({ top: 16, bottom: 8 })
      Row({ space: 8 }) {
        this.OptChip('自适应', 'matType', 0, () => {
          this.matType = 0;
          this.saveUi();
        })
        this.OptChip('沉浸', 'matType', 1, () => {
          this.matType = 1;
          this.saveUi();
        })
        this.OptChip('无材质', 'matType', 2, () => {
          this.matType = 2;
          this.saveUi();
        })
      }
      .width('100%')

      Text('材质等级')
        .fontSize(12)
        .fontColor(this.txt3())
        .width('100%')
        .margin({ top: 16, bottom: 8 })
      Row({ space: 8 }) {
        this.OptChip('自适应', 'matLevel', 0, () => {
          this.matLevel = 0;
          this.saveUi();
        })
        this.OptChip('精致', 'matLevel', 1, () => {
          this.matLevel = 1;
          this.saveUi();
        })
        this.OptChip('柔和', 'matLevel', 2, () => {
          this.matLevel = 2;
          this.saveUi();
        })
        this.OptChip('平滑', 'matLevel', 3, () => {
          this.matLevel = 3;
          this.saveUi();
        })
      }
      .width('100%')

      Text(this.matSupported()
        ? ('当前：' + this.matTypeName() + ' · ' + this.matLevelName() + '（系统材质 ' + this.styleName() + '）')
        : '本机不支持系统沉浸材质，底部导航胶囊退回手绘玻璃。')
        .fontSize(11)
        .fontColor(this.txt3())
        .width('100%')
        .margin({ top: 12 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .backgroundColor(this.cardBg())
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: this.cardShadowR(), color: '#22000000' })
    .margin({ bottom: 12 })
  }

  /** 外观 · 背景：颜色模式 / 主题色 / 背景图 / 模糊 / 明亮 */
  @Builder CardAppearanceBackground() {
    Column() {
      this.CardTitle('外观', $r('sys.symbol.paintbrush'))

      Text('颜色模式')
        .fontSize(12)
        .fontColor(this.txt3())
        .width('100%')
        .margin({ top: 12, bottom: 8 })
      Row({ space: 8 }) {
        this.OptChip('跟随系统', 'theme', 2, () => {
          this.setThemeMode(2);
        })
        this.OptChip('深色', 'theme', 0, () => {
          this.setThemeMode(0);
        })
        this.OptChip('浅色', 'theme', 1, () => {
          this.setThemeMode(1);
        })
      }
      .width('100%')

      Text('主题色')
        .fontSize(12)
        .fontColor(this.txt3())
        .width('100%')
        .margin({ top: 16, bottom: 8 })
      Row({ space: 10 }) {
        this.ThemeColorDot(0)
        this.ThemeColorDot(1)
        this.ThemeColorDot(2)
      }
      .width('100%')
      Row({ space: 10 }) {
        this.ThemeColorDot(3)
        this.ThemeColorDot(4)
        this.ThemeColorDot(5)
      }
      .width('100%')
      .margin({ top: 10 })

      Row() {
        Column() {
          Text('自定义背景图')
            .fontSize(14)
            .fontColor(this.txt())
          Text(this.bgPath.length > 0 ? '已选择，点右侧按钮可清除' : '默认使用渐变背景')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text(this.bgPath.length > 0 ? '清除' : '从图库选择')
          .fontSize(12)
          .fontColor(this.accent())
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .backgroundColor(this.dark ? '#1AFFFFFF' : '#10000000')
          .borderRadius(10)
          .onClick(() => {
            if (this.bgPath.length > 0) {
              this.clearBackground();
            } else {
              this.pickBackground();
            }
          })
      }
      .width('100%')
      .margin({ top: 18 })

      this.PctSliderRow('背景图模糊程度', 'blur')
      this.PctSliderRow('背景图明亮程度', 'bright')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .backgroundColor(this.cardBg())
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: this.cardShadowR(), color: '#22000000' })
    .margin({ bottom: 12 })
  }

  /** 主题色色块 */
  @Builder ThemeColorDot(idx: number) {
    Column() {
      Row()
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.themeColorAt(idx))
        .border({ width: this.themeColorIdx === idx ? 2 : 1, color: this.themeColorIdx === idx ? this.txt() : (this.dark ? '#33FFFFFF' : '#33000000') })
      Text(this.themeColorName(idx))
        .fontSize(10)
        .fontColor(this.themeColorIdx === idx ? this.txt() : this.txt3())
        .margin({ top: 5 })
    }
    .layoutWeight(1)
    .onClick(() => {
      this.themeColorIdx = idx;
      this.saveUi();
    })
  }
  @Builder CardAbout() {
    Column() {
      this.CardTitle('关于', $r('sys.symbol.info_circle'))
      Row() {
        Text('CFLark')
          .fontSize(14)
          .fontColor(this.txt())
        Blank()
        Text('v' + this.appVersion)
          .fontSize(13)
          .fontColor(this.txt3())
      }
      .width('100%')
      .margin({ top: 12 })
      Text('Cloudflare 节点优选 · 鸿蒙原生应用')
        .fontSize(11)
        .fontColor(this.txt3())
        .margin({ top: 6 })
      Text('TCP 筛选 → 数据中心 → 下载测速 → 加权排序，支持域名端到端校验与 edgetunnel 订阅上传。')
        .fontSize(11)
        .fontColor(this.txt3())
        .lineHeight(17)
        .margin({ top: 8 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 12 })
  }

  @Builder SettingsPage() {
    Column() {
      Scroll(this.settingsScroller) {
        Column() {
          this.CardUpload()
          this.CardAppearanceMaterial()
          this.CardAppearanceBackground()
          this.CardAbout()
          Column().height(104)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: px2vp(this.statusBarPx) + 66, bottom: this.pageBottomPad() })
        .constraintSize({ maxWidth: this.winW >= 900 ? 760 : 1600 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onScroll(() => {
        this.anyScrollY = this.settingsScroller.currentOffset().yOffset;
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }
  @Builder EtFieldRow(label: string, value: string, hint: string, isPwd: boolean, onChange: (v: string) => void) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(this.txt2())
        .width(90)
      TextInput({ text: value, placeholder: hint })
        .type(isPwd ? InputType.Password : InputType.Normal)
        .fontSize(13)
        .fontColor(this.txt())
        .placeholderColor(this.txt3())
        .backgroundColor(this.soft())
        .borderRadius(10)
        .height(40)
        .layoutWeight(1)
        .onChange(onChange)
    }
    .width('100%')
    .margin({ top: 10 })
  }

  @Builder EtModeChip(label: string, idx: number) {
    Text(label)
      .fontSize(13)
      .fontColor(this.etMode === idx ? '#FFFFFF' : this.txt2())
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(36)
      .borderRadius(9)
      .backgroundColor(this.etMode === idx ? this.accent() : this.soft())
      .onClick(() => {
        this.etMode = idx;
        this.saveEtConfig();
      })
  }

  @Builder EtPosChip(label: string, idx: number) {
    Text(label)
      .fontSize(12)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .height(36)
      .borderRadius(9)
      .backgroundColor(this.etPos === idx ? this.accent() : this.soft())
      .fontColor(this.etPos === idx ? '#FFFFFF' : this.txt2())
      .onClick(() => {
        this.etPos = idx;
        this.saveEtConfig();
      })
  }

  @Builder CardUpload() {
    Column() {
      this.CardTitle('订阅上传', $r('sys.symbol.icloud'))

      Row() {
        Column() {
          Text('扫描完成后自动上传')
            .fontSize(13)
            .fontColor(this.txt())
          Text('把优选结果写入 edgetunnel 的 ADD.txt 订阅')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.etEnabled })
          .selectedColor(this.accent())
          .onChange((on: boolean) => {
            this.etEnabled = on;
            this.saveEtConfig();
          })
      }
      .width('100%')
      .margin({ top: 12 })

      this.EtFieldRow('域名', this.etHost, 'edgetunnel.example.com', false, (v: string) => {
        this.etHost = v;
        this.saveEtConfig();
      })
      this.EtFieldRow('密码', this.etPassword, '后台登录密码', true, (v: string) => {
        this.etPassword = v;
        this.saveEtConfig();
      })

      Row() {
        Text('上传模式')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(90)
        Row({ space: 8 }) {
          this.EtModeChip('覆盖', 0)
          this.EtModeChip('追加', 1)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 10 })

      Row() {
        Text('自定义保留')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(90)
        Text(this.etCustom.trim().length > 0 ? ('已填 ' + this.etCustom.trim().split('\n').length.toString() + ' 行，每次上传都会带上') : '可选：每行一个域名或节点')
          .fontSize(11)
          .fontColor(this.txt3())
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 10 })

      TextArea({ text: this.etCustom, placeholder: '每行一个：cdn.example.com 或 1.2.3.4:443' })
        .height(84)
        .fontSize(12)
        .borderRadius(9)
        .backgroundColor(this.soft())
        .padding(10)
        .margin({ top: 6 })
        .onChange((v: string) => {
          this.etCustom = v;
          this.saveEtConfig();
        })

      Row() {
        Text('写入位置')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(90)
        Row({ space: 8 }) {
          this.EtPosChip('最前', 0)
          this.EtPosChip('最后', 1)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: 10 })

      Row() {
        Text('上传代理')
          .fontSize(13)
          .fontColor(this.txt2())
          .width(90)
        Column() {
          Text('仅订阅上传走代理')
            .fontSize(12)
            .fontColor(this.txt())
          Text('不影响测速与优选（请求级代理）')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.etProxyOn })
          .selectedColor(this.accent())
          .onChange((on: boolean) => {
            this.etProxyOn = on;
            this.saveEtConfig();
          })
      }
      .width('100%')
      .margin({ top: 10 })

      if (this.etProxyOn) {
        this.EtFieldRow('代理地址', this.etProxyHost, '127.0.0.1', false, (v: string) => {
          this.etProxyHost = v;
          this.saveEtConfig();
        })
        this.EtFieldRow('代理端口', this.etProxyPort, '7890', false, (v: string) => {
          this.etProxyPort = v;
          this.saveEtConfig();
        })
        this.EtFieldRow('代理用户', this.etProxyUser, '可选，留空为无认证', false, (v: string) => {
          this.etProxyUser = v;
          this.saveEtConfig();
        })
        this.EtFieldRow('代理密码', this.etProxyPass, '可选', true, (v: string) => {
          this.etProxyPass = v;
          this.saveEtConfig();
        })
      }

      Row() {
        Text(this.etStatus.length > 0 ? this.etStatus : '未上传')
          .fontSize(11)
          .fontColor(this.txt3())
          .layoutWeight(1)
        Text(this.etBusy ? '上传中…' : '立即上传')
          .fontSize(13)
          .fontColor(this.etBusy ? this.txt3() : this.accent())
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .backgroundColor(this.soft())
          .borderRadius(9)
          .onClick(() => {
            if (!this.etBusy) {
              this.uploadEdgeTunnel(false);
            }
          })
      }
      .width('100%')
      .margin({ top: 12 })

      Text('提示：edgetunnel 需把「优选订阅模式」设为自定义订阅；节点不是越多越好，建议只留延迟低、稳定的少量地址。')
        .fontSize(11)
        .fontColor(this.txt3())
        .lineHeight(16)
        .margin({ top: 8 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 12 })
  }
  @Builder CardLog(fill: boolean) {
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
    .backgroundColor(fill ? Color.Transparent : this.cardBg())
    .borderRadius(fill ? 0 : 16)
    .border({ width: fill ? 0 : 1, color: this.lineC() })
    .margin({ bottom: fill ? 0 : 12 })
  }

  @Builder ToolBar() {
    Row() {
      Text('补测速前 5')
        .fontSize(12)
        .fontColor('#FFFFFF')
        .textAlign(TextAlign.Center)
        .layoutWeight(1)
        .height(40)
        .backgroundColor(this.accent())
        .borderRadius(10)
        .onClick(() => {
          this.runSpeedTop();
        })
      Text('导出 TXT')
        .fontSize(12)
        .fontColor(this.txt2())
        .textAlign(TextAlign.Center)
        .width(88)
        .height(40)
        .backgroundColor(this.soft())
        .borderRadius(10)
        .margin({ left: 8 })
        .onClick(() => {
          this.doExport(ExportFormat.PLAIN_COLO_DELAY);
        })
      Text('导出 CSV')
        .fontSize(12)
        .fontColor(this.txt2())
        .textAlign(TextAlign.Center)
        .width(88)
        .height(40)
        .backgroundColor(this.soft())
        .borderRadius(10)
        .margin({ left: 8 })
        .onClick(() => {
          this.doExport(ExportFormat.CSV);
        })
    }
    .width('100%')
    .margin({ bottom: 10 })
  }

  // ---------- 第一轮：筛选结果（按地区分组，可展开看延迟） ----------
  @Builder PingPage() {
    Scroll(this.pingScroller) {
      Column() {
            Row().width('100%').height(px2vp(this.statusBarPx) + 66).hitTestBehavior(HitTestMode.None)
        Row() {
          Text('第一轮通过 ' + this.pingList.length.toString() + ' 个')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.txt())
          Text(' · ' + this.groups.length.toString() + ' 个地区')
            .fontSize(12)
            .fontColor(this.txt3())
          Blank()
          Text('开始测速')
            .fontSize(12)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
            .width(88)
            .height(34)
            .backgroundColor(this.accent())
            .borderRadius(9)
            .onClick(() => {
              this.startSpeedTest();
            })
        }
        .width('100%')
        .margin({ bottom: 10 })

        Row() {
          Text('地区码')
            .fontSize(12)
            .fontColor(this.txt2())
            .width(52)
          TextInput({ text: this.regionCode, placeholder: '可留空；如 HKG / LAX' })
            .layoutWeight(1)
            .height(36)
            .fontSize(12)
            .fontColor(this.txt())
            .backgroundColor(this.inputBg())
            .borderRadius(9)
            .onChange((v: string) => {
              this.regionCode = v.toUpperCase();
            })
        }
        .width('100%')
        .margin({ bottom: 10 })

        Text('先看下面各地区的最快延迟，挑延迟低的地区填码，再点右上「开始测速」；留空则测全部地区。')
          .fontSize(11)
          .fontColor(this.txt3())
          .margin({ bottom: 12 })

        if (this.pingList.length === 0) {
          Column() {
            Text('还没有筛选结果')
              .fontSize(15)
              .fontColor(this.txt2())
            Text('回到「扫描」页开始优选')
              .fontSize(12)
              .fontColor(this.txt3())
              .margin({ top: 6 })
          }
          .width('100%')
          .padding({ top: 60, bottom: 30 })
        }

        GridRow({
          columns: { sm: 12, md: 12, lg: 12 },
          gutter: { x: 14, y: 0 },
          breakpoints: { value: ['600vp', '900vp'], reference: BreakpointsReference.WindowSize }
        }) {
          ForEach(this.groups, (g: RegionGroup) => {
            GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
              this.GroupRow(g)
            }
          }, (g: RegionGroup) => g.colo + '#' + g.count.toString() + '#' +
            (this.expandedColos.indexOf(g.colo) >= 0 ? '1' : '0'))
        }
        .width('100%')

        Column().height(112)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: this.pageBottomPad() })
      .constraintSize({ maxWidth: 1600 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onScroll(() => {
      this.anyScrollY = this.pingScroller.currentOffset().yOffset;
    })
  }

  @Builder GroupRow(g: RegionGroup) {
    Column() {
      Row() {
        Column() {
          Text(g.colo === 'UNK' ? 'UNK 未知地区' : (Geo.flag(g.colo) + ' ' + Geo.placeZh(g.colo)))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.txt())
          Text(g.count.toString() + ' 个 · 最快 ' + (g.minLatency > 0 ? Math.round(g.minLatency).toString() : '—') +
            'ms · 平均 ' + (g.avgLatency > 0 ? Math.round(g.avgLatency).toString() : '—') + 'ms')
            .fontSize(11)
            .fontColor(this.txt3())
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text(this.expandedColos.indexOf(g.colo) >= 0 ? '收起' : '展开')
          .fontSize(12)
          .fontColor(this.accent())
      }
      .width('100%')
      .onClick(() => {
        this.toggleGroup(g.colo);
      })

      if (this.expandedColos.indexOf(g.colo) >= 0) {
        Column() {
          ForEach(g.items, (c: Candidate) => {
            Row() {
              Text(Exporter.endpoint(c, true))
                .fontSize(12)
                .fontColor(this.txt2())
                .layoutWeight(1)
              Text(this.delayText(c))
                .fontSize(12)
                .fontColor(OK_C)
            }
            .width('100%')
            .padding({ top: 8, bottom: 8 })
            .onClick(() => {
              this.copyIp(c.ip);
            })
          }, (c: Candidate) => 'p#' + c.ip + ':' + c.port.toString())
        }
        .width('100%')
        .margin({ top: 6 })
        .padding({ left: 8 })
        .border({ width: { left: 2 }, color: this.lineC() })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .linearGradient({ angle: 145, colors: this.dark ? [['#1FFFFFFF', 0.0], ['#0DFFFFFF', 0.5], ['#05FFFFFF', 1.0]] : [['#3DFFFFFF', 0.0], ['#26FFFFFF', 0.5], ['#12FFFFFF', 1.0]] })
    .borderRadius(20)
    .border({ width: 1, color: this.dark ? '#33FFFFFF' : '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 10 })
  }

  // ---------- 第二轮：测速结果（只显示参与测速的 N 个） ----------
  @Builder SpeedPage() {
    Scroll(this.speedScroller) {
      Column() {
            Row().width('100%').height(px2vp(this.statusBarPx) + 66).hitTestBehavior(HitTestMode.None)
        Row() {
          Text('测速 ' + this.speedList.length.toString() + ' 个')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.txt())
          Blank()
          Text('导出 TXT')
            .fontSize(12)
            .fontColor(this.txt2())
            .textAlign(TextAlign.Center)
            .width(84)
            .height(34)
            .backgroundColor(this.soft())
            .borderRadius(9)
            .onClick(() => {
              this.doExport(ExportFormat.PLAIN_SPEED);
            })
          Text('导出 CSV')
            .fontSize(12)
            .fontColor(this.txt2())
            .textAlign(TextAlign.Center)
            .width(84)
            .height(34)
            .backgroundColor(this.soft())
            .borderRadius(9)
            .margin({ left: 8 })
            .onClick(() => {
              this.doExport(ExportFormat.CSV);
            })
        }
        .width('100%')
        .margin({ bottom: 8 })

        if (this.scanning) {
          Column() {
            Row() {
              Text(this.phaseText)
                .fontSize(12)
                .fontColor(this.txt2())
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(this.total > 0 ? (this.done.toString() + '/' + this.total.toString()) : '')
                .fontSize(12)
                .fontColor(this.txt3())
            }
            .width('100%')

            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width('100%')
                .height(9)
                .backgroundColor(this.soft())
                .borderRadius(3)
              Row()
                .width(((this.total > 0 ? this.done / this.total : 0) * 100).toFixed(1) + '%')
                .height(9)
                .linearGradient({
                  angle: 90,
                  colors: this.done >= this.total && this.total > 0
                    ? [['#10B981', 0.0], ['#34D399', 1.0]]
                    : [['#4F46E5', 0.0], ['#8B95FF', 1.0]]
                })
                .borderRadius(4)
            }
            .width('100%')
            .height(9)
            .margin({ top: 8 })
          }
          .width('100%')
          .margin({ bottom: 10 })
        }

        Row() {
          Text(this.scanning ? '测速进行中…' : '重新测速')
            .fontSize(12)
            .fontColor(this.accent())
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(34)
            .backgroundColor(this.soft())
            .borderRadius(9)
            .onClick(() => {
              this.startSpeedTest();
            })
        }
        .width('100%')
        .margin({ bottom: 10 })

        if (this.speedList.length === 0) {
          Column() {
            Text(this.enableSpeed ? '还没有测速结果' : '下载测速已关闭')
              .fontSize(15)
              .fontColor(this.txt2())
            Text(this.enableSpeed ? '回到「扫描」页开始优选' : '在扫描页打开「下载测速」开关')
              .fontSize(12)
              .fontColor(this.txt3())
              .margin({ top: 6 })
          }
          .width('100%')
          .padding({ top: 60, bottom: 30 })
        }

        GridRow({
          columns: { sm: 12, md: 12, lg: 12 },
          gutter: { x: 14, y: 0 },
          breakpoints: { value: ['600vp', '900vp'], reference: BreakpointsReference.WindowSize }
        }) {
          ForEach(this.speedList, (c: Candidate, index: number) => {
            GridCol({ span: { sm: 12, md: 6, lg: 4 } }) {
              this.SpeedRow(c, index)
            }
          }, (c: Candidate, index: number) => 's#' + index.toString() + '#' + c.ip + ':' + c.port.toString())
        }
        .width('100%')

        Column().height(112)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: this.pageBottomPad() })
      .constraintSize({ maxWidth: 1600 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onScroll(() => {
      this.anyScrollY = this.speedScroller.currentOffset().yOffset;
    })
  }

  /** 把扫描结果拆成「第一轮筛选」与「第二轮测速」两份，并构建地区分组 */
  /** 从测速结果里拼出要上传的订阅内容（IP:端口，每行一个） */
  buildUploadContent(): string {
    const lines: string[] = [];
    for (let i = 0; i < this.speedList.length; i++) {
      const c: Candidate = this.speedList[i];
      // 只上传「真正测出速度」的节点：测速失败的（speedMbps 约为 0）不上传，
      // 否则订阅里会混进连不通的地址。
      if (c.verdict === Verdict.SPEEDED && c.speedMbps >= 0.01) {
        lines.push(c.ip + ':' + c.port.toString());
      }
    }
    return lines.join('\n');
  }

  currentEtConfig(): EdgeTunnelConfig {
    const cfg: EdgeTunnelConfig = defaultEdgeTunnelConfig();
    cfg.enabled = this.etEnabled;
    cfg.host = this.etHost;
    cfg.password = this.etPassword;
    cfg.mode = this.etMode === 1 ? 'append' : 'overwrite';
    cfg.customHead = this.etCustom;
    cfg.customPos = this.etPos === 1 ? 'bottom' : 'top';
    cfg.proxyType = this.etProxyOn ? 'http' : 'none';
    cfg.proxyHost = this.etProxyHost;
    const pt: number = parseInt(this.etProxyPort, 10);
    cfg.proxyPort = isNaN(pt) ? 7890 : pt;
    cfg.proxyUser = this.etProxyUser;
    cfg.proxyPass = this.etProxyPass;
    return cfg;
  }

  /** 改动即落盘，下次启动不用重填 */
  saveEtConfig(): void {
    ConfigStore.saveEdgeTunnel(this.currentEtConfig()).catch((e: BusinessError) => {
      this.addLog('保存订阅上传配置失败：' + e.message);
    });
  }

  initEtConfig(): void {
    const cfg: EdgeTunnelConfig = ConfigStore.edgeTunnel();
    this.etEnabled = cfg.enabled;
    this.etHost = cfg.host;
    this.etPassword = cfg.password;
    this.etMode = cfg.mode === 'append' ? 1 : 0;
    this.etCustom = cfg.customHead;
    this.etPos = cfg.customPos === 'bottom' ? 1 : 0;
    this.etProxyOn = cfg.proxyType === 'http';
    this.etProxyHost = cfg.proxyHost;
    this.etProxyPort = cfg.proxyPort.toString();
    this.etProxyUser = cfg.proxyUser;
    this.etProxyPass = cfg.proxyPass;
  }

  /**
   * 上传到 edgetunnel 订阅。
   * @param auto true=扫描完成后自动触发（失败只记日志，不弹 toast 打扰）
   */
  uploadEdgeTunnel(auto: boolean): void {
    if (this.etBusy) {
      return;
    }
    const content: string = this.buildUploadContent();
    if (content.length === 0) {
      if (!auto) {
        this.toast('没有可上传的节点，请先完成测速');
      }
      return;
    }
    const cfg: EdgeTunnelConfig = this.currentEtConfig();
    if (cfg.host.trim().length === 0) {
      if (!auto) {
        this.toast('请先填 edgetunnel 域名');
      }
      return;
    }
    if (cfg.password.trim().length === 0) {
      if (!auto) {
        this.toast('请先填 edgetunnel 密码');
      }
      return;
    }
    this.etBusy = true;
    this.etStatus = '准备上传…';
    const how: string = auto ? '自动' : '手动';
    this.addLog('edgetunnel ' + how + '上传开始，共 ' + content.split('\n').length.toString() + ' 个节点');
    this.toast('订阅' + how + '上传中…');
    EdgeTunnel.upload(cfg, content, (msg: string) => {
      this.etStatus = msg;
    }).then(() => {
      this.etBusy = false;
      this.etStatus = '上传成功';
      const total: string = EdgeTunnel.compose(cfg.customHead, cfg.customPos, content);
      const cnt: number = total.split('\n').length;
      this.addLog('edgetunnel 订阅上传成功，共 ' + cnt.toString() + ' 条（含自定义保留）');
      // 自动上传也弹 toast：用户这时多半停在测速页，看不到设置页的状态行
      this.toast('订阅上传成功，共 ' + cnt.toString() + ' 条');
    }).catch((e: BusinessError) => {
      this.etBusy = false;
      const msg: string = this.etErrText(e);
      this.etStatus = '上传失败：' + msg;
      this.addLog('edgetunnel 上传失败：' + msg);
      this.toast('订阅上传失败：' + msg);
    });
  }
  /** 把网络层返回的英文错误码翻译成中文提示 */
  etErrText(e: BusinessError): string {
    const raw: string = e.message === undefined ? '' : e.message;
    const code: number = e.code === undefined ? 0 : e.code;
    if (raw.length > 0 && (raw.indexOf('Internal error') >= 0 || raw.indexOf('internal') >= 0)) {
      return '网络请求失败，连接被重置（可能是运营商阻断了该域名，可在下方开启「上传代理」）';
    }
    if (code === 2300007 || raw.indexOf('timeout') >= 0 || raw.indexOf('Timeout') >= 0) {
      return '网络请求超时，请检查网络或开启「上传代理」';
    }
    if (code === 2300006) {
      return '无法解析 edgetunnel 域名，请检查地址是否正确';
    }
    if (code === 2300005) {
      return '无法连接到 edgetunnel 服务器，请检查地址或开启「上传代理」';
    }
    if (raw.length > 0) {
      return raw;
    }
    return '未知错误（错误码 ' + code.toString() + '）';
  }
  splitResults(list: Candidate[]): void {
    const ping: Candidate[] = [];
    const speed: Candidate[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: Candidate = list[i];
      if ((c.verdict === Verdict.PASS || c.verdict === Verdict.SPEEDED) && c.colo.length > 0) {
        ping.push(c);
      }
      if (c.stage === Stage.SPEED) {
        speed.push(c);
      }
    }
    ping.sort((a: Candidate, b: Candidate) => Ranker.delayOf(a) - Ranker.delayOf(b));
    speed.sort((a: Candidate, b: Candidate) => {
      const sa: number = a.verdict === Verdict.SPEEDED ? a.speedMbps : -1;
      const sb: number = b.verdict === Verdict.SPEEDED ? b.speedMbps : -1;
      if (sb !== sa) {
        return sb - sa;
      }
      return Ranker.delayOf(a) - Ranker.delayOf(b);
    });
    this.pingList = ping;
    this.speedList = speed;
    this.speedStates = [];
    this.buildGroups(ping);
    let regionLog: string = '第一轮地区分布：';
    const colos: string[] = [];
    const counts: number[] = [];
    for (let i = 0; i < ping.length; i++) {
      const co: string = ping[i].colo;
      const idx: number = colos.indexOf(co);
      if (idx < 0) {
        colos.push(co);
        counts.push(1);
      } else {
        counts[idx] = counts[idx] + 1;
      }
    }
    for (let i = 0; i < colos.length; i++) {
      regionLog += (i > 0 ? '、' : '') + colos[i] + ' ' + counts[i].toString() + ' 个';
    }
    this.addLog(regionLog);
  }

  buildGroups(list: Candidate[]): void {
    const colos: string[] = [];
    const groups: RegionGroup[] = [];
    const sums: number[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: Candidate = list[i];
      // 没有 colo 的节点在第一阶段就被淘汰了，这里再兜一道，不让它进分组
      if (c.colo.length === 0) {
        continue;
      }
      const co: string = c.colo;
      let idx: number = colos.indexOf(co);
      if (idx < 0) {
        colos.push(co);
        const g: RegionGroup = {
          colo: co,
          city: co === 'UNK' ? '' : Geo.cityZh(co),
          count: 0,
          minLatency: -1,
          avgLatency: -1,
          items: []
        };
        groups.push(g);
        sums.push(0);
        idx = groups.length - 1;
      }
      const g: RegionGroup = groups[idx];
      g.count = g.count + 1;
      g.items.push(c);
      const d: number = Ranker.delayOf(c);
      if (d > 0) {
        sums[idx] = sums[idx] + d;
        if (g.minLatency < 0 || d < g.minLatency) {
          g.minLatency = d;
        }
      }
    }
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].minLatency > 0) {
        groups[i].avgLatency = sums[i] / groups[i].count;
      }
    }
    groups.sort((a: RegionGroup, b: RegionGroup) => {
      if (a.minLatency < 0) {
        return 1;
      }
      if (b.minLatency < 0) {
        return -1;
      }
      return a.minLatency - b.minLatency;
    });
    this.groups = groups;
  }

  toggleGroup(colo: string): void {
    const arr: string[] = this.expandedColos.slice();
    const idx: number = arr.indexOf(colo);
    if (idx >= 0) {
      arr.splice(idx, 1);
    } else {
      arr.push(colo);
    }
    this.expandedColos = arr;
  }

  copyIp(ip: string): void {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, ip);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      this.toast('已复制 ' + ip);
    }).catch((err: BusinessError) => {
      this.toast('复制失败：' + err.message);
    });
  }

  /** 从文件导入自定义 IP 列表 */
  importIpFile(): void {
    if (this.ctx === undefined || this.ctx === null) {
      return;
    }
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 1;
    const dp = new picker.DocumentViewPicker(this.ctx);
    dp.select(opts).then((uris: string[]) => {
      if (uris === undefined || uris === null || uris.length === 0) {
        return;
      }
      try {
        const f = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
        const stat = fileIo.statSync(f.fd);
        const buf = new ArrayBuffer(stat.size);
        fileIo.readSync(f.fd, buf);
        fileIo.closeSync(f);
        const decoder = util.TextDecoder.create('utf-8');
        const text: string = decoder.decodeToString(new Uint8Array(buf));
        const merged: string = this.customText.length > 0 ? (this.customText + '\n' + text) : text;
        this.customText = merged;
        this.mode = ScanMode.CUSTOM;
        let lines: number = 0;
        const parts: string[] = text.split('\n');
        for (let i = 0; i < parts.length; i++) {
          if (parts[i].trim().length > 0) {
            lines++;
          }
        }
        this.toast('已导入 ' + lines.toString() + ' 行');
        this.addLog('从文件导入 ' + lines.toString() + ' 行候选地址');
      } catch (err) {
        const e2: BusinessError = err as BusinessError;
        this.toast('读取失败：' + e2.message);
      }
    }).catch((err: BusinessError) => {
      this.toast('选择文件失败：' + err.message);
    });
  }
  /** 测速是否还没出结果（0=待测 / 1=测速中） */
  isSpeedPending(index: number): boolean {
    if (index < 0 || index >= this.speedStates.length) {
      return false;
    }
    return this.speedStates[index] === 0 || this.speedStates[index] === 1;
  }

  /**
   * 测速页单行：先把全部待测节点铺出来（灰「待测」），
   * 轮到它时变「测速中…」（主色），测完换成速度结果（绿/红）。
   */
  @Builder SpeedRow(c: Candidate, index: number) {
    Column() {
      Row() {
        Text(Exporter.endpoint(c, true))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.txt())
          .maxLines(1)
        Blank()
        if (this.isSpeedPending(index)) {
          Text(index < this.speedStates.length && this.speedStates[index] === 1 ? '测速中…' : '待测')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(index < this.speedStates.length && this.speedStates[index] === 1 ? this.accent() : this.txt3())
        } else {
          Text(Ranker.info(c).text)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(Ranker.info(c).color)
        }
      }
      .width('100%')

      Row() {
        Text(this.coloText(c))
          .fontSize(11)
          .fontColor(this.txt3())
          .maxLines(1)
        Blank()
        Text(this.isSpeedPending(index) ? '' : this.delayText(c))
          .fontSize(11)
          .fontColor(Ranker.delayOf(c) >= 0 ? OK_C : this.txt3())
      }
      .width('100%')
      .margin({ top: 4 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    // 玻璃质感：系统背景模糊 + 半透明叠加 + 细边框 + 柔和外阴影，
    // 让卡片能透出底层的页面渐变，而不是纯色填充。
    .backgroundColor(this.dark ? '#33FFFFFF' : '#66FFFFFF')
    .borderRadius(20)
    .border({ width: 1, color: '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 10 })
    .onClick(() => {
      this.copyIp(c.ip);
    })
  }

  @Builder ResultRow(c: Candidate) {
    Column() {
      Row() {
        Text(Exporter.endpoint(c, true))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.txt())
          .maxLines(1)
        Blank()
        Text(this.delayText(c))
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Ranker.delayOf(c) >= 0 ? OK_C : this.txt3())
      }
      .width('100%')

      Row() {
        Text(this.coloText(c))
          .fontSize(11)
          .fontColor(this.txt3())
          .maxLines(1)
        Blank()
        Text(Ranker.info(c).text)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(Ranker.info(c).color)
      }
      .width('100%')
      .margin({ top: 4 })

      if (Ranker.detail(c).length > 0) {
        Text(Ranker.detail(c))
          .fontSize(10)
          .fontColor(this.txt3())
          .width('100%')
          .margin({ top: 3 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    // 玻璃质感：系统背景模糊 + 半透明叠加 + 细边框 + 柔和外阴影，
    // 让卡片能透出底层的页面渐变，而不是纯色填充。
    .backgroundColor(this.dark ? '#33FFFFFF' : '#66FFFFFF')
    .borderRadius(20)
    .border({ width: 1, color: '#66FFFFFF' })
    .shadow({ radius: 10, color: '#22000000' })
    .margin({ bottom: 10 })
    .onClick(() => {
      this.copyIp(c.ip);
    })
  }

  /** 对当前结果前 5 条手动补测速（可选操作） */
  runSpeedTop(): void {
    if (this.results.length === 0 || this.testing) {
      return;
    }
    const list: Candidate[] = this.results.slice(0, 5);
    if (list.length === 0) {
      return;
    }
    this.testing = true;
    this.testInfo = '测速中 0/' + list.length.toString();
    const c: ScanConfig = this.buildConfig();
    const token: CancellationToken = new CancellationToken();
    Scanner.stageSpeed(c, list, new ScanHooks(), token).then(() => {
      Ranker.apply(this.results, c);
      this.results = this.results.slice();
      this.testing = false;
      this.testInfo = '';
      this.toast('补测速完成');
    }).catch((e: BusinessError) => {
      this.testing = false;
      this.testInfo = '';
      this.toast('补测速失败：' + e.message);
    });
  }
}
