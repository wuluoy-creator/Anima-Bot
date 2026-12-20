/// Installs the WebView contract selected by the active ToolPkg API version.
function __animabotInstallComposeWebViewCompatibility(runtime) {
  if (!runtime.AnimaBotComposeDslRuntime) return;
  var createContext = runtime.AnimaBotComposeDslRuntime.createContext;
  /// Selects the controller contract when a plugin creates a controller.
  runtime.AnimaBotComposeDslRuntime.createContext = function (options) {
    var bundle = createContext(options);
    ['navigate', 'showToast'].forEach(function (name) {
      var invoke = bundle.ctx[name];
      bundle.ctx[name] = runtime.__animabotToolPkgApi.method()
        .between('1.0.0', '2.0.1', invoke)
        .since('2.0.1', async function () {
          await invoke.apply(this, arguments);
        })
        .build('ComposeContext.' + name);
    });
    bundle.ctx.createWebViewController = runtime.__animabotToolPkgApi.method()
      .between('1.0.0', '2.0.1', /** Creates the historical void controller for this context. */ function (key) {
        return AnimaBotComposeWebView.create(bundle, key, true);
      })
      .since('2.0.1', bundle.ctx.createWebViewController)
      .build('ComposeContext.createWebViewController');
    return bundle;
  };
}
