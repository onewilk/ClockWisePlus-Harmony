---
name: clockwise-plus-pixel-clock
description: >
  控制「像素时钟」App 连接的 ClockWise Plus 64×64 像素点阵时钟：查找、添加和管理时钟，查看全部设置，调亮度和亮度方式，
  设置夜间关屏或超大时钟，改时区、12/24 小时制、屏幕方向等，切换表盘、自动换表盘和轮换范围，读取和修改自定义表盘的样式，
  用 AI 生成的背景做成表盘并换到时钟上，在时钟上临时显示一张画面，管理「我的表盘」，重启时钟。
  适用情形：用户提到像素时钟、点阵时钟、ClockWise 时钟、桌上的时钟。
  不适用情形：手机闹钟、计时器、手机自己的时间和时区、手表或桌面小组件表盘。
compatibility: >
  需要手机上安装「像素时钟」App 1.1.0 或更高版本（本 Skill 的脚本随 App 安装）。App 1.0.x 只支持 listClocks、getClockStatus、
  setBrightness、setNightPolicy、listFaces、switchFace、setAutoChange 七项能力；生成表盘的 getFaceOptions、createCustomFace、
  exportMyFace 需要 App 1.2.0 以上，临时显示的 showOnClock、stopShowOnClock 需要 App 1.3.0 以上。时钟为 ClockWise Plus 固件，
  自定义表盘需要 v4.4 以上，读取时钟里保存的表盘需要 v4.42 以上，临时显示需要 v4.5 以上。
metadata:
  clis:
    - name: "ohos-arkTSScript"
---

# 像素时钟

## 触发场景

当用户要**查看或控制像素时钟**时调用。典型话术：
- "时钟亮度调到 30%"、"晚上 10 点到早上 7 点把时钟关了"、"夜里的大字换成琥珀色"
- "时钟换成马里奥"、"每小时随机换表盘，只在马里奥、吃豆人、皮卡丘里换"
- "把时钟上自定义表盘的时间改成红色、加点飘雪"、"时钟里现在存的是哪个表盘"
- "给时钟做一个雪山夜景的表盘"、"用这张图做个表盘换到时钟上"、"把我的晚霞表盘发给朋友"
- "在时钟上给我看看这张图"、"在时钟上显示今天的天气"、"在时钟上给她显示生日快乐"、"时钟别显示了，恢复原来的"
- "时钟改成东京时间"、"时钟用 12 小时制"、"时钟屏幕倒过来了"
- "帮我找一下家里的时钟"、"把这台时钟叫书房"、"重启一下时钟"

不调用的情况：
- "定个 7 点的闹钟"、"倒计时 5 分钟"——手机闹钟和计时器，不是这台时钟。
- "把手机调亮一点"、"手机改成东京时间"——手机自身的设置。
- "给时钟配网"——要在「像素时钟」App 里操作，引导用户打开 App。

## 领域知识

- 时钟在用户家的局域网里，手机和时钟要连同一个 WiFi。App 里保存过的时钟才能控制；一台都没有时先 findClocks 再 addClock。
- 有多台时钟时，不指定就操作默认那台（最近添加或在 App 里用过的，listClocks 里 isDefault 为 true）。
- 亮度方式三种：auto 环境光自动调节（亮度百分比是最亮时的亮度）、schedule 按时段调节（夜间时段用夜间亮度等级 1–5，其余时间用亮度百分比）、fixed 固定亮度（夜间策略不生效）。
- 夜间策略三种：screen_off 关闭显示、big_clock 超大时钟（颜色可改）、none 不处理。夜间时段只在按时段调节时生效。
- 表盘：自带 28 个（英文名，如 Super Mario、Pac Man、Pikachu，也认马里奥、吃豆人、皮卡丘这样的中文叫法）。28 号 Custom 是自定义表盘，时钟里只存一个，内容是一张照片加时间样式。「我的表盘」是 App 里收藏的自定义表盘，切换过去时会写进 28 号。
- 自定义表盘要固件 v4.4 以上，读取时钟里保存的表盘要 v4.42 以上（看 getClockStatus 的 customFaceSupported、customFaceReadable）。
- 临时显示（固件 v4.5 起，getClockStatus 的 showOnClockSupported）：把一张 64×64 画面推到时钟上显示约 2 分钟，然后时钟自动回到原来的表盘。只在时钟内存里，不保存、不替换 28 号表盘；时钟夜间关屏或显示大字时钟时看不到。
- 脚本随手机上的「像素时钟」App 安装，能用哪些能力取决于 App 版本：1.0.x 只有 listClocks、getClockStatus、setBrightness、setNightPolicy、listFaces、switchFace、setAutoChange 七项；其余能力要 App 1.1.0 及以上，生成表盘的三项要 1.2.0 及以上，临时显示的两项要 1.3.0 及以上。1.1.0 起每次返回都带 appVersion。

## 工具定义

所有能力都通过 exec 调用 ohos-arkTSScript 执行同一个脚本 `scripts/ClockSkill.ets`，交互方式均为「执行」。
参数一律是字符串，按 arg1、arg2… 的顺序全部传入；没有的值传空字符串 ""，不要省略。参数「时钟」是时钟名、IP 或芯片编号，不指定传 ""。

### CLI: ohos-arkTSScript
- **toolName**: ohos-arkTSScript
- **description**: 执行本 Skill 包内 `scripts/ClockSkill.ets`，用 functionName 指定方法，args 传该方法的入参 JSON。

| 调用 | 说明 | 样例 |
|------|------|------|
| `exec(command: "ohos-arkTSScript --skillName <skill> --scriptPath <path> --functionName <fn> --args <json>")` | 执行脚本内指定方法 | `exec(command: "ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'listClocks' --args '{}'")` |

带参数的样例（arg1 到 arg4 全部传，空值传 ""）：

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'setNightPolicy' --args '{
    "arg1": "screen_off",
    "arg2": "22:00",
    "arg3": "07:00",
    "arg4": ""
}'
)

下面各表的「参数」按 arg1、arg2… 顺序列出，类型都是 string、都必传。

### 时钟

| functionName | 参数 | 返回 data |
|---|---|---|
| getAppInfo | 无（args 传 {}） | appVersion、skillVersion、abilities（这台手机上的 App 支持的能力）、各项能力需要的固件版本 |
| listClocks | 无（args 传 {}） | clocks：name、ip、online、isDefault，在线时有 firmware、currentFace |
| findClocks | 1 方式：""=云端查找，"lan"=扫描当前网段（约 15 秒） | clocks：ip、chipId、online、firmware、saved（是否已添加）、name；note |
| addClock | 1 IP，或 findClocks 结果里的 chipId；2 名字（可空） | clock、ip、firmware；添加后成为默认时钟 |
| renameClock | 1 新名字（1–20 字）；2 时钟 | clock、oldName |
| removeClock | 1 确认（用户同意后传 "yes"）；2 时钟 | removed。只从 App 里删掉，时钟本身不变 |
| getClockStatus | 1 时钟 | 全部设置：currentFace、autoChange、autoInterval、rotationFaces、brightMethod、brightnessPercent、nightPolicy、nightPeriod、nightLevel、bigClockColor、lightThresholds、use24h、timezone、ntpServer、ntpAutoRestart、rotation、ledOrder、reversePhase、pageLanguage、firmware、wifi、runtime、customFaceSupported、customFaceReadable、showOnClockSupported |

### 亮度与夜间

| functionName | 参数 | 返回 data |
|---|---|---|
| setBrightness | 1 百分比 1–100；2 时钟 | brightnessPercent、brightMethod、note |
| setBrightnessMode | 1 auto / schedule / fixed；2 时钟 | brightMethod、note（现在怎么调） |
| setNightPolicy | 1 none / screen_off / big_clock（只改时段传 ""）；2 开始 HH:MM；3 结束 HH:MM（2、3 同给或同空，可跨 0 点）；4 时钟 | nightPolicy、nightPeriod、brightMethod、note（给了时段会自动改成按时段调节） |
| setNightStyle | 1 夜间亮度等级 1–5（1 最暗，不改传 ""）；2 超大时钟颜色（不改传 ""）；3 时钟 | nightLevel、bigClockColor、note |
| readLightSensor | 1 时钟 | light（光敏读数 0–4095）、darkThreshold、brightThreshold、note |

### 时间与显示

| functionName | 参数 | 返回 data |
|---|---|---|
| setTimeFormat | 1 "12" / "24"；2 时钟 | use24h |
| setTimezone | 1 城市或地区（北京、东京、纽约、伦敦、巴黎、悉尼…）、UTC 偏移（+8、UTC+5:30、东八区）或 POSIX 串；2 时钟 | timezone、note（含夏令时的地区会自动切换） |
| setRotation | 1 0 / 90 / 180 / 270（"倒过来"=180）；2 时钟 | rotation |
| setAdvanced | 1 名称；2 值；3 时钟。名称见下 | 这几项的当前值 |

setAdvanced 的名称：ntp_server 校时服务器（域名，或 阿里云 / 腾讯 / 微软）、ntp_restart 校时连续失败自动重启（on / off）、led_order 颜色通道 RGB / RBG / GBR、reverse_phase 反转相位（on / off）、page_language 时钟网页语言 zh / en、light_thresholds 自动亮度阈值「暗-亮」（暗 1–300、亮 800–4095，如 30-2000）。

### 表盘

| functionName | 参数 | 返回 data |
|---|---|---|
| listFaces | 无 | builtIn（id、name）、myFaces（我的表盘名字） |
| switchFace | 1 表盘名或编号（自带表盘英文名 / 中文叫法 / 1–28，或我的表盘名字）；2 时钟 | face、source、note。先在我的表盘里找，再找自带表盘 |
| setAutoChange | 1 off / order / random；2 间隔分钟（0=每天 0 点，或 10–1440 内 10 的倍数；不改传 ""）；3 时钟 | autoChange、interval、rotationFaces |
| setFaceRotation | 1 all / only / add / remove；2 自带表盘名单，用顿号或逗号分隔（all 时传 ""）；3 时钟 | rotationFaces、note。至少留 2 个 |
| readCustomFace | 1 另存进我的表盘的名字（不存传 ""）；2 时钟 | hasFace、showing（时钟正在显示它）、inMyFaces、savedAs、legacy、style |
| styleCustomFace | 1 改哪个（""=时钟里保存的，或我的表盘名字）；2 改动，写法见下；3 另存为的名字（可空）；4 时钟 | face、changes、style、note |
| resetCustomFace | 1 确认 "yes"；2 时钟 | backup（原表盘没收藏过时，先收进我的表盘用的名字） |
| renameMyFace | 1 表盘名；2 新名字 | face、oldName |
| deleteMyFace | 1 表盘名；2 确认 "yes" | deleted |

styleCustomFace 的改动写成 `名称=值`，多项用分号隔开，如 `color=红色;animation=飘雪;position=上`。背景照片不变。
- font 字体：Picopixel 像素、FreeSans 粗体、Atari 街机、像素 8 pt、像素 7 pt、变形金刚数字、FreeSans 粗斜体、经典点阵
- color 时间颜色（default=默认白色）、backingColor 底板颜色（auto=自动）、animationColor 动画颜色（default=默认）：颜色名（白、黑、红、橙、琥珀、黄、绿、薄荷绿、青、天蓝、蓝、紫、淡紫、粉、灰）或 #RRGGBB
- layout 布局：一行 / 两行；backing 底板：大 / 小 / 关闭
- animation 动画：无、星光、飘雪、边缘流光、流星、水波、极光、像素爱心
- position 位置：上、中、下、左上、右上、左下、右下，或 x,y（时间中心，0–63）

改完立即应用到时钟。被改的表盘在我的表盘里时原地更新它，第 3 个参数给了名字就另存一份。时钟按 RGB565 显示，读回的颜色值会和请求的略有差异。

### 生成表盘（App 1.2.0 起）

| functionName | 参数 | 返回 data |
|---|---|---|
| getFaceOptions | 1 打算用的样式（可空，写法同上） | backgrounds（背景写法）、fonts、animations、layouts、backings、positions、colors，timeArea（按这个样式时间会占的区域） |
| createCustomFace | 1 背景；2 样式（可空）；3 名字（可空）；4 时钟 | face、style、changes、timeArea、colorCount、preview（预览图）、file（.cwf）、backup、note。生成后**直接替换时钟上的 28 号表盘**并收进我的表盘；时钟里原来的表盘没收藏过的先收进我的表盘（backup） |
| exportMyFace | 1 我的表盘里的名字 | face、preview、file（可以发给别人，对方用像素时钟打开） |

背景的写法（createCustomFace 第 1 个参数）：
- `pixels:{"palette":["#101030","#FF3060"],"rows":["0011…",…]}`：像素文本。rows 是 8/16/32/64 行的方阵，每个字符 0-9A-Za-z 对应 palette 的下标（最多 62 色，「.」等于第 0 种），自动放大到 64×64。自己画图时用 16 或 32 格更稳
- `image:<base64 或 data URL>`：图片（PNG/JPEG/WebP，建议不超过 512×512），居中裁成正方形后缩到 64×64；`pixelimage:<base64>` 用于放大过的像素画，按格取样保持硬边；`file://…` 是授权给像素时钟读取的图片文件
- `solid:#RRGGBB` 纯色；`gradient:#上,#下[,horizontal]` 渐变，可以多于两个颜色
- `myface:<名字>` 沿用我的表盘里那个表盘的背景和样式；`clock` 沿用时钟里保存的表盘，第 2 个参数只写要改的样式

构图要点：屏幕只有 64×64，时间由时钟按当前时间叠在背景上，**背景里不要画时间数字**；主体避开 timeArea，或者在样式里加底板保证时间看得清；颜色少、对比强、轮廓大的图在 LED 上效果好。

### 临时显示（App 1.3.0 起，固件 v4.5 起）

| functionName | 参数 | 返回 data |
|---|---|---|
| showOnClock | 1 画面（写法同上面的背景，也可以是 `myface:名字`、`clock`）；2 时间样式（可空，写法同 styleCustomFace，另有 `时间=显示` / `时间=不显示`）；3 时钟 | seconds（显示多久，120）、showTime、changes、timeArea（叠了时间时）、preview（时钟上实际的画面）、note |
| stopShowOnClock | 1 时钟 | currentFace、note。立即恢复原来的表盘 |

约定：
- 显示约 2 分钟后时钟自动回到原来的表盘，Skill 不能续期；再调一次 showOnClock 会换成新画面并重新计时。
- 不保存、不改 28 号表盘、不进我的表盘；要长期挂着用 createCustomFace。
- 画面是像素文本、图片、纯色、渐变时默认**不叠时间**（第 2 个参数给了样式才叠）；`myface:`、`clock` 默认带那个表盘的时间样式。
- 只显示静态画面，颜色不限 256 种；不支持动画、不会自动刷新内容。
- 画面里可以画文字和数字（不叠时间时），字要大：64×64 上一行最多 5～6 个汉字或 10 个左右的字母数字。

场景清单（判断用哪个能力）：
- **适合 showOnClock**：生成表盘前先放到时钟上看效果，满意再 createCustomFace；即时信息（今天的天气、空气质量、日程或会议提醒、距离某天还有几天、快递到了）；传话和祝福（早安、晚安、我爱你、生日快乐、节日问候）；提醒（该喝水了、该睡觉了、下楼取外卖）；展示（把一张图或像素画放到时钟上看看）；认时钟（多台时钟时在一台上显示标记，确认是哪一台）。
- **改用 createCustomFace**：想一直挂着的背景、每天都要看的固定表盘、"把时钟换成…"。
- **做不到，如实告诉用户**：需要持续刷新的内容（实时天气表盘、秒表、比分直播）、动画或视频、超过 2 分钟的显示。动图、视频可以引导用户在「像素时钟」App 的「时钟动画」里播放（要 App 开着）。

### 维护

| functionName | 参数 | 返回 data |
|---|---|---|
| restartClock | 1 确认 "yes"；2 时钟 | restarting、note |
| eraseClockWifi | 1 确认 "yes"；2 时钟 | erased、note（时钟断网，要在 App 里重新配网） |

### 执行返回值

所有能力的返回格式相同，appVersion 是手机上「像素时钟」App 的版本（App 1.0.x 的返回里没有这两个版本字段）。成功：

{"type": "result", "status": "success", "appVersion": "1.1.0", "skillVersion": "1.1.0", "data": {"clock": "时钟 1234567", "brightnessPercent": 30, "brightMethod": "固定亮度", "note": ""}}

失败（suggestion 是可以直接说给用户的话）：

{"type": "result", "status": "failed", "appVersion": "1.1.0", "skillVersion": "1.1.0", "errCode": "ERR_OFFLINE", "errMsg": "时钟没有回应（连接超时）", "suggestion": "连不上「时钟 1234567」，请确认手机和时钟连的是同一个 WiFi、时钟已开机。"}

{
  "type": "object",
  "required": ["type", "status"],
  "properties": {
    "type": {"type": "string", "const": "result"},
    "status": {"type": "string", "enum": ["success", "failed"]},
    "appVersion": {"type": "string"},
    "skillVersion": {"type": "string"},
    "data": {"type": "object"},
    "errCode": {"type": "string", "enum": ["ERR_INVALID_PARAMS", "ERR_NO_CLOCK", "ERR_CLOCK_NOT_FOUND", "ERR_OFFLINE", "ERR_NOT_FOUND", "ERR_UNSUPPORTED", "ERR_CLOCK_REJECTED", "ERR_NEED_CONFIRM", "ERR_INTERNAL"]},
    "errMsg": {"type": "string", "minLength": 1},
    "suggestion": {"type": "string", "minLength": 1}
  },
  "oneOf": [
    {"properties": {"status": {"const": "success"}}, "required": ["data"]},
    {"properties": {"status": {"const": "failed"}}, "required": ["errCode", "errMsg", "suggestion"]}
  ]
}

errCode 含义：ERR_NO_CLOCK 没有保存过时钟；ERR_CLOCK_NOT_FOUND 指定的时钟不存在；ERR_OFFLINE 连不上时钟；ERR_NOT_FOUND 没有这个表盘；ERR_UNSUPPORTED 固件太旧或旧格式表盘；ERR_CLOCK_REJECTED 时钟拒绝了表盘文件；ERR_NEED_CONFIRM 需要用户确认；ERR_INVALID_PARAMS 参数不对；ERR_INTERNAL 其他错误。

## 经验攻略

| 用户输入 | 调用能力 | 要点 |
|---|---|---|
| 时钟亮度调到一半 | setBrightness("50", "") | "一半"→50 |
| 时钟太亮了 / 调暗一点 | getClockStatus → setBrightness | 先读 brightnessPercent，调暗约 20 个百分点，最低 5 |
| 晚上 11 点到早上 7 点关屏 | setNightPolicy("screen_off", "23:00", "07:00", "") | 时段跨 0 点是正常的 |
| 夜里显示大字，换成琥珀色 | setNightPolicy("big_clock", "", "", "") → setNightStyle("", "琥珀", "") | |
| 白天别那么暗 / 一直这么亮 | setBrightnessMode("fixed", "") | 固定亮度后夜间策略不生效，要说明 |
| 时钟换成马里奥 | switchFace("马里奥", "") | 中文叫法直接传 |
| 换成我做的晚霞那个表盘 | switchFace("晚霞", "") | 没把握时先 listFaces 看 myFaces |
| 每小时随机换，只在马里奥、吃豆人、皮卡丘里换 | setAutoChange("random", "60", "") → setFaceRotation("only", "马里奥、吃豆人、皮卡丘", "") | |
| 不要自动换表盘了 | setAutoChange("off", "", "") | |
| 自定义表盘的时间改成红色、加飘雪 | readCustomFace("", "") → styleCustomFace("", "color=红色;animation=飘雪", "", "") | 先确认时钟里有表盘且不是旧格式 |
| 时钟改成纽约时间 | setTimezone("纽约", "") | 会自动处理夏令时 |
| 时钟屏幕是倒的 | setRotation("180", "") | 已经是 180 就改回 0 |
| 书房那台时钟换成 Pikachu | switchFace("Pikachu", "书房") | 时钟名放最后一个参数 |
| 帮我找一下时钟 | findClocks("") | 没找到再 findClocks("lan") |
| 给时钟做一个雪山夜景表盘 | getFaceOptions("animation=飘雪;position=下") → 画背景 → createCustomFace(背景, "animation=飘雪;position=下", "雪山夜景", "") | 背景主体避开 timeArea；把 preview 给用户看 |
| 用这张图做表盘 | createCustomFace("image:<base64>", "", "", "") | 图片太大先缩到 512 以内 |
| 把晚霞表盘发给朋友 | exportMyFace("晚霞") | 把 file 交给用户分享 |
| 在时钟上给我看看这张图 | showOnClock("image:<base64>", "", "") | 把 preview 给用户看，说明约 2 分钟后恢复 |
| 先看看这个表盘在时钟上什么效果 | showOnClock(背景, 样式, "") → 用户满意 → createCustomFace(同样的背景和样式, "", 名字, "") | 样式要叠时间时第 2 个参数给样式 |
| 在时钟上给她显示生日快乐 | 画像素文本（大字、对比强）→ showOnClock(画面, "", "") | 默认不叠时间 |
| 时钟上的画面关掉 / 恢复原来的 | stopShowOnClock("") | |

## 操作规程（SOP）

### SOP-1：多台时钟时选择目标
用户没说是哪台 → 用默认那台，回复里带上时钟名
  ↓
返回 ERR_CLOCK_NOT_FOUND → 把 suggestion 里列出的已保存时钟告诉用户，请他选择 ← [确认门]

### SOP-2：表盘名匹配不到或用户没说换哪个
switchFace 返回 ERR_NOT_FOUND，或用户只说「换个表盘」
  ↓
调用 listFaces，从 myFaces 挑最多 2 个、builtIn 挑最多 2 个作为候选问用户 ← [确认门]，不要自己猜一个直接换

### SOP-3：还没有时钟（ERR_NO_CLOCK）
findClocks("") → 没找到再 findClocks("lan")
  ↓
只找到 1 台 saved 为 false 的 → addClock 并告诉用户；找到多台 → 列出 IP 和芯片编号请用户选 ← [确认门]
  ↓
都找不到 → 请用户报时钟开机时屏幕上显示的 IP，再 addClock

### SOP-4：需要确认的操作
removeClock、resetCustomFace、deleteMyFace、restartClock、eraseClockWifi
  ↓
确认参数先传 ""，返回 ERR_NEED_CONFIRM 后，把 suggestion 原样问用户 ← [确认门]
  ↓
用户明确同意后，同样的参数把确认改成 "yes" 再调一次；用户没同意就结束

### SOP-5：App 版本太旧
调用 1.0.x 七项以外的能力时，返回的不是上面的 result 格式（例如提示找不到方法、脚本执行失败），或者返回里没有 appVersion
  ↓
告诉用户：手机上的「像素时钟」App 版本较旧，这项功能要更新（临时显示要 1.3.0，生成表盘要 1.2.0，其余要 1.1.0），请到应用市场更新；不要重试，也不要用别的能力凑
  ↓
七项原有能力照常可用；拿不准 App 支持什么时调 getAppInfo，调用失败就按旧版 App 处理

### SOP-6：改自定义表盘样式
readCustomFace → hasFace 为 false：按 SOP-7 生成一个，或请用户在「像素时钟」App 里用照片、手绘做一个；legacy 为 true：旧格式不能改
  ↓
styleCustomFace，回复里说 changes 里改了什么

### SOP-7：生成表盘
先调 getFaceOptions（带上打算用的样式），拿到 timeArea 和可选项
  ↓
生成背景：像素文本或图片，主体避开 timeArea，不画时间数字
  ↓
createCustomFace 直接换到时钟上；把 preview 给用户看，note 里有备份就一并告诉用户
  ↓
用户想微调（换颜色、动画、位置）→ styleCustomFace("", 改动, "", "")；想换回原来的 → switchFace(backup 里的名字)

### SOP-8：临时显示
按场景清单判断：只是看一眼 → showOnClock；要长期用 → createCustomFace；要动画或持续刷新 → 如实说做不到
  ↓
showOnClock，把 preview 给用户看，告诉用户约 2 分钟后自动恢复；note 里说在夜间时段时一并转告
  ↓
用户说满意、想留着 → 用同样的画面和样式 createCustomFace；用户说关掉 → stopShowOnClock

## 安全红线

1. 禁止编造执行结果，必须以脚本返回为准；失败时用 suggestion 回复用户。
2. removeClock、resetCustomFace、deleteMyFace、restartClock、eraseClockWifi 必须用户明确同意后才传 "yes"，不能自己补上确认。
3. eraseClockWifi 只在用户明确要求清除时钟 WiFi 或重新配网时使用；清除后时钟会断网，Skill 无法帮它重新联网。
4. setAdvanced 的 led_order、reverse_phase 只在用户反映颜色不对、画面闪烁错位并要求修改时使用。
5. 不提供配网，用户要求时引导到「像素时钟」App。
6. 生成表盘时背景里不要画时间数字（时钟会自己画），也不要用他人的商标、肖像等可能侵权的内容。
7. 回复中不要出现 errCode、arg1、functionName 这类内部字段。
8. 只把时钟读回的值告诉用户，不要报用户请求的值。
9. 不要为了延长显示或做动画而反复、定时调用 showOnClock；一次请求最多调一次（用户换了画面再调）。
10. 临时显示的画面不要伪装成系统通知、警报或冒充他人，避免误导家里人。

## 与人协作

| 场景 | 策略 | 范例 |
|---|---|---|
| 没说亮度数值（"调亮点"） | 先读状态，增减约 20 个百分点，不追问 | 当前 30% → 50% |
| 只说"晚上关屏"没给时间 | 只改策略（时段传 ""），回复里说明当前夜间时段并问要不要改 | "已设为夜间关屏，当前夜间时段 22:00-08:00" |
| 时段只给了一头（"11 点以后关屏"） | 追问结束时间 | "到早上几点恢复？" |
| 只说"改个颜色"没说改哪里 | 追问是时间文字、底板还是动画 | |
| ERR_NO_CLOCK | 按 SOP-3 找时钟 | |
| ERR_OFFLINE | 直接转述 suggestion，不重试 | |
| ERR_NEED_CONFIRM | 按 SOP-4 问用户 | |
| 返回格式不对或没有 appVersion | 按 SOP-5 提示更新 App | "这项功能需要把像素时钟 App 更新到最新版" |
| 生成表盘时 appVersion 低于 1.2.0 | 按 SOP-5 提示更新 App | |
| 临时显示时 appVersion 低于 1.3.0 | 按 SOP-5 提示更新 App | |
| 临时显示返回 ERR_UNSUPPORTED | 转述 suggestion（固件要 v4.5），可以改用 createCustomFace 存成表盘 | |
