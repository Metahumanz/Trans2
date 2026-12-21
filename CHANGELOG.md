# 更新日志

## Trans2 v0.7.0

_2026-12-21_

### 新增

- 接入本地 Qwen3-ASR 1.7B / 0.6B GGUF（transcribe.cpp + Metal）：自动扫描本地模型，默认优先 1.7B；支持手动输入路径、下载模型和 Whisper 回退。
- Qwen3-ASR 使用 Silero VAD 分段生成 SRT 时间轴，支持 SRT、TXT、VTT、JSON 输出，不额外依赖对齐器。
- 重排任务工作台：任务队列只留左栏，转写、字幕翻译和输出回到主工作区；宽屏时输出设置与任务预览放在右栏，常规和紧凑宽度自适应。
- 转写模型改为紧凑选择框；没有模型时可以直接下载 1.7B，选择框菜单也提供 1.7B / 0.6B 下载入口。
- 高级设置支持「自动收起 / 固定显示」，偏好会持久化。

### 修复

- 修复宽屏下翻译卡与输出卡高度不一致、翻译需要滚动而输出不需要的问题。
- 清理开发构建与打包产物造成的多个同名 Trans2.app，避免 Spotlight / LaunchServices 重复显示。

### 维护

- 测试扩展到 275 项，新增 Qwen3-ASR 分段、SRT/VTT/JSON 输出和默认模型选择策略测试。
- 引入 transcribe.cpp Swift bindings 与 macOS xcframework，更新运行时打包、签名和第三方声明。
- 开发构建改为独立的 `Trans2 Dev.app` 和 bundle id；`dist/` 不再进入 Spotlight 索引。

**完整变更**：[v0.6.0...v0.7.0](https://github.com/Metahumanz/Trans2/compare/v0.6.0...v0.7.0)

## Trans2 v0.6.0

_2026-12-12_

### 新增

- 翻译文件名可自定义后缀，支持 `{lang}` 占位符。
- 批量运行中显示处理阶段、提取进度、经过时间和预计剩余时间。
- MP4、MOV、M4V 和 M4A 可按音频区间提取，减少读取的视频数据。

### 修复

- 同名输入自动分配不同的输出路径，保护源字幕及已有译文。运行前预览与实际写入使用同一套命名规则。
- 保留原始媒体的音轨时间戳、前置静音和剪辑间隙，避免字幕整体提前。
- 分别跟踪同名输入的进度与结果。部分失败时仍显示已生成的文件和每个失败项的原因。

### 维护

- PR 自动运行 macOS 测试，覆盖纯字幕翻译、混合队列、重名输出和延迟音轨。

**完整变更**：[v0.3.2...v0.6.0](https://github.com/Metahumanz/Trans2/compare/v0.3.2...v0.6.0)

## Trans2 v0.3.2

_2026-11-11_

### 文档
- 重写 README，突出 Transcribe + Translation (`a9041fb`)

### 维护
- 采用 GPL-3.0-or-later 许可证 (`73d06ae`)

**完整变更**：[v0.3.1...v0.3.2](https://github.com/Metahumanz/Trans2/compare/v0.3.1...v0.3.2)

## Trans2 v0.3.1

_2026-11-11_

### 维护
- 仓库转公开并移除私有更新 Token (`e57ce89`)

**完整变更**：[v0.3.0...v0.3.1](https://github.com/Metahumanz/Trans2/compare/v0.3.0...v0.3.1)

## Trans2 v0.3.0

_2026-11-11_

### 新增
- 增加应用内检查更新 (`ef9e72c`)

### 文档
- 补齐 0.2.0 更新日志历史 (`5909c17`)

**完整变更**：[v0.2.0...v0.3.0](https://github.com/Metahumanz/Trans2/compare/v0.2.0...v0.3.0)

## Trans2 v0.2.0

_2026-11-11_

### 新增
- 增加翻译时机与页签式设置 (`d7be5d6`)

### 文档
- 同步 0.1.0 更新日志与发布入口 (`32f895b`)

**完整变更**：[v0.1.0...v0.2.0](https://github.com/Metahumanz/Trans2/compare/v0.1.0...v0.2.0)

## Trans2 v0.1.0

_2026-11-11_

### 新增
- 重排任务界面并接入自动发布 (`471a099`)
- 初始化 Trans2（本地转写 + AI 字幕翻译） (`ae88487`)

**提交记录**：https://github.com/Metahumanz/Trans2/commits/v0.1.0
