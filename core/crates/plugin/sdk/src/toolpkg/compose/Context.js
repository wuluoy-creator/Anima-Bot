/// Creates one context with stores and services owned by its exact session.
var AnimaBotComposeDslRuntime = function () {
  function createContext(runtimeOptions) {
    var options = runtimeOptions && typeof runtimeOptions === 'object' ? runtimeOptions : {};
    var runtime = {
      profileStages: options.__animabot_profile_compose_stages === true,
      stateStore: AnimaBotComposeHost.copy(options.state),
      memoStore: AnimaBotComposeHost.copy(options.memo),
      moduleSpec: options.moduleSpec && typeof options.moduleSpec === 'object' ? options.moduleSpec : {},
      packageName: String(options.packageName || options.__animabot_ui_package_name || ''),
      toolPkgId: String(options.toolPkgId || options.__animabot_ui_toolpkg_id || ''),
      uiModuleId: String(options.uiModuleId || options.__animabot_ui_module_id || ''),
      routeInstanceId: String(options.routeInstanceId || options.__animabot_route_instance_id || ''),
      executionContextKey: String(options.executionContextKey || options.__animabot_compose_execution_context_key || ''),
      callRuntime: options.__animabot_call_runtime && typeof options.__animabot_call_runtime === 'object' ? options.__animabot_call_runtime : null,
      webViewControllers: new Map(),
      navigationCommands: [],
      stateObservers: new Map(),
      activeCommands: 0,
      stateChangeListeners: [],
      stateChangeScheduled: false,
      stateDirty: false,
      pendingStateChangePromise: null
    };
    runtime.actions = AnimaBotComposeActions.create();
    var state = AnimaBotComposeState.create(runtime);
    var theme = AnimaBotComposeTheme.create(runtime, options);
    var ctx = Object.assign({}, state.api, AnimaBotComposeHost.create(runtime), {
      Theme: theme.api,
      MaterialTheme: theme.material,
      createWebViewController: function (key) {
        return AnimaBotComposeWebView.create(runtime, key);
      },
      /// Generates the visible item window on the original session context.
      lazyItems: function (options, itemBuilder) {
        return AnimaBotComposeLazy.items(ctx, options, itemBuilder);
      },
      h: function (type, props, children) {
        return AnimaBotComposeNodes.build(runtime, type, props, children);
      },
      Modifier: AnimaBotComposeNodes.modifier([]),
      UI: AnimaBotComposeNodes.registry(runtime)
    });
    runtime.updateRuntimeOptions = function (next) {
      if (!next || typeof next !== 'object') return;
      if (next.__animabot_update_inputs === true) {
        var input = AnimaBotComposeHost.copy(next.__animabot_input_state);
        Object.keys(input).forEach(
        /// Publishes host writes through the same dependency index as useState setters.
        function (key) {
          runtime.stateStore[key] = input[key];
          AnimaBotComposeReactive.stateChanged(runtime.ctx, key);
        });
      }
      if (next.theme !== undefined && theme.update(next.theme)) AnimaBotComposeReactive.invalidateRoot(ctx);
      if (next.__animabot_call_runtime) runtime.callRuntime = next.__animabot_call_runtime;
    };
    runtime.ctx = ctx;
    AnimaBotComposeReactive.attach(ctx, /** Releases the page listener with its composition. */ function () {
      runtime.stateObservers.forEach(/** Releases each call-owned listener on page disposal. */ function (observer) { observer.stop(); });
      runtime.stateObservers.clear();
    });
    runtime.composition = AnimaBotComposeComposition.create(runtime);
    /// Transfers each navigation request to exactly one render response.
    runtime.takeNavigationCommands = function () {
      return runtime.navigationCommands.splice(0);
    };
    runtime.invokeAction = function (actionId, payload) {
      return runtime.actions.invoke(actionId, payload);
    };
    runtime.notifyStateChanged = state.notify;
    runtime.subscribeStateChange = state.subscribe;
    runtime.flushStateChanges = state.flush;
    runtime.setCallRuntime = function (callRuntime) {
      runtime.callRuntime = callRuntime;
    };
    return runtime;
  }
  return {
    createContext: createContext
  };
}();
