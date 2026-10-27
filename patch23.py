import io
g=r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
t=io.open(g,encoding='utf-8').read()
old='''      list = Scanner.officialCandidates(cfg);
      hooks.onLog('候选来源：官方 IP 段，生成 ' + list.length.toString() + ' 个');'''
new='''      list = Scanner.officialCandidates(cfg);
      if (cfg.ipVersion === IpVersion.V6) {
        hooks.onLog('候选来源：官方 IP 段（IPv6 按 /48 分层，可用 /48 共 ' +
          Scanner.lastLayeredBlock48.toString() + ' 个），生成 ' + list.length.toString() + ' 个');
      } else {
        hooks.onLog('候选来源：官方 IP 段（IPv4 按 /24 分层），生成 ' + list.length.toString() + ' 个');
      }'''
assert t.count(old)==1
t=t.replace(old,new)
io.open(g,'w',encoding='utf-8',newline='').write(t)
print('log patched')
