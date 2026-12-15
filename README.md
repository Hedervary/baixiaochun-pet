# 白小纯桌宠 1.0 版（独立工程）

真人的键盘鼠标桌宠，和桌面上的「白小豚桌宠1.0版」互不相干，两个可以同时开。

> 仓库：<https://github.com/PEIDACHUI/baixiaochun-pet>
> GitHub 的仓库名只认 ASCII，中文名会被吃成 `-`，所以仓库名用了拼音，项目名仍是「白小纯桌宠」。

## 下载后怎么跑

macOS 版源码和构建说明见 [`macos/README.md`](macos/README.md)。macOS 13 及更新版本可在本机编译使用，键盘联动需要在系统设置中开启“输入监控”。

1. `.NET 8` 不用装，`app\` 里是自包含运行时；只需要系统有 WebView2 Runtime（Win10/11 一般自带）。
2. 双击 `启动桌宠.bat`（等价于以 `app` 为工作目录启动 `app\白小纯桌宠1.0版.exe`）。

> 仓库不带 `*.bak` 备份和 `素材\` 美术源文件（约 170MB，含 348 帧动画），只放能直接跑的程序本体。

## 怎么开

双击桌面的「白小纯桌宠.lnk」，或本目录的 `启动桌宠.bat`。
实际程序是 `app\白小纯桌宠1.0版.exe`，工作目录必须是 `app`。

托盘图标右键：显示/隐藏、窗口置顶、点击穿透、键鼠联动、悬停语音、表情包、换装、退出。
角色身上：单击=说话、拖动=搬家、按住脑袋=摸头。
键盘快捷键：`M` 静音、`R` 重载皮肤。

## 图标

桌面快捷方式、exe 内嵌图标（任务栏 / Alt-Tab / 托盘）用的都是 `app\白小纯.ico`——由 4K 立绘抠图后合成的头像图标，16/20/24/32/40/48/64/96/128/256 十个尺寸。

- 想换构图：改 `素材\make_icon.py` 里的 `CROP`（裁哪一块）和 `SCALE`（人物多大），跑一遍重新出 ico。
- 换完 ico 要让 exe 也认新图标，用 `tools\rcedit-x64.exe app\白小纯桌宠1.0版.exe --set-icon app\白小纯.ico`（exe 在跑的时候文件被占用，先退出桌宠）。
- 改图标前的 exe 备份在 `tools\白小纯桌宠1.0版.exe.orig.bak`。
- 桌面图标没刷新就按 F5，或者跑一次 `ie4uinit.exe -show`。

## 目录

```
白小纯桌宠1.0版\
├─ app\                       运行程序（.NET 8 + WPF + WebView2）
│  ├─ 白小纯桌宠1.0版.exe
│  ├─ ChunZhiPet.dll          主程序（已改名，见下方「和旧工程的区别」）
│  ├─ web\                    前端渲染（desk.js 键鼠、pet.js 角色、skin.js 皮肤）
│  └─ skins\baixiaochun\      唯一皮肤：白小纯
│     ├─ manifest.json        皮肤清单（帧、台词、语音循环）
│     ├─ idle/blink/happy/type.png
│     └─ voice\01/03/04/05.mp3
├─ tools\
│  ├─ cdp.mjs                 调试工具：给运行中的桌宠截图/执行 JS
│  ├─ ChunZhiPet.dll.orig.bak 原版 DLL 备份（改名前）
│  ├─ 运行截图_白小纯.png
│  └─ 对照_豚鼠工程.png
└─ 启动桌宠.bat
```

## 数据目录（和旧工程完全隔离）

- 本工程：`%LOCALAPPDATA%\BaiXiaoChun-Pet1.0\`（settings.json / WebView2 / log.txt）
- 旧豚鼠工程：`%LOCALAPPDATA%\ChunZhiPet-Rebuild\`

两个目录互不覆盖，所以皮肤、位置、开关、语音设置都是各自独立的。
要改窗口位置或皮肤，改 `%LOCALAPPDATA%\BaiXiaoChun-Pet1.0\settings.json`：
`Left` / `Top` / `Scale` / `SkinId` / `OutfitId` / `TopMost` / `ClickThrough` / `EnableInputLink` / `LoopVoice`。

## 和旧工程的区别（都是等长字节替换，不影响程序逻辑）

1. `ChunZhiPet.dll` 里产品名 `白小豚桌宠 1.0 版` → `白小纯桌宠 1.0 版`（进程名、窗口标题、托盘名）
2. 数据目录串 `ChunZhiPet-Rebuild` → `BaiXiaoChun-Pet1.0`（UTF-16 字符串，等长 18 字符）
3. `web\index.html` 的 `<title>` 改成白小纯
4. 宿主 exe 从 `白小豚桌宠1.0版.exe` 改名 `白小纯桌宠1.0版.exe`
5. 删掉 `app\skins\tjb`，只留真人皮肤

原版 DLL 在 `tools\ChunZhiPet.dll.orig.bak`，要回滚直接覆盖回去即可（覆盖前先退出程序）。

## 站位与桌面道具

角色和「等距键盘 / 鼠标」是两套独立的坐标，调位置只看两个常量（都在 `app\web\src\desk.js` 和 `pet.js` 顶部）：

- `DECK_LIFT`（desk.js）= 46：键盘和鼠标整体上移的像素，现在让键盘后沿正好落在角色膝盖高度。调大＝键盘更高（更能盖住腿），调小＝键盘更低。
- `PET_CUT_Y`（pet.js）= 286：角色膝盖以下那一截在这个 y 处被裁掉，藏在键盘后面。作用是键盘抬高之后鞋子不会从键盘前沿下面钻出来。给角色留了约 20px 上下抖动的余量。

改完存文件、重启 `app\白小纯桌宠1.0版.exe` 即可（WebView2 会缓存模块，热重载不一定生效）。

## 表情与触发

皮肤里现在有 8 个表情帧，全部来自同一具身体，只换了头部（按发际线宽度归一化对齐，所以不会出现大头/比例漂移）：

| 帧 | 表情 | 什么时候出现 |
| --- | --- | --- |
| `idle` | 微笑 | 默认待机 |
| `blink` | 闭眼笑 | 每 2.6~6.8 秒自动眨一次，偶尔连眨两下 |
| `happy` | 蝴蝶结卖萌 | 悬停说话、摸头、点击、换装、摸鱼 |
| `type` | 火焰较劲 | 你在敲键盘时 |
| `shy` | 脸红害羞 | 拖动搬家、长时间没人理 |
| `silly` | 吐舌 wink | 点击随机反应、彩蛋 |
| `wow` | 星星眼 | 点击随机反应、长时间没人理、彩蛋 |
| `cool` | 墨镜坏笑 | 点击随机反应、猛敲键盘 42 下以上、彩蛋 |

行为改在 `app\web\src\main.js`：
- `react([...], 时长)` 从皮肤真实存在的帧里随机挑一个，缺帧自动退回 `happy`
- 点击时在 `happy/happy/silly/wow/cool/shy` 里随机
- `scheduleEgg()` 每 1.5~3 分钟没人管时自己搞怪一下
- `window.__pet` 暴露了渲染器，配合 `tools\cdp.mjs` 可以远程切表情截图

## 看效果 / 排查（重要）

这个 WPF 透明分层窗口**截不到屏**（GDI、DDA 都抓不到，豚鼠工程同样抓不到），所以别用截图判断它在不在。
正确姿势：用调试端口起，然后让 `cdp.mjs` 直接从 WebView2 里取画面。

```powershell
$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS="--remote-debugging-port=9223"
Start-Process -FilePath "app\白小纯桌宠1.0版.exe" -WorkingDirectory "app"
node tools\cdp.mjs shot 9223 shot.png      # 截图
node tools\cdp.mjs eval 9223 "document.title"
```

## 加表情 / 贴纸

`app\skins\baixiaochun\manifest.json`：

- `outfits[].frames` 里可以放任意键名，引擎会按 `frames[表情名]` 取图，取不到回落到 `idle`。
  引擎自己会触发的键：`idle`（默认）、`blink`（眨眼/自动）、`happy`（悬停、点击、摸头、摸鱼）、`shy`（拖拽）、`type`（敲键盘）。
- `stickers[]` 是表情包：`{ "id": "smug", "label": "得意", "file": "sticker/smug.png" }`，
  画成 144px 白色圆角卡贴在脑袋侧面。引擎内置触发的 id：`smug`（点击/摸头）、`snack`（摸鱼）、
  `sleepy`（长时间没人理）、`party`（猛敲键盘）、`salary`/`hungry`/`rush`（按时段应景）。
- `voiceLoop.items` 支持任意条数，鼠标悬停时轮播。
