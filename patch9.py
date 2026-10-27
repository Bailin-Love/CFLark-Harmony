import io
p=r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
s=io.open(p,encoding='utf-8').read()

helper = '''  /**
   * IPv6 有效延迟上限：随机 IPv6 地址在 Cloudflare 段内通常走较远的移动路由，
   * 实测平均最小延迟约 375ms；若沿用 IPv4 的 260ms 口径会误杀 90% 以上可达节点。
   * 这里按用户阈值放大 2.2 倍并封顶 800ms，IPv4 保持原值不变。
   */
  static effectiveLatencyLimit(cfg: ScanConfig): number {
    if (cfg.ipVersion !== IpVersion.V6) {
      return cfg.latencyLimitMs;
    }
    const adaptive: number = Math.round(cfg.latencyLimitMs * 2.2);
    return Math.max(cfg.latencyLimitMs, Math.min(800, adaptive));
  }

  static async stagePing(cfg: ScanConfig, list: Candidate[], hooks: ScanHooks,'''
old_head = '''  static async stagePing(cfg: ScanConfig, list: Candidate[], hooks: ScanHooks,'''
assert s.count(old_head)==1
s=s.replace(old_head, helper)

old_text = '''    hooks.onPhase(1, '第一阶段 · TCP 筛选 + 数据中心（TCP ' + cfg.pingTimes.toString() + ' 次，上限 ' +
      cfg.latencyLimitMs.toString() + 'ms，并行取 colo）');
    hooks.onLog('候选 IP 共 ' + list.length.toString() + ' 个，开始第一轮 TCP 延迟筛选');'''
new_text = '''    const limitMsEff: number = Scanner.effectiveLatencyLimit(cfg);
    hooks.onPhase(1, '第一阶段 · TCP 筛选 + 数据中心（TCP ' + cfg.pingTimes.toString() + ' 次，上限 ' +
      limitMsEff.toString() + 'ms，并行取 colo）');
    if (limitMsEff > cfg.latencyLimitMs) {
      hooks.onLog('IPv6 自适应延迟上限：' + cfg.latencyLimitMs.toString() + 'ms → ' + limitMsEff.toString() +
        'ms（随机 IPv6 路由普遍较远，沿用 IPv4 阈值会误杀大量可达节点）');
    }
    hooks.onLog('候选 IP 共 ' + list.length.toString() + ' 个，开始第一轮 TCP 延迟筛选');'''
assert s.count(old_text)==1
s=s.replace(old_text,new_text)

s=s.replace("if (r.ok && r.rttMs > 0 && r.rttMs <= cfg.latencyLimitMs * 0.6) {",
            "if (r.ok && r.rttMs > 0 && r.rttMs <= limitMsEff * 0.6) {")
s=s.replace("} else if (c.minLatencyMs >= cfg.latencyLimitMs) {",
            "} else if (c.minLatencyMs >= limitMsEff) {")
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('adaptive limit patched')
