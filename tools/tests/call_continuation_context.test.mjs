import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { installNativeHostBindings } from "./fixtures/native_host_bindings.mjs";

const bootstrap = readFileSync(new URL("../../core/crates/plugin/javascript-bridge/src/javascript/JsInitRuntime.script.js", import.meta.url), "utf8");

/** Exercises the real call registry and Promise continuation bridge without a permissive fake activator. */
test("shared Promise subscribers retain independent owners through fulfillment, rejection and nested continuations", async () => {
  for (const rejected of [false, true]) {
    const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
    vm.runInContext(bootstrap, sandbox);
    const results = vm.runInContext(`
      var resolveShared, rejectShared;
      var shared = new Promise(function(resolve, reject) { resolveShared = resolve; rejectShared = reject; });
      function subscribe(owner) {
        var state = __animabotRegisterCallSession(owner, {});
        state.callRuntime = { callId: owner };
        __animabotActivateCall(owner);
        return shared.then(function(value) { return value; }, function(error) { return error.message; })
          .then(function(value) {
            return Promise.resolve().then(function() {
              return { expected: owner, actual: __animabotCurrentCallId, runtime: __animabot_call_runtime_ref.callId, value: value };
            });
          });
      }
      var first = subscribe('initializer'), second = subscribe('consumer');
      __animabotRegisterCallSession('unrelated-hook', {});
      __animabotActivateCall('unrelated-hook');
      __animabotCleanupCallSession('unrelated-hook');
      ${rejected ? "rejectShared(new Error('original failure'));" : "resolveShared('shared service');"}
      Promise.all([first, second]);
    `, sandbox);
    assert.deepEqual(JSON.parse(JSON.stringify(await results)), ["initializer", "consumer"].map(owner => ({
      expected: owner, actual: owner, runtime: owner, value: rejected ? "original failure" : "shared service",
    })));
  }
});

/** Cancelling the owner cannot lend the continuation another live call's credentials. */
test("cancelled callbacks preserve their own identity and restore the outer call even after throwing", async () => {
  const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
  vm.runInContext(bootstrap, sandbox);
  const result = vm.runInContext(`
    var resolveCancelled;
    var pending = new Promise(function(resolve) { resolveCancelled = resolve; });
    var cancelled = __animabotRegisterCallSession('cancelled-owner', {});
    cancelled.callRuntime = { callId: 'cancelled-owner' };
    __animabotActivateCall('cancelled-owner');
    var completion = pending.then(function() {
      if (__animabotCurrentCallId !== 'cancelled-owner' || __animabotGetCallState(__animabotCurrentCallId) !== null || typeof __animabot_call_runtime_ref !== 'undefined') {
        throw new Error('Callback borrowed another live session');
      }
      throw new Error('original cancelled callback failure');
    });
    __animabotCancelCallSession('cancelled-owner');
    var outer = __animabotRegisterCallSession('outer-owner', {});
    outer.callRuntime = { callId: 'outer-owner' };
    __animabotActivateCall('outer-owner');
    resolveCancelled();
    completion;
  `, sandbox);
  await assert.rejects(result, /original cancelled callback failure/u);
  assert.equal(vm.runInContext("__animabotCurrentCallId", sandbox), "outer-owner");
  assert.equal(vm.runInContext("__animabot_call_runtime_ref === outer.callRuntime", sandbox), true);
  assert.equal(vm.runInContext("__animabotGetCallState('cancelled-owner')", sandbox), null);
});

/** Fulfillment, rejection and nested subscriptions retain cancelled ownership without runtime access. */
test("cancelled fulfillment and rejection keep their identity through nested continuations", async () => {
  for (const rejected of [false, true]) {
    const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
    vm.runInContext(bootstrap, sandbox);
    const result = vm.runInContext(`
      var settle;
      var pending = new Promise(function(resolve, reject) { settle = ${rejected ? 'reject' : 'resolve'}; });
      var reports = [];
      var cancelled = __animabotRegisterCallSession('cancelled-owner', {});
      cancelled.callRuntime = { callId: 'cancelled-owner' };
      __animabotActivateCall('cancelled-owner');
      /** Records the actual callback identity and runtime availability. */
      function record(value) {
        reports.push({ callId: __animabotCurrentCallId, hasSession: __animabotGetCallState(__animabotCurrentCallId) !== null,
          hasRuntime: typeof __animabot_call_runtime_ref !== 'undefined', value: value });
        return value;
      }
      /** Subscribes another callback while the cancelled identity owns the continuation. */
      function continuation(value) {
        record(value);
        return Promise.resolve(value).then(record);
      }
      var completion = pending.then(continuation, continuation);
      __animabotCancelCallSession('cancelled-owner');
      var outer = __animabotRegisterCallSession('outer-owner', {});
      outer.callRuntime = { callId: 'outer-owner' };
      __animabotActivateCall('outer-owner');
      settle('settled');
      completion;
    `, sandbox);
    assert.equal(await result, "settled");
    assert.deepEqual(JSON.parse(vm.runInContext("JSON.stringify(reports)", sandbox)), [
      { callId: "cancelled-owner", hasSession: false, hasRuntime: false, value: "settled" },
      { callId: "cancelled-owner", hasSession: false, hasRuntime: false, value: "settled" },
    ]);
    assert.equal(vm.runInContext("__animabotCurrentCallId", sandbox), "outer-owner");
    assert.equal(vm.runInContext("__animabot_call_runtime_ref === outer.callRuntime", sandbox), true);
  }
});

/** A cancelled continuation cannot restore an outer runtime cancelled during that callback. */
test("cancelled callbacks do not restore an outer session removed during execution", async () => {
  const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
  vm.runInContext(bootstrap, sandbox);
  const result = vm.runInContext(`
    var resolvePending;
    var pending = new Promise(function(resolve) { resolvePending = resolve; });
    __animabotRegisterCallSession('cancelled-owner', {});
    __animabotActivateCall('cancelled-owner');
    var completion = pending.then(function() {
      __animabotCancelCallSession('outer-owner');
      return 'completed';
    });
    __animabotCancelCallSession('cancelled-owner');
    var outer = __animabotRegisterCallSession('outer-owner', {});
    outer.callRuntime = { callId: 'outer-owner' };
    __animabotActivateCall('outer-owner');
    resolvePending();
    completion;
  `, sandbox);
  assert.equal(await result, "completed");
  assert.equal(vm.runInContext("__animabotCurrentCallId", sandbox), "");
  assert.equal(vm.runInContext("typeof __animabot_call_runtime_ref", sandbox), "undefined");
  assert.equal(vm.runInContext("__animabotGetCallState('outer-owner')", sandbox), null);
});

/** Completing one asynchronous hook preserves the context restored by its finalization. */
test("completed callbacks preserve the surviving call context selected by finalization", async () => {
  const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
  vm.runInContext(bootstrap, sandbox);
  const result = vm.runInContext(`
    var outer = __animabotRegisterCallSession('suspended-owner', {});
    outer.callRuntime = { callId: 'suspended-owner' };
    __animabotActivateCall('suspended-owner');
    var hook = __animabotRegisterCallSession('hook', {});
    hook.callRuntime = { callId: 'hook' };
    hook.previousCallId = 'suspended-owner';
    hook.previousCallRuntime = outer.callRuntime;
    __animabotActivateCall('hook');
    Promise.resolve().then(function() {
      __animabotCancelCallSession('hook');
      return 'hook completed';
    });
  `, sandbox);
  assert.equal(await result, "hook completed");
  assert.equal(vm.runInContext("__animabotCurrentCallId", sandbox), "suspended-owner");
  assert.equal(vm.runInContext("__animabot_call_runtime_ref === outer.callRuntime", sandbox), true);
  assert.equal(vm.runInContext("__animabotGetCallState('hook')", sandbox), null);
});

/** Native await must resume under the host request owner while another call remains live. */
test("native await retains the host completion owner across an overlapping hook", async () => {
  for (const rejected of [false, true]) {
    const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
    vm.runInContext(bootstrap, sandbox);
    const bindings = installNativeHostBindings(sandbox);
    let request;
    sandbox.__animabotNativeCallToolStructured = bindings.binding(id => { request = id; });
    vm.runInContext(readFileSync(new URL("../../core/crates/plugin/sdk/src/JsExecutionRuntimeBridge.script.js", import.meta.url), "utf8"), sandbox);
    const result = vm.runInContext(`
      var owner = __animabotRegisterCallSession('host-owner', {});
      owner.callRuntime = { callId: 'host-owner' };
      __animabotActivateCall('host-owner');
      var completion = (async function() {
        var value;
        try { value = await toolCall('echo', {}); }
        catch (error) { value = error.message; }
        return { owner: __animabotCurrentCallId, runtime: __animabot_call_runtime_ref.callId,
          hasState: __animabotGetCallState(__animabotCurrentCallId) === owner, value: value };
      })();
      var hook = __animabotRegisterCallSession('overlapping-hook', {});
      hook.callRuntime = { callId: 'overlapping-hook' };
      __animabotActivateCall('overlapping-hook');
      completion;
    `, sandbox);
    assert.notEqual(request, undefined);
    bindings.settle(request, rejected ? "host failure" : { success: true, data: "host result" }, rejected);
    assert.deepEqual(JSON.parse(JSON.stringify(await result)), {
      owner: "host-owner", runtime: "host-owner", hasState: true, value: rejected ? "host failure" : "host result",
    });
  }
});

/** Restoring a surviving call must read its runtime from the same live registry entry. */
test("retiring nested hooks never restores the runtime of an already retired parent", () => {
  const sandbox = vm.createContext({ /** Receives the active native execution owner. */ __animabotNativeActivateCall() {} });
  vm.runInContext(bootstrap, sandbox);
  const report = vm.runInContext(`
    var outer = __animabotRegisterCallSession('outer', {});
    outer.callRuntime = { callId: 'outer' };
    __animabotActivateCall('outer');
    var parent = __animabotRegisterCallSession('parent-hook', {});
    parent.callRuntime = { callId: 'parent-hook' };
    parent.previousCallId = 'outer'; parent.previousCallRuntime = outer.callRuntime;
    __animabotActivateCall('parent-hook');
    var nested = __animabotRegisterCallSession('nested-hook', {});
    nested.callRuntime = { callId: 'nested-hook' };
    nested.previousCallId = 'parent-hook'; nested.previousCallRuntime = parent.callRuntime;
    __animabotActivateCall('nested-hook');
    __animabotCancelCallSession('parent-hook');
    __animabotCancelCallSession('nested-hook');
    ({ callId: __animabotCurrentCallId, runtime: __animabot_call_runtime_ref.callId });
  `, sandbox);
  assert.deepEqual(structuredClone(report), { callId: "outer", runtime: "outer" });
});
