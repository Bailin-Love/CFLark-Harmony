import io,re
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
out=[]
for i,l in enumerate(s.split('\n'),1):
    if 'addLog(' in l and ('private' in l or '  addLog' in l):
        out.append('--- addLog at %d ---'%i)
        lines=s.split('\n'); 
        for j in range(i, min(len(lines), i+14)): out.append('%4d| %s'%(j+1,lines[j]))
for i,l in enumerate(s.split('\n'),1):
    if 'logScroller' in l:
        out.append('logScroller line %d| %s'%(i,l))
io.open(r'C:\Users\龍\Documents\deepseek-harness\default-workspace\tmp\ui\logcode2.txt','w',encoding='utf-8').write('\n'.join(out))
print('ok')
