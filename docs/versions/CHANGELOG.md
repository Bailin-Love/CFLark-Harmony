# CFLark 版本记录（回退用）

规则：每次改动前若涉及外观/虚化/导航等敏感项，先 bump 版本号并在此登记；
docs\versions\Index-vX.Y.Z.ets 保存该版本完整 Index.ets，可直接覆盖回退。

## v1.1.1 (2026-10-25 11:26)
- 虚化带**位置与总高不变**：顶部 0~132vp、底部 0~106.7vp（相对屏幕底）。
- 顶部：40 层 × 3.3vp（无重叠）→ **133 层 × 2.4vp，步长 1.0vp（2.4 倍重叠）**。
- 底部：36 层 × 5.2vp（步长 2.9）→ **107 层 × 2.4vp，步长 1.0vp**。
- 半径曲线不变：顶部 32·(1-y/132)^1.35+0.5，底部 32·(y/106.7)^1.35+0.5。
- 目的：消除阶梯/条带感，不改覆盖范围。
- 版号：AppScope/app.json5 versionName 1.1.0 → **1.1.1**（页面内回退值同步）。

## v1.1.0 (2026-10-25 11:14)
- 顶部 40 层 × 3.3vp = 132vp；底部 36 层 × 5.2vp = 106.7vp（步长 2.9）。
- 悬浮导航：上移 14vp、纯不透明底色、无材质、zIndex(10)。
- 标题 CFLark v1.1.0 内联；设置页 chips/sliders 可交互（slider 随自定义背景图门控）。
## v1.1.2 (2026-10-25 11:28) ROLLBACK
- Restore v1.1.0 blur geometry: top 40 x 3.3vp = 132vp; bottom 36 x 5.2vp step 2.9.
- Disable v1.1.1 thin-strip experiment: 2.4vp height + 1.0 step made top fade and bottom merge into a solid line.


## v1.1.3 (2026-10-25 11:32) FINER BANDS, SAME ENVELOPE
- Top: 80 bands, step 1.65vp, height 3.3vp (coverage unchanged 0..132vp).
- Bottom: 74 bands, step 1.45vp, height 5.2vp (coverage unchanged 0..106.7vp).
- Radius = same envelope as v1.1.2, multiplied by 0.82 to compensate stacking gain.
- v1.1.2 (Index-v1.1.2.ets) kept as the approved fallback.

## v1.1.4 (2026-10-25 11:35) TOGGLE COLOR UNIFIED
- globalImmersion Toggle missing .selectedColor(accent()); added, so all four Switches (enableSpeed / globalImmersion / etEnabled / etProxyOn) follow the theme color.
- No geometry / blur changes.
