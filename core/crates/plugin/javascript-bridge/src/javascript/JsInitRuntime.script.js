(function() {
    var root = typeof globalThis !== 'undefined'
        ? globalThis
        : (typeof window !== 'undefined' ? window : this);
    var windowRef = typeof window !== 'undefined' ? window : root;

    function expose(name, value) {
        var key = name == null ? '' : String(name).trim();
        if (!key || value === undefined) {
            return;
        }
        root[key] = value;
        windowRef[key] = value;
    }

    expose('__animabotExpose', expose);
    root.window = windowRef;

    /** Implements standard cancellation consistently in every plugin runtime. */
    class AbortSignal {
        /** Creates an initially active cancellation signal. */
        constructor() { this.aborted = false; this.reason = undefined; this.listeners = new Set(); }
        /** Registers a listener for the standard abort event. */
        addEventListener(type, listener) { if (type === 'abort') this.listeners.add(listener); }
        /** Removes an abort listener by identity. */
        removeEventListener(type, listener) { if (type === 'abort') this.listeners.delete(listener); }
        /** Throws the exact abort reason after cancellation. */
        throwIfAborted() { if (this.aborted) throw this.reason; }
    }
    /** Owns a standard AbortSignal independently of platform APIs. */
    class AbortController {
        /** Creates one signal for this controller. */
        constructor() { this.signal = new AbortSignal(); }
        /** Publishes cancellation once to all currently registered listeners. */
        abort(reason) {
            if (this.signal.aborted) return;
            if (reason === undefined) { reason = new Error('The operation was aborted'); reason.name = 'AbortError'; }
            this.signal.aborted = true;
            this.signal.reason = reason;
            var event = { type: 'abort', target: this.signal };
            this.signal.listeners.forEach(/** Delivers the standard abort event. */ function(listener) { listener(event); });
            this.signal.listeners.clear();
        }
    }
    expose('AbortController', AbortController);

    function ensureCallRegistry() {
        var registry = root.__animabotExecutionCallRegistry;
        if (!registry || typeof registry !== 'object') {
            registry = {};
            root.__animabotExecutionCallRegistry = registry;
        }
        return registry;
    }

    function normalizeCallId(callId) {
        return callId == null ? '' : String(callId).trim();
    }

    function getCallState(callId) {
        var resolvedCallId = normalizeCallId(callId);
        if (!resolvedCallId) {
            return null;
        }
        return ensureCallRegistry()[resolvedCallId] || null;
    }

    /** Returns an id only while its session still exists, so a finished call is never restored. */
    function liveCallId(callId) {
        var resolvedCallId = normalizeCallId(callId);
        return resolvedCallId && getCallState(resolvedCallId) ? resolvedCallId : '';
    }

    /** Restores identity and runtime together from the exact live registry entry. */
    function restoreCallContext(callId) {
        var state = getCallState(callId);
        if (state && !state.completed) {
            root.__animabotCurrentCallId = state.callId;
            root.__animabot_call_runtime_ref = state.callRuntime;
        } else {
            root.__animabotCurrentCallId = '';
            delete root.__animabot_call_runtime_ref;
        }
    }

    var callActivationSequence = 0;

    /** Advances the ordering that selects the most recently activated live call. */
    function nextCallActivation() {
        callActivationSequence += 1;
        return callActivationSequence;
    }

    /** Picks the newest call that can still own JavaScript work besides the excluded one. */
    function mostRecentLiveCallId(excludeCallId) {
        var registry = ensureCallRegistry();
        var excluded = normalizeCallId(excludeCallId);
        var selected = '';
        var selectedAt = -1;
        Object.keys(registry).forEach(function(callId) {
            var state = registry[callId];
            if (!state || state.completed || callId === excluded) return;
            var activatedAt = Number(state.activatedAt || 0);
            if (activatedAt >= selectedAt) {
                selectedAt = activatedAt;
                selected = callId;
            }
        });
        return selected;
    }

    /** Restores a live call, preferring the supplied id before the newest active call. */
    function restoreLiveCallId(preferredCallId, excludeCallId) {
        var preferred = liveCallId(preferredCallId);
        if (preferred) return preferred;
        return mostRecentLiveCallId(excludeCallId);
    }

    // These exact fields belong to the call runtime, never to a tool's business input.
    var runtimeParameterNames = new Set([
        '__animabot_environment_owner', '__animabot_package_lang', '__animabot_package_state',
        '__animabot_package_caller_name', '__animabot_package_chat_id',
        '__animabot_package_caller_participant_id', '__animabot_package_caller_owner',
        '__animabot_package_name', '__animabot_package_api_version',
        '__animabot_toolpkg_runtime_kind', '__animabot_toolpkg_api_version',
        '__animabot_execution_context_key', '__animabot_toolpkg_subpackage_id',
        '__animabot_ui_package_name', '__animabot_script_screen',
        '__animabot_inline_function_name', '__animabot_inline_function_source',
        '__animabot_registration_mode', '__animabot_registration_config_scope',
        '__animabot_registration_environment_names', '__animabot_plugin_id', '__animabot_ipc_trace_id'
    ]);

    /** Detaches temporary host fields before any package module or business handler executes. */
    function registerCallSession(callId, params, toolPkgContext) {
        var resolvedCallId = normalizeCallId(callId);
        if (!resolvedCallId) {
            throw new Error('callId is required');
        }
        var registry = ensureCallRegistry();
        var state = registry[resolvedCallId];
        var callState = state && typeof state === 'object' ? state : {};
        callState.callId = resolvedCallId;
        callState.activatedAt = nextCallActivation();
        var input = params && typeof params === 'object' ? params : {};
        callState.params = {};
        callState.arguments = {};
        Object.keys(input).forEach(/** Separates exact runtime names while preserving declared hook identity fields. */ function(key) {
            var packageIdentity = key === 'toolPkgId' || key === 'containerPackageName';
            var runtimeParameter = runtimeParameterNames.has(key);
            if (runtimeParameter || packageIdentity) callState.params[key] = input[key];
            if (!runtimeParameter && !(packageIdentity && input.__animabot_toolpkg_runtime_kind === 'sandbox')) {
                Object.defineProperty(callState.arguments, key, { value: input[key], enumerable: true, configurable: true, writable: true });
            }
        });
        callState.toolPkgContext = toolPkgContext ? Object.freeze(toolPkgContext) : null;
        callState.completed = false;
        callState.resultCompleted = false;
        callState.detached = false;
        callState.detachedCleanup = null;
        callState.cleanupCallbacks = new Set();
        callState.pendingReferences = 0;
        callState.lastExecStage = '';
        callState.lastExecFunction = '';
        callState.lastModulePath = '';
        callState.lastRequireRequest = '';
        callState.lastRequireFrom = '';
        callState.lastRequireResolved = '';
        callState.timerIds = {};
        callState.previousCallId = '';
        callState.previousCallRuntime = null;
        registry[resolvedCallId] = callState;
        return callState;
    }

    function registerCallTimer(callId, timerId) {
        var callState = getCallState(callId);
        if (!callState) {
            return;
        }
        if (!callState.timerIds || typeof callState.timerIds !== 'object') {
            callState.timerIds = {};
        }
        callState.timerIds[String(timerId)] = true;
        callState.pendingReferences += 1;
    }

    function unregisterCallTimer(callId, timerId) {
        var callState = getCallState(callId);
        if (!callState || !callState.timerIds || typeof callState.timerIds !== 'object') {
            return;
        }
        var key = String(timerId);
        if (!callState.timerIds[key]) return;
        delete callState.timerIds[key];
        releaseCallReference(callId);
    }

    function retainCallReference(callId) {
        var callState = getCallState(callId);
        if (callState) callState.pendingReferences = Number(callState.pendingReferences || 0) + 1;
    }

    function releaseCallReference(callId) {
        var callState = getCallState(callId);
        if (!callState) return;
        callState.pendingReferences = Math.max(0, Number(callState.pendingReferences || 0) - 1);
        if (callState.detached && callState.pendingReferences === 0) {
            root.__animabotNotifyDetachedCall(callId);
        }
    }

    /** Finalizes one detached call after its queued JavaScript jobs are delivered. */
    function finalizeDetachedCall(callId) {
        var callState = getCallState(callId);
        if (!callState || !callState.detached || Number(callState.pendingReferences || 0) > 0) {
            return false;
        }
        if (typeof callState.detachedCleanup === 'function') {
            try {
                callState.detachedCleanup();
            } catch (_cleanupError) {
            }
            callState.detachedCleanup = null;
        }
        cleanupCallSession(callId);
        return true;
    }

    /** Returns the structured registration capture required by the runtime lifecycle contract. */
    function readRegistrationCapture() {
        return root.__animabotToolPkgRegistrationCapture;
    }

    function detachedCallIds() {
        var registry = ensureCallRegistry();
        var result = [];
        Object.keys(registry).forEach(function(callId) {
            var state = registry[callId];
            if (state && state.detached && Number(state.pendingReferences || 0) > 0) result.push(callId);
        });
        return result;
    }

    function activateCall(callId) {
        var state = getCallState(callId);
        if (!state || state.completed) {
            nextCallActivation();
            root.__animabotCurrentCallId = callId;
            root.__animabotNativeActivateCall(callId, true);
            delete root.__animabot_call_runtime_ref;
            return false;
        }
        state.activatedAt = nextCallActivation();
        root.__animabotCurrentCallId = callId;
        root.__animabot_call_runtime_ref = state.callRuntime;
        return true;
    }

    // Explicit Promise continuations (including lowered async functions) belong to
    // their subscribing call, not to the call which happens to resolve a shared Promise.
    var activeCallId = root.__animabotCurrentCallId;
    Object.defineProperty(root, '__animabotCurrentCallId', {
        configurable: true,
        /** Returns the currently executing call identity. */
        get: function() { return activeCallId; },
        /** Selects the exact native execution owner whenever JavaScript changes context. */
        set: function(callId) {
            activeCallId = callId;
            root.__animabotNativeActivateCall(callId == null ? '' : String(callId), false);
        }
    });

    var originalThen = Promise.prototype.then;
    /** Internal timer reactions already retain their owner through the timer registration. */
    expose('__animabotThenUntracked', function(promise, fulfilled, rejected) {
        return originalThen.call(promise, fulfilled, rejected);
    });
    /** Retains each subscribed reaction until delivery under its exact execution owner. */
    Promise.prototype.then = function(onFulfilled, onRejected) {
        var ownerCallId = normalizeCallId(root.__animabotCurrentCallId);
        if (!ownerCallId) {
            return originalThen.call(this, onFulfilled, onRejected);
        }
        retainCallReference(ownerCallId);
        var retained = true;
        /** Releases this subscription once, including rejected and invalid-receiver paths. */
        function releaseSubscription() {
            if (!retained) return;
            retained = false;
            releaseCallReference(ownerCallId);
        }
        /** Preserves normal Promise forwarding while restoring the subscribing call's identity. */
        function bindContinuation(handler, rejected) {
            /** Isolates cancelled callbacks and releases their pending reaction ownership. */
            return function(value) {
                try {
                    if (typeof handler !== 'function') {
                        if (rejected) throw value;
                        return value;
                    }
                    var ownerState = getCallState(ownerCallId);
                    var previousCallId = normalizeCallId(root.__animabotCurrentCallId);
                    if (!ownerState) {
                        var cancelledActivation = callActivationSequence;
                        try {
                            root.__animabotCurrentCallId = ownerCallId;
                            root.__animabotNativeActivateCall(ownerCallId, true);
                            delete root.__animabot_call_runtime_ref;
                            return handler(value);
                        } finally {
                            if (normalizeCallId(root.__animabotCurrentCallId) === ownerCallId &&
                                callActivationSequence === cancelledActivation) {
                                restoreCallContext(previousCallId);
                            }
                        }
                    }
                    ownerState.activatedAt = nextCallActivation();
                    var continuationActivation = ownerState.activatedAt;
                    root.__animabotCurrentCallId = ownerCallId;
                    root.__animabot_call_runtime_ref = ownerState.callRuntime;
                    try { return handler(value); }
                    finally {
                        // Preserve explicit host-completion handoffs and never restore a retired call.
                        if (normalizeCallId(root.__animabotCurrentCallId) === ownerCallId &&
                            ownerState.activatedAt === continuationActivation) {
                            restoreCallContext(restoreLiveCallId(previousCallId, ownerCallId));
                        }
                    }
                } finally {
                    releaseSubscription();
                }
            };
        }
        try {
            return originalThen.call(this, bindContinuation(onFulfilled, false), bindContinuation(onRejected, true));
        } catch (error) {
            releaseSubscription();
            throw error;
        }
    };

    /** Activates one detached call before its queued JavaScript jobs are resumed. */
    function prepareDetachedCall(callId) {
        var state = getCallState(callId);
        if (!state || state.completed || !state.detached || Number(state.pendingReferences || 0) <= 0) {
            return false;
        }
        return activateCall(callId);
    }

    /** Cancels every timer owned by the session through the host Promise bridge. */
    function clearCallTimers(callState) {
        if (!callState || !callState.timerIds || typeof callState.timerIds !== 'object') {
            return;
        }
        var timerIds = Object.keys(callState.timerIds);
        for (var index = 0; index < timerIds.length; index += 1) {
            root.clearTimeout(timerIds[index]);
        }
        callState.timerIds = {};
    }

    /** Releases subscriptions under their exact owner and restores any surviving caller. */
    function cleanupCallSession(callId) {
        var resolvedCallId = normalizeCallId(callId);
        if (!resolvedCallId) {
            return;
        }
        var registry = ensureCallRegistry();
        var callState = registry[resolvedCallId];
        if (!callState) return;
        var previousCallId = normalizeCallId(root.__animabotCurrentCallId);
        var restoreCallId = previousCallId === resolvedCallId ? callState.previousCallId : previousCallId;
        root.__animabotCurrentCallId = resolvedCallId;
        root.__animabot_call_runtime_ref = callState.callRuntime;
        try {
            callState.cleanupCallbacks.forEach(/** Releases subscriptions owned by this exact call. */ function(cleanup) { cleanup(); });
            callState.cleanupCallbacks.clear();
        } finally {
            try {
                clearCallTimers(callState);
            } finally {
                delete registry[resolvedCallId];
                if (normalizeCallId(root.__animabotCurrentCallId) === resolvedCallId) {
                    restoreCallContext(restoreLiveCallId(restoreCallId, resolvedCallId));
                }
            }
        }
    }

    /** Cancels one call and restores identity and runtime from the same surviving session. */
    function cancelCallSession(callId) {
        var resolvedCallId = normalizeCallId(callId);
        if (!resolvedCallId) {
            return;
        }
        var callState = getCallState(resolvedCallId);
        if (!callState) {
            return;
        }
        callState.completed = true;
        cleanupCallSession(resolvedCallId);
    }

    function buildRuntimeContext(callId) {
        var callState = getCallState(callId);
        var mapping = [
            ['lastExecStage', 'stage'],
            ['lastExecFunction', 'function'],
            ['lastModulePath', 'module'],
            ['lastRequireRequest', 'require'],
            ['lastRequireFrom', 'from'],
            ['lastRequireResolved', 'resolved']
        ];
        var parts = [];
        for (var i = 0; i < mapping.length; i += 1) {
            var key = mapping[i][0];
            var label = mapping[i][1];
            var value = callState ? callState[key] : undefined;
            if (value != null && String(value).trim().length > 0) {
                parts.push(label + '=' + String(value));
            }
        }
        return parts.join(', ');
    }

    expose('__animabotGetCallState', getCallState);
    expose('__animabotRegisterCallSession', registerCallSession);
    expose('__animabotRegisterCallTimer', registerCallTimer);
    expose('__animabotUnregisterCallTimer', unregisterCallTimer);
    expose('__animabotRetainCallReference', retainCallReference);
    expose('__animabotReleaseCallReference', releaseCallReference);
    expose('__animabotGetDetachedCallIds', detachedCallIds);
    expose('__animabotReadRegistrationCapture', readRegistrationCapture);
    expose('__animabotActivateCall', activateCall);
    expose('__animabotPrepareDetachedCall', prepareDetachedCall);
    expose('__animabotFinalizeDetachedCall', finalizeDetachedCall);
    /** Forwards the detached-call notification through its mandatory structured host binding. */
    expose('__animabotNotifyDetachedCall', function(callId) {
        root.__animabotNativeNotifyDetachedCall(normalizeCallId(callId));
    });
    expose('__animabotCleanupCallSession', cleanupCallSession);
    expose('__animabotCancelCallSession', cancelCallSession);
    expose('__animabotRestoreLiveCallId', restoreLiveCallId);
    expose('__animabotRestoreCallContext', restoreCallContext);
    expose('__animabotBuildRuntimeContext', buildRuntimeContext);

    expose('__animabotGetActiveModuleExports', function() {
        return root.__animabotActiveModule ? root.__animabotActiveModule.exports : null;
    });
})();
