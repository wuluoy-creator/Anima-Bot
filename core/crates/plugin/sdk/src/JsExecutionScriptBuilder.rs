#[allow(non_snake_case)]
/// Builds the JavaScript prelude exposed to executable tool scripts.
pub fn buildExecutionPreludeSource() -> String {
    r#"
        function __animabotGetActiveCallRuntime() {
            var root = typeof globalThis !== 'undefined'
                ? globalThis
                : (typeof window !== 'undefined' ? window : this);
            var runtime =
                root &&
                root.__animabot_call_runtime_ref &&
                typeof root.__animabot_call_runtime_ref === 'object'
                    ? root.__animabot_call_runtime_ref
                    : __animabot_call_runtime;
            return runtime && typeof runtime === 'object' ? runtime : __animabot_call_runtime;
        }
        function __animabotInvokeCallRuntime(methodName, argsLike) {
            var runtime = __animabotGetActiveCallRuntime();
            var method = runtime ? runtime[methodName] : undefined;
            if (typeof method !== 'function') {
                return undefined;
            }
            return method.apply(runtime, Array.prototype.slice.call(argsLike || []));
        }
        function __animabotInvokeCallRuntimeConsole(methodName, argsLike) {
            var runtime = __animabotGetActiveCallRuntime();
            var runtimeConsole = runtime && runtime.console ? runtime.console : null;
            var method = runtimeConsole ? runtimeConsole[methodName] : undefined;
            if (typeof method !== 'function') {
                return undefined;
            }
            return method.apply(runtimeConsole, Array.prototype.slice.call(argsLike || []));
        }
        var sendIntermediateResult = function() { return __animabotInvokeCallRuntime('sendIntermediateResult', arguments); };
        var emit = function() { return __animabotInvokeCallRuntime('emit', arguments); };
        var delta = function() { return __animabotInvokeCallRuntime('delta', arguments); };
        var log = function() { return __animabotInvokeCallRuntime('log', arguments); };
        var update = function() { return __animabotInvokeCallRuntime('update', arguments); };
        var done = function() { return __animabotInvokeCallRuntime('done', arguments); };
        var complete = function() { return __animabotInvokeCallRuntime('complete', arguments); };
        var getEnv = function() { return __animabotInvokeCallRuntime('getEnv', arguments); };
        var getPluginConfigDir = function() { return __animabotInvokeCallRuntime('getPluginConfigDir', arguments); };
        var getState = function() { return __animabotInvokeCallRuntime('getState', arguments); };
        var getLang = function() { return __animabotInvokeCallRuntime('getLang', arguments); };
        var getCallerName = function() { return __animabotInvokeCallRuntime('getCallerName', arguments); };
        var getChatId = function() { return __animabotInvokeCallRuntime('getChatId', arguments); };
        /** Returns only the opaque execution participant injected by the authenticated native tool context. */
        var getCallerParticipantId = function() { return __animabotInvokeCallRuntime('getCallerParticipantId', arguments); };
        var __handleAsync = function() { return __animabotInvokeCallRuntime('handleAsync', arguments); };
        var console = {
            log: function() { return __animabotInvokeCallRuntimeConsole('log', arguments); },
            info: function() { return __animabotInvokeCallRuntimeConsole('info', arguments); },
            /** Forwards developer diagnostics to the active execution console. */
            debug: function() { return __animabotInvokeCallRuntimeConsole('debug', arguments); },
            /** Preserves the shared V1-V6 depth through the scoped execution console. */
            verbose: function() { return __animabotInvokeCallRuntimeConsole('verbose', arguments); },
            warn: function() { return __animabotInvokeCallRuntimeConsole('warn', arguments); },
            error: function() { return __animabotInvokeCallRuntimeConsole('error', arguments); }
        };
        var reportDetailedError = function() { return __animabotInvokeCallRuntime('reportDetailedError', arguments); };
        var ToolPkg = globalThis.ToolPkg;
        var Tools = globalThis.Tools;
        var Java = globalThis.Java;
        var Android = globalThis.Android;
        var PackageManager = globalThis.PackageManager;
        var ContentProvider = globalThis.ContentProvider;
        var SystemManager = globalThis.SystemManager;
        var DeviceController = globalThis.DeviceController;
        var AnimaBotComposeDslRuntime = globalThis.AnimaBotComposeDslRuntime;
        var CryptoJS = globalThis.CryptoJS;
        var Jimp = globalThis.Jimp;
        var UINode = globalThis.UINode;
        var PluginConfig = globalThis.PluginConfig;
        var RuntimeContext = globalThis.RuntimeContext;
        var withContext = globalThis.withContext;
        var OkHttpClientBuilder = globalThis.OkHttpClientBuilder;
        var OkHttpClient = globalThis.OkHttpClient;
        var RequestBuilder = globalThis.RequestBuilder;
        var OkHttp = globalThis.OkHttp;
        var pako = globalThis.pako;
        var _ = globalThis._;
        var dataUtils = globalThis.dataUtils;
        var toolCall = globalThis.toolCall;
        var getToolCatalog = globalThis.getToolCatalog;
    "#
    .to_string()
}

#[allow(non_snake_case)]
/// Loads the runtime bridge script used by JavaScript execution.
pub fn buildExecutionRuntimeBridgeScript() -> String {
    let script = include_str!("JsExecutionRuntimeBridge.script.js");
    script.to_string()
}
