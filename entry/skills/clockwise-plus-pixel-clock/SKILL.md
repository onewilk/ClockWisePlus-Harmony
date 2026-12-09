---
name: clockwise-plus-pixel-clock
description: >
  控制「像素时钟」App 连接的 ClockWise Plus 64×64 像素点阵时钟：查看时钟和在线状态，调亮度，
  设置夜间关屏或超大时钟以及夜间时段，切换自带表盘或「我的表盘」，设置自动换表盘。
  适用情形：用户提到像素时钟、点阵时钟、ClockWise 时钟、桌上的时钟，要调亮度、换表盘、晚上关屏、看时钟状态。
  不适用情形：手机闹钟、计时器、系统时间和时区设置、手表或桌面小组件表盘。
metadata:
  clis:
    - name: "ohos-arkTSScript"
---

# 像素时钟

## 触发场景

当用户要**查看或控制像素时钟**时调用。典型话术：
- "像素时钟亮度调到 30%"、"时钟太亮了，调暗一点"
- "晚上 10 点到早上 7 点把时钟关了"、"夜里时钟显示大字"
- "时钟换成马里奥"、"换成我那个晚霞星空的表盘"、"有哪些表盘"
- "时钟每小时随机换一个表盘"、"别自动换表盘了"
- "我的时钟在线吗"、"时钟现在是什么表盘"

不调用的情况：
- "定个 7 点的闹钟"、"倒计时 5 分钟"——手机闹钟和计时器，不是这台时钟。
- "把手机调亮一点"——手机屏幕亮度，走系统能力。
- "给时钟配网"、"重启时钟"、"清除时钟 WiFi"——本 Skill 不提供，引导用户在「像素时钟」App 里操作。

## 领域知识

- 时钟在用户家的局域网里，由「像素时钟」App 保存过的时钟才能控制；手机和时钟要连同一个 WiFi。
- 有多台时钟时，不指定就操作最近用过的那台（listClocks 结果里 isDefault 为 true 的那台）。
- 亮度用百分比 1–100。亮度方式有三种：环境光自动调节（设置的是最亮时的亮度）、按时段调节（设置的是夜间时段以外的亮度）、固定亮度。
- 夜间策略三种：关闭显示（screen_off）、超大时钟（big_clock）、不处理（none）。夜间时段只在「按时段调节」亮度时生效；设置时段时脚本会自动改成按时段调节，并在 note 里说明。
- 表盘分两类：自带的 28 个（英文名，如 Super Mario、Pac Man、Pikachu、Nyan Cat，也认常见中文叫法如马里奥、吃豆人、皮卡丘、彩虹猫），和「我的表盘」（用户在 App 里收藏的自定义表盘，名字由用户起）。

## 工具定义

所有能力都通过 exec 调用 ohos-arkTSScript 执行同一个脚本 `scripts/ClockSkill.ets`，交互方式均为「执行」。
参数一律是字符串，按 arg1、arg2… 的顺序全部传入；没有的值传空字符串 ""，不要省略。最后一个参数 clock 是时钟名、IP 或芯片编号，不指定时传 ""。

### CLI: ohos-arkTSScript
- **toolName**: ohos-arkTSScript
- **description**: 执行本 Skill 包内 `scripts/ClockSkill.ets`，用 functionName 指定方法，args 传该方法的入参 JSON。

| 调用 | 说明 | 样例 |
|------|------|------|
| `exec(command: "ohos-arkTSScript --skillName <skill> --scriptPath <path> --functionName <fn> --args <json>")` | 执行脚本内指定方法 | `exec(command: "ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'listClocks' --args '{}'")` |

下面各场景给出每个 functionName 的具体参数与返回结构。

### 场景1：列出时钟（listClocks）

执行参数（无参数）：

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'listClocks' --args '{}'
)

返回 data：`clocks` 数组，每项含 name、ip、online、isDefault，在线时还有 firmware、currentFace。

### 场景2：查看时钟状态（getClockStatus）

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'getClockStatus' --args '{
    "arg1": ""
}'
)

"args": {"type": "object", "properties": {"arg1": {"type": "string", "description": "时钟名、IP 或芯片编号，不指定传空字符串"}}, "required": ["arg1"]}

返回 data：clock、firmware、currentFace、brightMethod、brightnessPercent、nightPolicy、nightPeriod（如 22:00-07:00）、autoChange、autoInterval、use24h、wifi。

### 场景3：调亮度（setBrightness）

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'setBrightness' --args '{
    "arg1": "30",
    "arg2": ""
}'
)

"args": {"type": "object", "properties": {
  "arg1": {"type": "string", "description": "亮度百分比，1 到 100 的整数，如 \"30\""},
  "arg2": {"type": "string", "description": "时钟，不指定传空字符串"}
}, "required": ["arg1", "arg2"]}

返回 data：clock、brightnessPercent（时钟实际生效的值）、brightMethod、note。

### 场景4：夜间策略和时段（setNightPolicy）

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'setNightPolicy' --args '{
    "arg1": "screen_off",
    "arg2": "22:00",
    "arg3": "07:00",
    "arg4": ""
}'
)

"args": {"type": "object", "properties": {
  "arg1": {"type": "string", "enum": ["none", "screen_off", "big_clock", ""], "description": "夜间做什么；只改时段时传空字符串"},
  "arg2": {"type": "string", "description": "夜间开始时间 HH:MM（24 小时制），不改时段传空字符串"},
  "arg3": {"type": "string", "description": "夜间结束时间 HH:MM，可以跨过 0 点；必须和 arg2 同时给或同时为空"},
  "arg4": {"type": "string", "description": "时钟，不指定传空字符串"}
}, "required": ["arg1", "arg2", "arg3", "arg4"]}

返回 data：clock、nightPolicy、nightPeriod、brightMethod、note（例如已改为按时段调节）。

### 场景5：列出表盘（listFaces）

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'listFaces' --args '{}'
)

返回 data：`builtIn`（自带表盘的 id 和 name）、`myFaces`（我的表盘名字列表）。

### 场景6：切换表盘（switchFace）

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'switchFace' --args '{
    "arg1": "Super Mario",
    "arg2": ""
}'
)

"args": {"type": "object", "properties": {
  "arg1": {"type": "string", "description": "表盘名或编号：自带表盘的英文名/中文叫法/1–28，或「我的表盘」里的名字"},
  "arg2": {"type": "string", "description": "时钟，不指定传空字符串"}
}, "required": ["arg1", "arg2"]}

先在「我的表盘」里按名字找，找不到再找自带表盘。返回 data：clock、face、source（我的表盘 / 自带表盘 / 自定义表盘）、note。

### 场景7：自动换表盘（setAutoChange）

exec(command: ohos-arkTSScript --skillName 'clockwise-plus-pixel-clock' --scriptPath 'scripts/ClockSkill.ets' --functionName 'setAutoChange' --args '{
    "arg1": "random",
    "arg2": "60",
    "arg3": ""
}'
)

"args": {"type": "object", "properties": {
  "arg1": {"type": "string", "enum": ["off", "order", "random"], "description": "关闭 / 按顺序 / 随机"},
  "arg2": {"type": "string", "description": "间隔分钟：0 表示每天 0 点换，或 10 到 1440 之间 10 的倍数；不改间隔传空字符串"},
  "arg3": {"type": "string", "description": "时钟，不指定传空字符串"}
}, "required": ["arg1", "arg2", "arg3"]}

返回 data：clock、autoChange、interval。

### 执行返回值

所有能力的返回格式相同。成功：

{"type": "result", "status": "success", "data": {"clock": "时钟 1234567", "brightnessPercent": 30, "brightMethod": "固定亮度", "note": ""}}

失败（suggestion 是可以直接说给用户的话）：

{"type": "result", "status": "failed", "errCode": "ERR_OFFLINE", "errMsg": "时钟没有回应（连接超时）", "suggestion": "连不上「时钟 1234567」，请确认手机和时钟连的是同一个 WiFi、时钟已开机。"}

{
  "type": "object",
  "required": ["type", "status"],
  "properties": {
    "type": {"type": "string", "const": "result"},
    "status": {"type": "string", "enum": ["success", "failed"]},
    "data": {"type": "object"},
    "errCode": {"type": "string", "enum": ["ERR_INVALID_PARAMS", "ERR_NO_CLOCK", "ERR_CLOCK_NOT_FOUND", "ERR_OFFLINE", "ERR_NOT_FOUND", "ERR_UNSUPPORTED", "ERR_CLOCK_REJECTED", "ERR_INTERNAL"]},
    "errMsg": {"type": "string", "minLength": 1},
    "suggestion": {"type": "string", "minLength": 1}
  },
  "oneOf": [
    {"properties": {"status": {"const": "success"}}, "required": ["data"]},
    {"properties": {"status": {"const": "failed"}}, "required": ["errCode", "errMsg", "suggestion"]}
  ]
}

errCode 含义：ERR_NO_CLOCK 没有保存过时钟；ERR_CLOCK_NOT_FOUND 指定的时钟不存在；ERR_OFFLINE 连不上时钟；ERR_NOT_FOUND 没有这个表盘；ERR_UNSUPPORTED 固件太旧；ERR_CLOCK_REJECTED 时钟拒绝了表盘文件；ERR_INVALID_PARAMS 参数不对；ERR_INTERNAL 其他错误。

## 经验攻略

| 用户输入 | 调用能力 | 要点 |
|---|---|---|
| 时钟亮度调到一半 | setBrightness("50", "") | "一半"→50 |
| 时钟太亮了 / 调暗一点 | getClockStatus("") → setBrightness | 先读当前 brightnessPercent，调暗约 20 个百分点，最低 5 |
| 晚上 11 点到早上 7 点关屏 | setNightPolicy("screen_off", "23:00", "07:00", "") | 时段跨 0 点是正常的 |
| 夜里显示大字 | setNightPolicy("big_clock", "", "", "") | 只改策略、不改时段 |
| 时钟换成马里奥 | switchFace("马里奥", "") | 中文叫法直接传，脚本会匹配 |
| 换成我做的晚霞那个表盘 | switchFace("晚霞", "") | 没把握时先 listFaces 看 myFaces |
| 给我的时钟换个表盘（没说是哪个） | listFaces() → 让用户选 | 先列出「我的表盘」和几个自带表盘，给 1–3 个候选问用户，不要只回一句「想换成哪个表盘」 |
| 每小时随机换表盘 | setAutoChange("random", "60", "") | "每小时"→60 |
| 不要自动换表盘了 | setAutoChange("off", "", "") | |
| 书房那台时钟换成 Pikachu | switchFace("Pikachu", "书房") | 时钟名放最后一个参数 |

## 操作规程（SOP）

### SOP-1：多台时钟时选择目标
用户没说是哪台 → 用默认那台，回复里带上时钟名
  ↓
用户说的时钟名返回 ERR_CLOCK_NOT_FOUND → 把 suggestion 里列出的已保存时钟告诉用户，请他选择 ← [确认门]

### SOP-2：表盘名匹配不到
switchFace 返回 ERR_NOT_FOUND
  ↓
调用 listFaces，从 builtIn 和 myFaces 里挑最接近的 1–3 个问用户 ← [确认门]，不要自己猜一个直接换

### SOP-3：用户没说要换哪个表盘
用户只说「换个表盘」「换一个」
  ↓
先调用 listFaces，从 myFaces 里挑最多 2 个、builtIn 里挑最多 2 个作为候选，问用户选哪个 ← [确认门]
  ↓
用户选定后再 switchFace，不要自己直接换

## 安全红线

1. 禁止编造执行结果，必须以脚本返回为准；失败时用 suggestion 回复用户。
2. 不提供重启、清除 WiFi、配网、恢复默认表盘；用户要求时引导到「像素时钟」App。
3. 回复中不要出现 errCode、arg1 这类内部字段。
4. 只把 brightnessPercent、nightPeriod 等时钟读回的值告诉用户，不要报用户请求的值。

## 与人协作

| 场景 | 策略 | 范例 |
|---|---|---|
| 没说亮度数值（"调亮点"） | 先读状态，增减约 20 个百分点，不追问 | 当前 30% → 50% |
| 只说"晚上关屏"没给时间 | 只改策略（arg2、arg3 传空），回复里说明夜间时段并问要不要改 | "已设为夜间关屏，当前夜间时段 22:00-08:00" |
| 时段只给了一头（"11 点以后关屏"） | 追问结束时间 | "到早上几点恢复？" |
| ERR_NO_CLOCK / ERR_OFFLINE | 直接转述 suggestion，不重试 | |
