# Qwen3-ASR 本地模型接入记录

_2026-12-21 · 已实现并通过本地端到端验证_

## 已接入什么

- 通过 vendored `transcribe.cpp` 0.6.0（Swift bindings + macOS xcframework）接入本地 **Qwen3-ASR GGUF**。
- 支持 **Qwen3-ASR 1.7B / 0.6B**；两者走同一个紧凑模型选择框和同一个 `QwenTranscriptionService`。
- 默认选择顺序：**1.7B → 现有 Whisper → 0.6B → 其他**。只有 1.7B 不存在时才考虑 Whisper；0.6B 不会在 1.7B 或 Whisper 可用时被自动选中。
- **不接云端**；模型权重不打进 app，用户选择本机已有 GGUF。
- SRT 时间轴不依赖额外的 Qwen3-ForcedAligner 下载：使用 Trans2 已能获取的 **Silero VAD** 分段生成句级时间轴。VAD 模型缺失时，开始按钮会被阻塞并提示下载。
- 没有可用模型时提供 **下载 Qwen3-ASR 1.7B（Q5_K_M，约 1.4 GB）** 的按钮；选择框菜单里也可以下载 1.7B 或 0.6B。

## 模型选择器

### 自动扫描

App 启动时和点击「扫描本地」时，扫描以下位置的 `.gguf` 文件：

- `~/Library/Application Support/Trans2/models/`
- `~/Library/Application Support/com.henjicc.sayit/models/`
- `~/Library/Application Support/WhisperMac/runtime/Models/`
- `~/Library/Application Support/WhisperMac/custom-runtime/`
- `~/Downloads/`、`~/Documents/`、`~/Desktop/`
- 项目目录的 `Models/`
- 用户曾经手动添加过的路径

每个候选文件用 `transcribe.cpp` 的 metadata-only 模式读取 `arch` / `variant`，只接受 `arch == qwen3_asr` 的模型。扫描不会加载计算图，也不会启动 Metal。

### 默认选择和手动路径

- 选择器是**一个紧凑选择框**（菜单），显示当前模型名称、标签、来源摘要和路径；不再用大卡片占用转写区。
- 菜单里包含发现的模型（`Qwen3-ASR 1.7B` 推荐、`Qwen3-ASR 0.6B` 轻量、`Whisper` 现有）、「扫描本地」、「手动输入路径」以及「下载模型」选项。
- 选中的模型会显示完整路径，路径可选中复制。
- 「手动输入路径」展开一个输入框；支持 `~`，可以点「使用此路径」，也可以用「浏览…」选择 `.gguf`。无效路径或非 Qwen3-ASR 文件会显示内联错误。
- 选择结果和手动路径会持久化到 `UserDefaults`，下次启动继续使用。
- 现有 Whisper 模型仍通过「选择模型…」选择。

### 下载

- 没有可用模型时，选择框下方直接显示「下载 Qwen3-ASR 1.7B（约 1.4 GB）」按钮。
- 选择框菜单始终可以下载 1.7B Q5_K_M 或 0.6B Q5_K_M。
- 下载复用 `RuntimeInstaller` 的进度、取消、SHA-256 和文件头校验；文件写入 `~/Library/Application Support/Trans2/models/`，完成后自动重新扫描并选中。
- 1.7B 下载地址是 `handy-computer/Qwen3-ASR-1.7B-gguf`，0.6B 是 `handy-computer/Qwen3-ASR-0.6B-gguf`；跟随设置里的 Hugging Face 源/镜像。

## SRT 时间轴方案

本地 1.7B GGUF 经 `transcribe.cpp` 直接转写时，`timestamp_kind=none`，`segment`/`word` 时间戳不受支持；不能直接得到逐句时间轴。当前实现：

1. 先沿用 Trans2 的音频准备流程，生成 16 kHz 单声道 16-bit PCM WAV。
2. 用已安装的 Silero VAD 模型（`ggml-silero-v6.2.0.bin`）找出语音片段。Qwen 使用「高级转写」里的 VAD 参数（默认阈值 0.5、最短语音 250 ms、最短静音 500 ms、前后扩展 200 ms），这些值会冻结进本次运行快照。
3. 将相邻 VAD 片段合并成字幕级 cue：单个 cue 最长 **10 秒**；间隔不超过当前「最短静音时长」的片段会合并，cue 两侧按「语音前后扩展」加 padding，且不与下一 cue 重叠。
4. 每个 cue 单独送入 Qwen3-ASR（同一模型、同一 session，避免逐段重新加载），用 cue 的起止时间生成 SRT。
5. 同一个文本结果同时写出用户勾选的格式：SRT、TXT、VTT、JSON。

**不需要额外下载对齐器**。代价是时间轴精度为 VAD 边界级别，不是词级对齐；如果以后要逐词时间轴，可以再接 Qwen3-ForcedAligner，但不影响当前 SRT 可用性。

### VAD 和 Qwen3-ForcedAligner 是什么关系

两者**不是替代关系**：

- **VAD** 负责“哪里有语音、哪里是静音”，解决长音频切段、跳过静音和生成句级边界。
- **Qwen3-ForcedAligner** 负责“已知文本的每个字/词对应音频的什么时间”，解决词级/字级对齐。

两者组合确实可能让时间轴更细：VAD 把长音频切成不超过对齐器上限的片段，ForcedAligner 在片段内给出词/字级时间戳。它主要改善**时间精度**，不会改变 ASR 文本质量；需要额外的对齐模型和运行时，成本更高。当前实现只用 VAD 的句级边界，已能生成可用的 SRT。

## 高级选项显示方式

- 高级区只保留标题行的展开/收起，不再在每个卡片里重复放显示方式菜单。
- **自动收起 / 固定显示** 是应用级显示偏好，统一放在「设置 → 通用 → 任务工作台」。
- 选择「固定显示」后，转写和翻译的高级区都始终展开；偏好会持久化。
- Qwen3-ASR 的 VAD 分段是 SRT 时间轴的必需步骤，因此「高级转写」始终提供阈值、最短语音、最短静音和前后扩展滑块；Whisper 则在开启 VAD 后显示同一组滑块。

## 代码结构

- `Vendor/TranscribeCpp/`：MIT 的 transcribe.cpp Swift bindings、xcframework、许可证。
- `Sources/Trans2/TranscriptionModelScanner.swift`：模型发现、metadata 检查、默认选择策略。
- `Sources/Trans2/QwenTranscriptionService.swift`：VAD 分段、Qwen 逐段转写、SRT/TXT/VTT/JSON 写出、WAV 读取。
- `Sources/Trans2/AppModel.swift`：模型选择、扫描、手动路径、引擎快照、开始阻塞条件、运行分支。
- `Sources/Trans2/TaskWorkbenchView.swift`：转写模型选择器、手动路径输入、Qwen 状态和 VAD 参数滑块。
- `Package.swift`、`make-app.sh`、`Scripts/package-app.sh`：本地 Swift 包依赖、framework 打包、rpath 和签名。

## 验证

- 本地模型：`~/Library/Application Support/com.henjicc.sayit/models/official.transcribe-qwen3-asr-1.7b/Qwen3-ASR-1.7B-Q5_K_M.gguf`。
- App 启动后自动扫描到 Qwen3-ASR 1.7B 与 Whisper，默认选中 **Qwen3-ASR 1.7B**，没有默认选中 0.6B（本机也未安装 0.6B）。
- 紧凑选择框已验证；Qwen 高级区的 VAD 滑块已实际截图验证。
- 7.6 秒中文测试：App 内跑通，生成 `interview.srt` / `interview.txt`，转写正确。
- 53.4 秒中文多句测试：App 内跑通，VAD 分成 **6 条 SRT cue**，时间轴连续且文本正确；结果页可正常预览。
- VAD 参数接入后的真实回归：4.6 秒中文语音经 Qwen3-ASR 1.7B 生成 1 条 SRT（`00:00:00,000 --> 00:00:04,569`），结果页正常。
- 单元测试：`swift test --disable-sandbox` 通过 **292 个测试**；新增 cue 合并、VAD 参数映射、VAD 默认值恢复、SRT/VTT/JSON 写出、默认选择策略、任务计划与 SRT 选择恢复测试。

实际截图：[紧凑模型选择器](implementation/qwen-model-selector.png)、[固定显示高级区](implementation/advanced-fixed.png)、[Qwen SRT 结果](implementation/qwen-srt-result.png)。

## 当前限制

- 1.7B Q5_K_M 是量化权重；本机没有 0.6B 权重，因此 0.6B 只做了代码路径和默认选择策略覆盖，没有做本机质量/速度实测。
- VAD 分段参数已经暴露到「高级转写」并传入 Qwen 分段；它适合当前 SRT 交付，但仍不是词级对齐。
- 长音频、重复语音和边界漏句仍需要真实语料评测；之前的 61 秒重复拼接样本里 1.7B 曾漏过一段重复内容，VAD 分段版本在 53.4 秒多句样本上结果正常。
- Whisper 仍保留为回退；没有删除现有 Whisper 设置。
- 只新增了本地模型，没有新增云端 ASR。
