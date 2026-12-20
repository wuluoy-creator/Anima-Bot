import { compileComposeModule } from "../../plugins/tools/compile_compose_module.mjs";
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { productionBootstrap, bootstrapLibrarySource, prepareTestJavaScript, installTestJavaScriptCompiler } from './fixtures/production_bootstrap.mjs';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { composeStreamFixture } from './support/compose_stream_fixture.mjs';
import { readComposeBuffer } from './support/compose_buffer_fixture.mjs';
import { installNativeHostBindings } from './fixtures/native_host_bindings.mjs';

const ts = createRequire(new URL('../../plugins/packages/buildin/workflow/package.json', import.meta.url))('typescript');

const root = new URL('../../', import.meta.url);
const bridge = 'core/crates/plugin/javascript-bridge/src/javascript/';
const sdk = 'core/crates/plugin/sdk/src/';

/** Reads the production implementation rather than a copied bridge fixture. */
function source(path) { return readFileSync(new URL(path, root), 'utf8'); }

/** Extracts one explicitly delimited Rust raw JavaScript string. */
function embedded(path) {
  const text = source(path);
  const start = text.indexOf('r#"') + 3;
  return text.slice(start, text.indexOf('"#', start));
}

/** Supplies test host operations under the engine's actual binding names. */
function runtime(operations = {}) {
  const calls = [];
  const outputs = new Map();
  const failures = new Map();
  const timers = new Map();
  const context = vm.createContext({ structuredClone });
  const registry = installNativeHostBindings(context);
  const builtins = {
    /** Receives the exact execution owner selected by the production call registry. */
    __animabotNativeActivateCall() { return null; },
    /** Reads the exact trusted library requested by its production accessor. */
    __animabotNativeReadBootstrapLibrary: bootstrapLibrarySource,
    __animabotNativePrepareComposeModule: compileComposeModule,
    __animabotNativePrepareJavaScript: prepareTestJavaScript,
    __animabotNativeHashText(value) { return createHash("sha256").update(value).digest("hex"); },
    /** Records plugin logs as structured host requests. */
    __animabotNativeLog() { return null; },
    /** Records execution diagnostics without changing test output. */
    __animabotNativeLogJsExecutionTrace() { return null; },
    /** Records the structured final result before execution cleanup. */
    __animabotNativeSetCallResult(id, value) { outputs.set(id, value); return null; },
    /** Records the structured failure before execution cleanup. */
    __animabotNativeSetCallError(id, value) { failures.set(id, value); return null; },
    /** Cancels the exact scope owned by the runtime session or timer. */
    __animabotNativeCancelJavaScriptPromises(scope) { registry.cancel(scope); timers.delete(scope); return null; },
    /** Accepts the explicit detached-session lifecycle notification. */
    __animabotNativeNotifyDetachedCall(id) {
      setImmediate(() => context.__animabotFinalizeDetachedCall(id));
      return null;
    },
    ...operations,
  };
  const engine = source(bridge + 'JsEngine.rs');
  const syncBlock = engine.slice(engine.indexOf('let syncNames = ['), engine.indexOf('for name in syncNames'));
  const asyncBlock = engine.slice(engine.indexOf('let asyncNames = ['), engine.indexOf('for name in asyncNames'));
  /** Executes exactly the operation supplied by this test and rejects unconfigured capabilities. */
  function invoke(name, args) {
    calls.push({ name, args });
    assert.equal(typeof builtins[name], 'function', 'Unexpected host operation: ' + name);
    return builtins[name](...args);
  }
  for (const match of syncBlock.matchAll(/"([^"]+)"/g)) {
    const name = match[1];
    context[name] = (...args) => invoke(name, structuredClone(args));
  }
  const asyncNames = new Set([
    ...Array.from(asyncBlock.matchAll(/"([^"]+)"/g), match => match[1]),
    ...Array.from(engine.matchAll(/self\.registerCoreRoute\("([^"]+)"/g), match => match[1]),
  ]);
  for (const name of [...asyncNames, '__animabotNativeCallToolStructured']) {
    context[name] = registry.binding((id, ...args) => {
      Promise.resolve().then(() => invoke(name, args)).then(
        value => registry.settle(id, value, false),
        error => registry.settle(id, String(error.message), true),
      );
    });
  }
  // The engine registers this lifecycle binding separately from syncNames.
  context.__animabotNativeNotifyDetachedCall = builtins.__animabotNativeNotifyDetachedCall;
  context.__animabotNativeCancelJavaScriptPromises = builtins.__animabotNativeCancelJavaScriptPromises;
  context.__animabotNativeScheduleJavaScriptTimer = registry.binding((id, delay) => timers.set(id, delay));
  context.__animabotNativeLoadToolPkgWasm = (...args) => invoke('__animabotNativeLoadToolPkgWasm', args);
  installTestJavaScriptCompiler(context);
  vm.runInContext(productionBootstrap(), context, { filename: 'production-bootstrap.js' });
  /** Opens a real execution session for direct public library calls. */
  function openCall(id = 'owner', version = '2.0.0') {
    context.__animabotRegisterCallSession(id, {
      __animabot_toolpkg_api_version: version, toolPkgId: 'fixture', __animabot_ui_package_name: 'fixture',
    });
    context.__animabotActivateCall(id);
  }
  return { context, calls, outputs, failures, timers, openCall };
}

/** Flushes deterministic Promise turns without advancing any safety timers. */
async function flush() {
  for (let turn = 0; turn < 16; turn++) await Promise.resolve();
  // Native wakes finalize detached sessions after the queued Promise jobs drain.
  await new Promise(setImmediate);
  // Deliver finalization wakes raised while the preceding native wake was dispatched.
  await new Promise(setImmediate);
}

/** Confirms the complete bootstrap no longer installs a native-interface object or callback delegates. */
test('production bootstrap exposes public wrappers without the removed global object', () => {
  const { context } = runtime();
  assert.equal(Object.hasOwn(context, 'NativeInterface'), false);
  for (const name of ['toolCall', 'setTimeout', 'clearTimeout', 'setInterval', 'clearInterval']) {
    assert.equal(typeof context[name], 'function');
  }
  for (const name of ['CryptoJS', 'Jimp', 'pako', 'Java', 'Kotlin', 'ToolPkg']) assert.ok(context[name]);
  assert.equal(typeof context.__animabotV1InternalRuntime.create_session, 'function');
  assert.equal(typeof context.Tools.System.terminal.create, 'function');
  assert.notEqual(context.Tools.System.terminal.create, context.__animabotCanonicalTools.System.terminal.create);
});

/** Confirms crypto and compression preserve application strings and throw actual host failures. */
test('crypto and deflate use direct structured values without error-string guessing', () => {
  const { context, calls } = runtime({
    /** Returns literal application data resembling the retired error-text protocol. */
    __animabotNativeCrypto(algorithm, operation, args) {
      assert.equal(algorithm, 'md5'); assert.equal(operation, 'hash');
      assert.deepEqual([...args], ['input']);
      return '{"nativeError":"literal data"}';
    },
    /** Returns decompressed text without a JSON-result envelope. */
    __animabotNativeDecompress(data, algorithm) {
      assert.equal(data, 'encoded'); assert.equal(algorithm, 'deflate');
      return '{"nativeError":"decompressed text"}';
    },
  });
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  assert.equal(vm.runInContext('CryptoJS.MD5("input").toString()', context), '{"nativeError":"literal data"}');
  assert.equal(vm.runInContext('pako.inflate("encoded", {to:"string"})', context), '{"nativeError":"decompressed text"}');
  assert.equal(calls.filter(call => call.name !== '__animabotNativeReadBootstrapLibrary').length, 2);
  const failed = runtime({
    /** Rejects invalid cryptographic input instead of returning an empty plaintext. */
    __animabotNativeCrypto() { throw new Error('invalid AES key'); },
  }).context;
  assert.throws(() => vm.runInContext('CryptoJS.AES.decrypt("bad", "key").toString()', failed), /invalid AES key/);
});

/** Checks asynchronous image operations retain the session and never publish callback IDs. */
test('Jimp retains its owner while pending and releases all references on success and failure', async () => {
  let finishRead;
  const read = new Promise(resolve => { finishRead = resolve; });
  const { context, calls, openCall } = runtime({
    /** Returns an owned image handle or fails the exact submitted image operation. */
    __animabotNativeImageProcessing(operation, args) {
      if (operation === 'read') { assert.equal(args[0], 'encoded'); return read; }
      throw new Error('image operation rejected');
    },
  });
  openCall();
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  const pending = context.Jimp.read('encoded');
  await flush();
  assert.ok(context.__animabotGetCallState('owner').pendingReferences > 0, 'Pending image work must retain its owner');
  finishRead('image-handle');
  const image = await pending;
  assert.equal(image.id, 'image-handle');
  await flush();
  assert.equal(context.__animabotGetCallState('owner').pendingReferences, 0);
  await assert.rejects(image.crop(0, 0, 10, 10), /image operation rejected/);
  await flush();
  assert.equal(context.__animabotGetCallState('owner').pendingReferences, 0);
  assert.equal(calls.filter(call => call.name === '__animabotNativeImageProcessing')[1].args[1][0], 'image-handle');
  assert.equal(Object.keys(context).some(key => /^_jimp_|^__animabot_compose_webview_/.test(key)), false);
});

/** Confirms resource and WASM wrappers use structured Promise results, including exact host errors. */
test('ToolPkg resources and WASM pass owned arrays and never treat failures as paths', async () => {
  const { context, openCall } = runtime({
    /** Returns an absolute resource path or rejects a missing resource. */
    __animabotNativeReadToolPkgResource(target, key, output, internal) {
      assert.equal(target, 'fixture'); assert.equal(output, ''); assert.equal(internal, false);
      if (key === 'missing') throw new Error('resource is missing');
      return '/runtime/resources/value.bin';
    },
    /** Supplies real fixture bytes through the engine's current realm-owned WASM binding. */
    __animabotNativeLoadToolPkgWasm(target, module) {
      assert.equal(target, 'fixture'); assert.equal(module, 'math');
      context.fixtureBytes = Array.from(readFileSync(new URL('./fixtures/wasm/memory.wasm', import.meta.url)));
      return vm.runInContext('({bytes: Uint8Array.from(fixtureBytes), metadata: {exports: ["echo_i64"]}})', context);
    },
  });
  openCall();
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  assert.equal(await context.ToolPkg.readResource('value'), '/runtime/resources/value.bin');
  await assert.rejects(context.ToolPkg.readResource('missing'), /resource is missing/);
  assert.equal(await context.ToolPkg.wasm.call('math', 'echo_i64', [{type: 'i64', value: '42'}]), '42');
  await flush();
  assert.equal(context.__animabotGetCallState('owner').pendingReferences, 0);
});

/** Registers exact source before entering the production source-ID execution API. */
function executeScript(context, id, params, script, ...options) {
  const sourceId = createHash('sha256').update(script).digest('hex');
  context.__animabotRegisterScriptSource(sourceId, script);
  return context.__animabotExecuteScriptFunction(id, params, sourceId, ...options);
}

/** Runs an actual script through the bootstrap lifecycle and receives its final result as structured data. */
test('script completion uses structured host values with JSON text disabled', async () => {
  const { context, outputs, failures } = runtime();
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  executeScript(context, 'script-owner', {__animabot_toolpkg_api_version: '2.0.0'},
    'exports.run = function() { return { literal: "{\\\"data\\\":1}", nested: {value: 7} }; };', 'run');
  await flush();
  assert.equal(failures.size, 0);
  assert.equal(outputs.get('script-owner').literal, '{"data":1}');
  assert.equal(outputs.get('script-owner').nested.value, 7);
  assert.equal(context.__animabotGetCallState('script-owner'), null);
});

/** Exercises cancellation through the real bootstrap while a new chat waits for shared cleanup. */
test('cancelled tool execution releases a waiting chat initializer without reviving its session', async () => {
  let finishRead, reads = 0;
  const firstRead = new Promise(resolve => { finishRead = resolve; });
  const { context, outputs, failures } = runtime({
    /** Suspends the first storage read and serves the next call on the same retained handle. */
    __animabotNativeCallToolStructured(_type, name, parameters) {
      assert.equal(name, 'storage_request');
      switch (parameters.request.op) {
        case 'open_preferences': return { success: true, data: { op: 'open', handle: 'preferences', path: 'chats.preferences.json' } };
        case 'preferences_data':
          if (++reads === 1) return firstRead;
          return { success: true, data: { op: 'preferences_data', snapshot: { schemaVersion: 1, values: { selection: 'card:role' } } } };
        default: throw new Error('Unexpected preference operation: ' + parameters.request.op);
      }
    },
  });
  vm.runInContext(prepareTestJavaScript(source(sdk + 'js_sdk/storage_runtime.js')), context);
  vm.runInContext(`globalThis.Tools = { Storage: {
    /** Adapts the fixture tool surface to the production structured tool-call transport. */
    request(request) { return toolCall('storage_request', { request: request }); }
  } };`, context);
  const params = { __animabot_toolpkg_api_version: '2.0.0' };
  executeScript(context, 'weather-owner', params, `
    /** Retains the real preferences facade while its first queued read is suspended. */
    exports.run = async function() {
      globalThis.released = 0;
      globalThis.store = await __animabotPreferencesOpen({ path: 'chats.preferences.json' });
      try {
        await store.data();
        throw new Error('Cancelled operation resumed successfully');
      } finally {
        released++;
      }
    };
  `, 'run');
  await flush();
  executeScript(context, 'new-chat-owner', params, `
    /** Reads the binding through the same serialized queue using the new chat's own session. */
    exports.run = async function() {
      const binding = await store.data();
      return { selection: binding.get('selection'), owner: __animabotCurrentCallId };
    };
  `, 'run');
  await flush();
  assert.equal(outputs.size, 0);
  context.__animabotCancelCallSession('weather-owner');
  context.__animabotNativeCancelJavaScriptPromises('weather-owner');
  await flush();
  assert.equal(context.released, 1);
  assert.deepEqual(structuredClone(outputs.get('new-chat-owner')), { selection: 'card:role', owner: 'new-chat-owner' });
  assert.equal(reads, 2);
  assert.equal(outputs.has('weather-owner'), false);
  assert.equal(failures.size, 0);
  assert.equal(context.__animabotGetCallState('weather-owner'), null);
  assert.equal(context.__animabotGetCallState('new-chat-owner'), null);
  finishRead({ success: true, data: { op: 'preferences_data', snapshot: { schemaVersion: 1, values: { selection: 'card:cancelled' } } } });
  await flush();
  assert.equal(context.released, 1);
  assert.equal(outputs.size, 1);
});

/** Checks result conversion failures cannot mark a session completed before reporting the error. */
test('cyclic script results fail explicitly rather than producing replacement data', async () => {
  const { context, outputs, failures } = runtime({
    __animabotNativeSetCallResult(id, value) {
      assert.equal(id, 'cycle-owner');
      assert.equal(value.self, value);
      throw new TypeError('Host result contains a cycle');
    },
  });
  executeScript(context, 'cycle-owner', {__animabot_toolpkg_api_version: '2.0.0'},
    'exports.run = function() { var value = {}; value.self = value; return value; };', 'run');
  await flush();
  assert.equal(outputs.size, 0);
  assert.equal(failures.get('cycle-owner').success, false);
  assert.match(failures.get('cycle-owner').message, /cycle/i);
  assert.equal(context.__animabotGetCallState('cycle-owner'), null);
});

/** Checks Java arguments remain arrays and successful application strings are never decoded as envelopes. */
test('Java wrappers dispatch structured values and do not probe alternative member transports', () => {
  const { context, openCall } = runtime({
    /** Returns the explicit compatibility application-context descriptor. */
    __animabotNativeJavaGetApplicationContext() { return {__javaHandle: 'context', __javaClass: 'android.app.Application'}; },
    /** Preserves literal application text from a Java compatibility method. */
    __animabotNativeJavaCallInstance(handle, method, args) {
      assert.equal(handle, 'context'); assert.equal(method, 'toString'); assert.equal(args.length, 0);
      return '{"success":false,"message":"literal text"}';
    },
    /** Reports a static call failure through the host exception contract. */
    __animabotNativeJavaCallStatic(_class, _method, args) {
      assert.equal(Array.isArray(args), true); throw new Error('static call is unsupported');
    },
  });
  openCall('java-owner');
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  assert.equal(vm.runInContext('Java.getApplicationContext().toString()', context), '{"success":false,"message":"literal text"}');
  assert.throws(() => vm.runInContext('Java.callStatic("Example", "run", {value:7})', context), /static call is unsupported/);
});

/** Checks the controller signatures on both sides of the API 2.0.1 boundary. */
test('Compose WebView and file picker have no callback-ID or JSON-text bridge', async () => {
  const commands = [];
  const { context, calls, openCall } = runtime({
    /** Accepts a structured suspended command through the host Promise ABI. */
    __animabotNativeComposeWebViewControllerCommandSuspend(payload) {
      assert.equal(payload.key, 'web');
      commands.push(payload.command);
      if (payload.command === 'getState') return {success: true, data: {title: 'current'}};
      if (payload.command === 'reload') return {success: false, message: 'Host refused reload'};
      return {success: true, data: '{"literal":true}'};
    },
    /** Returns the file-picker's ordinary structured data contract. */
    __animabotNativeComposeFilePickerCommand(payload) {
      assert.equal(payload.executionContextKey, 'ui-owner');
      assert.equal(payload.routeInstanceId, 'route');
      assert.deepEqual(JSON.parse(JSON.stringify(payload.options)), {picker: 'document', allowedMimeTypes: ['image/png']});
      return {cancelled: false, files: [{path:'/picked/value'}]};
    },
    /** Receives UTF-8 exports as structured data through the same scoped host Promise ABI. */
    __animabotNativeComposeFileSaveCommand(payload) {
      assert.equal(payload.executionContextKey, 'ui-owner');
      assert.equal(payload.routeInstanceId, 'route');
      assert.deepEqual(JSON.parse(JSON.stringify(payload.options)), { suggestedName: '角色.json', content: '{"name":"角色"}', mimeType: 'application/json', extensions: ['json'] });
      return { cancelled: false, path: '/selected/角色.json' };
    },
  });
  openCall('owner', '2.0.1');
  const compose = context.AnimaBotComposeDslRuntime.createContext({routeInstanceId:'route', executionContextKey:'ui-owner'}).ctx;
  const web = compose.createWebViewController('web');
  await assert.rejects(compose.navigate(''), /route is required/);
  assert.equal(await compose.navigate('settings'), undefined);
  await assert.rejects(web.loadUrl(''), /requires a non-empty url/);
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  assert.equal(web.toJSON().onStateSnapshot, undefined);
  assert.equal((await web.getState()).title, 'current');
  await web.loadUrl('https://example.test');
  assert.equal(await web.evaluateJavascript('1'), '{"literal":true}');
  assert.deepEqual(commands, ['getState', 'loadUrl', 'evaluateJavascript']);
  await assert.rejects(web.reload(), /Host refused reload/);
  assert.equal(commands.pop(), 'reload');
  assert.equal((await compose.openFilePicker({picker: 'document', allowedMimeTypes: ['image/png']})).files[0].path, '/picked/value');
  assert.equal((await compose.saveFile({ suggestedName: '角色.json', content: '{"name":"角色"}', mimeType: 'application/json', extensions: ['json'] })).path, '/selected/角色.json');
  await flush();
  assert.equal(context.__animabotGetCallState('owner').pendingReferences, 0);
  for (const version of ['2.0.0', '1.0.1', '1.0.0']) {
    openCall(version, version);
    const legacyCompose = context.AnimaBotComposeDslRuntime.createContext({routeInstanceId:'route', executionContextKey:version}).ctx;
    assert.throws(() => legacyCompose.navigate(''), /route is required/);
    const legacy = legacyCompose.createWebViewController('web');
    assert.throws(() => legacy.loadUrl(''), /requires a non-empty url/);
    assert.equal(legacy.getState(), null);
    legacy.toJSON().onStateSnapshot({state: {title: 'published'}});
    assert.equal(legacy.getState().title, 'published');
    assert.equal(legacy.loadUrl('https://example.test'), undefined);
    assert.equal(legacy.reload(), undefined);
    assert.equal(await legacy.evaluateJavascript('1'), '{"literal":true}');
    assert.deepEqual(commands.splice(3), ['loadUrl', 'reload', 'evaluateJavascript']);
  }
  assert.deepEqual(calls.filter(call => call.name === '__animabotNativeLog').map(call => call.args),
    ['2.0.0', '1.0.1', '1.0.0'].map(version => ['error', version, 'Host refused reload']));
  assert.equal(Object.keys(context).some(key => /^__animabot_compose_webview_/.test(key)), false);
});

/** Checks package operations use only their typed host Promise contract rather than trying another entry. */
test('Compose package management uses required host bindings and preserves exact error semantics', async () => {
  const { context, calls, openCall } = runtime({
    /** Reports the package state as a boolean, not a serialized string. */
    __animabotNativeIsPackageImported(packageName) { assert.equal(packageName, 'fixture'); return true; },
    /** Returns literal package-management data without interpreting envelope-looking text. */
    __animabotNativeImportPackage(packageName) { assert.equal(packageName, 'fixture'); return '{"success":false}'; },
    /** Rejects a denied removal through the single required host transport. */
    __animabotNativeRemovePackage() { throw new Error('package removal denied'); },
    /** Rejects a package-list failure rather than producing an empty list. */
    __animabotNativeListImportedPackages() { throw new Error('package enumeration denied'); },
    /** Resolves the identity using typed fields and an exact boolean preference. */
    __animabotNativeResolveToolName(packageName, subpackage, name, preferImported) {
      assert.equal(packageName, 'fixture'); assert.equal(subpackage, '');
      assert.equal(name, 'run'); assert.equal(preferImported, false);
      return 'fixture:run';
    },
  });
  openCall();
  const compose = context.AnimaBotComposeDslRuntime.createContext({packageName:'fixture'}).ctx;
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  assert.equal(await compose.isPackageImported('fixture'), true);
  assert.equal(await compose.importPackage('fixture'), '{"success":false}');
  await assert.rejects(compose.removePackage('fixture'), /package removal denied/);
  await assert.rejects(compose.listImportedPackages(), /package enumeration denied/);
  assert.equal(await compose.resolveToolName({toolName:'run', preferImported:false}), 'fixture:run');
  await flush();
  assert.equal(context.__animabotGetCallState('owner').pendingReferences, 0);
  assert.equal(calls.some(call => call.name === '__animabotNativeCallToolStructured'), false);
});

/** Checks environment values stay literal and environment objects cross the host boundary directly. */
test('Compose environment access uses structured values and propagates write failures', async () => {
  const environment = {};
  const { context, openCall } = runtime({
    /** Receives the explicit owner and original string value. */
    __animabotNativeSetEnv(owner, key, value) {
      assert.equal(owner, 'owner');
      if (key === 'denied') throw new Error('environment write denied');
      environment[key] = value;
    },
    /** Receives the environment object without any JSON text transport. */
    __animabotNativeSetEnvs(owner, values) { assert.equal(owner, 'owner'); Object.assign(environment, values); },
  });
  openCall();
  context.__animabot_call_runtime_ref = {
    /** Preserves the host environment's literal text. */
    getEnv(key) { return environment[key]; },
  };
  const compose = context.AnimaBotComposeDslRuntime.createContext({__animabot_call_runtime: context.__animabot_call_runtime_ref}).ctx;
  vm.runInContext('JSON.parse = JSON.stringify = function() { throw Error("JSON transport used"); };', context);
  await compose.setEnv('literal', '{"success":false,"data":"application text"}');
  assert.equal(compose.getEnv('literal'), '{"success":false,"data":"application text"}');
  await compose.setEnvs({other:'value'});
  assert.equal(compose.getEnv('other'), 'value');
  await assert.rejects(compose.setEnv('denied', 'value'), /environment write denied/);
});

/** Checks CommonJS candidate lookup distinguishes missing and empty resources from real host failures. */
test('module reads preserve empty source and propagate the original resource-owner error', async () => {
  const resources = new Map([
    ['dist/empty.js', ''],
    ['dist/shared.js', 'exports.label = "module value";'],
  ]);
  const successful = runtime({
    /** Implements the selected resource owner's explicit text-or-null contract. */
    __animabotNativeReadToolPkgTextResource(packageName, path) {
      assert.equal(packageName, 'fixture');
      return resources.has(path) ? resources.get(path) : null;
    },
  });
  executeScript(successful.context, 'modules', {
    __animabot_toolpkg_api_version:'2.0.0', toolPkgId:'fixture', __animabot_ui_package_name:'fixture',
    __animabot_script_screen:'dist/main.js',
  }, 'var empty = require("./empty"); var shared = require("./shared"); exports.run = function() { return {empty:empty.missing===undefined, label:shared.label}; };', 'run');
  await flush();
  assert.equal(successful.failures.size, 0);
  assert.equal(successful.outputs.get('modules').empty, true);
  assert.equal(successful.outputs.get('modules').label, 'module value');
  const failed = runtime({
    /** Rejects the real owner failure instead of reporting an absent module or empty source. */
    __animabotNativeReadToolPkgTextResource() { throw new Error('resource owner read denied'); },
  });
  executeScript(failed.context, 'failed-modules', {
    __animabot_toolpkg_api_version:'2.0.0', toolPkgId:'fixture', __animabot_ui_package_name:'fixture',
    __animabot_script_screen:'dist/main.js',
  }, 'var shared = require("./shared"); exports.run = function() { return shared; };', 'run');
  await flush();
  assert.equal(failed.outputs.size, 0);
  assert.match(failed.failures.get('failed-modules').message, /resource owner read denied/);
});

/** Ensures source and artifacts use the same cached compiler boundary without a page-owned parser. */
test('page bootstrap owns no compiler and precompiled factories use shared preparation once', () => {
  let preparations = 0;
  const { context } = runtime({
    /** Uses the production preparation entry for both source and compiled artifacts. */
    __animabotNativePrepareComposeModule(source, identity) { preparations++; return compileComposeModule(source, identity); },
  });
  assert.equal(vm.runInContext('typeof __animabotAcorn + ":" + typeof AnimaBotComposeCompiler', context), 'undefined:undefined');
  const source = '// @animabot-compose-artifact 4\nexports.run = function() { return 7; };';
  const factory = context.__animabotGetFactory('main', 'pkg:artifact', source, true);
  const module = { exports: {} };
  factory(module, module.exports, () => { throw Error('Unexpected require'); }, {});
  assert.equal(module.exports.run(), 7);
  assert.equal(context.__animabotGetFactory('main', 'pkg:artifact', source, true), factory);
  assert.equal(preparations, 1);
  assert.throws(() => context.__animabotGetFactory('main', 'pkg:bad', '// @animabot-compose-artifact 999\n', true), /Unsupported Compose artifact/);
});

for (const [folder, bucket, screen, text, state = {}] of [
  ['voice_call', 'uiRoutes', 'dist/call.ui.js', 'Uses the selected speech recognition and voice settings. Each call window gets its own conversation.'],
  ['voice_call', 'uiRoutes', 'dist/call.ui.js', 'Start call', { callSurface: true }],
  ['ai_chat_presentation', 'toolboxUiModules', 'dist/settings.ui.js', '正在加载对话配置…'],
]) {
  /** Exercises registration and rendering with separate CommonJS modules in the production loader. */
  test(`${folder} registers an isolated default UI entry and renders its first frame ${JSON.stringify(state)}`, async () => {
    const base = new URL(`../../plugins/packages/external/${folder}/`, import.meta.url);
    const manifest = JSON.parse(readFileSync(new URL('manifest.json', base), 'utf8'));
    const resources = new Map();
    /** Transpiles current package sources in memory while preserving their CommonJS boundaries. */
    function resource(modulePath) {
      if (resources.has(modulePath)) return resources.get(modulePath);
      if (!modulePath.startsWith('dist/') || !modulePath.endsWith('.js')) return null;
      const filename = new URL('src/' + modulePath.slice(5, -3) + '.ts', base);
      let input;
      try { input = readFileSync(filename, 'utf8'); }
      catch (error) { if (error.code === 'ENOENT') return null; throw error; }
      const output = ts.transpileModule(input, { fileName: filename.pathname,
        compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
      }).outputText;
      resources.set(modulePath, output);
      return output;
    }
    const params = { __animabot_toolpkg_api_version: '2.0.0', toolPkgId: manifest.toolpkg_id,
      __animabot_ui_package_name: manifest.toolpkg_id, __animabot_script_screen: manifest.main };
    const registration = runtime({
      /** Reads only resources owned by this plugin during actual registration. */
      __animabotNativeReadToolPkgTextResource(owner, modulePath) {
        assert.equal(owner, manifest.toolpkg_id);
        return resource(modulePath);
      },
    });
    executeScript(registration.context, 'register-ui', { ...params, __animabot_registration_mode: true },
      resource(manifest.main), 'registerToolPkg');
    await flush();
    assert.equal(registration.failures.size, 0, JSON.stringify([...registration.failures]));
    const entries = registration.context.__animabotToolPkgRegistrationCapture[bucket].map(JSON.parse);
    assert.equal(entries.length, 1);
    const entry = entries[0];
    assert.equal(entry.screen, screen);
    assert.equal(entry.screenExport, 'default');
    assert.equal(resources.has(screen), false, 'Registration must not execute UI dependencies');

    let stream;
    const rendering = runtime({
      /** Loads the real dependency client and model module for the selected UI resource. */
      __animabotNativeReadToolPkgTextResource(owner, modulePath) {
        assert.equal(owner, manifest.toolpkg_id);
        return resource(modulePath);
      },
      /** Supplies the window capability queried by the launcher effect. */
      __animabotNativeCallToolStructured() { return { supported: true, permissionGranted: true, scope: 'application' }; },
    });
    // The engine installs these structured sinks separately from its ordinary sync bindings.
    rendering.context.__animabotNativeSendStructuredIntermediate = (_id, frame) => {
      const owned = structuredClone(frame, { transfer: [frame.buffer] });
      stream.accept(readComposeBuffer(owned).phase, owned);
    };
    rendering.context.__animabotNativeSetCallStructuredResult = (id, value) => rendering.outputs.set(id, value);
    stream = composeStreamFixture(rendering.context);
    executeScript(rendering.context, 'render-ui', { ...params, __animabot_script_screen: entry.screen, moduleSpec: entry, state },
      resource(entry.screen), '__animabot_render_compose_dsl', true);
    await flush();
    assert.equal(rendering.failures.size, 0, JSON.stringify([...rendering.failures]));
    assert.ok(stream.latest, 'The registered entry must publish a complete frame');
    assert.ok([...stream.nodes.values()].some(node => node.props.text === text));
    if (state.callSurface) {
      const stage = [...stream.nodes.values()].find(node => node.nodeType === 'MediaStage');
      assert.ok(stage, 'The floating call must publish its media surface');
      assert.equal(stage.props.imageUri.__composeUndefined, true);
      assert.equal(stage.props.activeParticipantId.__composeUndefined, true);
    }
    assert.equal(rendering.context.__animabot_compose_entry.__animabot_toolpkg_export_name, 'default');
  });
}
