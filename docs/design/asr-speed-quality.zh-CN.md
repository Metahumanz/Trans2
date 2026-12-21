# 本地 ASR 速度与质量对比

_2026-12-21 · 按你的口径只用 Whisper large-v3，不用 turbo；不含云端_

> 本文记录接入前的速度/质量验证。Qwen3-ASR 1.7B / 0.6B 已接入 Trans2，SRT 使用 Silero VAD 分段生成；实现细节见 [`qwen3-asr-integration.zh-CN.md`](qwen3-asr-integration.zh-CN.md)。

## 先给结论

- 本地找到了 **Qwen3-ASR-1.7B-Q5_K_M.gguf**，位于 SayIt 的模型目录里，大小约 1.4 GB。
- 在 M2 / 16 GB 上，用 `transcribe.cpp` 的 Metal 后端实测：**1.7B Q5 的整进程耗时约为 Whisper large-v3 的 1/2（快 2.1–2.2 倍）**；单看模型调用则快 3–6 倍。
- 质量上，**1.7B 的中文短句和中文长文都优于 large-v3**，英文干净语音两者都能转对，1.7B 还带更自然的标点；但 1.7B Q5 不是完美的：在一条 61 秒重复拼接样本里它漏了一段重复内容，长音频分段需要继续验证。
- **1.7B 这个本地 GGUF 不能直接给词级/句级时间戳。** `transcribe.cpp` 返回的是整段一个 segment（`timestamp_kind=none`），`timestamps='segment'/'word'` 会报 unsupported。要接 Trans2 的 SRT，需要额外加 VAD 分段或 Qwen3-ForcedAligner。
- 0.6B MLX 仍然是最快、最轻的本地档；1.7B 更适合做“质量优先”档。你已经有 1.7B 的 Q5 权重，下一轮可以优先验证它，但要先解决时间轴。

## 本地 1.7B 模型

```
~/Library/Application Support/com.henjicc.sayit/models/
  official.transcribe-qwen3-asr-1.7b/Qwen3-ASR-1.7B-Q5_K_M.gguf
```

- 模型包：SayIt 的 `official.transcribe-qwen3-asr-1.7b`，`Q5_K_M` 量化，约 1.4 GB。
- 我用的推理路径：`transcribe.cpp` v0.6.0 的 macOS arm64 Metal 预编译库 + Python bindings 0.6.0，`backend="metal"`。
- 这个 Q5_K_M 是量化权重；下面“公开质量”表是官方未量化权重的数据，不能把两者当成完全同一个模型。

## 实测环境与口径

- 机器：MacBook Air，Apple M2（8 核），16 GB 内存，macOS 27.3。
- 基线：Whisper **large-v3**，`whisper-cli` 1.9.3-dev，`-l auto -pp -mc 0`，不开 VAD、不翻译。
- Qwen 0.6B：`mlx-qwen3-asr` 0.4.4 / MLX 0.33.0，不开 VAD。
- Qwen 1.7B：`transcribe.cpp` 0.6.0，Metal，Q5_K_M，不开 VAD。
- 音频：macOS `say` 合成，16 kHz 单声道 WAV；中文 7.6 秒、英文 6.9 秒、中文重复长音频 61.1 秒、中文多句长音频 53.4 秒。
- “整进程耗时”来自 `/usr/bin/time -l` 的 wall time，包含进程启动、模型加载和一次推理；“模型调用”是脚本内 `transcribe()` 的耗时，不含前面的 Metal 库初始化。
- Whisper 的 `total time` 是它自己报告的推理总时间；Qwen 1.7B 的整进程耗时里约有 7.5 秒是一次性的 Metal shader 库编译/初始化。真实应用如果把引擎常驻，单文件延迟会更接近“模型调用”一列。

## 实测结果

| 音频 | Whisper large-v3 | Qwen3-ASR 0.6B MLX | Qwen3-ASR 1.7B Q5_K_M | 质量备注 |
| --- | ---: | ---: | ---: | --- |
| 中文 7.6 秒 | 19.97 秒 wall / 6.01 GB | 5.72 秒 wall / 1.75 GB | **9.66 秒 wall**（模型调用 1.70 秒）/ RSS 0.39 GB | 1.7B 和 0.6B 都正确；large-v3 把“访谈录音”听成“反常录音” |
| 英文 6.9 秒 | 19.23 秒 wall / 6.01 GB | 5.59 秒 wall / 1.75 GB | **9.88 秒 wall**（模型调用 1.70 秒）/ RSS 0.39 GB | 1.7B、0.6B 都正确且有标点；large-v3 单词正确，但输出小写、无标点 |
| 中文重复长音频 61.1 秒 | 31.49 秒 wall / 6.13 GB | 10.45 秒 wall / 1.76 GB | **14.36 秒 wall**（模型调用 6.85 秒）/ RSS 0.42 GB | large-v3 只输出 5/8 段且有错字；1.7B 输出 7/8 段；0.6B 8/8 段，但部分“清楚”变成“清晰” |
| 中文多句长音频 53.4 秒 | 33.71 秒 wall / 6.15 GB | — | **15.72 秒 wall**（模型调用 7.26 秒）/ RSS 0.42 GB | 1.7B 错字少于 large-v3，但仍有“音转话、查录音”“先检查”“制作人名”等错误；large-v3 有“反弹录音”“拿上早开软件”“想造”“听准”等更多错误 |

读表注意：

- 1.7B Q5 的整进程 wall 约是 large-v3 的 **1/2**；模型调用时间约是 large-v3 的 **1/3–1/6**。
- 1.7B 的 RSS 读数只有约 0.4 GB，但这是进程 RSS，Metal 缓冲和统一内存不一定完整计入；实际模型文件 1.4 GB，仍明显小于 large-v3 的 2.9 GB。这个内存数字不要和 Whisper 的 6 GB 做严格等量比较。
- 重复拼接的 61 秒样本是压力测试，不是自然长音频。1.7B 在这里漏了一段，说明“长音频直接整段喂给模型”不能作为最终方案；真实集成应加 VAD 分段、边界合并和长文件评测。

### 中文短句的转写差异

原始中文：

> 大家好，欢迎来到本期节目。今天我们聊聊如何把一段访谈录音整理成清楚的字幕。

Whisper large-v3：

> 大家好,欢迎来到本期节目。  
> 今天我们聊聊如何把一段反常录音整理成清楚的字幕。

Qwen3-ASR 1.7B Q5_K_M：

> 大家好，欢迎来到本期节目。今天我们聊聊如何把一段访谈录音整理成清楚的字幕。

## 公开质量数据

Qwen3-ASR 官方仓库给出的公开数据集 WER（越低越好；官方对比的基线是 Whisper-large-v3）：

| 数据集 | Whisper-large-v3 | Qwen3-ASR 0.6B | Qwen3-ASR 1.7B |
| --- | ---: | ---: | ---: |
| WenetSpeech net | 9.86 | 5.97 | **4.97** |
| WenetSpeech meeting | 19.11 | 6.88 | **5.88** |
| AISHELL-2 test | 5.06 | 3.15 | **2.71** |
| Fleurs-zh | 4.09 | 2.88 | **2.41** |
| LibriSpeech clean（英文） | **1.51** | 2.11 | 1.63 |
| LibriSpeech other（英文） | 3.97 | 4.55 | **3.38** |

方向很明确：**中文、中文会议、方言和复杂场景，Qwen3-ASR 1.7B 明显领先；干净英文，Whisper-large-v3 仍略好，1.7B 才接近。** 我们的本地实测与这个方向一致，但只是几条合成语音，不能替代真实语料评测。

## 时间轴是接入 Trans2 前必须补的一课

我检查了 `transcribe.cpp` 对本地 1.7B GGUF 的时间戳支持：

- `timestamps='auto'`：`timestamp_kind=none`，`segments=1`，这一条 segment 覆盖整段 53 秒音频；
- `timestamps='segment'` / `'word'`：返回 `unsupported timestamp granularity`。

因此，**不能直接把这份 GGUF 接到现有 SRT 输出上**。可选方案：

1. 用 Silero VAD 把音频切成句/段，再逐段转写，用 VAD 边界生成 SRT（SayIt 的模型包带了 `silero_vad.onnx`，但准确度和切句效果需要验证）；
2. 用 `Qwen3-ForcedAligner-0.6B` 做词/字级对齐（官方对齐器支持 11 种语言，单次最多 5 分钟）；
3. 先只把它用于 TXT 或翻译输入，SRT 仍由 Whisper 生成——适合先验证质量，不适合直接替代转写流水线。

## 对 Trans2 的建议

1. 你的 1.7B Q5 权重已经可用，且比 large-v3 快、中文质量更好；**下一轮可以优先验证 1.7B，而不是 0.6B**。
2. 但先做“VAD 分段 + 1.7B 转写 + SRT 时间轴”的原型，重点测长音频、重复语音、专有名词和边界处漏句；时间轴不过关就不要切默认。
3. 0.6B MLX 保留为轻量档：它在这台 M2 上仍是最快（7.6 秒音频约 5.7 秒 wall）且内存最低。
4. Whisper large-v3 保留为回退；本次没有接云端，也没有改模型的默认选择。
5. 若要让 Trans2 常驻引擎，`transcribe.cpp` 的 Metal 初始化开销只付一次，1.7B 的实际批量吞吐会比“整进程”列更好；如果继续用独立 CLI，则要看整进程 wall。

## 复现命令

```sh
# Whisper large-v3
whisper-cli -m ggml-large-v3.bin -f zh_10s.wav \
  -of out/whisper/zh-10s -l auto -pp -mc 0 -otxt

# Qwen3-ASR 1.7B Q5_K_M（transcribe.cpp）
TRANSCRIBE_LIBRARY=/path/to/libtranscribe.dylib \
  DYLD_LIBRARY_PATH=/path/to/transcribe-native \
  python run_transcribe_cpp.py zh_10s.wav Qwen3-ASR-1.7B-Q5_K_M.gguf

# Qwen3-ASR 0.6B（MLX）
mlx-qwen3-asr zh_10s.wav --model Qwen/Qwen3-ASR-0.6B \
  -f txt -o out/qwen --no-progress
```

## 来源

- [Qwen3-ASR 官方仓库](https://github.com/QwenLM/Qwen3-ASR)（公开数据集 WER 表、ForcedAligner 说明）
- [mlx-qwen3-asr](https://github.com/moona3k/mlx-qwen3-asr)（Apple Silicon MLX 运行时）
- [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp)（GGUF / Metal / Qwen3-ASR 推理路径）
- [SenseVoice 官方仓库](https://github.com/QwenAudio/SenseVoice)（仅作其他本地选项参考，本次未做 M2 实测）
