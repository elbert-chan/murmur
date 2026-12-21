# Third-party notices

Murmur is a native macOS UI and recorder built around open-source local speech
components. Murmur itself is MIT licensed (see `LICENSE` in the app bundle).

| Component | Version | License | Source |
| --- | --- | --- | --- |
| transcribe.cpp / `transcribe-cpp` | 0.4.0 | MIT | https://github.com/handy-computer/transcribe.cpp |
| ggml / ggml-metal / ggml-cpu | shipped with transcribe.cpp | MIT | https://github.com/ggml-org/ggml |
| koffi | 3.0.x | MIT | https://koffi.dev |
| Node.js runtime | bundled from the build machine (Node 22+ required) | MIT and third-party licenses | https://github.com/nodejs/node |
| silero-vad | shipped with transcribe.cpp | MIT | https://github.com/snakers4/silero-vad |
| miniz | shipped with transcribe.cpp | MIT | https://github.com/richgel999/miniz |

The full native license texts are included in
`Contents/Resources/Licenses/` inside the app bundle. The Node.js binary is
unmodified and is covered by Node.js's own license and the licenses of its
components.

## Models

Murmur downloads model weights only after the user selects them. Each catalog
entry pins an immutable Hugging Face revision and SHA-256 checksum, and the app
verifies the digest before installation.

| Model | Publisher | License (per pi-voice catalog) | Source |
| --- | --- | --- | --- |
| Qwen3-ASR 0.6B / 1.7B (Q8_0 GGUF) | handy-computer / Qwen | Apache-2.0 | https://huggingface.co/handy-computer/Qwen3-ASR-0.6B-gguf |
| SenseVoice Small (Q8_0 GGUF) | handy-computer / FunAudioLLM | other (see model card) | https://huggingface.co/handy-computer/SenseVoiceSmall-gguf |
| Whisper Large v3 Turbo (Q8_0 GGUF) | handy-computer / OpenAI | Apache-2.0 (per catalog) | https://huggingface.co/handy-computer/whisper-large-v3-turbo-gguf |
| Nemotron 3.5 Streaming 0.6B (Q8_0 GGUF, live draft only) | handy-computer / NVIDIA | other (see model card) | https://huggingface.co/handy-computer/nemotron-3.5-asr-streaming-0.6b-gguf |

Model catalog metadata and the explicit Chinese-language model recommendation
are adapted from `@earendil-works/pi-voice` 0.2.0 (MIT):
https://github.com/earendil-works/pi-voice

The downloads use `hf-mirror.com` first when "优先使用国内镜像" is enabled and
fall back to `huggingface.co`. Murmur never uploads audio or transcripts.
