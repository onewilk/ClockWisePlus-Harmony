# 像素时钟 · ClockWise Plus 鸿蒙客户端

[English](README.en.md)

[ClockWise Plus](https://topyuan.top/clock/) 64×64 像素时钟的 HarmonyOS 原生客户端（Stage 模型 / ArkTS）。时钟原本要用浏览器打开局域网 IP、在网页表单里配置；这个 App 把配网、找时钟、改设置、换表盘和做自定义表盘都做成了原生界面，打开就能用。

**下载**：[华为应用市场](https://appgallery.huawei.com/app/detail?id=wilk.cp.next)（手机、平板、PC/2in1）　**更新日志**：[CHANGELOG.md](CHANGELOG.md)

> 本项目是第三方开源客户端，与 ClockWise Plus 固件作者、上游 ClockWise 项目没有隶属关系。时钟固件和云端查找服务由 ClockWise Plus 项目提供。

- 应用名「像素时钟」（英文 Pixel Clock），包名 `wilk.cp.next`
- 支持 HarmonyOS 5.0.0(12) 及以上的手机、平板、PC/2in1
- 界面支持简体中文和英文，跟随系统语言

## 截图

### 手机

<p>
<img src="docs/screenshots/1_home.jpg" alt="首页：我的时钟、附近的时钟、手动填写 IP" width="240">
<img src="docs/screenshots/2_faces.jpg" alt="时钟设置「表盘」：当前表盘、自定义表盘入口、自动换表盘" width="240">
<img src="docs/screenshots/3_face_list.jpg" alt="全部 28 个表盘，点一下立即切换" width="240">
</p>
<p>
<img src="docs/screenshots/4_config.jpg" alt="时钟设置「配置」：亮度、夜间策略，改动立即生效" width="240">
<img src="docs/screenshots/5_maintain.jpg" alt="时钟设置「维护」：设备信息、重启、清除 WiFi" width="240">
<img src="docs/screenshots/6_my_faces.jpg" alt="自定义表盘：我的表盘" width="240">
</p>
<p>
<img src="docs/screenshots/7_import.jpg" alt="导入 .cwf 表盘文件：半屏弹窗预览" width="240">
<img src="docs/screenshots/8_editor.jpg" alt="表盘编辑器：照片、时间位置、字体" width="240">
<img src="docs/screenshots/9_editor_style.jpg" alt="表盘编辑器：文字颜色、底板、附加动画" width="240">
</p>

### 平板（横屏自动两栏）

<p>
<img src="docs/screenshots/tablet_1_home.jpg" alt="平板首页：左栏快捷入口和我的时钟，右栏附近的时钟和手动连接" width="440">
<img src="docs/screenshots/tablet_2_faces.jpg" alt="平板时钟设置「表盘」：左栏当前表盘和自动换表盘，右栏表盘列表" width="440">
</p>
<p>
<img src="docs/screenshots/tablet_3_config.jpg" alt="平板时钟设置「配置」：两栏排列" width="440">
<img src="docs/screenshots/tablet_4_my_faces.jpg" alt="平板自定义表盘：左栏制作、导入、恢复默认，右栏我的表盘" width="440">
</p>
<p>
<img src="docs/screenshots/tablet_5_editor.jpg" alt="平板表盘编辑器：左栏预览一直可见，右栏样式选项" width="440">
</p>

截图里时钟的芯片编号、局域网 IP 和 WiFi 名做了打码；平板截图连的是本机模拟的时钟（`127.0.0.1:8080`）。

## 功能

- **新设备配网**：引导到系统 WLAN 连接时钟的 `-Clock-` 热点，连上后自动继续，在 App 里完成时钟的配网页面。
- **找时钟**：云端查找（按公网出口 IP 匹配同一网络下的时钟）、扫描局域网、手动填写 IP 三种方式；用过的时钟留在首页，打开即显示在线状态，时钟换了 IP 会按芯片编号自动更新。
- **时钟设置**，分三个标签，所有改动立即写入时钟：
  - **表盘**：当前表盘、28 个表盘一键切换、自动换表盘的方式和间隔、轮换范围勾选。
  - **配置**：亮度（环境光 / 按时段 / 固定值）与光照阈值校准、夜间策略与超大时钟颜色、12/24 小时制、对时服务器、时区（固定偏移或 POSIX 夏令时规则）、屏幕方向、LED 颜色通道和相位。滑块松手后写入，输入框按回车后写入；写入后回读，时钟修正过的值以读回的为准。
  - **维护**：设备信息、固件更新日志、重启、清除 WiFi。
- **自定义表盘**（28 号 Custom 表盘，固件 v4.4 起）：
  - 原生编辑器：选照片后拖动裁剪、双指缩放，设置时间的位置、布局、8 种字体、颜色、底板和 7 种附加动画，预览带动画，和时钟显示逐像素一致。
  - 「我的表盘」：应用过或保存的表盘收在本机，可以随时再切换、编辑、重命名、分享、删除。
  - 收发 `.cwf` 表盘文件：在文件管理里用「打开方式」或从聊天软件分享给「像素时钟」即可导入；通过系统分享面板把表盘发给朋友。文件和时钟自带网页的表盘编辑器通用。
  - 手绘：单屏像素画编辑器，画笔、橡皮、油漆桶、形状、取色；长按取色、双指缩放、双指轻点撤销；整色替换、颜色精简（合并相近色）、左右对称；照片背景和已保存的表盘也能逐格修改，橡皮擦回原图。
  - 读回时钟里的表盘（固件 v4.42 起）：时钟设置和自定义表盘页里的 28 号显示时钟实际保存的表盘；「从时钟读取」把它打开到预览弹窗，可以收藏、编辑、分享。每次进页面现读，不在本机缓存。
  - 在时钟上实时预览、在时钟上看看（固件 v4.5 起）：编辑器和手绘页里改一笔时钟就跟着变；「我的表盘」和导入弹窗里应用前先放到时钟上看效果。都不写闪存、不替换时钟里的表盘，离开页面或关掉弹窗就恢复。
- **时钟动画**（固件 v4.5 起）：把 GIF、动态 WebP、视频、动态照片在时钟上循环播放。取景（铺满 / 完整显示、拖动、缩放）、所有帧共用一套颜色的精简、自动找循环点、来回播放、速度、叠加时间；按时间推帧、来不及就跳帧（实测每秒 7～11 帧）。要 App 开着、手机和时钟在同一个 WiFi，离开页面就恢复原表盘；当前画面可以存成自定义表盘。
- **没连上时钟也能用**：表盘预览照常能看，切换类选项置灰并写明原因；自定义表盘（我的表盘、制作、导入、分享）不需要连接时钟。
- **平板和 PC**：内容区宽度到 840vp 以上（平板横屏、PC 窗口）时，首页、时钟设置、自定义表盘、编辑器、关于页自动改成两栏；窗口拖窄后回到单栏；PC 上可点的地方有鼠标悬停高亮。
- **时钟网页兜底**：首页时钟卡片上的「网页」在 App 里打开时钟自带的设置页，固件新增的功能 App 还没跟上时也能用。
- **小艺 Skill**（`entry/skills/clockwise-plus-pixel-clock`）：通过小艺用说话或打字操作时钟，覆盖 App 里除配网以外的全部功能：查找和添加时钟、全部设置、切换表盘和轮换范围、读取和修改自定义表盘的样式、管理「我的表盘」、重启；1.2.0 起还能用 Agent 或 AI 生成的背景（像素文本、图片、纯色、渐变）配上字体、颜色、位置等选项，直接做成表盘换到时钟上；1.3.0 起能在时钟上临时显示一张画面约 2 分钟（固件 v4.5 起）。重启、清除 WiFi、删除这类操作要用户确认后才执行。需要在小艺开放平台导入后使用，手机上的「像素时钟」要 1.1.0 及以上。
- **中英双语**：系统语言是中文时显示简体中文，其他语言一律显示英文；App 里不单独设语言开关，使用中途切换系统语言界面会跟着换。
- **全球在线设备**：在「使用说明与关于」里查看各地在线时钟的分布图（固件作者提供）。

App 只和局域网里的时钟直接通信，没有账号，不收集个人信息；「云端查找」会访问固件作者提供的查找接口。详见 [隐私政策草稿](docs/privacy-policy.md)。

## 构建

用 DevEco Studio 打开工程，在 `File → Project Structure → Signing Configs` 里配好自己的签名后运行。仓库里的 `build-profile.json5` 不带签名配置，签名材料只留在本地，不要提交。

命令行（复用 DevEco Studio 自带的 hvigor、node、JBR 和 SDK）：

```bash
./scripts/build.sh                                        # debug HAP
./scripts/build.sh default release                        # release HAP
TASK=assembleApp ./scripts/build.sh default release       # 上架用的 .app（先在本地配好发布签名）
./tools/logic_test.sh                                     # 纯逻辑单元测试
./tools/cwf_compat_test.sh                                # 自定义表盘与时钟编辑器逐字节、逐帧比对（需联网）
python3 tools/i18n_check.py                               # 检查中英字符串一一对应、代码里没有漏掉的中文
python3 tools/make_icon.py                                # 重新生成分层图标和商店图标
```

## 目录结构

```
entry/src/main/ets/
├── entryability/
│   ├── EntryAbility.ets       # 启动；接收其他应用打开或分享来的 .cwf
│   ├── SkillDebug.ets         # 调试包专用：不经过小艺直接调用 Skill（见技术要点 13）
│   └── DisplayProbe.ets       # 调试包专用：测外部显示的推帧速度（__fps）
├── common/
│   ├── I18n.ets               # 界面文字：tr('键', 参数...)，读 resources 里的中英字符串
│   ├── Ui.ets                 # toast / 跳转 / 应用内打开网页，统一走 UIContext
│   ├── CwfFiles.ets           # .cwf 读写、系统分享
│   ├── CwfPainter.ets         # 64×64 帧绘制、照片解码与裁剪、缩略图
│   ├── SlotFace.ets           # 读回时钟 28 号保存的表盘并生成缩略图
│   ├── AnimationSource.ets    # 时钟动画素材：GIF / 视频 / 动态照片解码成中间帧
│   └── AnimationProcessor.ets # 中间帧按取景缩到 64×64
├── components/
│   ├── UI.ets                 # 深色主题的卡片、分段选择、滑块、标题栏、标签等
│   ├── FaceCover.ets          # 表盘封面、表盘内容提示
│   ├── ColorRow.ets           # 颜色选择（默认 / 预设 / 自定义 RGB）
│   └── LiveRow.ets            # 「在时钟上实时预览」开关
├── model/
│   ├── ClockConfig.ets        # 配置字段、响应头解析、写入前校验、UTC 偏移 / POSIX、RGB565
│   ├── Faces.ets              # 28 个表盘元数据
│   ├── CustomFace.ets         # .cwf 编解码、照片量化、时间排版与动画渲染（移植自时钟编辑器）
│   ├── PixelArt.ets           # 像素画：画笔、直线、矩形、椭圆、油漆桶、撤销，转 256 色背景
│   ├── DisplayFrame.ets       # 外部显示：时间叠加参数、帧打包、多帧颜色精简、找循环点、时间轴（有单元测试）
│   └── Route.ets              # 页面参数
├── service/
│   ├── ClockHttp.ets          # 保留响应头的 HTTP 封装
│   ├── ClockService.ets       # get / set / read / restart / erase、地址校验
│   ├── ConfigDiff.ets         # 差量写入
│   ├── DiscoveryService.ets   # 云端查找 + 网段扫描
│   ├── NetBinding.ets         # setAppNet 绑定 / 恢复
│   ├── CustomFaceService.ets  # /custom-clockface/slot 上传、读回、恢复默认
│   ├── FaceLibrary.ets        # 「我的表盘」：本机收藏的 .cwf
│   ├── DisplayService.ets     # /display/frame、/display/heartbeat：外部显示
│   ├── LiveDisplay.ets        # 实时预览、在时钟上看看：只推最新一帧、心跳续期、退出恢复
│   ├── AnimationPlayer.ets    # 时钟动画播放：按时间推帧、跳帧、暂停、统计帧率
│   └── DeviceStore.ets        # 保存过的时钟列表
└── pages/
    ├── Index.ets              # 首页：我的时钟 / 附近的时钟 / 手动 IP
    ├── ProvisionPage.ets      # 配网向导
    ├── ConfigPage.ets         # 时钟设置：表盘 / 配置 / 维护
    ├── CustomFacePage.ets     # 自定义表盘：我的表盘、导入 .cwf、恢复默认
    ├── CustomFaceEditorPage.ets # 表盘编辑器
    ├── PixelPainterPage.ets   # 手绘背景（64×64 像素画）
    ├── ClockAnimationPage.ets # 时钟动画
    ├── DeviceWebPage.ets      # 应用内网页（时钟自带网页和所有外部链接）
    └── AboutPage.ets          # 使用说明、常见问题、隐私、相关链接
entry/src/main/resources/
├── base/element/              # 英文字符串（系统语言不是中文时的兜底）
└── zh_CN/element/             # 简体中文字符串
docs/                          # 隐私政策草稿、截图、商店图标
tools/                         # 图标生成、多语言检查、逻辑测试、表盘兼容性测试
scripts/build.sh               # 命令行构建
entry/skills/clockwise-plus-pixel-clock/
├── SKILL.md                   # 小艺 Skill 说明：能力、参数、操作规程、安全红线
├── references/clis/           # ohos-arkTSScript 的定义
└── scripts/
    ├── ClockSkill.ets         # Skill 入口，每个 public 方法是一项能力
    ├── SkillArgs.ets          # 时区、颜色、表盘名、表盘样式、像素文本等参数解析（有单元测试）
    └── FaceBuilder.ets        # 生成表盘：图片解码取样、预览图、导出文件
```

## 技术要点

1. **配置在响应头里**：`GET /get` 返回 `204`，全部字段放在响应头，头名大小写不敏感，`ClockConfig.pick()` 不区分大小写匹配。
2. **`/set` 基本不校验**：`autoBright` 必须是 `0030,2000` 这种 9 字符格式；`autoInterval` 只接受 0 或 10~1440 内 10 的倍数；表单里的 `+` 会被当成空格；空字符串等于没提交。所以写入前用 `ClockConfig.validate()` 拦截，写入后回读。
3. **时区三项要一起提交**：`timemode` / `sqtext` / `posix`。固件真正用的是 `posix`；POSIX 名称部分只允许字母数字和 `+-`，半点时区写成 `<+0530>-5:30`。从夏令时规则切回固定偏移时要重新生成 `posix`。
4. **不能主动连 WiFi**：`SET_WIFI_CONFIG`、`MANAGE_WIFI_CONNECTION` 三方应用申请不到，只能跳系统 WLAN，App 轮询 SSID 自动继续。
5. **连上热点后 HTTP 走不通**：热点没有外网，系统默认出口可能仍是蜂窝。`connection.setAppNet()` 把进程固定到 WiFi；离开配网页一定要恢复，否则热点断开后整个 App 都没有网。
6. **设备接口无鉴权、明文 HTTP**，只能在可信局域网使用。
7. **自定义表盘协议**：`POST /custom-clockface/slot`（请求头 `X-Clockface-Editor: 1`，请求体为 .cwf 原始字节，大小只能是 4620/4624/4626/4628），响应头 `X-Clockface-Deferred: 1` 表示夜间大字模式结束后才显示；失败时响应体是错误码。`DELETE` 同一地址恢复默认；固件 v4.42 起 `GET` 同一地址读回保存的 .cwf（200 是文件，204 表示没有保存，旧固件 404）。没有截屏接口。8 号字体（FreeSans 20 pt）和 CWF1–3 是旧格式，只预览照片、不能编辑时间样式，与时钟编辑器一致。.cwf 格式见 `model/CustomFace.ets` 文件头注释；时钟编辑器脚本升级后先跑 `tools/cwf_compat_test.sh`。
8. **文件「打开方式」**：`module.json5` 里 `viewData` 的 uris 要写 `type`（自定义 UTD）和 `"linkFeature": "FileOpen"`；系统分享（`sendData`）用的是 `utd`。
9. **ArkUI 的坑**：子组件里会变的参数要用 `@Prop`，`@Builder` 按值传参不会随状态刷新；`drawImage(ImageBitmap, …)` 的目标尺寸按物理像素算；`PinchGesture` 和 `PanGesture` 互斥组合时双指缩放永远触发不了（编辑器改成自己跟踪触点）。
10. **界面文字走资源**：`resources/base` 放英文（兜底），`zh_CN` 放简体中文，代码里用 `tr('键', 参数...)`，占位符只用 `%s`。模块顶层的常量会在 `initI18n()` 之前求值，带文字的要写成函数；系统语言变化时 `EntryAbility.onConfigurationUpdate` 重新加载首页。改完文字跑 `tools/i18n_check.py`。
11. **只支持 ClockWise Plus 固件**：上游 ClockWise 固件的接口不同（版本头 `CW_FW_VERSION`、`/set` 每次只收一个 URL 参数、没有换表盘），目前不兼容。
12. **Skill 和 App 的版本**：Skill 的脚本随 App 安装，小艺平台上的 SKILL.md 可能比用户手机上的 App 新。所以已有方法的参数只能往后加、不能改含义；新能力在 SKILL.md 里写明最低 App 版本（`compatibility` 和领域知识），脚本的 `SKILL_VERSION`、`module.json5` 里 `skillProfiles` 的 version 都跟 App 版本走；每次返回带 `appVersion`，旧版 App 调不到新方法时 Agent 按 SOP 提示更新。
13. **在真机上调试 Skill**：小艺平台没有本地触发方式。调试包里可以直接调用 Skill 的方法，参数是和 arg1、arg2… 对应的字符串数组，结果写在 hilog 的 `ClockSkill` 标签下：`hdc shell "aa start -b wilk.cp.next -a EntryAbility --ps skillFn setBrightness --ps skillArgs '[\"30\",\"\"]'"`，再用 `hdc shell hilog -x -T ClockSkill` 查看。正式包里这个入口不生效。
14. **外部显示**（固件 v4.5）：`PUT /display/frame` 请求体是 64×64 RGB565 小端逐行、8192 字节，可选请求头 `X-Display-Clock: x,y,font,layout,backing,color,backingColor`（取值同 .cwf，省略则不叠时间）；每次推帧或 `POST /display/heartbeat` 续期 120 秒，过期自动恢复表盘、心跳返回 409；`DELETE /display/frame` 立即恢复。只在内存里，夜间关屏和大字时钟优先。实测（手机连真时钟）每帧约 90～150 毫秒，每秒 7～11 帧，叠时间几乎不影响，两路并发不稳定；时钟 WiFi 开了省电，ping 约 100 毫秒。心跳是空 POST，请求体传空字符串会被网络库当成参数错误，要传 undefined。调试包里 `aa start … --ps skillFn __fps` 可以再测一次。鸿蒙没有适合「给时钟推画面」的长时任务类型，所以动画只在 App 前台播放，Skill 只显示一帧。时钟动画的素材：手机拍的视频、动态照片取出的帧是 HDR（10 位色），直接 `drawImage` 画不出来（日志报 The width and height exceed the limit size），要先 `toSdr()` 再 `convertPixelFormat(RGBA_8888)`；动态照片的 `MediaAssetDataHandler.onDataPrepared` 被系统调用时不绑定 `this`，回调里不能用 `this`。系统相册选择器给的 URI 有临时授权，`getAssets`、`requestMovingPhoto` 不需要申请相册权限。

## 致谢与声明

- [ClockWise](https://github.com/jnthas/clockwise)（MIT）：时钟固件的上游开源项目。
- [ClockWise Plus](https://topyuan.top/clock/)：本 App 对接的固件、云端查找服务和设备文档。
- 表盘名称和 `entry/src/main/resources/rawfile/faces/` 里的表盘预览图取自 ClockWise Plus 文档站。表盘是互联网爱好者自制的，部分使用了游戏、动漫、品牌的角色和标志，版权归各自权利人所有，仅供学习体验。
- `model/CustomFace.ets` 中 .cwf 格式、字体点阵、时间排版和附加动画的实现移植自时钟自带网页里的表盘编辑器脚本，以便和时钟显示逐像素一致；这部分逻辑归原作者所有。

如果你是上述内容的权利人，对本项目的使用有异议，请提 Issue 联系，会尽快处理。

## 许可证

除上面「致谢与声明」中列出的第三方内容外，本项目代码以 [MIT](LICENSE) 许可证发布。
