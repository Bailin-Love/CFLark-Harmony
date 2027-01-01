# CFLark v1.4.7 更新说明

- 版本号：1.4.7（versionCode 1004007）
- 应用包名：`com.bailin.cflark`
- 日期：2027-01-01
- 基线：v1.4.6
- 应用内更新说明：`entry/src/main/ets/core/Changelog.ets` 的 1.4.7 条目（中英双语）

## 面向用户的变化（相对 1.4.6）

### 优化

1. **历史记录走势图更紧凑**：延迟与速度两张走势图的高度从 112vp 收紧到 88vp，宽度保持满宽；手机和平板上都减少纵向占用，历史列表能多露出一条左右。
2. **页面背景启用组缓存**：把壁纸/默认渐变、可读性蒙版与极光层统一放进独立背景容器并开启组缓存，滚动时不再连带整屏背景反复光栅化，降低 GPU 占用、让滚动更顺畅，观感保持不变；自定义背景图与默认渐变背景均生效。

## 验证环境

| 设备 | 形态 | 结果 |
| --- | --- | --- |
| 平板模拟器 | 横屏 2800×1840 视口 | 通过：历史页走势图高度收紧、宽度保持满宽，刻度、曲线、时间轴与图例正常 |
| 手机模拟器 | 竖屏 1320×2848 | 通过：历史页走势图保持满宽、高度收紧，历史卡片正常显示 |
| 手机真机（调试测试包） | 竖屏 | 通过：背景与卡片显示正常、历史数据保留；用户对比实测滚动有轻微提升 |

## 构建与产物

| 项 | 值 |
| --- | --- |
| 构建方式 | `devecocli build`（直接调 `hvigorw` 会报 `DEVECO_SDK_HOME` 错误） |
| debug HAP | `entry/build/default/outputs/default/entry-default-unsigned.hap`（发布资产 `CFLark-Harmony-1.4.7-debug.hap`；release 构建前先单独构建 debug，避免产物被覆盖） |
| release App Pack | `build/outputs/default/CFLark-Harmony-default-unsigned.app`（发布资产 `CFLark-Harmony-1.4.7-app-release.app.hap`） |

> 字节数随每次构建浮动，以实际产物为准。

## 安装

- debug HAP：`hdc install CFLark-Harmony-1.4.7-debug.hap`。
- release App Pack 发布时改名为 `CFLark-Harmony-1.4.7-app-release.app.hap`，拖入 Hokit 即可安装（Hokit 认 `.app.hap` 后缀）。
- 两个包均为未签名构建：侧载生态（Hokit、轻启、Hapkit、小白盒子等）会在安装时自动重签，无需自带签名。

## 未验证 / 已知限制

- 背景组缓存的收益受设备与页面影响，手机真机对比有轻微提升；平板模拟器主要验证显示正常。
- 运行日志卡片的原有交互行为未改动。
