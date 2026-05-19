# 代码改动说明

## 核心变化：移除音频（STT/TTS）相关功能

### 删除的文件
- `swama/Sources/Swama/CLI/Transcribe.swift` — 转写 CLI 子命令
- `swama/Sources/SwamaKit/Model/SpeechToTextRunner.swift` — STT runner
- `swama/Sources/SwamaKit/Model/TTSRunner.swift` — TTS runner
- `swama/Sources/SwamaKit/Server/TranscriptionsHandler.swift` — `/v1/audio/transcriptions` 端点
- `swama/Sources/SwamaKit/Server/TextToSpeechHandler.swift` — `/v1/audio/speech` 端点

### 修改的文件
- `Package.swift` — 平台从 `macOS 15.4` 降回 `macOS 14.0`；移除 `mlx-swift-audio` 依赖和 `MLXAudio` 产品
- `Command.swift` — 注册的子命令里去掉 `Transcribe`
- `Pull.swift` — 帮助文案去掉 "supports LLM, audio STT, and TTS models"
- `Remove.swift` — 删除 TTS 模型解析分支，简化为统一走 `ModelAliasResolver`
- `ModelAliases.swift` — 删掉 `sttAliases`、`ttsAliases` 和 `isAudioModel/isTTSModel/resolveAudioModelName` 等方法（约 141 行）
- `ModelDownloader.swift` — 简化 `fetchModel`：去掉 TTS/Audio 的多 repo 处理和 WhisperKit 兼容报错，改用新的 `ModelPaths.resolveLocalModelID`
- `ModelManager.swift` — 去掉 "audio directory" 特殊判断，改为统一通过 `looksLikeModelDirectory`（检查 `config.json` / `tokenizer.json`）扫描目录
- `ModelPaths.swift` — 移除 `audioModelsDirectory`、TTS/Audio 模型的特殊路径和清理逻辑；新增 `resolveLocalModelID`（用短名匹配本地模型）和 `isModelShapedDirectory`
- `ModelPool.swift` — 删除 `runSpeechToText` / `runTTS` 等约 175 行的音频相关方法
- `HTTPHandler.swift` — 路由表去掉 `/v1/audio/transcriptions` 与 `/v1/audio/speech`

## 附带的功能新增（`Run.swift`，约 +200 行）

- `prompt` 参数改为可选
- 无 prompt + 非 TTY 时：从 stdin 读取
- 无 prompt + TTY 时：进入交互式 REPL（支持 `/bye`、`/exit`、`/quit`）
- 直跑路径新增 `printGenerationStats`，输出 prompt / generation 的 token 数与 tok/s 速度

## 总览

整体上是「砍掉音频/TTS 整条线、把 `swama run` 升级成支持管道和交互式 REPL」的重构。

- 17 个文件变更
- +287 / -2419 行
