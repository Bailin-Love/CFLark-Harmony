import io
cs=r'C:\cfdev\cflark\entry\src\main\ets\core\ConfigStore.ets'
s=io.open(cs,encoding='utf-8').read()
old="export const PORT_OPTIONS: number[] = [443, 2053, 2083, 2087, 2096, 8443];"
new="""export const PORT_OPTIONS: number[] = [443, 2053, 2083, 2087, 2096, 8443];

/** 内置优选库（均由第三方持续维护、可直接拉取的纯文本 CIDR 列表） */
export interface LibSource {
  label: string;
  url: string;
  note: string;
}

export const LIB_SOURCES: LibSource[] = [
  { label: 'CF官方 IPv6', url: 'https://www.cloudflare.com/ips-v6', note: 'Cloudflare 官方发布的 IPv6 段，随官方更新' },
  { label: 'CF官方 IPv4', url: 'https://www.cloudflare.com/ips-v4', note: 'Cloudflare 官方发布的 IPv4 段，随官方更新' },
  { label: '社区 IPv6库', url: 'https://www.baipiao.eu.org/cloudflare/ips-v6', note: '社区维护的 Cloudflare IPv6 段列表' },
  { label: '社区 IPv4库', url: 'https://www.baipiao.eu.org/cloudflare/ips-v4', note: '社区维护的 Cloudflare IPv4 段列表' }
];"""
assert s.count(old)==1
s=s.replace(old,new)
io.open(cs,'w',encoding='utf-8',newline='').write(s)

p=r'C:\cfdev\cflark\entry\src\main\ets\pages\Index.ets'
s=io.open(p,encoding='utf-8').read()
old_imp="import { ConfigStore, ThemeMode, UiConfig, defaultUiConfig, defaultScanConfig, PORT_OPTIONS, maxScanConcurrency, defaultScanConcurrency } from '../core/ConfigStore';"
new_imp="import { ConfigStore, ThemeMode, UiConfig, defaultUiConfig, defaultScanConfig, PORT_OPTIONS, LIB_SOURCES, LibSource, maxScanConcurrency, defaultScanConcurrency } from '../core/ConfigStore';"
assert s.count(old_imp)==1
s=s.replace(old_imp,new_imp)

old_ui="""        Row() {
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
        .margin({ top: 10 })"""
new_ui="""        Text('内置优选库（第三方持续维护）')
          .fontSize(11)
          .fontColor(this.txt3())
          .width('100%')
          .margin({ top: 10 })
        Row() {
          ForEach(LIB_SOURCES.slice(0, 2), (lib: LibSource, i: number) => {
            Text(lib.label)
              .fontSize(12)
              .fontColor(this.importUrl === lib.url ? '#FFFFFF' : this.txt2())
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(32)
              .backgroundColor(this.importUrl === lib.url ? this.accent() : this.soft())
              .borderRadius(9)
              .margin({ right: 6 })
              .onClick(() => { this.importUrl = lib.url; })
          }, (lib: LibSource) => lib.url)
        }
        .width('100%')
        .margin({ top: 6 })
        Row() {
          ForEach(LIB_SOURCES.slice(2), (lib: LibSource, i: number) => {
            Text(lib.label)
              .fontSize(12)
              .fontColor(this.importUrl === lib.url ? '#FFFFFF' : this.txt2())
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(32)
              .backgroundColor(this.importUrl === lib.url ? this.accent() : this.soft())
              .borderRadius(9)
              .margin({ right: 6 })
              .onClick(() => { this.importUrl = lib.url; })
          }, (lib: LibSource) => lib.url)
        }
        .width('100%')
        .margin({ top: 6 })

        Row() {
          TextInput({ text: this.importUrl, placeholder: '也可手动粘贴链接（txt，每行一个地址或 CIDR）' })
            .layoutWeight(1)
            .height(34)
            .fontSize(11)
            .fontColor(this.txt())
            .backgroundColor(this.inputBg())
            .borderRadius(9)
            .padding({ left: 8, right: 8 })
            .onChange((v: string) => { this.importUrl = v; })
          Text('拉取导入')
            .fontSize(12)
            .fontColor(this.accent())
            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
            .backgroundColor(this.soft())
            .borderRadius(9)
            .margin({ left: 8 })
            .onClick(() => { this.importIpUrl(); })
        }
        .width('100%')
        .margin({ top: 6 })"""
assert s.count(old_ui)==1
s=s.replace(old_ui,new_ui)
io.open(p,'w',encoding='utf-8',newline='').write(s)
print('preset libraries patched')
