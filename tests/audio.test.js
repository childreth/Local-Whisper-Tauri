import test from 'node:test';
import assert from 'node:assert/strict';
import { downsample } from '../src/lib/audio-utils.js';

for (const rate of [16000, 44100, 48000]) {
  test(`chunked ${rate} Hz input preserves timing and sample values`, () => {
    const samples = Float32Array.from({ length: rate }, (_, i) => Math.sin(i / 10));
    const chunks = [];
    for (let i = 0; i < rate; i += 2048) chunks.push(samples.subarray(i, i + 2048));
    const result = downsample(chunks, rate, 16000);
    assert.equal(result.length, 16000);
    for (let i = 0; i < result.length; i++) {
      const pos = i * rate / 16000;
      const lo = Math.floor(pos);
      const frac = pos - lo;
      const expected = samples[lo] * (1 - frac) + (samples[lo + 1] ?? 0) * frac;
      assert.ok(Math.abs(result[i] - expected) < 1e-6);
    }
  });
}
