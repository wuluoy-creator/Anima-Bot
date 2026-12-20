export function installHostSnapshot(context) {
  context.__animabotHostSnapshotJsonObject = value => context.__animabotSnapshotJsonObject(value);
}

// Node runs the SDK here; the Rust host owns the actual value conversion and Promise handles.
export function installNativeHostBindings(context) {
  installHostSnapshot(context);
  const pending = new Map();
  let nextId = 0;

  function settle(id, value, failed = false) {
    const request = pending.get(id);
    if (!request) return;
    pending.delete(id);
    if (failed) request.reject(value);
    else request.resolve(value);
  }

  return {
    syncBinding(submit) {
      return (...args) => submit(...structuredClone(args));
    },
    binding(submit) {
      return (scope, ...args) => new Promise((resolve, reject) => {
        const id = ++nextId;
        pending.set(id, { scope, resolve, reject });
        try { submit(id, ...structuredClone(args)); }
        catch (error) { settle(id, error, true); }
      });
    },
    settle,
    cancel(scope) {
      for (const [id, request] of pending) {
        if (request.scope === scope) settle(id, 'JavaScript execution was cancelled', true);
      }
    },
  };
}
