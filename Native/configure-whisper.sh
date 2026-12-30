#!/bin/bash
# Apply to the private build copy of whisper.cpp 1.8.3 only. Upstream always
# probes beside the weights. Accept a separately bundled encoder per context
# instead, and fail explicitly if the requested encoder can't load.
set -eu
cd "$1"
grep -q 'const auto path_coreml = whisper_get_coreml_path_encoder(ctx->path_model);' src/whisper.cpp
sed -i '' '
/^struct whisper_context {$/a\
    std::string encoder_path;
s/    const auto path_coreml = whisper_get_coreml_path_encoder(ctx->path_model);/    if (!ctx->encoder_path.empty()) { const auto \& path_coreml = ctx->encoder_path;/
/^        WHISPER_LOG_INFO.*Core ML model loaded/{n;a\
    }
}
s/^            whisper_coreml_encode(\(.*\));/            if (!whisper_coreml_encode(\1)) return false;/
' src/whisper.cpp
cat >> src/whisper.cpp <<'CPP'

extern "C" whisper_context * lw_init_encoder(const char *model, const char *encoder) {
    auto params = whisper_context_default_params();
    params.use_gpu = false;
    auto ctx = whisper_init_from_file_with_params_no_state(model, params);
    if (!ctx) return nullptr;
    ctx->encoder_path = encoder;
    ctx->state = whisper_init_state(ctx);
    if (!ctx->state) {
        whisper_free(ctx);
        return nullptr;
    }
    return ctx;
}
CPP
sed -i '' 's/void whisper_coreml_encode(/int whisper_coreml_encode(/' src/coreml/whisper-encoder.{h,mm}
sed -i '' '
s/config.computeUnits = MLComputeUnitsAll;/config.computeUnits = MLComputeUnitsCPUAndNeuralEngine;/
 /memcpy(out, outCoreML/i\
        if (!outCoreML.output || outCoreML.output.dataType != MLMultiArrayDataTypeFloat32) return 0;
 /memcpy(out, outCoreML/a\
        return 1;
' src/coreml/whisper-encoder.mm
