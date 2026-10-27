import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
assert s.count('this.CardLog(true, 430)')==1
s=s.replace('this.CardLog(true, 430)','this.CardLog(true, 500)')
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('tablet h 500')
