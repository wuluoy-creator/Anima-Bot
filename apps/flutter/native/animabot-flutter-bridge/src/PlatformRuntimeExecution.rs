//! Native lifecycle and owner-event execution through the runtime's scheduler.

use std::future::Future;
use std::sync::mpsc;

use animabot_link::CoreLinkError;

use crate::AnimaBotFlutterBridge;

impl AnimaBotFlutterBridge {
    /// Stops native peer services before Core destruction.
    pub(crate) fn stopPeerServices(&self) {
        if let Ok(application) = self.coreApplication.lock() {
            if let Some(application) = application.as_ref() {
                if let Ok(services) = application.nodeServices() {
                    if let Err(error) = self
                        .runHostRuntimeAsyncTask("animabot-flutter-node-stop", move || async move {
                            services.peers().stop().await
                        })
                    {
                        animabot_util::AppLogger::AppLogger::e("AnimaBotFlutterBridge", &error);
                    }
                }
            }
        }
    }

    /// Executes a prepared shared task on this runtime's required scheduler host.
    pub(crate) fn runHostRuntimeAsyncTask<T, F>(
        &self,
        name: &'static str,
        task: impl FnOnce() -> F + Send + 'static,
    ) -> Result<T, String>
    where
        T: Send + 'static,
        F: Future<Output = T> + 'static,
    {
        let (sender, receiver) = mpsc::channel();
        self.taskScheduler
            .scheduleHostRuntimeAsyncTask(
                name,
                Box::new(move || {
                    Box::pin(async move {
                        use futures_util::FutureExt as _;
                        let outcome = std::panic::AssertUnwindSafe(task()).catch_unwind().await;
                        let result = outcome.map_err(|payload| {
                            format!(
                                "FATAL_CORE_PANIC: {}",
                                crate::BridgeExports::panic_payload_message(payload.as_ref())
                            )
                        });
                        let _ = sender.send(result);
                    })
                }),
            )
            .map_err(|error| error.to_string())?;
        receiver
            .recv()
            .map_err(|error| format!("Runtime task result channel closed: {error}"))?
    }

    /// Executes owner event ingress on the runtime's scheduler for C/JNI callers.
    pub(crate) fn emitRuntimeEvent(&self, encoded: &str) -> String {
        let result =
            crate::PlatformRuntimeFactory::runtimeEventRequest(encoded).and_then(|request| {
                let task = self.prepareCall(request);
                self.runHostRuntimeAsyncTask("animabot-flutter-runtime-event", move || task.execute())
                    .map_err(CoreLinkError::internal)?
                    .result
            });
        crate::PlatformRuntimeFactory::runtimeEventResponse(result)
    }
}
