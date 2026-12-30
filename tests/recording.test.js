import test from 'node:test';
import assert from 'node:assert/strict';
import { createRecorder, serialQueue } from '../src/lib/recording.js';

function setup(prepare) {
  const events = [];
  const recorder = createRecorder({
    prepare,
    begin: (paste) => events.push(paste ? 'dictation' : 'manual'),
    finish: () => events.push('stop'),
    fail: () => events.push('error'),
  });
  return { events, recorder };
}

test('release during microphone startup cancels dictation', async () => {
  const { events, recorder } = setup(async () => {});
  const pending = recorder.onDown();
  recorder.onUp();
  await pending;
  assert.deepEqual(events, []);
});

test('rapid re-press and key repeat start only the latest session', async () => {
  const { events, recorder } = setup(async () => {});
  const first = recorder.onDown();
  recorder.onUp();
  await Promise.all([first, recorder.onDown(), recorder.onDown()]);
  recorder.onUp();
  recorder.onUp();
  assert.deepEqual(events, ['dictation', 'stop']);
});

test('failed hotkey startup cannot enable auto-paste for manual recordings', async () => {
  let denied = true;
  const { events, recorder } = setup(async () => {
    if (denied) throw new Error('denied');
  });
  await recorder.onDown();
  denied = false;
  await recorder.toggle();
  recorder.onUp();
  assert.deepEqual(events, ['error', 'manual']);
  recorder.toggle();
  assert.equal(events.at(-1), 'stop');
});

test('slow clipboard does not block inference or reorder pastes', async () => {
  const paste = serialQueue();
  const infer = serialQueue();
  const events = [];
  let release;
  const waiting = new Promise((resolve) => { release = resolve; });
  const first = paste(async () => {
    await waiting;
    events.push('first');
  });
  const second = paste(() => events.push('second'));
  await assert.rejects(infer(async () => { throw new Error('failed'); }));
  await infer(() => events.push('inference'));
  assert.deepEqual(events, ['inference']);
  release();
  await Promise.all([first, second]);
  assert.deepEqual(events, ['inference', 'first', 'second']);
});
