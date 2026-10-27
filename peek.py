import io,re
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
for m in re.finditer(r'运行日志', s):
    ln=s[:m.start()].count('\n')+1
    print('hit line',ln)
# find CardLog builder and scroll usage
i=s.find('运行日志')
print('--- context ---')
print(s[i-200:i+900])
