// A release can arrive during permission prompts, wake-up, or mic startup.
// Only the session that requested the mic may switch into recording mode.
export function createRecorder({ prepare, begin, finish, fail }) {
  let session = null;

  async function start(hotkey) {
    if (session) return;
    const request = { hotkey, active: false };
    session = request;
    try {
      await prepare();
      if (session !== request) return;
      request.active = true;
      begin(hotkey);
    } catch (error) {
      if (session !== request) return;
      session = null;
      fail(error);
    }
  }

  function stop() {
    const current = session;
    session = null;
    if (current?.active) finish();
  }

  return {
    onDown: () => start(true),
    onUp: () => { if (session?.hotkey) stop(); },
    toggle: () => session ? stop() : start(false),
    cancel: () => { session = null; },
  };
}

// Each resource is serial, but inference needn't wait for clipboard restoration.
export function serialQueue() {
  let tail = Promise.resolve();
  return (task) => {
    const result = tail.then(task);
    tail = result.catch(() => {});
    return result;
  };
}
