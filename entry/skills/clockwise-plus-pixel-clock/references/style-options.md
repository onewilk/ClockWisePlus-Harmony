# 表盘样式的取值

styleCustomFace 的第 2 个参数、createCustomFace 和 showOnClock 的样式参数都用这套写法：`名称=值`，多项用分号隔开，如 `color=红色;animation=飘雪;position=上`。也可以调 getFaceOptions 实时查到这些取值。

| 名称 | 含义 | 取值 |
|---|---|---|
| font | 时间字体 | Picopixel 像素、FreeSans 粗体、Atari 街机、像素 8 pt、像素 7 pt、变形金刚数字、FreeSans 粗斜体、经典点阵 |
| color | 时间颜色 | 颜色名或 #RRGGBB；default=默认白色 |
| backingColor | 底板颜色 | 颜色名或 #RRGGBB；auto=按时间颜色自动取对比色 |
| animationColor | 动画颜色 | 颜色名或 #RRGGBB；default=默认 |
| layout | 布局 | 一行 / 两行 |
| backing | 底板 | 大 / 小 / 关闭 |
| animation | 附加动画 | 无、星光、飘雪、边缘流光、流星、水波、极光、像素爱心 |
| position | 时间位置 | 上、中、下、左上、右上、左下、右下，或 x,y（时间中心，0–63） |

颜色名：白、黑、红、橙、琥珀、黄、绿、薄荷绿、青、天蓝、蓝、紫、淡紫、粉、灰。

时钟按 RGB565 显示，读回的颜色值会和请求的略有差异。附加动画只在存进时钟的表盘里有，showOnClock 临时显示时不显示动画。

showOnClock 另有 `时间=显示` / `时间=不显示`，控制是否在画面上叠时间。
