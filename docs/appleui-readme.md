# com.hm.appleui.hw

AppleUI 是一个面向 HarmonyOS / OpenHarmony 的**液态玻璃（Liquid Glass）透镜** ArkUI 组件。它通过 `XComponent(TEXTURE)` + 原生 **EGL / OpenGL ES 3.0** 独立渲染线程实时绘制玻璃效果，玻璃中心保持纯透明「看穿」，仅在边缘实现折射、色散、模糊与玻璃扭曲。

## 特性

- **透明玻璃组件**：组件自身不绘制任何背景，叠在**任意背景之上**即可实时折射其**紧邻下层**的内容，**无需传入或配置背景**。
- **参与布局**：根节点尺寸严格等于 `Width × Height`、透镜铺满根节点四周没有任何间隙，并像 `Row` / `Column` 的子组件一样占据对应布局槽位。可直接与其它组件在同一 `Row` / `Column` 内依次排放，位置完全由父容器布局决定，**无需手写坐标**。
- **实时跟随背景**：以约 60fps 的自驱动节拍持续截取下层背景，滚动、动画等任何背景变化都能实时反映到玻璃中；只截取「透镜 + 采样余量」的小区域，且截帧与几何节拍解耦，拉伸/放大时背景同样跟手。
- **纯 GPU 实时渲染**：native C++ 渲染线程 + GLSL 片元着色器，不依赖任何图片资源。
- **中心看穿**：透镜中心区域 alpha 全透明，背后的内容原样可见，不做整体蒙层。
- **边缘折射**：只在边缘取样并放大，形成「厚度」观感。
- **边缘色散**：RGB 通道径向错开，产生真实的彩色镶边。
- **背景模糊**：可选，`0` 表示中心完全不模糊。
- **玻璃扭曲**：边缘切向正弦位移，模拟玻璃流纹。
- **参数可调**：宽高、圆角、模糊、折射强度均可动态修改，修改后实时生效。
- **生命周期自管理**：页面销毁时自动释放 native 渲染线程与 GL 资源。

## 效果与原理

组件每一帧的处理流程如下：

1. 组件从自身出发沿 FrameNode 父链**逐层上溯**，在每一层里把「位于自己之前」的前序兄弟**从最近往最远依次检查**，取第一个与透镜可见区域有重叠的兄弟子树——即**紧邻透镜下方的那一层背景**——作为截帧目标（解析结果按「自身屏幕位置 + 画布像素尺寸」缓存，未变化时直接复用），再按玻璃在屏幕上的实际位置（布局位置与祖先滚动/位移）换算截帧区域，用 `componentSnapshot` **按该区域（`region`）局部截取**该目标的内容，作为玻璃背后的真实画面；
2. 将截图上传为 GL 纹理；
3. native 渲染线程在独立 EGL 上下文中执行片元着色器：
   - 中心区域直接采样原图（透明看穿）；
   - 边缘区域按法线方向偏移采样，产生折射与「厚度」；
   - RGB 三分量分别偏移，产生色散镶边；
   - 叠加切向正弦扰动，产生玻璃流纹；
4. 结果通过 `XComponent(TEXTURE)` 合成回 ArkUI 渲染树。

截帧由自驱动节拍驱动：组件自身完全透明，无法感知下层背景何时变化，因此以约 60fps 的频率持续截帧刷新（截帧耗时过长时自动退让）。`componentSnapshot` 会把目标子树里 XComponent 的纹理节点一并截入，**截帧目标必须是不包含本组件的兄弟层**；若以包含自身的祖先节点为目标，玻璃会把上一帧的自己当成背景采样，形成逐帧自反馈，透镜内会出现青/品红「花色」噪声。同时，截帧目标还必须与透镜在屏幕上实际位置重叠，否则截到的画面与玻璃错位，透镜内看不到下层内容。因此组件会在父链的每一层里，从「前一个兄弟」开始逐个向前检查，**只取紧邻透镜下方、且与透镜可见区域有重叠的那一层兄弟子树**（越晚绘制、越靠近玻璃的兄弟越优先）；本层没有重叠兄弟时才上溯一层，**绝不跨层去取更底层的背景**。整条父链都没有可用的紧邻层时（例如玻璃是根容器的第一个子节点）不截帧，玻璃保持全透明。

需要特别说明的是：只挂图像特效（`blur` / `linearGradientBlur` 等）、**自身不绘制任何内容**的空容器（无子节点、无背景色），`componentSnapshot` 对它返回的是 **RGB 全 0、Alpha 全 255 的实心黑图**（只截取目标子树自身的绘制内容，不会合成下层内容或图像特效）。这类层若被选为截帧目标，玻璃会整块发黑。组件因此对每次截帧结果做「黑图判定」：整张图不存在任何非近黑像素、且同一目标**连续命中 3 次**（避开启动瞬间的一两帧黑图）时，即把该层判为不可用并跳过，自动改取更外层真正有内容的紧邻层；最坏情况下（整条父链都无可用层）玻璃保持全透明，绝不会出现黑块。

为保证拉伸/放大时背景完全实时跟随，刷新链路做了四项优化：

1. **截帧目标解析结果缓存**：目标只在组件自身屏幕位置或画布尺寸变化时才可能改变（拉伸/放大只改透镜几何），因此以「自身屏幕位置 + 画布像素尺寸」为键缓存解析结果，热路径只做一次位置查询，不再逐帧遍历 FrameNode 树。
2. **截帧与几何节拍解耦**：几何每拍稳定推进；截帧只发起、不等待（同一时刻只允许一次截帧在飞），避免单帧截帧耗时把放大/拉伸动画整体拖慢。
3. **截帧区域 = 透镜 + 采样余量**：余量按着色器的最大采样偏移计算（折射 `0.48 × min(halfSize) × (NeoStrength / 0.20)` + 模糊 `2.93 × blurPx` + 4px），而非整块画布，单帧拷贝量更小、更快。着色器在透镜之外不输出任何内容，该裁剪不影响画面。
4. **像素缓冲按容量复用**：容量内不重新分配，避免放大过程中逐帧分配大块 `ArrayBuffer` 触发 GC 卡顿。

因此，透镜的观感由「背景内容 + 形状参数」共同决定，背景越丰富，折射与色散越明显。调用方**只需把 `AppleUI` 叠在任意背景之上**即可，组件自身完全透明，直接显示下层内容。

## 环境要求

- DevEco Studio 26.0.0 及以上。
- HarmonyOS SDK **API 20 及以上**（本库 `compatibleSdkVersion` 为 `6.0.0(20)`，即 HarmonyOS 6.0.0）。
- Stage 模型。
- 仅提供 `arm64-v8a` 原生库（ABI 不匹配的设备无法运行）。

## 安装

在工程根目录或模块目录下执行：

```bash
ohpm install com.hm.appleui.hw
```

或在模块的 `oh-package.json5` 中声明依赖：

```json5
{
  "dependencies": {
    "com.hm.appleui.hw": "^2.1.0"
  }
}
```

## 快速开始

`AppleUI` 自身背景完全透明，并且**参与父容器布局**：它像 `Row` / `Column` 的普通子组件一样占据 `Width × Height` 的槽位，位置由父容器布局决定，可与其它组件在同一 `Row` / `Column` 内依次排列，无需手写坐标。

要把玻璃**浮在背景之上**时，用 `Stack` 把下层背景与 `AppleUI` 叠放即可（`AppleUI` 会自动实时截取下层背景）：

```ts
import { AppleUI } from 'com.hm.appleui.hw';

@Entry
@Component
struct Index {
  build() {
    // 用 Stack 把「下层背景」与「上层玻璃」叠放；AppleUI 参与布局，占据自己那一层槽位
    Stack({ alignContent: Alignment.Bottom }) {
      // ① 下层：任意背景内容（滚动的、静态的都可以，AppleUI 会自动实时截取）
      Scroll() {
        Column({ space: 14 }) {
          ForEach([1, 2, 3, 4, 5], (item: number) => {
            Text('卡片 ' + item)
              .fontSize(20)
              .fontColor('#FFFFFF')
              .width('100%')
              .height(180)
              .textAlign(TextAlign.Center)
              .borderRadius(26)
              .linearGradient({ angle: 135, colors: [['#FF5F6D', 0.0], ['#FFC371', 1.0]] })
          }, (item: number) => item.toString())
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 340 })
      }
      .width('100%')
      .height('100%')

      // ② 上层：AppleUI 与其它普通组件在同一 Row 内依次排放，位置由布局决定
      Row({ space: 16 }) {
        Text('左')
          .fontSize(20)
          .fontColor('#FFFFFF')
          .width(56)
          .height(56)
          .textAlign(TextAlign.Center)
          .borderRadius(28)
          .backgroundColor('#33FFFFFF')

        AppleUI({
          Width: 200,
          Height: 100,
          Circle: '50%',
          Blur: 0,
          NeoStrength: 0.22
        })

        Text('右')
          .fontSize(20)
          .fontColor('#FFFFFF')
          .width(56)
          .height(56)
          .textAlign(TextAlign.Center)
          .borderRadius(28)
          .backgroundColor('#33FFFFFF')
      }
      .margin({ bottom: 56 })
    }
    .width('100%')
    .height('100%')
  }
}
```

## API

| 参数 | 类型 | 默认值 | 单位 | 说明 |
| --- | --- | --- | --- | --- |
| `Width` | `number` | `210` | vp | 玻璃透镜宽度。根节点宽度即该值，四周没有任何间隙。 |
| `Height` | `number` | `210` | vp | 玻璃透镜高度。根节点高度即该值，四周没有任何间隙。 |
| `Circle` | `string` | `'100%'` | - | 圆角（半径占比）。`'100%'` 最大圆角（半径=短边一半），`'50%'` 半径=短边 1/4，`'0%'` 直角矩形。 |
| `Blur` | `number` | `0` | vp | 背景模糊度。`0` 表示不模糊，透镜中心保持纯透明看穿。 |
| `NeoStrength` | `number` | `0.20` | - | 边缘折射强度，同时决定玻璃扭曲幅度。 |
| `ProUI` | `boolean` | `false` | - | 是否开启弹性交互：单击放大回弹、长按放大保持、直接拖动拉伸并位移。 |
| `Click` | `() => void` | `undefined` | - | 点击玻璃时触发的回调。与 `ProUI` 共存：开启时同时播放放大回弹动画。 |
| `Vibrate` | `boolean` | `false` | - | 点击玻璃时是否触发触感震动反馈。需应用侧声明 `ohos.permission.VIBRATE`。 |

色散幅度（2.0vp）与玻璃扭曲系数（0.12）为组件内固定值。

### 弹性交互（ProUI）

`ProUI: true` 时组件支持三种弹性交互：

| 操作 | 效果 |
| --- | --- |
| 单击 | 快速放大到 1.5 倍后回弹复位。 |
| 长按 | 放大到 1.5 倍并保持。 |
| 拖动 | **无需先长按**，直接沿拖动方向拉伸玻璃并位移，松手后弹簧回弹复位。 |

放大/拉伸只作用于**玻璃透镜几何本身**，玻璃内显示的背景按屏幕 1:1 实时采样，不会被一起缩放变形，且持续跟随下层背景刷新。放大到最大倍率（单击/长按 1.5 倍、拖动拉伸合计 2.25 倍）或拖到屏幕边缘时，透镜始终完整显示、不会被裁切。

`ProUI: false` 时组件不挂任何手势，触摸与滑动手势全部透传给下层内容（透镜区域可正常滚动/点击下层内容）。

### 点击回调（Click）

`Click` 是一个 `() => void` 回调，点击玻璃时触发；与 `ProUI` 共存：

```ts
AppleUI({
  Width: 200,
  Height: 100,
  ProUI: true,
  Click: () => {
    console.info('glass clicked');
  }
})
```

- `ProUI: true`：点击时**同时**播放原有放大回弹动画，并触发 `Click`。
- `ProUI: false`：仅触发 `Click`，不播放动画、不挂任何手势，不影响透镜区域下层内容的滚动等手势。

### 触感反馈（Vibrate）

`Vibrate: true` 时，点击玻璃会触发一次预设触感震动（`haptic.clock.timer`），仅在**点击时**触发（拖动、长按不触发），与 `Click` / `ProUI` 相互独立：

```ts
AppleUI({
  Width: 200,
  Height: 100,
  Vibrate: true,
  Click: () => {
    console.info('glass clicked');
  }
})
```

需要在应用模块的 `module.json5` 中声明权限：

```json5
{
  "module": {
    "requestPermissions": [
      { "name": "ohos.permission.VIBRATE" }
    ]
  }
}
```

设备不支持震动或未授予权限时，组件仅输出 hilog 警告，不影响点击回调与动画。

### 媒体内容插槽

通过**尾随闭包**在玻璃上层叠加图片、文字等任意媒体内容：

```ts
AppleUI({ Width: 200, Height: 100, Circle: '50%', ProUI: true }) {
  Row({ space: 8 }) {
    Image($r('app.media.startIcon')).width(28).height(28).borderRadius(14)
    Text('Liquid Glass').fontSize(15).fontColor('#FFFFFF')
  }
}
```

媒体层与玻璃几何同源缩放/位移，因此放大/拉伸时媒体始终贴合并跟随玻璃。

### Circle（圆角）语义

`Circle` 使用百分比字符串表示**圆角半径占短边的比例**：

| Circle | 效果 |
| --- | --- |
| `'100%'` | 最大圆角，半径为短边一半（`Width == Height` 时为圆形） |
| `'50%'` | 半径为短边的 1/4 |
| `'25%'` | 半径为短边的 1/8 |
| `'0%'` | 直角矩形 |

## 参数调优建议

| 想要的效果 | 建议调整 |
| --- | --- |
| 更「厚」的玻璃感 | 提高 `NeoStrength`（如 `0.25` ~ `0.35`）。 |
| 更明显的彩色镶边 | 提高 `NeoStrength`，并让背景包含高对比色块。 |
| 磨砂玻璃 | 提高 `Blur`（如 `8` ~ `20`），中心不再完全看穿。 |
| 更像药丸/胶囊 | 将 `Circle` 设为 `'100%'`。 |
| 更像圆角矩形 | 降低 `Circle`（如 `'25%'` ~ `'50%'`）。 |

## 说明与限制

- 组件自身完全透明，用 `componentSnapshot` 按「透镜 + 采样余量」的小区域（`region`）局部截取下层背景节点的内容并上传为 GL 纹理；区域按玻璃的实际屏幕位置与当前缩放/拉伸逐帧重算，截帧由自驱动节拍驱动，并与几何节拍解耦。
- 组件根节点尺寸严格等于 `Width × Height` 并参与父容器布局，位置由父容器决定；如需把玻璃浮在内容之上，请用 `Stack` 叠放背景与玻璃。
- 组件会自行管理 native 渲染线程的生命周期，页面销毁时（`aboutToDisappear`）自动释放。
- 若设备/模拟器缺少 EGL 或 OpenGL ES 3.0 支持，渲染线程会启动失败并输出 hilog 日志。
- 当前仅提供 `arm64-v8a` 原生库，请勿在其它 ABI 的设备上使用。

## 目录结构

```
neoui/
├── Index.ets                       # 对外入口，导出 AppleUI
├── oh-package.json5                # 包信息（名称/版本/作者/协议）
├── build-profile.json5             # 模块构建配置（含 externalNativeOptions）
├── CHANGELOG.md                    # 版本变更记录
├── LICENSE                         # Apache-2.0
├── README.md                       # 本文档
└── src/main/
    ├── module.json5                # 模块声明（type: har）
    ├── ets/components/AppleUI.ets  # 组件实现（ArkTS）
    ├── cpp/                        # native 渲染源码（EGL / OpenGL ES）
    │   ├── CMakeLists.txt
    │   ├── napi_init.cpp
    │   ├── liquid_glass_renderer.cpp
    │   ├── liquid_glass_renderer.h
    │   └── types/libliquidglass/   # native 接口声明（index.d.ts）
    └── resources/                  # 资源
```

## 常见问题（FAQ）

**Q：引入后玻璃是黑的 / 没有效果？**
A：请确认设备支持 OpenGL ES 3.0，并检查父容器尺寸是否为确定值；再看 hilog 中是否有渲染线程启动失败的日志。

**Q：背景没有跟着滚动刷新？**
A：截帧由自驱动节拍持续刷新，背景实时更新，无需依赖滚动事件。请确认 `AppleUI` 位于页面容器的内容层级中，并作为背景之上的一层（例如与背景一起放进 `Stack`），且父容器尺寸确定。

**Q：中心区域是模糊的，不是完全透明？**
A：把 `Blur` 设为 `0`，中心区域即为纯透明看穿。

**Q：能否只发布字节码（不含源码）？**
A：本库为开源发布，HAR 内含 `.ets` 源码；如需字节码 HAR，请在模块 `build-profile.json5` 中设置 `buildOption.arkOptions.byteCodeHar: true` 后重新构建。

## 更新日志

详见 [CHANGELOG.md](./CHANGELOG.md)。

## 开源协议

本项目采用 [Apache License 2.0](./LICENSE) 协议开源。
