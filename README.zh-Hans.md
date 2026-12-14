# MusicRoute

[English](README.md) · **简体中文**

MusicRoute 是一个 macOS 菜单栏应用，可让输出设备的采样率跟随 Apple Music 正在播放的曲目。
你可以保留 macOS 的直出路径，也可以将 Apple Music、Spotify 或系统混音转发到扬声器、
有线耳机或 DAC，并使用十段均衡器。

## 选择输出模式

| | 直出 | 转发（音频路由） |
| --- | --- | --- |
| 实际发声设备 | macOS「声音」中当前选中的输出 | 在 MusicRoute 里指定设备，或让应用自动选择 |
| 音源 | macOS 继续将所有应用的声音送往所选设备 | 可选只播放 Apple Music、只播放 Spotify、两个音乐应用一起播放，或系统混音 |
| 均衡器 | 此模式不可用 | 播放时实时调节十个频段和前级增益 |
| 设置要求 | 无需安装 MusicRoute 虚拟驱动或授权系统音频录制 | 需要虚拟驱动和 macOS 的系统音频录制权限 |
| 停止时 | 「音频 MIDI 设置」保留最后设置的采样率 | 恢复之前的系统输出，并隐藏 MusicRoute 虚拟设备 |

两个模式一次只能开一个。切换模式前，先停止正在运行的模式。

## 安装 MusicRoute

MusicRoute 需要 **macOS 15.4 或更新版本**。应用和驱动均包含 Apple 芯片及 Intel 版本。
v0.1.4 已在一台 Apple M5 Mac 上实测有线耳机跟随 Apple Music 在线曲目切换 44.1 和 48 kHz，
并通过本地 ALAC 测试曲目验证了 96 kHz。内置扬声器成为默认输出时，直出模式也能跟随切换。
其他 Mac 机型、系统版本及 DAC 组合的表现可能不同。

[GitHub 发布包](https://github.com/asher0913/musicroute/releases)目前使用
Apple Development 签名的预览版，尚未通过 Apple 公证。其他 Mac 的 Gatekeeper
可能拦截这个安装包。[Apple 的签名与公证说明](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

1. 下载 ZIP，解压后把 `MusicRoute.app` 拖进「应用程序」。升级时先退出旧版。
2. 打开 MusicRoute，点击菜单栏的波形图标。应用默认使用英文。在 **Language → 简体中文** 中
   即可切换，应用会记住语言选择。
3. 如果希望 Apple Music 播放无损音源，在「音乐 → 设置 → 播放」中开启「无损音频」，
   并选择串流音质。Apple Music 自己决定播放的音频格式。[Apple 的 Mac 无损播放指南](https://support.apple.com/en-mide/guide/music/mus90b573cbb/mac)

## 使用直出

1. 在「系统设置 → 声音 → 输出」中选中扬声器、有线耳机或 DAC。
2. 在 MusicRoute 菜单中选择 **开启直出自动切换采样率**。
3. 在 Apple Music 播放音乐。对照菜单里的「Apple Music」（检测到的曲目采样率）和
   「实际输出」（从 Core Audio 回读的设备名称和采样率）。也可以点「打开音频 MIDI 设置」，
   查看实体设备的「格式」。
4. 不再需要自动切换时，选择 **停止直出自动切换采样率**。设备会保留最后设置的采样率，
   你也可以在「音频 MIDI 设置」里手动改回去。

直出会跟随 macOS 默认输出的变化。其他应用和系统声音仍可走同一个输出。
想让设备只播放 Apple Music，可以先停止直出，在「转发音源」里选择「只播放 Apple Music」再开始转发。

## 使用转发与选择音源

1. 在 MusicRoute 空闲时选择 **安装虚拟音频驱动…**。如果菜单提供 **更新虚拟音频驱动…**，
   可以选该项。按 macOS 提示授权管理员权限。安装、更新或卸载驱动会短暂重启 Core Audio。
2. 在 **输出设备** 里选定实体设备，或选 **自动（跟随耳机插拔）**。自动模式会优先使用当前
   支持的系统输出，也可以在连接新的有线耳机或 USB 设备时跟随切换。
3. 在 **转发音源** 选择 **只播放 Apple Music**、**只播放 Spotify**、
   **Apple Music 和 Spotify** 或 **系统混音**，再选 **开始音频转发**。
   首次启动时，按 macOS 提示允许系统音频录制。播放音乐后，在「实际输出」确认设备和采样率。
4. 转发期间，macOS「声音」会显示 **MusicRoute** 虚拟输出。想改到别的实体设备，请在
   MusicRoute 的「输出设备」里选择。选「系统混音」后，虚拟输出上的其他
   应用声音和系统声音也会一起转发。
5. 选择 **停止并恢复正常声音** 或退出 MusicRoute 来结束转发。停止后，可以在同一菜单
   选择 **移除虚拟音频驱动…**。

音源限制作用于转发所选的实体输出设备。用 Spotify 时，请用桌面应用在本机播放。
「只播放 Spotify」优先请求 44.1 kHz。「Apple Music 和 Spotify」共用同一个设备采样率，
检测到 Apple Music 曲目的采样率时会跟随它。

## 使用均衡器

1. 在「输出设备」中选好有线耳机或 USB DAC，再开始转发。
2. 打开菜单里的 **均衡器…**，勾选 **启用均衡器**。
3. 调整从 31 Hz 到 16 kHz 的十个频段。每段范围为 −12 到 +12 dB。
   提升多个频段时可适当调低 **前级增益**。转发的 PCM 峰值超过 0 dBFS 时，
   窗口会显示提示。请降低前级增益，直到提示消失。
4. 点 **恢复平直**，可把所有增益设回 0 dB。取消「启用均衡器」会旁路效果并保留曲线。
   应用会记住你的设置。

所选音源共用一条 EQ 曲线。选择「系统混音」时，通知和其他应用的声音也会经过均衡器。

### 保持 PCM 输出格式

「PCM 输出」显示设备报告的采样率、位深，以及整数或浮点格式。调 EQ 只会更新增益和滤波器参数，
不会重新设置输出格式。如果设备支持 24 位／48 kHz，可先在「音频 MIDI 设置」里选好该格式，
再播放 48 kHz 曲目检查回读值。[Apple 的音频 MIDI 设置指南](https://support.apple.com/en-tm/guide/audio-midi-setup/ams59f301fda/mac)

部分设备向 macOS 报告的是 32 位浮点 PCM，或只支持 16 位整数 PCM。读数以设备的实体音频流为准。
24 位整数样本可在处理前由 32 位浮点 PCM 精确表示。开启 EQ 且调了增益时，样本值会随曲线改变。
关闭 EQ 或增益全部为 0 dB 时，在输出增益为 1 的情况下，EQ 处理前后的样本逐值一致。
这项检查针对 EQ 处理阶段，转发链路仍可能由 Core Audio 做时钟补偿和设备格式转换。

## 采样率和码率分别表示什么

- **Apple Music** 显示从播放日志识别的曲目采样率。可识别 44.1、48、88.2、96、176.4 和
  192 kHz。
- **实际输出** 显示从 Core Audio 回读的设备标称采样率。比较这两行可以确认设备有没有
  跟上曲目。设备支持原始采样率时，两种模式都优先使用原值。对超过 96 kHz 的曲目，
  如果设备不支持原值，两种模式都会选择设备支持的最高整数分频。例如，192 kHz 可回退到
  96 kHz，176.4 kHz 可回退到 88.2 kHz。转发还需要虚拟驱动支持该采样率。
  找不到原值或适用的高解析度整数分频时，直出会保留当前值。转发会优先选同一
  44.1 kHz 或 48 kHz 系列中最接近的支持值。
- **PCM 码率** 描述实体设备的输出数据量。MusicRoute 用标称采样率乘以 Core Audio 报告的
  立体声每帧位数。例如，48 kHz、每声道 32 位、双声道的输出会显示 **3072 kb/s**。
  原始 ALAC 的压缩码率取决于编码后的数据量，PCM 码率读数无法反推出这个值。
- **菜单栏显示** 可选仅图标、显示采样率、显示 PCM 码率，或同时显示两项。
  完整菜单会分别显示检测到的曲目采样率和设备回读值。

## 实现方式

### 识别曲目采样率

直出和 Apple Music 转发共用同一套检测逻辑。MusicRoute 监听 Apple Music 的播放通知，并在 macOS 统一日志中
筛选播放及解码器格式事件。它会按换曲时间关联附近的日志，优先采用实际播放格式相关的证据，
减少把预加载的下一首歌当成当前曲目的情况。如果格式日志来得晚或缺失，设备会沿用当前采样率，
等检测到可靠的格式信息再调整。[检测代码](Sources/RateMonitor.m)

### 直出的音频路径

Apple Music → macOS 默认音频输出 → 实体设备。

MusicRoute 读取 macOS 当前的默认输出设备，通过 Core Audio 的
`kAudioDevicePropertyNominalSampleRate` 属性修改它的采样率，再回读确认设备已接受更改。
MusicRoute 本身不经过音频数据，因此直出时没有 MusicRoute 的 PCM 捕获、缓冲区复制、
音量调整或时钟漂移补偿。[直出代码](Sources/App.m) · [Core Audio 采样率属性](https://developer.apple.com/documentation/coreaudio/kaudiodevicepropertynominalsamplerate)

### 转发的音频路径

Apple Music、Spotify 或系统混音 → MusicRoute 虚拟输出 → Core Audio 进程音频捕获（tap）→ 私有聚合设备 → 实体设备。

- 转发期间，Core Audio HAL 虚拟驱动会成为系统默认输出。MusicRoute 先把虚拟设备和实体设备
  都设到选定的标称采样率，并检查两边格式，再开始转发。
- 私有 tap 捕获选中的应用发往虚拟设备的 PCM，或捕获虚拟输出上的混音。按应用限制音源时
  还会建立第二个 tap，
  将试图绕开转发、直接送到所选实体设备音频流的声音静音，MusicRoute 自己的转发声音除外。
- 私有聚合设备把 tap 和实体设备组合起来，以实体设备作为主设备。转发使用 32 位浮点 PCM，
  将声音映射到设备的立体声声道，并启用 Core Audio 的时钟漂移补偿。
  音频在本机实时处理，不会保存成文件。
- 启用 EQ 后，应用会对每个声道的 PCM 应用前级增益和一组双二阶峰值滤波器。
  控制队列负责计算系数，音频回调用双精度处理，并在调整时用约 20 毫秒交叉淡化来减少杂音。
  EQ 不会额外执行有损编码或重新采样。设备采样率由当前转发设置决定。
- 停止转发时会关闭 tap。如果系统默认输出仍指向虚拟设备，MusicRoute 会恢复原来的输出。
  设备仍然连接、采样率也还是 MusicRoute 上次设定的值时，会恢复设备原先的采样率。
  异常退出时，后台恢复进程和虚拟驱动的限时启用机制会协助恢复正常声音并隐藏虚拟设备。

[转发代码](Sources/Route.m) · [均衡器代码](Sources/Equalizer.c) · [Audio EQ Cookbook](https://www.w3.org/TR/audio-eq-cookbook/) · [虚拟驱动代码](Driver/MusicRouteOutput.c) · [Apple 的 Core Audio tap 文档](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)

## 两种模式的潜在音质区别

曲目与设备采样率一致，可以避免由标称采样率不匹配引起的一次转换。但两个数字相同，并不能证明
每一个样本都原封不动地到了设备。播放器、macOS 或实体设备仍可能做混音、音量调整或格式转换。

**直出**和在「音频 MIDI 设置」里手动设好对应采样率时走的是同一条 macOS 播放路径。
**转发**多了一层 PCM 捕获和播放，MusicRoute 不会把它重新压缩成 AAC、MP3 等有损格式。
即使两边显示相同的标称采样率，Core Audio 也可能为了对齐虚拟设备与实体设备的时钟而做轻微
重采样。如果硬件音量控制不可用，转发还可能使用软件增益或静音。
[Apple 的聚合设备时钟同步说明](https://support.apple.com/en-ie/guide/audio-midi-setup/ams094c7edb4/mac)

两种模式在设备切换采样率时都可能短暂断音，转发还可能需要重建音频通道。
目前实测确认了输出采样率可以跟随曲目，尚没有逐样本对比或等音量盲听结果可以证明两条路径完全一致。

## 常见问题

| 现象 | 可以检查什么 |
| --- | --- |
| 一直显示「等待采样率」 | 在 Apple Music 播放或换一首歌，触发新的格式事件。检测依赖当前 macOS 和「音乐」版本输出的日志。 |
| 曲目和设备采样率不同 | 在「音频 MIDI 设置」中检查实体设备支持哪些采样率。如果支持曲目的采样率，等格式日志到达、设备完成切换后再看回读值。 |
| 转发时没声音 | 确认「输出设备」和「转发音源」是否选对。应用报错时，菜单里有「打开系统音频录制权限」。 |
| macOS 声音列表里找不到 MusicRoute | 开始转发后才会显示虚拟输出。如果应用菜单提供安装或更新虚拟驱动的选项，先完成该操作。 |
| 某个设备无法选择 | 当前版本支持 Core Audio 识别为内置、USB、雷雳或 PCI 的合适输出设备。蓝牙和 AirPlay 不在支持范围内。 |

## 从源码构建

安装 Xcode 并配置 macOS 签名证书。脚本默认使用本机的 Apple Development 签名。
需要选择其他签名身份时，设置 `MUSICROUTE_SIGNING_IDENTITY`。使用转发时，驱动与应用需由同一个
Apple 开发团队签名。

```sh
./Tools/build.sh
./Tools/package.sh
```

生成的应用位于 `.build/MusicRoute.app`，ZIP 位于 `.build/releases/`。
虚拟输出基于 Apple 的 NullAudio 示例，使用 [Apple 示例的许可](Driver/LICENSE.txt)。
其余项目代码采用 [MIT 许可](LICENSE)。
