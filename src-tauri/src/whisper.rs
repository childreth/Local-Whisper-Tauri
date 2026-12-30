use std::path::Path;
use std::sync::{Arc, Mutex};

use whisper_rs::{
    FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters, WhisperState,
};

use crate::error::TranscribeError;

/// One reusable inference workspace per model. WhisperState owns its context.
/// Cloning the engine keeps in-flight work alive across model changes.
#[derive(Clone)]
pub struct WhisperEngine {
    state: Arc<Mutex<WhisperState>>,
}

impl WhisperEngine {
    pub fn load(path: &Path) -> Result<Self, TranscribeError> {
        let path_str = path
            .to_str()
            .ok_or_else(|| TranscribeError::Other("non-utf8 model path".into()))?;
        let ctx = WhisperContext::new_with_params(path_str, WhisperContextParameters::default())
            .map_err(|e| TranscribeError::WhisperFailed(format!("load: {e}")))?;
        let state = ctx
            .create_state()
            .map_err(|e| TranscribeError::WhisperFailed(format!("create_state: {e}")))?;
        Ok(Self {
            state: Arc::new(Mutex::new(state)),
        })
    }
}

/// Blocking inference over a slice of f32 PCM samples at 16kHz mono.
/// Returns concatenated segment text.
pub fn run_inference(engine: &WhisperEngine, samples: &[f32]) -> Result<String, TranscribeError> {
    // Sanity check: less than ~100ms of audio isn't worth running through whisper.
    if samples.len() < 1600 {
        return Err(TranscribeError::AudioTooShort(samples.len()));
    }

    let mut state = engine
        .state
        .lock()
        .map_err(|_| TranscribeError::WhisperFailed("inference state poisoned".into()))?;

    let mut params = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
    // Optimization: Reduce hallucinations on silent/noisy clips which waste significant CPU cycles
    params.set_no_context(true);
    params.set_suppress_blank(true);
    params.set_language(Some("en"));
    params.set_translate(false);
    params.set_print_progress(false);
    params.set_print_special(false);
    params.set_print_realtime(false);
    params.set_print_timestamps(false);
    params.set_no_speech_thold(0.6);

    let threads = std::thread::available_parallelism()
        .map(|n| n.get() as i32)
        .unwrap_or(4);
    params.set_n_threads(threads);

    state
        .full(params, samples)
        .map_err(|e| TranscribeError::WhisperFailed(format!("full: {e}")))?;

    // whisper-rs 0.16: full_n_segments returns i32 directly (no Result),
    // and per-segment text is read via get_segment(i).to_str().
    let n = state.full_n_segments();

    // Pre-allocate assuming ~32 bytes per segment on average
    let mut out = String::with_capacity(n as usize * 32);
    for i in 0..n {
        let segment = state
            .get_segment(i)
            .ok_or_else(|| TranscribeError::WhisperFailed(format!("missing segment {i}")))?;
        let text = segment
            .to_str()
            .map_err(|e| TranscribeError::WhisperFailed(format!("segment_text: {e}")))?;
        out.push_str(text);
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read_pcm(key: &str) -> Vec<f32> {
        let bytes = std::fs::read(std::env::var(key).unwrap()).unwrap();
        bytes
            .chunks_exact(2)
            .map(|pair| i16::from_le_bytes([pair[0], pair[1]]) as f32 / 32768.0)
            .collect()
    }

    #[test]
    #[ignore = "requires a local Whisper model and two distinct 16 kHz mono signed LE16 PCM files"]
    fn independent_utterances() {
        let model = std::env::var("WHISPER_MODEL").unwrap();
        let engine = WhisperEngine::load(Path::new(&model)).unwrap();
        let a = read_pcm("WHISPER_PCM_A");
        let b = read_pcm("WHISPER_PCM_B");
        let first = run_inference(&engine, &a).unwrap();
        let second = run_inference(&engine, &b).unwrap();
        assert!(!first.trim().is_empty() && !second.trim().is_empty());
        assert_ne!(first, second);
        assert_eq!(first, run_inference(&engine, &a).unwrap());
        let fresh = WhisperEngine::load(Path::new(&model)).unwrap();
        assert_eq!(second, run_inference(&fresh, &b).unwrap());
    }
}
