import io
p = r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
s = io.open(p, encoding='utf-8').read()

def rep(old, new, cnt=1):
    global s
    n = s.count(old)
    assert n == cnt, ('anchor %d != %d for %r' % (n, cnt, old[:70]))
    s = s.replace(old, new)

# 1) remove speedLow declaration
rep("    let speedLow: number = 0;\n", "")

# 2) remove inline gate block (from comment to before coloOk)
start = s.index("    // 「合格速度」预检（第一轮末端、进入测速之前）：按延迟从低到高，")
end = s.index("    const coloOk: number = keep.length;")
s = s[:start] + """    // 质量预检已抽到 Scanner.stagePrecheck：在第一轮结束、正式测速前单独执行，
    // 这样「凑满目标才进测速」「进度/在途数上报」「不误标未检测节点」都能单独控制。
""" + s[end:]

# 3) summary log w/o speedLow
rep("""    const coloOk: number = keep.length;
    const coloDropped: number = Math.max(0, passed - speedLow - keep.length);
    hooks.onLog('第一阶段完成：候选 ' + list.length.toString() + ' 个；TCP 成功 ' + passed.toString() +
      ' 个（延迟达标）；延迟超限 ' + overLimit.toString() + ' 个；连接超时 ' + timeouts.toString() +
      ' 个；合格速度未达标 ' + speedLow.toString() +
      ' 个；其他错误 ' + otherErrors.toString() + ' 个；取消/未执行 ' + skipped.toString() +
      ' 个；最终通过 ' + keep.length.toString() + ' 个（拿到 colo ' + coloOk.toString() + ' 个）' +
      (coloDropped > 0 ? ('，另有 ' + coloDropped.toString() + ' 个无法完成 HTTPS 探测') : ''));""",
"""    const coloOk: number = keep.length;
    const coloDropped: number = Math.max(0, passed - keep.length);
    hooks.onLog('第一阶段完成：候选 ' + list.length.toString() + ' 个；TCP 成功 ' + passed.toString() +
      ' 个（延迟达标）；延迟超限 ' + overLimit.toString() + ' 个；连接超时 ' + timeouts.toString() +
      ' 个；其他错误 ' + otherErrors.toString() + ' 个；取消/未执行 ' + skipped.toString() +
      ' 个；最终通过 ' + keep.length.toString() + ' 个（拿到 colo ' + coloOk.toString() + ' 个）' +
      (coloDropped > 0 ? ('，另有 ' + coloDropped.toString() + ' 个无法完成 HTTPS 探测') : ''));""")

# 4) insert precheck methods before stagePing
anchor = "  static async stagePing(cfg: ScanConfig, list: Candidate[], hooks: ScanHooks,\n"
assert s.count(anchor) == 1
methods = """  /**
   * IPv6 环境自检：真机/路由掉线时先给一条可区分的日志，
   * 避免把「环境没有 IPv6」误判成「代码故障」。
   */
  static async checkV6Env(): Promise<boolean> {
    try {
      const r: TcpResult = await TcpProbe.pingOnce('2606:4700:4700::1111', 443, 3000);
      return r.ok && r.rttMs > 0;
    } catch (e) {
      return false;
    }
  }

  /** 质量预检单节点：小窗口快速估速（只用于判断能否达标，不参与最终统计） */
  private static async probeQuality(c: Candidate, cfg: ScanConfig, windowMs: number): Promise<boolean> {
    const t: SpeedTarget = {
      ip: c.ip,
      port: c.port,
      host: DEFAULT_TRACE_HOST,
      url: 'https://' + DEFAULT_TRACE_HOST + SPEED_PATH,
      timeoutMs: Math.min(cfg.traceTimeoutMs, 3000),
      windowMs: windowMs,
      maxBytes: 2 * 1024 * 1024
    };
    try {
      const r = await SpeedTest.run(t);
      return r.ok && r.avgMbps >= cfg.minSpeedMbps;
    } catch (e) {
      return false;
    }
  }

  /**
   * 质量预检：进入正式测速前，按延迟从低到高只挑出「测速地址数」个达标节点。
   * - 完全测速：所有地区合计目标 = speedCount；全部地区：每地区各 speedPerRegion 个；
   *   地区测速：只预检 regionCode 指定地区；三种都支持合格速度门槛。
   * - 有界并发 4、达标即停；不达标顺延；检测数/合格数/在途数实时上报；
   * - 候选耗尽或明显异常时提前结束，返回已经合格的节点，不把未检测节点误标失败。
   */
  static async stagePrecheck(cfg: ScanConfig, candidates: Candidate[], hooks: ScanHooks,
    token: CancellationToken): Promise<PrecheckResult> {
    const res: PrecheckResult = new PrecheckResult();
    const all: Candidate[] = candidates.slice();
    all.sort((a: Candidate, b: Candidate): number => {
      const la: number = a.minLatencyMs > 0 ? a.minLatencyMs : 1e9;
      const lb: number = b.minLatencyMs > 0 ? b.minLatencyMs : 1e9;
      return la - lb;
    });
    const oneRegion: boolean = cfg.speedScope === SpeedScope.REGION;
    const perRegion: boolean = cfg.speedScope === SpeedScope.PER_REGION;
    const wantRegion: string = cfg.regionCode.trim().length > 0 ? cfg.regionCode.trim().toUpperCase() : 'UNK';
    const need: Map<string, number> = new Map<string, number>();
    if (perRegion) {
      const per: number = Math.max(1, Math.min(20, cfg.speedPerRegion));
      for (let i = 0; i < all.length; i++) {
        const k: string = all[i].colo.length > 0 ? all[i].colo.toUpperCase() : 'UNK';
        if (need.get(k) === undefined) {
          need.set(k, per);
          res.quota += per;
        }
      }
    } else if (oneRegion) {
      let n: number = 0;
      for (let i = 0; i < all.length; i++) {
        const k: string = all[i].colo.length > 0 ? all[i].colo.toUpperCase() : 'UNK';
        if (k === wantRegion) {
          n++;
        }
      }
      res.quota = Math.min(Math.max(1, cfg.speedCount), Math.max(1, n));
    } else {
      res.quota = Math.min(Math.max(1, cfg.speedCount), Math.max(1, all.length));
    }
    hooks.onPrecheckStart(res.quota, all.length);
    const minSpeed: number = cfg.minSpeedMbps;
    if (minSpeed <= 0 || all.length === 0 || res.quota <= 0) {
      const taken: Candidate[] = [];
      for (let i = 0; i < all.length && taken.length < res.quota; i++) {
        const k: string = all[i].colo.length > 0 ? all[i].colo.toUpperCase() : 'UNK';
        if (oneRegion && k !== wantRegion) {
          continue;
        }
        taken.push(all[i]);
      }
      res.list = taken;
      res.qualified = taken.length;
      res.checked = 0;
      res.exhausted = res.qualified < res.quota;
      hooks.onPrecheckDone(res.qualified, res.checked, res.exhausted, res.quota);
      return res;
    }
    const gateWindow: number = Math.min(2500, Math.max(1600, Math.floor(cfg.speedWindowMs * 2 / 3)));
    const gateConc: number = 4;
    const maxChecked: number = Math.max(res.quota * 6, 40);
    const limitMs: number = Math.max(30000, res.quota * 12000);
    const startAt: number = Date.now();
    hooks.onPhase(2, '质量预检（目标 ' + res.quota.toString() + ' 个，窗口 ' + gateWindow.toString() +
      'ms，并发 ' + gateConc.toString() + '）');
    hooks.onLog('质量预检开始：参与 ' + all.length.toString() + ' 个，目标 ' + res.quota.toString() +
      ' 个，合格速度 ' + minSpeed.toString() + ' MB/s，单次窗口 ' + gateWindow.toString() + 'ms');

    let next: number = 0;
    const inflight: Set<string> = new Set<string>();
    let abortReason: string = '';
    const quotaOf = (c: Candidate): number => {
      const k: string = c.colo.length > 0 ? c.colo.toUpperCase() : 'UNK';
      const v: number | undefined = need.get(k);
      return v === undefined ? 0 : v;
    };
    const provider = async (): Promise<void> => {
      while (true) {
        if (token.isCancelled()) {
          abortReason = 'cancelled';
          return;
        }
        if (res.qualified >= res.quota) {
          return;
        }
        if ((Date.now() - startAt) > limitMs) {
          abortReason = 'timeout';
          return;
        }
        if (res.checked + inflight.size >= maxChecked) {
          abortReason = 'checked-limit';
          return;
        }
        let pick: number = -1;
        while (next < all.length) {
          const c: Candidate = all[next];
          next++;
          if (perRegion && quotaOf(c) <= 0) {
            continue;
          }
          if (oneRegion) {
            const k: string = c.colo.length > 0 ? c.colo.toUpperCase() : 'UNK';
            if (k !== wantRegion) {
              continue;
            }
          }
          pick = next - 1;
          break;
        }
        if (pick < 0) {
          abortReason = 'exhausted';
          return;
        }
        const c: Candidate = all[pick];
        const key: string = c.ip + ':' + c.port.toString();
        inflight.add(key);
        hooks.onPrecheckTick(res.checked, res.qualified, inflight.size, res.quota);
        const ok: boolean = await Scanner.probeQuality(c, cfg, gateWindow);
        inflight.delete(key);
        if (token.isCancelled()) {
          abortReason = 'cancelled';
          return;
        }
        res.checked++;
        if (ok) {
          c.verdict = Verdict.PASS;
          c.remark = '预检达标';
          c.failReason = '';
          res.list.push(c);
          res.qualified = res.list.length;
          if (perRegion) {
            const k: string = c.colo.length > 0 ? c.colo.toUpperCase() : 'UNK';
            const left: number | undefined = need.get(k);
            need.set(k, (left === undefined ? 1 : left) - 1);
          }
        } else {
          c.verdict = Verdict.FAILED;
          c.remark = '合格速度不达标';
          c.failReason = 'quality';
        }
        hooks.onPrecheckTick(res.checked, res.qualified, inflight.size, res.quota);
        hooks.onProgress(res.checked, all.length, res.qualified,
          Math.max(0, res.checked - res.qualified));
      }
    };
    const workers: Promise<void>[] = [];
    const workerCount: number = Math.max(1, Math.min(gateConc, all.length));
    for (let i = 0; i < workerCount; i++) {
      workers.push(provider());
    }
    await Promise.all(workers);
    if (token.isCancelled()) {
      res.cancelled = true;
    }
    res.exhausted = res.qualified < res.quota;
    if (abortReason === 'cancelled') {
      hooks.onLog('质量预检已取消：已检测 ' + res.checked.toString() + ' 个，达标 ' + res.qualified.toString() + ' 个');
    } else if (res.qualified >= res.quota) {
      hooks.onLog('质量预检完成：已检测 ' + res.checked.toString() + ' 个，达标 ' + res.qualified.toString() +
        ' 个（目标 ' + res.quota.toString() + '）');
    } else if (abortReason === 'timeout') {
      hooks.onLog('质量预检超时结束：已用 ' + Math.round((Date.now() - startAt) / 1000).toString() +
        ' 秒，已检测 ' + res.checked.toString() + ' 个，仅达标 ' + res.qualified.toString() +
        ' 个（疑似网络异常或合格速度设置过高，请检查网络）');
    } else if (abortReason === 'checked-limit') {
      hooks.onLog('质量预检提前结束：已检测 ' + res.checked.toString() + ' 个仍不足目标，仅达标 ' +
        res.qualified.toString() + ' 个（达标率过低，请检查网络或调低合格速度）');
    } else {
      hooks.onLog('质量预检结束：候选耗尽，共检测 ' + res.checked.toString() + ' 个，达标 ' +
        res.qualified.toString() + ' 个（目标 ' + res.quota.toString() + '）');
    }
    hooks.onPrecheckDone(res.qualified, res.checked, res.exhausted, res.quota);
    return res;
  }

"""
s = s.replace(anchor, methods + anchor)

# 5) domain sampling rewrite
old_domain = """    // 域名解析采样：开启后用测速域名解析（IPv4 取 A，IPv6 取 AAAA）并并入候选
    if (cfg.domain.length > 0) {
      try {
        const info = await DnsService.resolve(cfg.domain);
        const seeds: string[] = [];
        for (let i = 0; i < info.ips.length; i++) {
          const ipIsV6: boolean = IpUtil.isV6(info.ips[i]);
          if (cfg.ipVersion === IpVersion.V6 ? ipIsV6 : !ipIsV6) {
            seeds.push(info.ips[i] + ':' + cfg.port.toString());
          }
        }
        if (seeds.length > 0) {
          if (cfg.ipVersion === IpVersion.V6) {
            // IPv6 随机地址几乎不可达：只用域名的 AAAA 候选，显著提高有效命中率
            list = Scanner.customCandidates(seeds.join('\\n'), cfg.port);
          } else {
            list = list.concat(Scanner.customCandidates(seeds.join('\\n'), cfg.port));
            list = Scanner.dedupe(list);
          }
          hooks.onLog('域名采样：' + cfg.domain + ' 解析到 ' + seeds.length.toString() + ' 个地址，已并入候选');
        } else {
          hooks.onLog('域名采样：' + cfg.domain + ' 无可用记录（A/AAAA）');
        }
      } catch (e) {
        hooks.onLog('域名采样失败：域名解析异常');
      }
    }
"""
assert s.count(old_domain) == 1
new_domain = """    // 域名解析采样：填了域名就自动解析（IPv4→A，IPv6→AAAA）并入候选，保留随机地址。
    // IPv6 随机地址命中率低，域名记录是正向补充，不能替换掉随机候选。
    const seedDomain: string = cfg.domain.length > 0 ? cfg.domain :
      (cfg.ipVersion === IpVersion.V6 ? DEFAULT_TRACE_HOST : '');
    if (seedDomain.length > 0) {
      try {
        const info = await DnsService.resolve(seedDomain);
        const seeds: string[] = [];
        for (let i = 0; i < info.ips.length; i++) {
          const ipIsV6: boolean = IpUtil.isV6(info.ips[i]);
          if (cfg.ipVersion === IpVersion.V6 ? ipIsV6 : !ipIsV6) {
            // 只放纯 IP：带端口拼接对 IPv6 会产生 2606:4700::1:443 这类歧义写法
            seeds.push(info.ips[i]);
          }
        }
        if (seeds.length > 0) {
          const extra: Candidate[] = Scanner.customCandidates(seeds.join('\\n'), cfg.port);
          list = Scanner.dedupe(list.concat(extra));
          hooks.onLog('域名采样：' + seedDomain + ' 解析到 ' + seeds.length.toString() +
            ' 个地址，已并入候选（保留随机地址）');
        } else {
          hooks.onLog('域名采样：' + seedDomain + ' 无匹配记录（A/AAAA），继续用随机地址');
        }
      } catch (e) {
        hooks.onLog('域名采样失败：' + seedDomain + ' 解析异常，继续用随机地址');
      }
    }
    if (Scanner.lastParseSkipped > 0) {
      hooks.onLog('自定义候选：有 ' + Scanner.lastParseSkipped.toString() + ' 行无法解析，已忽略');
    }
    if (cfg.ipVersion === IpVersion.V6) {
      const envOk: boolean = await Scanner.checkV6Env();
      hooks.onLog(envOk ? 'IPv6 环境自检：可用（测试地址已连通）' :
        'IPv6 环境自检：不可用或超时（本机无 IPv6 或网络掉线时属环境问题，不是代码故障）');
    }
"""
s = s.replace(old_domain, new_domain)

io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('scanner part2 ok')
