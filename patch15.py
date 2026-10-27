import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
old="    this.mode = c.mode;\n    this.ipVersion = c.ipVersion;"
new="    this.mode = c.mode;\n    this.ipVersion = c.ipVersion;\n    this.srcIdx = this.mode === ScanMode.OFFICIAL ? 0 : 3;"
assert s.count(old)==1
s=s.replace(old,new)
old2="      if (this.mode === ScanMode.CUSTOM) {"
assert s.count(old2)==1
s=s.replace(old2,"      if (this.srcIdx >= 1) {")
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('srcIdx sync patched')
