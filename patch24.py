import io
lines=[l.strip() for l in io.open(r'C:\cfdev\cflark\_v6pool.txt',encoding='ascii',errors='ignore') if l.strip()]
assert len(lines)>100
body=',\n'.join("  '%s'"%l for l in lines)
src="""/**
 * Cloudflare IPv6 常用 /48 池（社区维护 baipiao 列表快照）。
 * 官方 /32 段内随机 /48 的命中率极低（实测 8/5005），
 * 而实际可达节点集中在这些 /48 块内，因此官方 IPv6 采样优先使用本池。
 * 列表可离线使用；需要更新时可用「自定义导入 · 链接导入」重新拉取。
 */
export const CF_IPV6_POOL_48: string[] = [
%s
];
"""%body
io.open(r'C:\cfdev\cflark\entry\src\main\ets\core\V6Pool.ets','w',encoding='utf-8',newline='').write(src)
print('V6Pool.ets written',len(lines))

g=r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
t=io.open(g,encoding='utf-8').read()
# import
anchor="import { IpUtil } from './IpUtil';"
assert t.count(anchor)==1, t.count(anchor)
t=t.replace(anchor, anchor+"\nimport { CF_IPV6_POOL_48 } from './V6Pool';")
old='''    if (cfg.ipVersion === IpVersion.V6) {
      // 显式分层：按 /48 块分层，每个 /48 只取 1 个地址，避免随机采样扎堆在少数 /48
      const per: number = Math.max(1, Math.ceil(cfg.sampleCount / CF_IPV6_RANGES.length));
      let blockTotal: number = 0;
      for (let i = 0; i < CF_IPV6_RANGES.length; i++) {
        blockTotal += IpUtil.v6Block48Count(CF_IPV6_RANGES[i]);
      }
      for (let i = 0; i < CF_IPV6_RANGES.length; i++) {
        const ips: string[] = IpUtil.sampleV6Layered(CF_IPV6_RANGES[i], per);
        for (let j = 0; j < ips.length; j++) {
          out.push(Scanner.makeCandidate(ips[j], cfg.port, 6));
        }
      }
      Scanner.lastLayeredBlock48 = blockTotal;
      return out;
    }'''
new='''    if (cfg.ipVersion === IpVersion.V6) {
      // 官方 IPv6：优先用社区维护的 /48 池（实测命中率远高于 /32 随机 /48），
      // 池为空时退回官方 /32 段分层采样。
      const usePool: boolean = CF_IPV6_POOL_48.length > 0;
      Scanner.lastLayeredBlock48 = usePool ? CF_IPV6_POOL_48.length : 0;
      if (usePool) {
        const per: number = Math.max(1, Math.ceil(cfg.sampleCount / CF_IPV6_POOL_48.length));
        for (let i = 0; i < CF_IPV6_POOL_48.length; i++) {
          const ips: string[] = IpUtil.sampleV6Layered(CF_IPV6_POOL_48[i], per);
          for (let j = 0; j < ips.length; j++) {
            out.push(Scanner.makeCandidate(ips[j], cfg.port, 6));
          }
        }
        return out;
      }
      const per: number = Math.max(1, Math.ceil(cfg.sampleCount / CF_IPV6_RANGES.length));
      for (let i = 0; i < CF_IPV6_RANGES.length; i++) {
        const ips: string[] = IpUtil.sampleV6Layered(CF_IPV6_RANGES[i], per);
        for (let j = 0; j < ips.length; j++) {
          out.push(Scanner.makeCandidate(ips[j], cfg.port, 6));
        }
      }
      return out;
    }'''
assert t.count(old)==1
t=t.replace(old,new)
# log text
oldlog='''        hooks.onLog('候选来源：官方 IP 段（IPv6 按 /48 分层，可用 /48 共 ' +
          Scanner.lastLayeredBlock48.toString() + ' 个），生成 ' + list.length.toString() + ' 个');'''
newlog='''        hooks.onLog('候选来源：官方 IP 段（IPv6 社区 /48 池共 ' +
          Scanner.lastLayeredBlock48.toString() + ' 个 /48），生成 ' + list.length.toString() + ' 个');'''
assert t.count(oldlog)==1
t=t.replace(oldlog,newlog)
io.open(g,'w',encoding='utf-8',newline='').write(t)
print('scanner patched to pool')
