import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import { installHostSnapshot } from './fixtures/native_host_bindings.mjs';

const source = readFileSync(new URL(
  '../../core/crates/plugin/sdk/src/JsExecutionRuntimeBridge.script.js', import.meta.url,
), 'utf8');

/** Runs the actual SDK wrapper with observable call-scoped lifecycle hooks. */
function runtime(native = {}) {
  const references = new Map();
  const activations = [];
  const context = vm.createContext({
    ...native,
    __animabotCurrentCallId: 'owner',
    __animabotExpose(name, value) { context[name] = value; },
    __animabotRetainCallReference(id) {
      references.set(id, (references.get(id) || 0) + 1);
    },
    __animabotReleaseCallReference(id) {
      references.set(id, references.get(id) - 1);
    },
    __animabotActivateCall(id) {
      activations.push(id);
      context.__animabotCurrentCallId = id;
    },
  });
  installHostSnapshot(context);
  vm.runInContext(source, context);
  return { context, references, activations };
}

/** Flushes the deferred reference release after the public Promise completes. */
async function flush() {
  await Promise.resolve();
  await Promise.resolve();
}

test('structured SDK calls avoid JSON text, preserve data and release after continuation', async () => {
  let request;
  const { context, references, activations } = runtime({
    __animabotNativeCallToolStructured(...args) {
      request = args;
      return Promise.resolve({ success: true, data: '{"literal":true}' });
    },
  });
  const output = vm.runInContext(`
    JSON.stringify = JSON.parse = function() { throw Error('JSON text used'); };
    toolCall({type:'custom', name:'echo', params:{text:'中\\n"', ['__proto__']:{safe:true}}})
  `, context);
  assert.equal(references.get('owner'), 1);
  let continuationReferences;
  const result = await output.then(value => {
    continuationReferences = references.get('owner');
    return value;
  });
  assert.equal(result, '{"literal":true}');
  assert.deepEqual(request.slice(0, 3), ['owner', 'custom', 'echo']);
  assert.equal(request[3].text, '中\n"');
  assert.equal(Object.hasOwn(request[3], '__proto__'), true);
  assert.equal(request[3].safe, undefined);
  assert.equal(continuationReferences, 1);
  await flush();
  assert.equal(references.get('owner'), 0);
  assert.deepEqual(activations, ['owner']);
  assert.equal(Object.keys(context).some(key => key.startsWith('__animabot_tool_')), false);
});

/** Requires the structured host contract and never dispatches the retired callback ABI. */
test('missing structured binding rejects and releases its owner without another transport', async () => {
  const { context, references } = runtime();
  await assert.rejects(vm.runInContext("toolCall('echo', { x: 7 })", context), /__animabotNativeCallToolStructured/);
  await flush();
  assert.equal(references.size, 0);
  assert.equal(Object.keys(context).some(key => key.startsWith('__animabot_tool_')), false);
});

/** Rejects unsupported callbacks before submitting a host request or retaining a scope. */
test('intermediate callbacks fail explicitly instead of silently executing a non-streaming call', async () => {
  let submitted = false;
  const { context, references } = runtime({
    /** Records any incorrectly submitted request. */
    __animabotNativeCallToolStructured() { submitted = true; return Promise.resolve({ success: true }); },
  });
  await assert.rejects(context.toolCall('echo', { x: 7 }, {
    /** Represents a requested streaming callback. */
    onIntermediateResult() {},
  }), /does not support intermediate-result callbacks/);
  assert.equal(submitted, false);
  assert.equal(references.size, 0);
});

/** Rejects text envelopes rather than guessing whether application strings contain JSON. */
test('malformed host result envelopes reject and release their owner', async () => {
  for (const value of ['{"success":true,"data":7}', null, {}, { success: 'true' }]) {
    const { context, references } = runtime({
      /** Supplies a malformed envelope directly from the test host. */
      __animabotNativeCallToolStructured() { return Promise.resolve(value); },
    });
    await assert.rejects(vm.runInContext("toolCall('echo', {})", context), /invalid result envelope/);
    await flush();
    assert.equal(references.get('owner'), 0);
  }
});

/** Validates overloads before allocating native completion handles. */
test('unsupported parameters and invalid argument overloads reject before retain', async () => {
  const { context, references } = runtime({
    /** Prevents invalid arguments from reaching the host. */
    __animabotNativeCallToolStructured() { throw new Error('Invalid submission'); },
  });
  for (const args of [['echo', []], ['echo', null], [], ['default', 'echo', 7]]) {
    await assert.rejects(context.toolCall(...args), /Tool parameters|Invalid toolCall/);
  }
  assert.equal(references.size, 0);
});

test('business failures, native rejections and synchronous conversion failures release once', async () => {
  for (const native of [
    () => Promise.resolve({ success: false, message: 'business failure', data: { reason: 1 } }),
    () => Promise.reject(new Error('native failure')),
    () => { throw new TypeError('conversion failure'); },
  ]) {
    const { context, references } = runtime({ __animabotNativeCallToolStructured: native });
    await assert.rejects(vm.runInContext("toolCall('echo', {})", context), /failure/);
    await flush();
    assert.equal(references.get('owner'), 0);
  }
});

test('out-of-order structured completions reactivate their original call scopes', async () => {
  const pending = new Map();
  const { context, references, activations } = runtime({
    __animabotNativeCallToolStructured(scope) {
      return new Promise(resolve => pending.set(scope, resolve));
    },
  });
  context.__animabotCurrentCallId = 'first';
  const first = vm.runInContext("toolCall('echo', {})", context);
  context.__animabotCurrentCallId = 'second';
  const second = vm.runInContext("toolCall('echo', {})", context);
  const observed = [];
  const firstResult = first.then(value => observed.push([value, context.__animabotCurrentCallId]));
  const secondResult = second.then(value => observed.push([value, context.__animabotCurrentCallId]));
  pending.get('second')({ success: true, data: 2 });
  await secondResult;
  pending.get('first')({ success: true, data: 1 });
  await firstResult;
  await flush();
  assert.deepEqual(observed, [[2, 'second'], [1, 'first']]);
  assert.deepEqual(activations, ['second', 'first']);
  assert.deepEqual([...references], [['first', 0], ['second', 0]]);
});

test('parameter getters reject without invocation or acquiring a call reference', async () => {
  const { context, references } = runtime({
    __animabotNativeCallToolStructured() { throw Error('Should not be submitted'); },
  });
  context.getterCalled = false;
  await assert.rejects(vm.runInContext(`toolCall('echo', {
    get value() { globalThis.getterCalled = true; throw new Error('getter failure'); },
  })`, context), /non-JSON property/);
  assert.equal(context.getterCalled, false);
  assert.equal(references.size, 0);
});
