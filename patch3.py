import io
p = r'C:\cfdev\cflark\entry\src\main\ets\core\Types.ets'
s = io.open(p, encoding='utf-8').read()
old = "  verdict: Verdict;\n  remark: string;\n}"
assert s.count(old) == 1, s.count(old)
s = s.replace(old, "  verdict: Verdict;\n  remark: string;\n  /** 失败原因分类（timeout/refused/quality/colo 等，用于日志与调试） */\n  failReason: string;\n}")
io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('types ok')
