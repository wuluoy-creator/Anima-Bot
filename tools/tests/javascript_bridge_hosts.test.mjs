import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const root = new URL('../../', import.meta.url);

function source(path) { return readFileSync(new URL(path, root), 'utf8'); }

/** Uses production bootstrap timers with host Promise completion rather than callback globals. */
function timerRuntime() {
  const text = source('core/crates/plugin/javascript-bridge/src/javascript/JsLibraries.rs');
  const start = text.indexOf('        var console = {{');
  const end = text.indexOf('        {}', start);
  const nativeTimers = new Map();
  const callTimers = new Set();
  const failures = [];
  const context = vm.createContext({
    /** Receives the exact native execution owner. */
    __animabotNativeActivateCall() {},
    __animabotCurrentCallId: 'owner',
    /** Internal timer subscriptions use the original Promise method; timers retain their owner. */
    __animabotThenUntracked(promise, fulfilled, rejected) {
      return Promise.prototype.then.call(promise, fulfilled, rejected);
    },
    /** Records each native timer Promise under its explicit cancellation scope. */
    __animabotNativeScheduleJavaScriptTimer(scope, delay) {
      return new Promise((resolve, reject) => nativeTimers.set(scope, { delay, resolve, reject }));
    },
    /** Removes the host completion handles for an explicitly cancelled timer. */
    __animabotNativeCancelJavaScriptPromises(scope) { nativeTimers.delete(scope); },
    /** Tracks the owning execution's retained timers. */
    __animabotRegisterCallTimer(callId, id) { assert.equal(callId, 'owner'); callTimers.add(id); },
    /** Releases exactly the owning execution's retained timer. */
    __animabotUnregisterCallTimer(callId, id) { assert.equal(callId, 'owner'); callTimers.delete(id); },
    /** Reactivates the timer owner before calling plugin handlers. */
    __animabotActivateCall(callId) { context.__animabotCurrentCallId = callId; },
    /** Supplies the active execution error reporting contract. */
    __animabotGetCallState() { return { callRuntime: { fail(error) { failures.push(error); } } }; },
  });
  context.window = context;
  vm.runInContext(text.slice(start, end).replaceAll('{{', '{').replaceAll('}}', '}'), context);
  return { context, nativeTimers, callTimers, failures };
}

/** Checks timer retain/release timing, cancellation and error propagation on the single host path. */
test('timers retain owners, clear native Promise handles and never install global callbacks', async () => {
  const { context, nativeTimers, callTimers, failures } = timerRuntime();
  const seen = [];
  const id = context.setTimeout(value => seen.push(value), 5, 'done');
  assert.equal(context[id], undefined);
  assert.equal(nativeTimers.get(id).delay, 5);
  assert.equal(callTimers.has(id), true);
  nativeTimers.get(id).resolve(null);
  await Promise.resolve();
  assert.deepEqual(seen, ['done']);
  assert.equal(callTimers.has(id), true);
  await Promise.resolve();
  assert.equal(callTimers.has(id), false);
  const cleared = context.setTimeout(() => seen.push('cancelled'), 10);
  context.clearTimeout(cleared);
  assert.equal(nativeTimers.has(cleared), false);
  assert.equal(callTimers.has(cleared), false);
  const failing = context.setTimeout(() => { throw new Error('timer failure'); }, 0);
  nativeTimers.get(failing).resolve(null);
  await Promise.resolve();
  await Promise.resolve();
  assert.equal(failures[0].message, 'timer failure');
  assert.equal(callTimers.has(failing), false);
});

/** Exercises actual session cancellation against host-backed timers owned by different calls. */
test('actual call-session cleanup cancels only its timers and suppresses queued completion', async () => {
  const { context, nativeTimers } = timerRuntime();
  vm.runInContext(source('core/crates/plugin/javascript-bridge/src/javascript/JsInitRuntime.script.js'), context);
  const seen = [];
  const firstState = context.__animabotRegisterCallSession('first', {});
  context.__animabotActivateCall('first');
  const first = context.setTimeout(() => seen.push('first'), 5);
  const firstCompletion = nativeTimers.get(first);
  const secondState = context.__animabotRegisterCallSession('second', {});
  context.__animabotActivateCall('second');
  const second = context.setTimeout(() => seen.push('second'), 5);
  assert.equal(firstState.pendingReferences, 1);
  assert.equal(secondState.pendingReferences, 1);
  context.__animabotCancelCallSession('first');
  assert.equal(nativeTimers.has(first), false);
  assert.equal(nativeTimers.has(second), true);
  assert.equal(context.__animabotGetCallState('first'), null);
  firstCompletion.resolve(null);
  nativeTimers.get(second).resolve(null);
  await Promise.resolve();
  await Promise.resolve();
  assert.deepEqual(seen, ['second']);
  assert.equal(secondState.pendingReferences, 0);
});

/** Releases repeating timer state along with the exact pending timeout when its session ends. */
test('session cancellation removes interval state and prevents further ticks', async () => {
  const { context, nativeTimers } = timerRuntime();
  vm.runInContext(source('core/crates/plugin/javascript-bridge/src/javascript/JsInitRuntime.script.js'), context);
  const state = context.__animabotRegisterCallSession('interval-owner', {});
  context.__animabotActivateCall('interval-owner');
  let ticks = 0;
  context.setInterval(() => { ticks++; }, 5);
  assert.equal(Object.keys(context.intervalStates).length, 1);
  const completion = [...nativeTimers.values()][0];
  assert.equal(state.pendingReferences, 1);
  context.__animabotCancelCallSession('interval-owner');
  assert.equal(Object.keys(context.intervalStates).length, 0);
  assert.equal(nativeTimers.size, 0);
  completion.resolve(null);
  await Promise.resolve();
  assert.equal(ticks, 0);
});

/** Guards the required host contract and prevents retired bindings from being reintroduced. */
test('bridge source exposes only mandatory structured asynchronous transports', () => {
  const host = source('core/crates/foundation/host-contract/src/lib.rs');
  assert.match(host, /fn callHostJavaScriptFunction\([\s\S]*?\) -> HostResult<Value>;/);
  for (const method of ['registerHostJavaScriptAsyncJsonFunction',
    'settleHostJavaScriptPromise', 'cancelHostJavaScriptPromises', 'scheduleHostRuntimeCooperativeAsyncTask']) {
    assert.match(host, new RegExp('fn ' + method + '\\([\\s\\S]*?\\) -> HostResult<\\(\\)>;'));
  }
  for (const path of [
    'core/crates/plugin/javascript-bridge/src/javascript/JsEngine.rs',
    'core/crates/plugin/javascript-bridge/src/javascript/JsLibraries.rs',
    'core/crates/plugin/sdk/src/JsExecutionRuntimeBridge.script.js',
    'core/crates/plugin/codegen/src/declarations.rs',
    'core/crates/plugin/codegen/src/runtime_bindings.rs',
    'core/crates/plugin/sdk/src/chat_runtime.js',
    'core/crates/plugin/sdk/src/js_sdk/storage_runtime.js',
    'core/crates/plugin/sdk/src/js_sdk/core.rs',
    'core/crates/plugin/sdk/src/toolpkg/ToolPkgComposeDslBridge.rs',
    'core/crates/plugin/sdk/src/toolpkg/ToolPkgRegistrationBridge.rs',
    'core/crates/plugin/javascript-bridge/src/javascript/JsHostOperations.rs',
    'core/crates/plugin/javascript-bridge/src/javascript/JsJavaBridge.rs',
    'core/crates/plugin/javascript-bridge/src/javascript/CryptoJS.script.js',
    'core/crates/plugin/javascript-bridge/src/javascript/Jimp.script.js',
    'core/crates/plugin/javascript-bridge/src/javascript/pako.script.js',
    'plugins/types/v201/core.d.ts', 'plugins/types/v201/index.d.ts',
  ]) {
    assert.doesNotMatch(source(path), /callToolAsync|callToolSerialized|JsAsyncCallback::Legacy|SdkCallback|JsCallbackDelivery|__animabotNativeInvokeToolPkgIpcAsync|__animabotParseToolResult|NativeInterface/);
  }
  const native = source('hosts/common/animabot-host-native-scheduler/src/javascript_engine.rs');
  assert.match(native, /fn registerHostJavaScriptAsyncJsonFunction\(/);
  assert.match(native, /fn registerHostJavaScriptFunction\(/);
  assert.doesNotMatch(native, /registerHostJavaScriptStringFunction|registerHostJavaScriptVoidFunction/);
  assert.match(native, /fn settleHostJavaScriptPromise\(/);
  assert.match(native, /fn cancelHostJavaScriptPromises\(/);
});

/** Loads the engine-owned IPC service and its production host Promise helper. */
function ipcRuntime(native) {
  let retained = 0;
  const activations = [];
  const context = vm.createContext({
    __animabotCurrentCallId: 'owner',
    /** Supplies the immutable native identity of the active UI call. */
    __animabotGetCallState(id) {
      assert.equal(id, 'owner');
      return { toolPkgContext: { packageTarget: 'fixture', contextKey: 'ui-context', runtime: 'ui' } };
    },
    /** Records the exact retained owner identity. */
    __animabotRetainCallReference(id) { assert.equal(id, 'owner'); retained++; },
    /** Records the matching completion reference release. */
    __animabotReleaseCallReference(id) { assert.equal(id, 'owner'); retained--; },
    /** Restores the original execution context on completion. */
    __animabotActivateCall(id) { activations.push(id); },
    /** Installs the same shared SDK helpers used by the real bootstrap. */
    __animabotExpose(name, value) { context[name] = value; },
    __animabotNativeInvokeToolPkgIpc: native,
  });
  vm.runInContext(source('core/crates/plugin/sdk/src/JsExecutionRuntimeBridge.script.js'), context);
  vm.runInContext(source('core/crates/plugin/javascript-bridge/src/javascript/JsToolPkgIpc.script.js'), context);
  context.ipcApi = context.__animabotToolPkgIpc;
  return { context, activations, retained: () => retained };
}

/** Confirms cross-context IPC passes structured data and preserves application-level failure values. */
test('cross-context IPC uses the required Promise ABI and preserves public continuation ownership', async () => {
  let args;
  const { context, activations, retained } = ipcRuntime((...values) => {
    args = values;
    return Promise.resolve({ success: true, value: { success: false, literal: '{"x":1}' } });
  });
  vm.runInContext(`JSON.parse=JSON.stringify=function(){throw new Error('JSON text used');};`, context);
  const payload = { value: 7 };
  const result = context.ipcApi.call('echo', payload, { targetRuntime: 'main' });
  assert.equal(retained(), 1);
  assert.deepEqual(args, ['owner', 'fixture', 'ui-context', '', 'main', 'echo', payload]);
  let continuationReferences;
  const value = await result.then(value => { continuationReferences = retained(); return value; });
  assert.deepEqual(value, { success: false, literal: '{"x":1}' });
  assert.equal(continuationReferences, 1);
  await Promise.resolve();
  assert.equal(retained(), 0);
  assert.deepEqual(activations, ['owner']);
  assert.equal(Object.keys(context).some(key => key.startsWith('__animabot_toolpkg_ipc_')), false);
});

/** Checks all IPC failure classes release the exact acquired owner reference. */
test('cross-context IPC releases ownership for business, native and synchronous submission failures', async () => {
  for (const native of [
    () => Promise.resolve({ success: false, message: 'business failure' }),
    () => Promise.reject(new Error('native failure')),
    () => { throw new Error('submission failure'); },
  ]) {
    const { context, retained } = ipcRuntime(native);
    await assert.rejects(context.ipcApi.call('echo', {}, { targetRuntime: 'main' }), /failure/);
    await Promise.resolve();
    assert.equal(retained(), 0);
  }
});

test('ToolPkg WASM uses the native loader ABI and keeps module state per package', async () => {
  const bytes = readFileSync(new URL('./fixtures/wasm/memory.wasm', import.meta.url));
  const loads = [];
  const context = vm.createContext({ bytes,
    __animabotNativeLoadToolPkgWasm(target, module) {
      loads.push([target, module]);
      return vm.runInContext('({ bytes: Uint8Array.from(bytes), metadata: { exports: ["echo_i64", "next", "grow"] } })', context);
    },
  });
  vm.runInContext(source('core/crates/plugin/sdk/src/toolpkg/ToolPkgWasmApi.js'), context);
  const first = context.__animabotCreateToolPkgWasmApi(() => 'first', false);
  const second = context.__animabotCreateToolPkgWasmApi(() => 'second', false);
  const value = '-9007199254740993';
  assert.equal(await first.call('Math', 'echo_i64', [{ type: 'i64', value }]), value);
  assert.equal(await first.call('math', 'next'), 1);
  assert.equal(await first.call('math', 'next'), 2);
  assert.equal(await second.call('math', 'next'), 1);
  assert.deepEqual(loads, [['first', 'math'], ['second', 'math']]);

  const instance = await first.open('math');
  instance.writeMemory(0, vm.runInContext('Uint8Array.of(1, 3, 5, 7)', context));
  const beforeGrowth = instance.memory().byteLength;
  instance.call('grow', [{ type: 'i32', value: 1 }]);
  assert.equal(instance.memory().byteLength, beforeGrowth + 65536);
  assert.deepEqual([...instance.readMemory(0, 4)], [1, 3, 5, 7]);
  instance.close();
  assert.throws(() => instance.memory(), /closed/);
});
