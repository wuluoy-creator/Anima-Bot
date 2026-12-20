use animabot_host_api::HostResult;
use std::sync::Arc;

/// Publishes session changes while delegating terminal work to the supplied host.
#[derive(Clone)]
pub(crate) struct RuntimeSessionPublishingTerminalHost {
    inner: Arc<dyn animabot_host_api::TerminalHost>,
}

impl RuntimeSessionPublishingTerminalHost {
    /// Creates a terminal host wrapper that publishes runtime session snapshots.
    pub(crate) fn new(inner: Arc<dyn animabot_host_api::TerminalHost>) -> Self {
        Self { inner }
    }

    /// Publishes the current terminal session snapshot through RuntimeTerminalService.
    fn publish_sessions(&self) -> animabot_host_api::HostResult<()> {
        crate::services::publish_terminal_sessions_for_host(self.inner.as_ref())
            .map(|_| ())
            .map_err(animabot_host_api::HostError::new)
    }
}

impl animabot_host_api::TerminalHost for RuntimeSessionPublishingTerminalHost {
    /// Publishes fresh interactive and command processes without shell bootstrap commands.
    fn openTerminalSession(&self, request: &animabot_host_api::TerminalSessionRequest) -> HostResult<animabot_host_api::TerminalSessionInfo> {
        let session = self.inner.openTerminalSession(request)?;
        if let Some(command) = &request.command {
            super::RuntimeTerminalService::register_terminal_command_output(&session.sessionId, command);
        }
        self.publish_sessions()?;
        Ok(session)
    }
    /// Forwards the platform-owned editing schema.
    fn terminalProfileSupport(
        &self,
    ) -> animabot_host_api::HostResult<Vec<animabot_host_api::TerminalProfileSupport>> {
        self.inner.terminalProfileSupport()
    }
    /// Reads the Core-local profile registry.
    fn terminalProfileSettings(
        &self,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalProfileSettings> {
        self.inner.terminalProfileSettings()
    }
    /// Persists profiles without altering running sessions.
    fn saveTerminalProfileSettings(
        &self,
        settings: animabot_host_api::TerminalProfileSettings,
    ) -> animabot_host_api::HostResult<()> {
        self.inner.saveTerminalProfileSettings(settings)
    }
    /// Forwards exact host launch configuration without introducing another implementation.
    fn configuredTerminal(
        &self,
        profile: &animabot_host_api::TerminalProfile,
    ) -> animabot_host_api::HostResult<Arc<dyn animabot_host_api::TerminalHost>> {
        self.inner.configuredTerminal(profile)
    }
    /// Exposes only distribution downloads supported by the executing host.
    fn terminalDistributions(
        &self,
    ) -> animabot_host_api::HostResult<Vec<animabot_host_api::TerminalDistribution>> {
        self.inner.terminalDistributions()
    }
    /// Exposes managed storage from the registry's owning host.
    fn terminalDistributionStorage(&self) -> HostResult<Option<animabot_host_api::TerminalDistributionStorage>> {
        self.inner.terminalDistributionStorage()
    }
    /// Preserves profile and session checks before deleting installed files.
    fn removeTerminalDistribution(&self, instanceId: &str) -> HostResult<()> {
        self.inner.removeTerminalDistribution(instanceId)
    }
    /// Resolves references through the native host rather than client path comparisons.
    fn terminalDistributionProfileIds(&self, instanceId: &str, profiles: &[animabot_host_api::TerminalProfile]) -> HostResult<Vec<String>> {
        self.inner.terminalDistributionProfileIds(instanceId, profiles)
    }
    /// Clears only the download cache protected by installation locks.
    fn clearTerminalDistributionCache(&self) -> HostResult<()> {
        self.inner.clearTerminalDistributionCache()
    }
    /// Opens the selected instance on the Core device.
    fn openTerminalDistributionDirectory(&self, instanceId: &str) -> HostResult<()> {
        self.inner.openTerminalDistributionDirectory(instanceId)
    }
    /// Preserves the host's installation rollback boundary.
    fn discardTerminalDistribution(&self, instanceId: &str) -> HostResult<()> {
        self.inner.discardTerminalDistribution(instanceId)
    }
    /// Keeps download ownership in the registry and native host installer.
    fn installTerminalDistribution(
        &self,
        distributionId: &str,
        instanceId: &str,
        name: &str,
        control: animabot_host_api::HttpDownloadControl,
        progress: animabot_host_api::TerminalInstallProgressCallback,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalProfile> {
        self.inner
            .installTerminalDistribution(distributionId, instanceId, name, control, progress)
    }
    /// Creates an exact profile session and publishes the full registry's session list.
    fn createOrGetProfileSession(
        &self,
        name: &str,
        profileId: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalSessionInfo> {
        let session = self.inner.createOrGetProfileSession(name, profileId)?;
        self.publish_sessions()?;
        Ok(session)
    }
    /// Preserves exact implementation selection when several implementations share a shell.
    fn createOrGetTerminalSession(
        &self,
        name: &str,
        terminal: &str,
        terminalType: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalSessionInfo> {
        let session = self
            .inner
            .createOrGetTerminalSession(name, terminal, terminalType)?;
        self.publish_sessions()?;
        Ok(session)
    }

    /// Preserves filesystem resource mounts owned by the selected host.
    fn mountWorkingDirectory(&self, vfsPath: &str, path: &str) -> animabot_host_api::HostResult<String> {
        self.inner.mountWorkingDirectory(vfsPath, path)
    }

    /// Preserves the selected backend's workspace bindings.
    fn resolveWorkspaceDirectory(
        &self, terminal: &str, terminalType: &str, directory: &str, primary: bool,
        resolve: &dyn Fn(&str) -> animabot_host_api::HostResult<String>,
    ) -> animabot_host_api::HostResult<String> {
        self.inner.resolveWorkspaceDirectory(terminal, terminalType, directory, primary, resolve)
    }

    /// Preserves the wrapped terminal's ownership of its working-directory namespace.
    fn resolveWorkingDirectory(
        &self,
        terminal: &str,
        terminalType: &str,
        workingDir: &str,
        resolveHostDirectory: &dyn Fn(&str) -> animabot_host_api::HostResult<String>,
    ) -> animabot_host_api::HostResult<String> {
        self.inner
            .resolveWorkingDirectory(terminal, terminalType, workingDir, resolveHostDirectory)
    }

    /// Returns terminal capabilities exposed by the wrapped host.
    fn terminalInfo(&self) -> animabot_host_api::HostResult<animabot_host_api::TerminalInfo> {
        self.inner.terminalInfo()
    }

    /// Starts a PTY session and publishes the updated session list.
    fn startPtySession(
        &self,
        sessionName: &str,
        terminal: &str,
        terminalType: &str,
        workingDir: &str,
        rows: u16,
        cols: u16,
    ) -> animabot_host_api::HostResult<String> {
        let sessionId = self.inner.startPtySession(
            sessionName,
            terminal,
            terminalType,
            workingDir,
            rows,
            cols,
        )?;
        self.publish_sessions()?;
        Ok(sessionId)
    }

    /// Reads buffered PTY output from the wrapped host.
    /// Awaits binary output from the backend that owns this exact session.
    fn nextPtySessionOutput<'a>(&'a self, sessionId: &'a str) -> animabot_host_api::TerminalPtyOutputFuture<'a> {
        Box::pin(async move {
            self.inner.nextPtySessionOutput(sessionId).await
        })
    }

    /// Publishes the process observer's bytes to workspace viewers before returning them unchanged.
    fn readPtySession(&self, sessionId: &str) -> animabot_host_api::HostResult<Vec<u8>> {
        let bytes = self.inner.readPtySession(sessionId)?;
        super::RuntimeTerminalService::publish_terminal_command_output(sessionId, &bytes);
        Ok(bytes)
    }

    /// Writes bytes to a PTY session on the wrapped host.
    fn writePtySession(&self, sessionId: &str, data: &[u8]) -> animabot_host_api::HostResult<usize> {
        self.inner.writePtySession(sessionId, data)
    }

    /// Resizes a PTY session on the wrapped host.
    fn resizePtySession(
        &self,
        sessionId: &str,
        rows: u16,
        cols: u16,
    ) -> animabot_host_api::HostResult<()> {
        self.inner.resizePtySession(sessionId, rows, cols)
    }

    /// Publishes observed process exits even when a command has no workspace output subscriber.
    fn pollPtyExitCode(&self, sessionId: &str) -> animabot_host_api::HostResult<Option<i32>> {
        let exitCode = self.inner.pollPtyExitCode(sessionId)?;
        if exitCode.is_some() {
            self.publish_sessions()?;
        }
        Ok(exitCode)
    }

    /// Closes a PTY session and publishes the updated session list.
    fn closePtySession(&self, sessionId: &str) -> animabot_host_api::HostResult<()> {
        self.inner.closePtySession(sessionId)?;
        super::RuntimeTerminalService::close_terminal_pty_output_stream(sessionId);
        self.publish_sessions()
    }

    /// Lists terminal sessions from the wrapped host.
    fn listSessions(
        &self,
    ) -> animabot_host_api::HostResult<Vec<animabot_host_api::TerminalSessionListEntry>> {
        self.inner.listSessions()
    }

    /// Creates or returns a named terminal session and publishes the updated session list.
    fn createOrGetSession(
        &self,
        sessionName: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalSessionInfo> {
        let session = self.inner.createOrGetSession(sessionName)?;
        self.publish_sessions()?;
        Ok(session)
    }

    /// Creates or returns an exactly typed session and publishes the updated session list.
    fn createOrGetTypedSession(
        &self,
        sessionName: &str,
        terminalType: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalSessionInfo> {
        let session = self
            .inner
            .createOrGetTypedSession(sessionName, terminalType)?;
        self.publish_sessions()?;
        Ok(session)
    }

    /// Executes a command inside an existing terminal session.
    fn executeInSession(
        &self,
        sessionId: &str,
        command: &str,
        timeoutMs: u64,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalCommandOutput> {
        self.inner.executeInSession(sessionId, command, timeoutMs)
    }

    /// Preserves raw streaming when terminal access passes through the Flutter owner wrapper.
    fn executeInSessionStreaming(
        &self,
        sessionId: &str,
        command: &str,
        timeoutMs: u64,
        onOutput: &mut dyn FnMut(&[u8]) -> HostResult<()>,
    ) -> HostResult<animabot_host_api::TerminalCommandOutput> {
        self.inner
            .executeInSessionStreaming(sessionId, command, timeoutMs, onOutput)
    }

    /// Preserves the exact backend when a caller obtains cooperative command state directly.
    fn beginInSessionStreaming(
        self: Arc<Self>,
        sessionId: String,
        command: String,
        timeoutMs: u64,
    ) -> HostResult<Box<dyn animabot_host_api::TerminalCommand::TerminalCommandExecution>> {
        self.inner.clone().beginInSessionStreaming(sessionId, command, timeoutMs)
    }

    /// Retains the concrete Host's scheduling model and publishes command lifecycle changes.
    fn scheduleInSessionStreaming(
        self: Arc<Self>,
        scheduler: Arc<dyn animabot_host_api::HostRuntimeTaskSchedulerHost>,
        sessionId: String,
        command: String,
        timeoutMs: u64,
        mut onOutput: animabot_host_api::TerminalOutputCallback,
        onComplete: animabot_host_api::TerminalCompletionCallback,
    ) -> HostResult<()> {
        let publisher = self.clone();
        let outputScheduler = scheduler.clone();
        let completionScheduler = scheduler.clone();
        let mut started = false;
        self.inner.clone().scheduleInSessionStreaming(
            scheduler,
            sessionId,
            command,
            timeoutMs,
            Box::new(move |bytes, finalFrame| {
                if !started {
                    let publisher = publisher.clone();
                    outputScheduler.scheduleHostRuntimeTask("terminal-session-started", Box::new(move || {
                        if let Err(error) = publisher.publish_sessions() {
                            animabot_host_api::logHostError("terminal-session-started", &error.message);
                        }
                    }))?;
                    started = true;
                }
                onOutput(bytes, finalFrame)
            }),
            Box::new(move |result| {
                let completion = Arc::new(std::sync::Mutex::new(Some(onComplete)));
                let delivered = completion.clone();
                let scheduled = completionScheduler.scheduleHostRuntimeTask("terminal-session-completed", Box::new(move || {
                    let result = result.and_then(|receipt| { self.publish_sessions()?; Ok(receipt) });
                    let complete = delivered.lock().unwrap_or_else(|error| error.into_inner()).take();
                    if let Some(complete) = complete {
                        complete(result);
                    }
                }));
                if let Err(error) = scheduled {
                    let complete = completion.lock().unwrap_or_else(|error| error.into_inner()).take();
                    if let Some(complete) = complete {
                        complete(Err(error));
                    }
                }
            }),
        )
    }

    /// Executes a hidden command through the wrapped host.
    fn executeHiddenCommand(
        &self,
        command: &str,
        executorKey: &str,
        timeoutMs: u64,
    ) -> animabot_host_api::HostResult<animabot_host_api::HiddenTerminalCommandOutput> {
        self.inner
            .executeHiddenCommand(command, executorKey, timeoutMs)
    }

    /// Sends text or control input to an existing terminal session.
    fn inputInSession(
        &self,
        sessionId: &str,
        input: Option<&str>,
        control: Option<&str>,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalInputOutput> {
        self.inner.inputInSession(sessionId, input, control)
    }

    /// Closes a terminal session and publishes the updated session list.
    fn closeSession(
        &self,
        sessionId: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalCloseOutput> {
        let output = self.inner.closeSession(sessionId)?;
        if output.success { super::RuntimeTerminalService::close_terminal_pty_output_stream(sessionId); }
        self.publish_sessions()?;
        Ok(output)
    }

    /// Publishes the session list only after a successful conditional close.
    fn closeSessionIfIdle(
        &self,
        sessionId: &str,
        sessionName: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalCloseOutput> {
        let output = self.inner.closeSessionIfIdle(sessionId, sessionName)?;
        if output.success { super::RuntimeTerminalService::close_terminal_pty_output_stream(sessionId); }
        self.publish_sessions()?;
        Ok(output)
    }

    /// Reads the current terminal screen from the wrapped host.
    fn getSessionScreen(
        &self,
        sessionId: &str,
    ) -> animabot_host_api::HostResult<animabot_host_api::TerminalScreenOutput> {
        self.inner.getSessionScreen(sessionId)
    }
}
