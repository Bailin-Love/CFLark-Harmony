import io
p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()

old="  @State customText: string = '';"
new="  @State customText: string = '';\n  @State importUrl: string = 'https://www.cloudflare.com/ips-v6/';"
assert s.count(old)==1
s=s.replace(old,new)

old_row = """        Row() {
          Text('从文件导入（txt / csv，每行一个地址）')"""
new_row = """        Row() {
          TextInput({ text: this.importUrl, placeholder: '优选库链接（txt，每行一个地址或 CIDR）' })
            .layoutWeight(1)
            .height(34)
            .fontSize(11)
            .fontColor(this.txt())
            .backgroundColor(this.inputBg())
            .borderRadius(9)
            .padding({ left: 8, right: 8 })
            .onChange((v: string) => { this.importUrl = v; })
          Text('导入')
            .fontSize(12)
            .fontColor(this.accent())
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .backgroundColor(this.soft())
            .borderRadius(9)
            .margin({ left: 8 })
            .onClick(() => { this.importIpUrl(); })
        }
        .width('100%')
        .margin({ top: 10 })

        Row() {
          Text('从文件导入（txt / csv，每行一个地址）')"""
assert s.count(old_row)==1
s=s.replace(old_row,new_row)

old_marker = """  /** 测速是否还没出结果（0=待测 / 1=测速中） */"""
new_marker = """  /** 从链接导入自定义 IP 列表（优选库） */
  importIpUrl(): void {
    const url: string = this.importUrl.trim();
    if (url.length === 0) {
      this.toast('请先填写链接');
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      this.toast('链接需以 http(s):// 开头');
      return;
    }
    this.toast('正在拉取优选库…');
    const req = http.createHttp();
    req.request(url, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 10000,
      readTimeout: 20000,
      usingCache: false
    }).then((resp: http.HttpResponse) => {
      req.destroy();
      if (resp.responseCode !== 200) {
        this.toast('拉取失败：HTTP ' + resp.responseCode.toString());
        return;
      }
      const text: string = typeof resp.result === 'string' ? resp.result as string : '';
      if (text.length === 0) {
        this.toast('链接内容为空');
        return;
      }
      const lines: string[] = text.split('\\n');
      let valid: number = 0;
      const add: string[] = [];
      for (let i = 0; i < lines.length; i++) {
        let ln: string = lines[i].trim();
        if (ln.length === 0 || ln.startsWith('#') || ln.startsWith('//')) {
          continue;
        }
        const sp: number = ln.indexOf(' ');
        if (sp > 0) {
          ln = ln.substring(0, sp);
        }
        add.push(ln);
        valid++;
      }
      const merged: string = this.customText.length > 0 ? (this.customText + '\\n' + add.join('\\n')) : add.join('\\n');
      this.customText = merged;
      this.mode = ScanMode.CUSTOM;
      this.scheduleScanSave();
      this.toast('已从链接导入 ' + valid.toString() + ' 行');
      this.addLog('从链接导入 ' + valid.toString() + ' 行优选地址：' + url);
    }).catch((err: BusinessError) => {
      try { req.destroy(); } catch (e) { }
      this.toast('拉取失败：' + err.message);
    });
  }

  /** 测速是否还没出结果（0=待测 / 1=测速中） */"""
assert s.count(old_marker)==1
s=s.replace(old_marker,new_marker)
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('url import patched')
