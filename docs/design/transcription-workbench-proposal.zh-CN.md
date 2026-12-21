# Trans2：转写工作台与多模型方案

_2026-12-21 · 方案稿 + Phase 1 实现记录_

> **本轮进展：** Phase 1 的界面重排已实现；随后已接入本地 Qwen3-ASR（1.7B / 0.6B）模型选择器和 Silero VAD 分段 SRT 流水线，Whisper 保留为回退，未增加云端。实际运行截图见 [`implementation/`](implementation/)，本地 ASR 实测见 [`asr-speed-quality.zh-CN.md`](asr-speed-quality.zh-CN.md)，接入细节见 [`qwen3-asr-integration.zh-CN.md`](qwen3-asr-integration.zh-CN.md)。

## 先给结论

1. **本地已经找到 Qwen3-ASR-1.7B Q5_K_M，下一轮优先验证 1.7B；0.6B 保留为轻量档。** 实测 1.7B 比 Whisper large-v3 快约 2.1–2.2 倍（整进程），中文短句和长文质量更好；但这个本地 GGUF 不能直接出时间轴，需要 VAD 分段或 Qwen3-ForcedAligner。Fun-ASR-Nano 适合“中文 + 专有名词”，SenseVoiceSmall 适合快速草稿；Parakeet 不含中文。
2. **布局问题的根因不是控件太少，而是任务设置被放进了应用设置。** 现在「音频语言、VAD、加速模式」在设置弹窗的「转写」页，「输出格式、输出位置」在「输出」页；主界面只留摘要。改造后，任务级设置全部回到主工作区，设置窗口只保留通用、模型与运行时、翻译服务。
3. **转写工作台用三张卡片：转写、字幕翻译、输出。** 常用选项直接显示；高级选项在当前卡片内展开。宽屏时转写和翻译在主栏上下排列，输出与任务预览放进右侧栏，避免翻译/输出并排时高度不一致；不再使用 01/02/03 序号。
4. **响应式按容器宽度分三档：** 宽屏三栏、常规两栏、紧凑顶栏文件条 + 单列。建议把最小窗口宽度从 980 降到 820，并为模型卡、字段行、底部动作栏分别做自适应，而不是只把阅读列居中。
5. **实施顺序建议：先重排现有 Whisper 的任务设置，再接第一个新引擎。** 这样第一步就能解决“每次都要弹一层窗口”的体验问题；新模型接入则放到能力描述和运行时边界稳定之后。

![宽屏转写工作台](reference/images/01-wide.png)

_宽屏参考图：左队列、中转写工作台、右任务预览。_

## 1. 项目现在是什么样

Trans2 是原生 SwiftUI 的 macOS / Apple Silicon 应用，当前版本 0.6.0。主流程是：

`音视频 → 音频提取 → whisper.cpp → SRT → OpenAI 兼容 API / Ollama → 双语 SRT`

`.srt` 输入会跳过转写，直接进入翻译。转写在本机完成；只有翻译开启时，字幕文本才会发送到翻译服务。核心实现可以看 [README](../../README.md)、[TranscriptionService.swift](../../Sources/Trans2/TranscriptionService.swift) 和 [WhisperInvocation.swift](../../Sources/Trans2/WhisperInvocation.swift)。

### 当前界面里的几个关键事实

| 观察 | 位置 | 直接后果 |
| --- | --- | --- |
| 左侧任务轨固定 320 pt，下面依次是翻译、转写、输出 | `TaskWorkspaceMetrics.queueWidth`，[MainWorkspaceViews.swift](../../Sources/Trans2/MainWorkspaceViews.swift)；[TaskSidebarView.swift](../../Sources/Trans2/TaskSidebarView.swift) | 左侧同时承担队列和设置，纵向空间很快被翻译表单占满 |
| 「转写」「输出」在主界面只有摘要和箭头 | `TaskSidebarView.transcriptionSection`、`outputSection` | 用户看到的是“自动检测 · VAD 关”，想改就得离开当前上下文 |
| 点击摘要箭头会打开一个 820×660 的 `SettingsSheet` | [ContentView.swift](../../Sources/Trans2/ContentView.swift) 的 `.sheet`；[SettingsWindow.swift](../../Sources/Trans2/SettingsWindow.swift) | 设置盖住主工作区；返回后要重新确认队列、输出和按钮状态 |
| 设置里有 6 个页签：通用、转写、翻译、输出、提供商、模型与运行时 | `SettingsTab`，[SettingsWindow.swift](../../Sources/Trans2/SettingsWindow.swift) | “翻译”在主界面和设置里各有一套控件，转写/输出只在设置里 |
| 窗口最小 980×720；工作区宽度超过 1100 时只把阅读列从 760 放宽到 820 并居中 | [Trans2App.swift](../../Sources/Trans2/Trans2App.swift)；`WindowSizeMode.next` | 现有“响应式”主要是宽屏排版，不是真正的布局重排；如果直接把转写表单塞进左栏，窄窗口会更挤 |
| 转写设置是 Whisper 形态：音频语言、输出为英语、跨窗口文字上下文、VAD、加速模式 | `TranscriptionSettingsTab`，[SettingsWindow.swift](../../Sources/Trans2/SettingsWindow.swift) | 增加新模型后，如果直接复用这张表单，会向用户展示该模型并不支持的选项 |

### 需要改的不是“再加一层弹窗”

现在的设置弹窗解决的是“应用配置”的问题：密钥、路径、默认模型这些低频、全局、配置一次的内容适合弹窗。转写参数不一样：它们每次任务都可能改，改完还要马上看输出文件列表和开始按钮是否可用。把高频任务参数放进低频设置窗口，才是“不顺手”的来源。

## 2. Whisper 之外，能转写文件的模型

下面的“能转写文件”指可以对录音/视频文件做整段转写，而不是只做实时听写。与 Trans2 最相关的是前三个本地选项。

| 选项 | 语言与能力 | 文件 / 字幕适配 | 在 Trans2 里的建议位置 |
| --- | --- | --- | --- |
| **Qwen3-ASR 0.6B / 1.7B**（阿里 Qwen） | 30 种语言 + 22 种中文方言；自动语言识别；支持长音频 | 时间轴需要搭配 **Qwen3-ForcedAligner 0.6B**；官方对齐器单次最多 5 分钟语音，长文件要按 VAD 分段后再对齐 | **首选新增本地引擎**；本地已有 1.7B Q5，优先验证 1.7B；0.6B 作为轻量档 |
| **Fun-ASR-Nano-2512 / Fun-ASR-MLT-Nano-2512**（通义实验室） | 800M；Nano 覆盖中文、英文、日文及中文方言/口音；MLT 覆盖 31 种语言 | 原生 token 时间戳；支持热词；FunASR、Transformers、llama.cpp / GGUF 均有路径 | **中文和专有名词场景的候选**；如果用户经常转访谈、课程、会议记录，值得做第二引擎 |
| **SenseVoiceSmall**（FunAudioLLM） | 中文、粤语、英文、日文、韩文；非自回归，速度优先 | 强项是转写、语种识别和音频事件；做 SRT 需要配合 FunASR 的 VAD / CTC 时间戳流程，模型本身不是词级对齐器 | **快速草稿 / 低资源模式**；适合先出文字，再决定是否精修 |
| **NVIDIA Parakeet TDT 0.6B v3 / Parakeet Ultra** | 25 种欧洲语言；英语和欧洲语言很快；不含中文 | FluidAudio 提供 CoreML / Apple Silicon 路径，也有 MLX 实现 | **英语、欧洲语言专用档**；不放在中文默认路径里 |
| **Mistral Voxtral**（可选关注） | 多语种、音频理解能力强，模型体积比上面几项大 | 有开源权重和第三方推理路径，但 Apple Silicon 的现成集成不如前三项直接 | 暂不作为第一批；除非目标用户主要是欧洲语言或需要音频理解 |
| **AssemblyAI STT-3.7**（云端） | 32 种语言，原生 code-switching、上下文提示；Universal-2 可回退到 99 种语言 | 文件转写 API；有词级时间戳、字幕导出、说话人分离等能力 | 可选的云端引擎；**必须明确提示会上传文件**，不能默认开启 |
| **ElevenLabs Scribe**（云端） | 支持音视频文件，文件上限 5 GB；自动语种、词级时间戳、说话人分离、音频事件 | 文件 API 可直接提交音频/视频；当前文档已出现 `scribe_v3` 参数 | 同上，适合“本地模型不覆盖的语言/不想装模型”的场景 |
| **Deepgram Nova-3**（云端） | 批量或流式；会议、多人、嘈杂/远场场景；多语言 | 文件转写 API；关键词、说话人分离等 | 同上；更适合英语和会议录音，不建议做中文默认 |

> 上表只列与 Trans2 当前“文件转写 + 字幕时间轴”最相关的选项。Moonshine、Vosk 这类轻量/边缘模型也能处理文件，但中文长音频的字幕质量、标点和时间轴需要额外评估，因此不放在第一批推荐里。

### 为什么首选 Qwen3-ASR

- **覆盖面和 Trans2 的目标最接近。** 中文、英文、粤语、日语、韩语都在覆盖范围内，中文方言也比“只做英语/欧洲语言”的模型更有价值。
- **有明确的时间轴方案，但需要单独接。** 官方用 `Qwen3-ForcedAligner-0.6B` 做词/字级对齐；本地 1.7B GGUF 经 `transcribe.cpp` 只返回整段文本，`segment`/`word` 时间戳不受支持，必须补 VAD 分段或对齐器。
- **1.7B 质量优先，0.6B 轻量优先。** 本地 1.7B Q5 约 1.4 GB，实测 7.6 秒中文约 9.7 秒 wall（模型调用 1.7 秒）；0.6B MLX 约 5.7 秒 wall、1.75 GB 峰值内存。1.7B 在 61 秒重复拼接样本中漏过一段，长音频仍需验证。
- **许可证对集成友好。** Qwen3-ASR 和 ForcedAligner 在 ModelScope 模型页标注 Apache-2.0；第三方运行时的许可证仍需单独核对。

需要提前承认的两个不确定性：

1. Qwen3-ASR 的官方运行时以 Python / PyTorch / vLLM 为主，Apple Silicon 上成熟的 MLX 路径来自社区项目 `moona3k/mlx-qwen3-asr`，不是官方一等支持。本地 1.7B 走 `transcribe.cpp` 的 Metal / GGUF 路线，打包更接近现有 `whisper-cli`，但时间轴和长音频分段还要先补齐。
2. 厂商和社区给出的 WER/CER 不能替代 Trans2 自己的测试集。正式确定默认模型前，应先用同一批文件比较转写质量、时间轴、速度、内存和失败恢复。

### 最小评测集

建议先准备 30–50 个片段，全部用同一套输出验收：

- 中文独白、中文访谈、中英混合、粤语、英文各一组；
- 含长静音、背景音乐、噪声、多人重叠、专有名词/人名的样本；
- 30 秒、5 分钟、30 分钟以上各一档，专门验证分段、对齐和时间戳漂移；
- 记录 CER/WER、SRT 可用性、首段时间戳误差、实时率（RTF）、峰值内存、失败恢复、许可证与安装包体积。

只有评测通过后，Qwen3-ASR 才替换 Whisper 成为默认；否则保留 Whisper 作为默认，新引擎作为可选。

本轮已经在一台 M2 上用 Qwen3-ASR 0.6B 和 Whisper large-v3-turbo 做了第一轮实测：7.6 秒中文片段 Qwen 快约 2.4 倍，61 秒片段快约 1.8 倍，峰值内存低约 11%，中文样本也更准确。详细口径和公开基准见 [`asr-speed-quality.zh-CN.md`](asr-speed-quality.zh-CN.md)。

## 3. 布局方案：任务设置回到任务里

### 3.1 一条边界

**任务级设置只在主工作区；应用级设置才进设置窗口。**

- **主工作区负责本次任务：** 识别模型、音频语言、VAD、翻译开关、目标语言、提供商、翻译时机、输出格式、输出位置、字幕命名。
- **设置窗口负责长期配置：** 界面语言与更新、已安装模型/运行时路径/下载源、翻译服务与 API Key。
- **不再出现第二份转写、翻译、输出表单。** 设置窗口删除「转写 / 翻译 / 输出」页签，只留「通用 / 模型与运行时 / 翻译服务」。

这样“弹不弹窗”不是靠把弹窗做小，而是从信息架构上取消它：任务参数本来就不应该出现在设置里。

### 3.2 主工作区

#### 左侧：只放任务队列

队列、文件路径、拖入区域、隐私说明保留；删除队列下方的翻译表单、转写摘要和输出摘要。左侧变窄后，主工作区获得更多横向空间，用户也不会在“队列”和“设置”两种职责之间来回切换。

#### 中间：三张任务卡

**转写（始终展开）**

- 模型以三张选项卡展示：`Qwen3-ASR 0.6B`（推荐）、`SenseVoiceSmall`（最快）、`Whisper large-v3-turbo`（现有）。每张卡显示语言覆盖、推荐标签、安装状态和下载入口。
- 常用项直接放在卡片内：音频语言、静音检测（VAD）。常用项不折叠。
- 「高级转写」在卡片内展开，显示 VAD 阈值、最短语音/静音时长、语音前后扩展等；跨窗口文字上下文和加速模式只对 Whisper 显示。
- 切换模型时，不兼容的选项自动收起或禁用，并在卡片内说明原因；不把用户带到设置页。

**字幕翻译（开关控制内容）**

- 目标语言、翻译时机、翻译服务、翻译引擎直接显示。
- 「更多翻译选项」在同一卡片内展开：字幕排版、润色、文件名后缀等。
- 提供商凭据和连接测试仍然通过「管理」进入应用级设置；这是服务配置，不是每次任务的转写参数。

**输出（始终展开）**

- 格式用可多选的 chip：TXT / SRT / VTT / JSON；至少保留一种。
- 输出位置、翻译字幕后缀、最终文件名预览直接显示。
- 计划生成的路径随选项实时更新。

#### 右侧：任务预览 + 输出设置（宽屏）

把「本次任务 / 将生成」和输出设置做成右侧固定栏：将处理文件数、流程、输出格式、输出位置、将生成文件、隐私说明。宽屏时它一直可见；常规宽度时任务预览收成顶部一条 plan strip，输出卡回到主栏与翻译卡并排；紧凑宽度时并入标题下的一行摘要。

#### 底部：动作栏

保留现有的状态 + 主按钮结构。开始按钮始终可见；模型缺失、格式为空等阻塞原因在主按钮左侧用一句话说明，而不是等用户点下后才弹错。

![常规宽度转写工作台](reference/images/02-regular.png)

_常规宽度参考图：队列 + 工作台，任务预览变成顶部摘要条。_

### 3.3 状态与能力边界

新增模型后，界面不能继续假设“所有模型都支持 Whisper 的所有选项”。建议引入一个只描述能力的 `TranscriptionEngineDescriptor`：

- 支持语言 / 自动识别；
- 时间轴方式：原生 token / 独立对齐器 / VAD 分段；
- 是否支持 VAD、热词或上下文提示、翻译为英语、不同加速模式；
- 运行时、模型文件、下载大小、许可证。

工作台根据这个描述生成控件，而不是写死 `if model == whisper`。状态处理：

- **未安装：** 模型卡内显示下载按钮和大小；开始按钮禁用并说明缺什么。
- **下载中：** 模型卡内显示进度，不打开额外窗口；可取消。
- **运行中：** 任务卡禁用并显示锁图标，避免中途改设置；应用级设置仍可打开。
- **能力不匹配：** 保留用户看得懂的解释，不显示无效控件，也不悄悄丢设置。

## 4. 响应式布局

建议把现有的 `WindowSizeMode` 从“regular / expanded 只改阅读列”扩展成三档窗口布局，并继续用容器几何 + 迟滞判断，避免拖动窗口时抖动。

| 窗口内容宽度 | 布局 | 队列 | 预览 | 三张任务卡 |
| --- | --- | --- | --- | --- |
| **≥ 1320 pt（宽屏）** | 三栏 | 左侧 264 pt 固定轨 | 右侧 288 pt 固定栏：输出设置 + 任务预览 | 主栏转写、翻译上下排列；输出在右栏 |
| **980–1319 pt（常规）** | 两栏 | 左侧 248 pt 固定轨 | 顶部三格摘要条 | 翻译/输出并排时等高；容器不足时堆叠 |
| **820–979 pt（紧凑）** | 单栏 | 顶部横向文件 chip（可横向滚动） | 标题下一行摘要 | 全部单列；不隐藏任务设置 |

建议把最小窗口从 980×720 调到 820×700。紧凑布局下内容区可以纵向滚动，顶部文件条和底部动作栏固定；不要求所有内容同时塞进一屏。

除了窗口三档，还要有**组件级自适应**：

- 模型卡用 adaptive grid，最小宽度约 220 pt：宽时 3 列，中等 2 列，窄时 1 列；
- 两列字段行用 `ViewThatFits` / 容器宽度切换，低于约 600 pt 改为上下排列；
- 翻译/输出卡片在中间容器低于约 820 pt 时改为单列；
- 底部动作栏在宽度不足或大字体时从“状态 + 按钮一行”切换为“状态在上、按钮在下”；
- 图标和文字同时表达状态（勾选、标签、说明），不能只靠颜色；给模型卡、开关、下载按钮补 VoiceOver 标签。

![紧凑宽度转写工作台](reference/images/03-compact.png)

_紧凑宽度参考图：文件队列收成顶部文件条，任务卡单列；内容超过一屏时滚动。_

### 一个细节：高级设置不离开当前卡片

![高级转写原位展开](reference/images/04-inline-advanced.png)

_高级设置参考图：展开只是把 01 卡片撑高，队列、预览和底部动作栏都不被遮挡。_

这张图也说明了能力边界：当前选中的 Qwen3-ASR 没有 Whisper 的“跨窗口文字上下文 / 加速模式”，这些选项不会出现在表单里；切换到 Whisper 才会出现。

## 5. 实施建议

### Phase 0：引擎 spike，不先改主界面

- 在 Apple Silicon 上跑 Qwen3-ASR 0.6B + ForcedAligner 0.6B，分别试 MLX 和 ggml/CLI 路线；
- 用上面的最小评测集比较 Whisper large-v3-turbo、Qwen3-ASR 0.6B、Fun-ASR-Nano、SenseVoiceSmall；
- 记录打包复杂度：是否需要 Python 运行时、模型下载体积、首次启动时间、离线可用性、签名/公证影响。

### Phase 1：只改信息架构和布局，仍用现有 Whisper（本轮已完成）

- 左侧只留队列；
- 三张任务卡接管转写、翻译、输出设置；
- 设置窗口缩成「通用 / 模型与运行时 / 翻译服务」；
- 实现宽屏 / 常规 / 紧凑三档和组件级自适应；
- 这一步就能独立交付并解决“设置要多弹一层”的问题。

### Phase 2：接入第一个新引擎

- 抽出引擎描述和能力矩阵；
- 接入 Qwen3-ASR 0.6B（+ 对齐器）；0.6B 作为推荐档，1.7B 作为可选质量档；
- 模型下载、完整性校验、取消和失败恢复沿用现有运行时下载体系；
- Whisper 保留为回退，评测不通过就不切默认。

### Phase 3：第二引擎与可选云端

- 根据用户场景选择 Fun-ASR-Nano（中文/热词）或 SenseVoiceSmall（快速草稿）；
- 如确实需要云端，单独做“云端转写”开关：首次使用明确说明文件会上传，密钥走现有提供商存储，绝不混进本地默认路径。

### 验收时至少要覆盖

- 三种宽度、深色/浅色、大字体下无控件截断；
- 模型已安装 / 未安装 / 下载中 / 下载失败 / 运行中锁定；
- 切换模型后不兼容选项隐藏或禁用，且不会影响正在运行的任务；
- 队列、计划输出路径、底部主按钮状态随设置实时一致；
- 现有 Whisper 路径的回归测试与纯字幕任务不退化。

## 6. 需要你拍板

1. 下一轮是否按实测结果优先做 **本地 Qwen3-ASR 1.7B + VAD/ForcedAligner 时间轴**？0.6B 作为轻量档，还是先做更偏中文专有名词的 Fun-ASR-Nano？
2. 运行时更看重“先做出来”还是“安装包简单”？前者可以接受 MLX / Python 辅助进程，后者优先验证 ggml/CLI 路线。
3. 是否接受把最小窗口宽度降到 820，以启用紧凑布局？如果坚持 980 最小宽度，紧凑档可以暂缓。
4. 云端转写（AssemblyAI / ElevenLabs Scribe / Deepgram）是否进入近期范围？如果不需要，第一版只做本地。

我建议的顺序是：先确认第 1–3 项，然后立刻做 Phase 1；新引擎在 Phase 0 评测结果出来后再定默认。

## 参考来源

- [Qwen3-ASR 官方仓库](https://github.com/QwenLM/Qwen3-ASR)（语言覆盖、ForcedAligner 5 分钟限制、官方运行时）
- [Qwen3-ASR-0.6B 模型页](https://www.modelscope.cn/models/Qwen/Qwen3-ASR-0.6B)（Apache-2.0）
- [mlx-qwen3-asr 社区实现](https://github.com/moona3k/mlx-qwen3-asr)（Apple Silicon、长音频、对齐器、内存数据）
- [Fun-ASR 官方仓库](https://github.com/QwenAudio/Fun-ASR)（Nano 能力、时间戳、热词、llama.cpp/GGUF）
- [SenseVoice 官方仓库](https://github.com/QwenAudio/SenseVoice)（语言范围、速度、时间戳流程、许可证说明）
- [FluidAudio 模型目录](https://github.com/FluidInference/FluidAudio)（Parakeet / CoreML / Apple Silicon 路径）
- [AssemblyAI 模型选择文档](https://www.assemblyai.com/docs/pre-recorded-audio/select-the-speech-model)（STT-3.7、Universal-2、语言与回退策略）
- [ElevenLabs Create transcript API](https://elevenlabs.io/docs/api-reference/speech-to-text/convert)（文件类型、5 GB 限制、时间戳、说话人分离）
- [Deepgram Models & languages](https://developers.deepgram.com/docs/models-languages-overview)（Nova-3、批量/流式、场景）

> 参考图为设计示意，不是当前应用截图；图中的模型名称和状态是目标形态，当前版本仍使用 whisper.cpp。参考图源文件和可重渲染脚本在 [`reference/source`](reference/source/)。

## 本轮实现记录

- 新增 `TaskWorkbenchView.swift`：三张任务卡、模型状态、VAD/语言/输出内联设置、任务预览侧栏与常规宽度摘要条。
- 宽屏二次优化：移除 01/02/03 序号；宽屏主栏放转写 + 翻译，右栏放输出设置 + 任务预览；翻译字段改为 2 列，常规宽度下翻译/输出卡等高，减少滚动和高度错位。
- `TaskSidebarView.swift` 改为只负责队列，并新增紧凑宽度的顶部文件条。
- `SettingsWindow.swift` 只保留「通用 / 翻译服务 / 模型与运行时」三个页签；原任务级设置页签和旧 Setup 表单已移除。
- 新增 `WorkbenchLayoutMode`：`≥1320` 三栏、`980–1319` 两栏、`<980` 紧凑单列；窗口最小尺寸从 `980×720` 调整为 `820×700`。
- 实际运行截图：[宽屏](implementation/wide.png)、[常规](implementation/regular.png)、[紧凑](implementation/compact.png)。
- 验证：`swift test --disable-sandbox` 通过（270 个测试；依赖真实模型/网络的端到端用例按原样跳过）。
- 为截图/手动校验新增了 DEBUG-only 的 `translation:on|off` 驱动命令和 `TRANS2_DEBUG_DEFAULTS_SUITE` 隔离偏好设置，不会影响正式版本。
- 接入本地 Qwen3-ASR：扫描本地 GGUF、默认优先 1.7B、保留手动路径、Whisper 回退；用 Silero VAD 分段生成 SRT，不额外下载对齐器。详见 [`qwen3-asr-integration.zh-CN.md`](qwen3-asr-integration.zh-CN.md)。
- 后续界面收敛：转写模型改为紧凑选择框；无模型时可下载 1.7B/0.6B；高级区支持自动收起/固定显示。
- 任务计划统一：新增 `TaskPlan`，由输入类型、翻译开关、输出模式和格式共同生成标题、主按钮、流程预览、进度阶段和结果标题；仅 SRT 时隐藏转写卡并跳过转写阶段，翻译关闭时提示 SRT 会被跳过。
- 就绪状态补齐：翻译提供商缺少 API Key 时开始按钮被阻塞并在卡片和底部说明原因；隐私摘要按在线 API / Ollama / 翻译关闭动态变化；翻译开启时 SRT 自动选中并标记为必需；仅翻译字幕时导出格式固定为翻译后的 SRT。
- Qwen3-ASR 的「高级转写」现在可调 VAD 阈值、最短语音、最短静音和前后扩展，参数直接传入 Silero VAD 与 cue 合并逻辑；Whisper 与 Qwen 共用同一组滑块。
- 高级选项显示方式移到「设置 → 通用 → 任务工作台」；宽屏输出侧栏可独立滚动；结果页「调整选项」保留队列但清除上一轮状态徽标；紧凑布局文件条补充处理状态；清空队列增加确认。
- 二次界面收敛：仅 SRT 时隐藏翻译时机，单媒体时提示翻译时机的适用范围；顶栏隐私徽标按本地/在线任务变化；VAD 说明合并、滑块两列布局、增加“恢复默认”和共用参数提示；添加文件反馈 3 秒后回到就绪状态；空状态移除重复添加入口；清空确认按钮改为“取消”。
- 0.8.1 修正：关闭翻译时恢复自动加入的 SRT 选择，并跨重启保留；添加文件警告不再被“先添加媒体”覆盖；纯 SRT 在线翻译的隐私摘要只说明字幕文本外发。
- 验证：`swift test --disable-sandbox` 通过 **292 个测试**；并用 DEBUG-only 快照驱动检查了空队列、混合队列、仅 SRT 翻译、1320×700 侧栏滚动和 Qwen VAD 高级区。
