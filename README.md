# cef-builds

用 GitHub 的免费机器，从源码编译带 H.264、AAC、HEVC 的 [CEF](https://github.com/chromiumembedded/cef)（Chromium Embedded Framework），只有 Linux arm64。

官方包有意不带这些编码（[cef#3559](https://github.com/chromiumembedded/cef/issues/3559)），网页里的 MP4 视频放不了。这里的包文件名、目录结构与官方 minimal 包一致，换个下载地址就能用。

本仓库与 CEF、Chromium、Google、Spotify 无关，不是官方构建。

## 下载与核对

在 [Releases](../../releases) 里，每个版本有三个文件：`cef_binary_<版本>_linuxarm64_minimal.tar.bz2`、它的 `.sha256`，以及编译时的 `.args.gn`。

```sh
gh release download '<标签>' --repo lszddzzz/cef-builds
sha256sum -c cef_binary_*_minimal.tar.bz2.sha256
gh attestation verify cef_binary_*_minimal.tar.bz2 --repo lszddzzz/cef-builds
```

最后一条核对 GitHub 签发的构建证明：这个文件确实由本仓库的 workflow 在 GitHub 的机器上产出。

### 标签的区别

| 标签 | 内容 |
| --- | --- |
| `<CEF 版本>` | 只加了编码，源码没有改。只有 `158.0.7+g8900448+chromium-158.0.8127.108` 这一个，早于补丁 |
| `<CEF 版本>-p1`、`-p2`…… | 加了编码，也打了 [`patches/`](patches) 里的补丁。同一 CEF 版本改了补丁或参数重编，数字加一 |

同一 CEF 版本的几个 Release，**文件名相同、内容不同**，以标签和 SHA-256 区分。发布过的不会被覆盖：标签已经有 Release 时，新的一次运行开头就会失败。

## 补丁

| 文件 | 作用 |
| --- | --- |
| [`bt709.patch`](patches/bt709.patch) | 硬件解码的 BT.709 视频颜色正确，不再按 BT.601 显示 |
| [`folder-upload.patch`](patches/folder-upload.patch) | 选文件夹上传时，不再多弹一次确认框 |

编译前打在 Chromium 源码根上，上下文对不上就立刻失败。打包时核对源码里的补丁还在，再从成品的 `libcef.so` 里反查两个函数实际调用了什么（[`scripts/check-patches.py`](scripts/check-patches.py)），看到没打补丁的写法就不发布。ThinLTO 会跨文件内联，函数或调用可能查不到，这时只记一行，以源码为准。

加补丁：放进 `patches/`（第一行写作用，会出现在 Release 说明里），在 `check-patches.py` 的 `CHECKS` 里加一条判据，`REVISION` 加一。

## 编译参数

以 CEF 官方 linuxarm64 的参数为准（`is_official_build=true use_sysroot=true is_cfi=false use_thin_lto=false chrome_pgo_phase=0`），改动有：

| 参数 | 说明 |
| --- | --- |
| `proprietary_codecs=true ffmpeg_branding=Chrome` | H.264、AAC 软件解码 |
| `use_vaapi=true` | VA-API 硬件解码，Chromium 在 Linux arm64 上本来就开，这里写明 |
| `enable_platform_hevc=true enable_hevc_parser_and_hw_decoder=true` | HEVC 平台解码。只有硬件解码，没有软件解码 |
| `use_thin_lto=true` | 链接时跨文件优化。`-p2` 起 |
| `chrome_pgo_phase=2` | 按 Chromium 的 PGO 配置优化。`-p2` 起 |
| `v8_enable_builtins_optimization=true` | 按 V8 的配置优化它的内建函数。`-p2` 起 |
| `symbol_level=0` | 官方是 1；不要调试信息，每段之间搬运的东西小很多 |
| `treat_warnings_as_errors=false` | 不让一条警告浪费一天 |

其他优化参数没有动，目标指令集仍是通用的 ARMv8-A。Chromium 自己的 Linux arm64 官方构建也默认打开 PGO 和 ThinLTO。没有专给 Linux arm64 的 PGO 配置，所有 Linux 架构都用在 x64 上录的那一份（`chrome/build/linux.pgo.txt`）；对不上的函数只是得不到这项优化，不影响正确。V8 的配置也是 x64 的，V8 的编译脚本写明可以用于 arm64。

16K 页：Chromium 在 Linux arm64 上运行时才取页大小，动态库按 64K 对齐，4K、16K、64K 页的内核都能加载。

最后一段会检查：FFmpeg 的 H.264、AAC 解码器和 HEVC 的 VA-API 解码在 `libcef.so` 的符号表里，架构是 AArch64，每个段的对齐不小于 16K。这是静态检查，没有实际播放视频。

## 怎么编

Actions → **Build CEF** → Run workflow，几个输入框都留空就行。编什么由两个文件决定：

- `CEF_VERSION`：CEF 完整版本号。
- `REVISION`：同一 CEF 版本的第几次发布，`p1`、`p2`……

一个任务最多跑 6 小时，所以编译拆成几段接力：每段编到第 300 分钟停下，把整棵树打包传给下一段，ninja 接着编；留了 8 段。编完自动发布到 Release，标签是 `<CEF_VERSION>-<REVISION>`。

多久：

- 从零开始：不开 PGO 和 ThinLTO 时 3 段、14 小时；打开后预计更久。
- 同一分支（版本号倒数第二段相同，如 `8127`）、编译器没换：复用上次的编译产物（保留 90 天），只重编变了的部分，会快很多。改了 PGO、ThinLTO 这类参数，等于几乎全部重编。要强制从头编就勾 `clean`。

## 升级 CEF

1. 找版本号。**Watch CEF** 每天查一次官方稳定版，有新的会开 issue，标题里就是；也可以到 [官方下载页](https://cef-builds.spotifycdn.com/index.html#linuxarm64) 看 Linux ARM64 的 Stable。要完整的一串，如 `158.0.7+g8900448+chromium-158.0.8127.108`。
2. 改 `CEF_VERSION` 为新版本号，`REVISION` 改回 `p1`，推送到 `main`。
3. Actions → **Build CEF** → Run workflow，输入框留空。或者 `gh workflow run build.yml --repo lszddzzz/cef-builds`。
4. 等十几分钟，看第一段 **Check out and build 01**：「Check out CEF and Chromium, patch and configure」变绿，就是补丁打上、配置通过了。之后不用守着。
5. 全部变绿后，Release 里有新标签。用的那边把标签和 SHA-256（在 `.sha256` 文件里）一起换掉。

编译期间不要改 `.github/workflows/`，否则最后可能因为标签权限发布不了。仓库 60 天没有动静时 GitHub 会停掉 Watch CEF，要到 Actions 里重新打开。

### 断了怎么接

- 机器丢失、网络出错：在那次运行里点 **Re-run failed jobs**，从失败的那段重来，前面的不用重编。
- 要改脚本才能修好：改完推送，重新运行 Build CEF，`resume_run` 填失败那次的 run id（网址末尾的数字），`resume_part` 填那次最后一个 `cef-state-linuxarm64-<段号>` 的段号（如 `02`）。
- 改了补丁不能这样接，要从头运行（两个框留空）。
- 中间产物只留 7 天，过期就得从头编。

### 补丁打不上怎么办

第一段十几分钟就会失败，报 `patches/<文件> does not apply`。打开这个版本的源码对照，网址是 `https://chromium.googlesource.com/chromium/src/+/<Chromium 版本>/<补丁里的文件路径>`：

- 上游已经改成一样的效果：删掉这个补丁，以及 `check-patches.py` 里它那一条和上面表格里那一行。
- 只是周围的代码变了：按新代码重做补丁，保留开头的说明。下载那一个文件，放在同样的相对路径下，用 `patch -N -p1 --fuzz=0 --dry-run -d <目录> < patches/<文件>` 试，通过再推送。

然后重新运行 Build CEF。

如果是最后报 `Not in libcef.so`：补丁打上了，但成品里的函数和判据对不上，多半是上游改了这个函数。看它现在的写法，改 `check-patches.py` 里对应的判据，再按「要改脚本才能修好」接着编；不要直接删掉检查。

## 许可

脚本和 workflow 是 [MIT](LICENSE)，改自 [KodeinKoders/BoCEFwPC](https://github.com/KodeinKoders/BoCEFwPC)（它又改自 [bottreas-cef](https://github.com/qinuoyun/bottreas-cef) 和 [OpenArch](https://github.com/dpfaffenbauer/OpenArch)）。

编出来的包不适用 MIT：CEF 和 Chromium 是 BSD 许可，包里有 `LICENSE.txt` 和 `CREDITS.html`；其中的 FFmpeg 是 LGPL，源码即该版本 Chromium 自带的 FFmpeg。

**编码专利**：H.264、AAC、HEVC 在许多国家受专利保护。使用或分发这些包、或含有它们的程序，所需的专利许可由使用者自己负责。这里不提供任何专利许可，也不作任何担保。
