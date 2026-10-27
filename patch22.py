import io
g=r'C:\cfdev\cflark\entry\src\main\ets\core\Scanner.ets'
t=io.open(g,encoding='utf-8').read()
t=t.replace('''      if (out.length > 0) {
        hooksLogV6Layered(out.length, blockTotal);
      }
      return out;''','''      Scanner.lastLayeredBlock48 = blockTotal;
      return out;''')
# add static field before officialCandidates doc comment
anchor='''  /** 官方 IP 段候选：每个 /24 随机取 1 个，对齐 CFData-WEB 的 getRandomIPv4s */'''
assert t.count(anchor)==1
t=t.replace(anchor,'''  /** 最近一次官方 IPv6 分层采样可用 /48 块总数（仅用于日志展示） */
  static lastLayeredBlock48: number = 0;

'''+anchor)
io.open(g,'w',encoding='utf-8',newline='').write(t)
print('static field ok')
