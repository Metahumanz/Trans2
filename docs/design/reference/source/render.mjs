import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync } from "node:child_process";

const here = path.dirname(fileURLToPath(import.meta.url));
const referenceDir = path.resolve(here, "..");
const imageDir = path.join(referenceDir, "images");
const tempDir = "/tmp/trans2-design-render";
const chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const css = fs.readFileSync(path.join(here, "workbench.css"), "utf8");

fs.mkdirSync(imageDir, { recursive: true });
fs.mkdirSync(tempDir, { recursive: true });
fs.mkdirSync(path.join(tempDir, "home"), { recursive: true });

const paths = {
  plus: '<path d="M12 5v14M5 12h14"/>',
  clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3.1 1.9"/>',
  gear:
    '<circle cx="12" cy="12" r="3.1"/><path d="M19.4 15a1.7 1.7 0 0 0 .34 1.88l.06.06-2.86 2.86-.06-.06a1.7 1.7 0 0 0-1.88-.34 1.7 1.7 0 0 0-1 1.56V21h-4v-.08a1.7 1.7 0 0 0-1-1.56 1.7 1.7 0 0 0-1.88.34l-.06.06-2.86-2.86.06-.06A1.7 1.7 0 0 0 4.6 15a1.7 1.7 0 0 0-1.56-1H3v-4h.08A1.7 1.7 0 0 0 4.64 9a1.7 1.7 0 0 0-.34-1.88l-.06-.06L7.1 4.2l.06.06a1.7 1.7 0 0 0 1.88.34 1.7 1.7 0 0 0 1-1.56V3h4v.08a1.7 1.7 0 0 0 1 1.56 1.7 1.7 0 0 0 1.88-.34l.06-.06 2.86 2.86-.06.06A1.7 1.7 0 0 0 19.4 9a1.7 1.7 0 0 0 1.56 1H21v4h-.08a1.7 1.7 0 0 0-1.52 1Z"/>',
  waveform: '<path d="M4 10v4M8 6v12M12 3v18M16 7v10M20 10v4"/>',
  captions:
    '<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M7 11h4M7 15h2.5M14 15h3M14 11h3"/>',
  folder:
    '<path d="M3.5 7.5a2 2 0 0 1 2-2h4l2 2h7a2 2 0 0 1 2 2v7.5a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2Z"/>',
  lock:
    '<rect x="5" y="10" width="14" height="10" rx="2.5"/><path d="M8.5 10V7.5a3.5 3.5 0 0 1 7 0V10"/>',
  download: '<path d="M12 3v12m0 0 4.5-4.5M12 15l-4.5-4.5M5 20h14"/>',
  chevronDown: '<path d="m6 9 6 6 6-6"/>',
  chevronRight: '<path d="m9 6 6 6-6 6"/>',
  check: '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
  file:
    '<path d="M6.5 3.5h7l4 4V20a1 1 0 0 1-1 1h-10a1 1 0 0 1-1-1V4.5a1 1 0 0 1 1-1Z"/><path d="M13.5 3.5v4h4M8.5 12h7M8.5 16h5"/>',
  translate:
    '<path d="M4 5h9M8.5 3v2M11.2 5c-.7 3.3-2.9 6.2-6.2 8M6.2 8c1.3 2.5 3.4 4.5 6 5.5M14 20l3.5-9 3.5 9M15.4 17h4.2"/>',
  sparkle:
    '<path d="M12 3.5 13.6 8l4.4 1.7-4.4 1.6L12 16l-1.6-4.7L6 9.7 10.4 8ZM18.5 15.5l.7 2 2 .7-2 .7-.7 2-.7-2-2-.7 2-.7Z"/>',
  info: '<circle cx="12" cy="12" r="8.5"/><path d="M12 10.5V17M12 7.2v.1"/>',
  arrowRight: '<path d="M5 12h14m0 0-5-5m5 5-5 5"/>',
  minus: '<path d="M6 12h12"/>',
  slider:
    '<path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/>',
};

function icon(name, size = 16, extra = "") {
  const body = paths[name] || paths.file;
  return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" ${extra}>${body}</svg>`;
}

function titlebar() {
  return `
    <div class="titlebar">
      <div class="lights"><span class="light red"></span><span class="light yellow"></span><span class="light green"></span></div>
      <div class="window-title">Trans2</div>
      <div class="toolbar">
        <span class="toolbar-button">${icon("plus", 17)}</span>
        <span class="toolbar-button">${icon("clock", 17)}</span>
        <span class="toolbar-divider"></span>
        <span class="toolbar-button active">${icon("gear", 17)}</span>
      </div>
    </div>`;
}

function queueRail() {
  return `
    <aside class="queue-rail">
      <div class="rail-head">
        <span class="rail-title">任务队列</span>
        <span class="count">2 个文件</span>
        <span class="icon-button raised">${icon("plus", 14)}</span>
      </div>
      <div class="queue-list">
        <div class="queue-item selected">
          <span class="file-tile">${icon("waveform", 16)}</span>
          <div class="file-meta">
            <div class="file-name">interview.wav</div>
            <div class="file-path">~/Movies/访谈</div>
          </div>
          <span class="icon-button remove">${icon("minus", 13)}</span>
        </div>
        <div class="queue-item">
          <span class="file-tile caption">${icon("captions", 16)}</span>
          <div class="file-meta">
            <div class="file-name">notes.srt</div>
            <div class="file-path">~/Movies/访谈</div>
          </div>
          <span class="icon-button remove">${icon("minus", 13)}</span>
        </div>
      </div>
      <div class="drop-zone">
        <span class="plus-badge">${icon("plus", 14)}</span>
        <span class="drop-title">拖入音频、视频或 SRT</span>
        <span class="drop-detail">也可以添加整个文件夹</span>
      </div>
      <div class="rail-spacer"></div>
      <div class="rail-foot">${icon("lock", 14)}<span>音频与字幕只在这台 Mac 上处理，不会上传。</span></div>
    </aside>`;
}

function modelCard({ name, size, desc, tag, tagClass, selected = false, pending = false }) {
  return `
    <div class="model${selected ? " selected" : ""}">
      <div class="model-head">
        <div class="model-name">${name}${size ? ` <small>${size}</small>` : ""}</div>
        ${selected ? `<span class="model-check">${icon("check", 11)}</span>` : ""}
      </div>
      <div class="model-desc">${desc}</div>
      <div class="model-foot">
        <span class="tag ${tagClass}">${tag}</span>
        <span class="model-install${pending ? " pending" : ""}"><span class="dot"></span>${pending ? "需下载 0.8 GB" : "已安装"}</span>
      </div>
    </div>`;
}

function switchControl(on = true, small = false) {
  return `<span class="switch${on ? " on" : ""}${small ? " small" : ""}"></span>`;
}

function transcribeCard({ advanced = false, expanded = false } = {}) {
  const advancedBlock = expanded
    ? `
      <div class="advanced">
        <div class="advanced-head">${icon("slider", 14)}静音检测参数<span class="advanced-badge">改动只影响下一次运行</span></div>
        <div class="slider-grid">
          <div class="slider-row">
            <div class="slider-meta"><span>语音阈值</span><span class="value">0.50</span></div>
            <div class="slider"><div class="fill" style="width:50%"></div><div class="thumb" style="left:50%"></div></div>
          </div>
          <div class="slider-row">
            <div class="slider-meta"><span>最短语音时长</span><span class="value">250 ms</span></div>
            <div class="slider"><div class="fill" style="width:12.5%"></div><div class="thumb" style="left:12.5%"></div></div>
          </div>
          <div class="slider-row">
            <div class="slider-meta"><span>最短静音时长</span><span class="value">500 ms</span></div>
            <div class="slider"><div class="fill" style="width:25%"></div><div class="thumb" style="left:25%"></div></div>
          </div>
          <div class="slider-row">
            <div class="slider-meta"><span>语音前后扩展</span><span class="value">200 ms</span></div>
            <div class="slider"><div class="fill" style="width:20%"></div><div class="thumb" style="left:20%"></div></div>
          </div>
        </div>
        <div class="legacy-note">${icon("info", 14)}<span>跨窗口文字上下文与加速模式只适用于 Whisper；当前模型会自动隐藏不兼容的选项，不再让你在设置里猜。</span></div>
      </div>`
    : "";

  return `
    <section class="card transcribe-card">
      <div class="card-head">
        <span class="step">01</span>
        <div class="card-head-copy">
          <div class="card-title">转写</div>
          <div class="card-subtitle">识别模型、语言与静音处理</div>
        </div>
        <div class="card-head-right"><span class="status-dot"></span>识别与对齐器已就绪</div>
      </div>
      <div class="model-grid">
        ${modelCard({ name: "Qwen3-ASR", size: "0.6B", desc: "52 种语言与方言", tag: "推荐", tagClass: "blue", selected: true })}
        ${modelCard({ name: "SenseVoiceSmall", desc: "5 种语言 · 速度优先", tag: "最快", tagClass: "green" })}
        ${modelCard({ name: "Whisper", size: "large-v3-turbo", desc: "沿用现有模型与流程", tag: "现有", tagClass: "" })}
      </div>
      <div class="fields-2">
        <label class="field">
          <span class="field-label">音频语言</span>
          <span class="select">
            <span class="select-value">自动检测（推荐）</span>
            <span class="select-note">52 种</span>
            <span class="chevron">${icon("chevronDown", 14)}</span>
          </span>
        </label>
        <div class="switch-panel">
          <div class="switch-copy">
            <div class="switch-title">静音检测（VAD）</div>
            <div class="switch-desc">跳过静音段，减少空段与误识别</div>
          </div>
          ${switchControl(true)}
        </div>
      </div>
      ${expanded ? advancedBlock : ""}
      <div class="${advanced ? "advanced-toggle" : "disclosure"}">
        <span class="chevron">${expanded ? icon("chevronDown", 14) : icon("chevronRight", 14)}</span>
        <span>高级转写</span>
        <span class="${advanced ? "toggle-note" : "disclosure-note"}">${expanded ? "VAD 阈值与分段" : "VAD 阈值与分段"}</span>
      </div>
    </section>`;
}

function translationCard() {
  return `
    <section class="card">
      <div class="card-head">
        <span class="step">02</span>
        <div class="card-head-copy">
          <div class="card-title">字幕翻译</div>
          <div class="card-subtitle">转写后自动翻译</div>
        </div>
        <div class="card-head-right">${switchControl(true, true)}</div>
      </div>
      <div class="compact-grid">
        <label class="field">
          <span class="field-label">目标语言</span>
          <span class="select compact"><span class="select-value">中文</span><span class="chevron">${icon("chevronDown", 14)}</span></span>
        </label>
        <label class="field">
          <span class="field-label">翻译时机</span>
          <span class="select compact"><span class="select-value">全部转写完成后</span><span class="chevron">${icon("chevronDown", 14)}</span></span>
        </label>
      </div>
      <div class="service-row">
        <span class="field-label">翻译服务</span>
        <span class="select compact"><span class="select-value">本地 Mock</span><span class="chevron">${icon("chevronDown", 14)}</span></span>
        <span class="small-button">管理</span>
      </div>
      <div class="service-row" style="margin-top:9px">
        <span class="field-label">翻译引擎</span>
        <span class="segmented"><span class="active">在线 API</span><span>本地 Ollama</span></span>
      </div>
      <div class="disclosure">
        <span class="chevron">${icon("chevronRight", 14)}</span>
        <span>更多翻译选项</span>
        <span class="disclosure-note">双语排版 · 润色</span>
      </div>
    </section>`;
}

function outputCard() {
  return `
    <section class="card">
      <div class="card-head">
        <span class="step">03</span>
        <div class="card-head-copy">
          <div class="card-title">输出</div>
          <div class="card-subtitle">格式、位置与命名</div>
        </div>
        <div class="card-head-right"><span class="status-dot blue"></span>4 个文件</div>
      </div>
      <div class="chips">
        <span class="chip active"><span class="chip-check">${icon("check", 9)}</span>TXT</span>
        <span class="chip active"><span class="chip-check">${icon("check", 9)}</span>SRT</span>
        <span class="chip">VTT</span>
        <span class="chip">JSON</span>
      </div>
      <div class="output-fields">
        <label class="field">
          <span class="field-label">输出位置</span>
          <span class="select compact"><span class="select-value">跟随每个输入文件夹</span><span class="chevron">${icon("chevronDown", 14)}</span></span>
        </label>
        <span class="small-button">${icon("folder", 14)}选择</span>
      </div>
      <div class="output-fields" style="margin-top:10px">
        <label class="field">
          <span class="field-label">翻译字幕后缀</span>
          <span class="select compact"><span class="select-value">.{lang}</span><span class="select-note">interview.zh.srt</span></span>
        </label>
        <span class="small-button">恢复</span>
      </div>
    </section>`;
}

function planStrip() {
  return `
    <div class="plan-strip">
      <div class="plan-cell">
        <div class="plan-label">输入</div>
        <div class="plan-value">2 个文件 · 1 媒体 + 1 字幕</div>
      </div>
      <div class="plan-cell">
        <div class="plan-label">流程</div>
        <div class="plan-value">转写 → 翻译为中文 → 双语 SRT</div>
      </div>
      <div class="plan-cell">
        <div class="plan-label">输出</div>
        <div class="plan-value">4 个文件 · 跟随输入文件夹</div>
      </div>
    </div>`;
}

function summaryPanel() {
  return `
    <aside class="summary-panel">
      <div class="summary-head">
        <h2>任务预览</h2>
        <span class="small-count">自动更新</span>
      </div>
      <div class="summary-section">
        <div class="summary-label">将处理</div>
        <div class="summary-big">2 个文件</div>
        <div class="summary-small">1 个媒体 · 1 个已有字幕</div>
      </div>
      <div class="summary-section">
        <div class="summary-label">流程</div>
        <div class="flow-list">
          <div class="flow-row"><span class="flow-icon">${icon("waveform", 13)}</span><span>本地转写原文</span></div>
          <div class="flow-arrow"></div>
          <div class="flow-row"><span class="flow-icon purple">${icon("translate", 13)}</span><span>翻译为中文</span></div>
          <div class="flow-arrow"></div>
          <div class="flow-row"><span class="flow-icon green">${icon("captions", 13)}</span><span>输出双语 SRT</span></div>
        </div>
      </div>
      <div class="summary-section">
        <div class="summary-label">识别模型</div>
        <span class="model-pill">${icon("sparkle", 12)}Qwen3-ASR 0.6B + 对齐器</span>
      </div>
      <div class="summary-section">
        <div class="summary-label">将生成</div>
        <div class="summary-outputs">
          <div class="summary-output">${icon("file", 12)}interview.srt</div>
          <div class="summary-output">${icon("file", 12)}interview.txt</div>
          <div class="summary-output">${icon("file", 12)}interview.zh.srt</div>
          <div class="summary-output">${icon("file", 12)}notes.zh.srt</div>
        </div>
      </div>
      <div class="summary-spacer"></div>
      <div class="privacy-box">${icon("lock", 14)}<span>转写在本机完成。开启翻译后，只有字幕文本会发送到你选择的翻译服务。</span></div>
    </aside>`;
}

function workbenchHead({ compact = false } = {}) {
  return `
    <div class="workbench-head">
      <div>
        <div class="kicker"><span class="kicker-dot"></span>本次任务</div>
        <h1>设置这次转写</h1>
        <p>${compact ? "2 个文件 · 4 个输出 · 本地处理" : "模型、语言、翻译和输出都在这一页。"}</p>
      </div>
      ${compact ? "" : `<div class="local-chip"><span class="status-dot"></span>音视频不离开这台 Mac</div>`}
    </div>`;
}

function bottomBar() {
  return `
    <div class="bottom-bar">
      <div class="bottom-status">
        <span class="status-dot"></span>
        <span><strong>准备就绪</strong> <span class="status-sub">· 已添加 2 个文件</span></span>
      </div>
      <div class="bottom-spacer"></div>
      <span class="secondary-button">${icon("clock", 14)}历史</span>
      <span class="primary-button">${icon("arrowRight", 15)}开始转写并翻译</span>
    </div>`;
}

function compactFileStrip() {
  return `
    <div class="compact-files">
      <span class="compact-files-label">文件</span>
      <span class="file-chip">${icon("waveform", 13)}interview.wav<span class="chip-x">${icon("minus", 11)}</span></span>
      <span class="file-chip">${icon("captions", 13)}notes.srt<span class="chip-x">${icon("minus", 11)}</span></span>
      <span class="file-chip add">${icon("plus", 13)}添加</span>
      <span class="compact-file-count">2 个文件 · 4 个输出</span>
    </div>`;
}

function fullPage({ width, height, variant }) {
  const wide = variant === "wide";
  const compact = variant === "compact";
  const railWidth = wide ? 264 : 248;
  const summaryWidth = 288;
  return `<!doctype html>
<html lang="zh-CN">
<head><meta charset="utf-8"><title>Trans2 · 转写工作台参考图</title><style>${css}</style></head>
<body>
  <div class="stage" style="--stage-w:${width}px;--stage-h:${height}px;--rail-w:${railWidth}px;--summary-w:${summaryWidth}px">
    <div class="window">
      ${titlebar()}
      ${compact ? compactFileStrip() : ""}
      <div class="body-row">
        ${compact ? "" : queueRail()}
        <main class="main-column">
          <div class="main-scroll">
            <div class="workbench">
              ${workbenchHead({ compact })}
              ${!wide && !compact ? planStrip() : ""}
              ${transcribeCard()}
              <div class="cards-grid"${compact ? ' style="grid-template-columns:1fr"' : ""}>
                ${translationCard()}
                ${outputCard()}
              </div>
            </div>
          </div>
        </main>
        ${wide ? summaryPanel() : ""}
      </div>
      ${bottomBar()}
    </div>
  </div>
</body>
</html>`;
}

function detailPage({ width = 900, height = 790 } = {}) {
  return `<!doctype html>
<html lang="zh-CN">
<head><meta charset="utf-8"><title>Trans2 · 高级设置参考细节</title><style>${css}</style></head>
<body>
  <div class="detail-stage" style="--stage-w:${width}px;--stage-h:${height}px">
    <div class="detail-caption">
      <strong>高级转写：在原位展开</strong>
      <span>展开后只是把卡片撑高，不盖住队列，也不离开当前任务。</span>
      <span class="caption-tag">参考细节 04</span>
    </div>
    <div class="detail-window">
      ${transcribeCard({ advanced: true, expanded: true })}
    </div>
    <div class="detail-foot">
      <span>所有参数均为界面示意，数值沿用 Trans2 默认值。</span>
      <span class="legend"><span class="legend-dot"></span>只显示当前模型支持的选项</span>
    </div>
  </div>
</body>
</html>`;
}

const shots = [
  { name: "01-wide", width: 1440, height: 960, html: fullPage({ width: 1440, height: 960, variant: "wide" }) },
  { name: "02-regular", width: 1160, height: 960, html: fullPage({ width: 1160, height: 960, variant: "regular" }) },
  { name: "03-compact", width: 820, height: 1160, html: fullPage({ width: 820, height: 1160, variant: "compact" }) },
  { name: "04-inline-advanced", width: 900, height: 790, html: detailPage() },
];

for (const shot of shots) {
  const htmlPath = path.join(tempDir, `${shot.name}.html`);
  const pngPath = path.join(imageDir, `${shot.name}.png`);
  fs.writeFileSync(htmlPath, shot.html);
  try {
    execFileSync(chrome, [
      "--headless=new",
      "--disable-gpu",
      "--no-sandbox",
      "--disable-crash-reporter",
      "--disable-breakpad",
      "--no-first-run",
      "--no-default-browser-check",
      `--user-data-dir=${path.join(tempDir, `chrome-profile-${shot.name}`)}`,
      "--hide-scrollbars",
      "--force-color-profile=srgb",
      "--force-device-scale-factor=1",
      `--window-size=${shot.width},${shot.height}`,
      `--screenshot=${pngPath}`,
      `file://${htmlPath}`,
    ], { stdio: "pipe", timeout: 45000, env: { ...process.env, HOME: path.join(tempDir, "home") } });
  } catch (error) {
    if (!fs.existsSync(pngPath) || fs.statSync(pngPath).size < 1000) throw error;
    console.warn(`${shot.name}: Chrome returned a non-zero status after writing the screenshot; keeping the PNG.`);
  }
  console.log(`${shot.name}: ${shot.width}×${shot.height} -> ${pngPath}`);
}
