# Third-party components

| Component | Licence | Use |
|---|---|---|
| [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.8 | Apache-2.0 | Runs the speech models. Linked into the app. |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) b13710 | MIT | Runs the cleanup model. Embedded in the app. |
| [Cohere Transcribe 2.0 Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano), [Core ML version](https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml) | Apache-2.0 | Default speech model. Downloaded on first start. |
| [Whispy Cleanup v2](https://huggingface.co/ai-launchpad/whispy-cleanup-v2-gguf), from Qwen3-0.6B | Apache-2.0 | Cleanup model. Downloaded on first start. Its NOTICE lists the training data. |
| [Parakeet Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml), by moondream, from NVIDIA Parakeet | CC-BY-4.0 | Optional speech model. |
| [Underdog Bark 3.0](https://huggingface.co/FluidInference/bark-3.0-coreml), by Conway Research | CC-BY-4.0 | Optional speech model. |
| [Parakeet TDT 0.6B v2](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml), by NVIDIA | CC-BY-4.0 | Optional speech model. |

Model licences are as tagged on Hugging Face on 25 December 2026.

Full licence texts of the code inside the app are in [Resources/Licences](Resources/Licences), and in the app under `Contents/Resources/Licences`.
