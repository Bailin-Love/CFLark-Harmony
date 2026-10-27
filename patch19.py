import io
p=r'C:\cfdev\cflark\entry\src\main\ets\core\ConfigStore.ets'
s=io.open(p,encoding='utf-8').read()
assert s.count('speedWindowMs: 3000,')==1
s=s.replace('speedWindowMs: 3000,','speedWindowMs: 6000,')
io.open(p,'w',encoding='utf-8',newline='').write(s)

p2=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
t=io.open(p2,encoding='utf-8').read()
t=t.replace('单次下载窗口 3000ms','单次下载窗口 6000ms')
t=t.replace("'窗口', 3000", "'窗口', 6000")
io.open(p2,'w',encoding='utf-8',newline='').write(t)
print('window 6000')
