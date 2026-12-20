import assert from 'node:assert/strict';
import vm from 'node:vm';
import test from 'node:test';
import { readSdkScript } from '../../plugins/tools/compose_scripts.mjs';

/** Evaluates the actual public registration boundary with a known owning package. */
function runtime() {
  const context = vm.createContext({
    __animabotCurrentCallId: 'registration',
    __animabotGetCallState: () => ({ params: {
      toolPkgId: 'com.animabot.review', __animabot_toolpkg_api_version: '2.0.0',
    } }),
    __animabotExpose(name, value) { context[name] = value; },
  });
  vm.runInContext(readSdkScript('ToolPkgApiRuntimeScript.rs'), context);
  vm.runInContext(readSdkScript('ToolPkgRegistrationBridge.rs')
    .replace('__ANIMABOT_TOOLPKG_REGISTRATION_ONLY__', 'true'), context);
  return context;
}

for (const surface of ['chat_message_after', 'workspace', 'workspace_home']) {
  test(`${surface} preserves registered routes and opaque plugin input`, () => {
    const context = runtime();
    vm.runInContext(`
      ToolPkg.registerUiRoute({ id: 'review', route: 'toolpkg:com.animabot.review:ui:review',
        screen: 'dist/review.ui.js', runtime: 'compose_dsl' });
      ToolPkg.registerNavigationEntry({ id: 'entry', surface: '${surface}',
        route: 'toolpkg:com.animabot.review:ui:review', params: { mode: 'opaque', count: 3 } });
    `, context);
    const [entry] = context.__animabotToolPkgRegistrationCapture.navigationEntries.map(JSON.parse);
    assert.equal(entry.surface, surface);
    assert.equal(entry.route, 'toolpkg:com.animabot.review:ui:review');
    assert.deepEqual(entry.params, { mode: 'opaque', count: 3 });
  });

  test(`${surface} rejects missing, foreign, unregistered and duplicate routes`, () => {
    for (const [setup, route, error] of [
      ['', 'undefined', /route is required/],
      ['', "'toolpkg:other:ui:review'", /must belong to this package/],
      ['', "'toolpkg:com.animabot.review:ui:review'", /not registered/],
      [`for (let i = 0; i < 2; i++) ToolPkg.registerUiRoute({ id: 'review',
        route: 'toolpkg:com.animabot.review:ui:review', screen: 'screen.ui.js' });`,
        "'toolpkg:com.animabot.review:ui:review'", /duplicated/],
    ]) {
      const context = runtime();
      vm.runInContext(setup, context);
      assert.throws(() => vm.runInContext(`ToolPkg.registerNavigationEntry({
        id: 'entry', surface: '${surface}', route: ${route} });`, context), error);
      assert.equal(context.__animabotToolPkgRegistrationCapture.navigationEntries.length, 0);
    }
  });

  test(`${surface} rejects native action callbacks and non-Compose routes`, () => {
    const context = runtime();
    assert.throws(() => vm.runInContext(`ToolPkg.registerNavigationEntry({
      id: 'entry', surface: '${surface}', action: () => {} });`, context), /action is unsupported/);
    vm.runInContext(`ToolPkg.registerUiRoute({ id: 'review',
      route: 'toolpkg:com.animabot.review:ui:review', screen: 'screen.ui.js', runtime: 'other' });`, context);
    assert.throws(() => vm.runInContext(`ToolPkg.registerNavigationEntry({
      id: 'entry', surface: '${surface}', route: 'toolpkg:com.animabot.review:ui:review' });`, context), /must use compose_dsl/);
  });
}

test('surface names are exact and JSON input is validated before capture', () => {
  const context = runtime();
  for (const surface of ['chat_message_after ', 'Chat_Message_After', ' workspace']) {
    assert.throws(() => vm.runInContext(`ToolPkg.registerNavigationEntry({
      id: 'entry', surface: '${surface}' });`, context), /surface is unsupported/);
  }
  vm.runInContext(`ToolPkg.registerUiRoute({ id: 'review',
    route: 'toolpkg:com.animabot.review:ui:review', screen: 'screen.ui.js' });`, context);
  assert.throws(() => vm.runInContext(`ToolPkg.registerNavigationEntry({
    id: 'entry', surface: 'chat_message_after',
    route: 'toolpkg:com.animabot.review:ui:review', params: { bad: Infinity } });`, context), /finite JSON numbers/);
});
