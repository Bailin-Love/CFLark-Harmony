import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
old="""        .height(bodyH)
        .margin({ top: 6 })
        .scrollBar(BarState.Auto)"""
new="""        .height(bodyH)
        .margin({ top: 6 })
        .scrollBar(BarState.On)"""
assert s.count(old)==1
s=s.replace(old,new)
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('bar on')
