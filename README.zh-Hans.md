# MusicRoute

[English](README.md) · **简体中文**

MusicRoute 是一个 macOS 菜单栏工具，能把 Apple Music 转发到内置扬声器、
有线耳机或 USB 音频输出，并让设备采样率跟随正在播放的曲目。
开启「只播放 Apple Music」后，选中的输出只会收到 Apple Music 的声音。

## 安装与使用

1. 解压 [Release 下载包](https://github.com/asher0913/musicroute/releases)，把
   `MusicRoute.app` 拖进「应用程序」。
2. 打开 MusicRoute，点菜单栏的波形图标。界面默认是英文。在「Language」中选择「简体中文」即可立即切换。
3. 首次使用时，选「安装虚拟音频驱动」。菜单显示「更新虚拟音频驱动」时，选该项。
   按系统提示授权，安装时声音可能短暂中断。
4. 选「开始 Apple Music 转发」。首次启动时，按提示允许「系统音频录制」。
5. 在「输出设备」里选自动或指定设备，在「菜单栏显示」里选择采样率、PCM 码率、
   两项一起或仅图标。
6. 转发时，macOS 的声音输出列表会显示「MusicRoute」。停止转发或退出应用后，
   原有输出会恢复，列表也会自动隐藏 MusicRoute。停止后可在同一菜单移除虚拟驱动。

需要 macOS 15.4 或更高版本。下载包包含 Intel 和 Apple 芯片版本。
开发签名预览版尚未通过 Apple 公证，macOS 的默认安全设置可能阻止打开。

## 显示与输出

- 菜单里的「Apple Music」是检测到的曲目采样率。「实际输出」来自设备的回读。
  当设备支持实际曲目采样率时，MusicRoute 会匹配它。否则会选择设备支持的接近值。
- PCM 码率按 Core Audio 报告的实际输出采样率、位深和使用的声道计算。
  Apple Music 网络流量和 ALAC 压缩后的码率是另外的指标。
- MusicRoute 使用 Apple Music 的播放事件和音频格式日志。某些系统或曲目可能延后
  提供格式，等待期间会继续使用当前采样率。切换设备采样率时可能短暂静音。
- 系统音频在本机实时处理，MusicRoute 不会保存音频文件。

## 从源码构建

安装 Xcode 并配置 macOS 代码签名证书，然后运行 `Tools/build.sh`。
脚本默认选择本机的 Apple Development 签名。存在多个证书时，设置
`MUSICROUTE_SIGNING_IDENTITY` 选中需要的身份。构建结果在
`.build/MusicRoute.app`，运行 `Tools/package.sh` 生成 ZIP。

虚拟输出基于 Apple 的 NullAudio 示例，使用 [Apple 示例的许可](Driver/LICENSE.txt)。
其余项目代码采用 [MIT 许可](LICENSE)。
