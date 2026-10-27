import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
lines=io.open(p,encoding='utf-8').read().split('\n')
out=[]
for i,l in enumerate(lines,1):
    if '\u8fd0\u884c\u65e5\u5fd7' in l:
        out.append('=== hit %d ==='%i)
        start=max(1,i-8); end=min(len(lines),i+70)
        for j in range(start,end+1):
            out.append('%4d| %s'%(j,lines[j-1]))
        out.append('')
io.open(r'C:\Users\龍\Documents\deepseek-harness\default-workspace\tmp\ui\logcode.txt','w',encoding='utf-8').write('\n'.join(out))
print('ok')
