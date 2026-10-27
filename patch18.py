import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
s=s.replace("      .borderRadius(10)\n      .onClick(act)", "      .borderRadius(10)\n      .margin({ bottom: 8 })\n      .onClick(act)")
s=s.replace("        .width('100%')\n        .margin({ top: 12 })\n        .space(8)\n      } else if (this.mode === 1) {",
            "        .width('100%')\n        .margin({ top: 12 })\n      } else if (this.mode === 1) {")
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('space fixed')
