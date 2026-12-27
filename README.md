# cef-builds

用 GitHub 的免费机器，从源码编译带 H.264、AAC、HEVC 的 [CEF](https://github.com/chromiumembedded/cef)（Chromium Embedded Framework），只有 Linux arm64。

官方包有意不带这些编码（[cef#3559](https://github.com/chromiumembedded/cef/issues/3559)），网页里的 MP4 视频放不了。这里的包文件名、目录结构与官方 minimal 包一致，换个下载地址就能用。

本仓库与 CEF、Chromium、Google、Spotify 无关，不是官方构建。

## 下载与核对

在 [Releases](../../releases) 里，每个版本有三个文件：`cef_binary_<版本>_linuxarm64_minimal.tar.bz2`、它的 `.sha256`，以及编译时的 `.args.gn`。

```sh
gh release download '<版本>' --repo lszddzzz/cef-builds
sha256sum -c cef_binary_*_minimal.tar.bz2.sha256
gh attestation verify cef_binary_*_minimal.tar.bz2 --repo lszddzzz/cef-builds
```

最后一条核对 GitHub 签发的构建证明：这个文件确实由本仓库的 workflow 在 GitHub 的机器上产出。

## 编译参数

以 CEF 官方 linuxarm64 的参数为准（`is_official_build=true use_sysroot=true is_cfi=false use_thin_lto=false chrome_pgo_phase=0`），改动只有：

| 参数 | 说明 |
| --- | --- |
| `proprietary_codecs=true ffmpeg_branding=Chrome` | H.264、AAC 软件解码 |
| `use_vaapi=true` | VA-API 硬件解码，Chromium 在 Linux arm64 上本来就开，这里写明 |
| `enable_platform_hevc=true enable_hevc_parser_and_hw_decoder=true` | HEVC 平台解码。只有硬件解码，没有软件解码 |
| `symbol_level=0` | 官方是 1；不要调试信息，每段之间搬运的东西小很多 |
| `treat_warnings_as_errors=false` | 不让一条警告浪费一天 |

16K 页：Chromium 在 Linux arm64 上运行时才取页大小，动态库按 64K 对齐，4K、16K、64K 页的内核都能加载。

最后一段会检查：FFmpeg 的 H.264、AAC 解码器和 HEVC 的 VA-API 解码在 `libcef.so` 的符号表里，架构是 AArch64，每个段的对齐不小于 16K。这是静态检查，没有实际播放视频。

## 怎么编

Actions → **Build CEF** → Run workflow，版本默认取 `CEF_VERSION` 文件。

一个任务最多跑 6 小时，所以编译拆成几段接力：每段编到第 300 分钟停下，把整棵树打包传给下一段，ninja 接着编。从零开始大约 3 到 4 段、14 到 20 小时；留了 8 段。编完发布到 Release。同一分支的小版本更新会复用上次的编译产物（保留 90 天），只重编变了的部分。

### 出错了怎么续

- 机器丢失、网络出错：在那次运行里点 **Re-run failed jobs**，从失败的那段重来，前面的不用重编。
- 要改脚本才能修好：改完推送，重新运行 Build CEF，`resume_run` 填失败那次的 run id，`resume_part` 填最后一个 `cef-state-linuxarm64-<段号>` 的段号（如 `02`）。
- 中间产物只留 7 天，过期就得从头编。

### 换版本

**Watch CEF** 每天查一次官方稳定版，有新的就开 issue 提醒，不会自动编。要编就改 `CEF_VERSION`，推送，再运行 Build CEF。仓库 60 天没有动静时 GitHub 会停掉定时任务，要到 Actions 里重新打开。

## 许可

脚本和 workflow 是 [MIT](LICENSE)，改自 [KodeinKoders/BoCEFwPC](https://github.com/KodeinKoders/BoCEFwPC)（它又改自 [bottreas-cef](https://github.com/qinuoyun/bottreas-cef) 和 [OpenArch](https://github.com/dpfaffenbauer/OpenArch)）。

编出来的包不适用 MIT：CEF 和 Chromium 是 BSD 许可，包里有 `LICENSE.txt` 和 `CREDITS.html`；其中的 FFmpeg 是 LGPL，源码即该版本 Chromium 自带的 FFmpeg。

**编码专利**：H.264、AAC、HEVC 在许多国家受专利保护。使用或分发这些包、或含有它们的程序，所需的专利许可由使用者自己负责。这里不提供任何专利许可，也不作任何担保。
