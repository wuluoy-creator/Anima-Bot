use std::sync::Arc;

use animabot_host_api::{
    HostManager::{defaultHostRuntimeTaskSchedulerHost, HostManager},
    HostRuntimeTaskSchedulerHost, HostSecretStore, RuntimeSqliteHost, RuntimeStorageHost,
    RuntimeStorageWriteHost,
};
use animabot_store::db::AppDatabase::AppDatabase;
use animabot_store::RuntimeStorePaths::RuntimeStorePaths;

use crate::data::backup::LegacyV1SnapshotImportManager::{
    observeLegacyV1SnapshotImportProgress, publishLegacyV1SnapshotImportProgress,
    LegacyV1ModelConfigImportResult, LegacyV1ModelConfigSnapshotPreview,
    LegacyV1SnapshotImportManager, LegacyV1SnapshotImportProgress, LegacyV1SnapshotImportResult,
    LegacyV1SnapshotPreview,
};
use crate::data::backup::RawSnapshotBackupManager::{
    RawSnapshotBackupManager, RawSnapshotManifest,
};
use crate::services::ArchiveTransferManager::{
    ArchiveTransferManager, StagedArchive, StagedArchiveFile,
};

/// Applies snapshot-specific parsing and restore operations to a staged archive.
#[derive(Clone)]
pub struct SnapshotImportManager {
    archiveTransferManager: ArchiveTransferManager,
    storageHost: Arc<dyn RuntimeStorageHost>,
    storageWriteHost: Arc<dyn RuntimeStorageWriteHost>,
    sqliteHost: Arc<dyn RuntimeSqliteHost>,
    secretStore: Option<Arc<dyn HostSecretStore>>,
}

impl SnapshotImportManager {
    /// Creates a snapshot importer bound to the runtime owner's archive transfer service.
    #[allow(non_snake_case)]
    pub fn getInstance(hostManager: &HostManager) -> Result<Self, String> {
        Ok(Self {
            archiveTransferManager: ArchiveTransferManager::getInstance(hostManager)?,
            secretStore: hostManager.hostSecretStore.clone(),
            storageHost: hostManager.runtimeStorageHost.clone().ok_or_else(|| {
                "RuntimeStorageHost is not registered for snapshot operations".to_string()
            })?,
            storageWriteHost: hostManager.runtimeStorageWriteHost.clone().ok_or_else(|| {
                "RuntimeStorageWriteHost is not registered for snapshot restore".to_string()
            })?,
            sqliteHost: hostManager.runtimeSqliteHost.clone().ok_or_else(|| {
                "RuntimeSqliteHost is not registered for snapshot operations".to_string()
            })?,
        })
    }

    /// Streams a raw snapshot into host storage and returns only its sealed file reference.
    #[allow(non_snake_case)]
    pub async fn exportRawSnapshot(&self) -> Result<StagedArchiveFile, String> {
        let transfer = self.archiveTransferManager.clone();
        let backup = RawSnapshotBackupManager::new(
            self.storageHost.clone(),
            self.storageWriteHost.clone(),
            self.secretStore.clone(),
        );
        let (sender, receiver) = tokio::sync::oneshot::channel();
        defaultHostRuntimeTaskSchedulerHost()
            .scheduleHostRuntimeAsyncTask(
                "raw-snapshot-export",
                Box::new(move || {
                    Box::pin(async move {
                        let result = transfer.exportArchive(|writer| backup.exportSnapshot(writer));
                        if let Err(undelivered) = sender.send(result) {
                            if let Ok(file) = undelivered {
                                if let Err(error) =
                                    transfer.discardArchiveUpload(file.archive.archiveId)
                                {
                                    animabot_host_api::logHostError("SnapshotExport", &error);
                                }
                            }
                        }
                    })
                }),
            )
            .map_err(|error| format!("Unable to schedule snapshot export: {error}"))?;
        receiver
            .await
            .map_err(|error| format!("Snapshot export returned no result: {error}"))?
    }

    /// Reads raw snapshot metadata from a sealed archive without changing runtime storage.
    #[allow(non_snake_case)]
    pub fn inspectRawSnapshot(
        &self,
        archive: StagedArchive,
    ) -> Result<RawSnapshotManifest, String> {
        RawSnapshotBackupManager::new(
            self.storageHost.clone(),
            self.storageWriteHost.clone(),
            self.secretStore.clone(),
        )
        .inspectSnapshotSource(self.archiveTransferManager.openStagedArchive(&archive)?)
    }

    /// Restores one sealed raw snapshot after closing the active database handle.
    #[allow(non_snake_case)]
    pub fn restoreRawSnapshot(&self, archive: StagedArchive) -> Result<(), String> {
        let source = self.archiveTransferManager.openStagedArchive(&archive)?;
        AppDatabase::closeDatabase();
        RawSnapshotBackupManager::new(
            self.storageHost.clone(),
            self.storageWriteHost.clone(),
            self.secretStore.clone(),
        )
        .restoreSnapshotSource(source)
    }

    /// Previews an legacy v1 model-configuration snapshot from a sealed archive.
    #[allow(non_snake_case)]
    pub fn inspectLegacyV1ModelConfigSnapshot(
        &self,
        archive: StagedArchive,
    ) -> Result<LegacyV1ModelConfigSnapshotPreview, String> {
        self.legacyV1Importer().inspectModelConfigSnapshotSource(
            self.archiveTransferManager.openStagedArchive(&archive)?,
        )
    }

    /// Previews an legacy v1 full snapshot from a sealed archive.
    #[allow(non_snake_case)]
    pub fn inspectLegacyV1Snapshot(
        &self,
        archive: StagedArchive,
    ) -> Result<LegacyV1SnapshotPreview, String> {
        self.legacyV1Importer()
            .inspectSnapshotSource(self.archiveTransferManager.openStagedArchive(&archive)?)
    }

    /// Imports an legacy v1 model configuration from a sealed archive into the selected profile.
    #[allow(non_snake_case)]
    pub fn importLegacyV1ModelConfigSnapshot(
        &self,
        archive: StagedArchive,
        configId: String,
        modelId: String,
    ) -> Result<LegacyV1ModelConfigImportResult, String> {
        self.legacyV1Importer().importModelConfigSnapshotSource(
            self.archiveTransferManager.openStagedArchive(&archive)?,
            configId,
            modelId,
        )
    }

    /// Imports one sealed legacy v1 snapshot and publishes progress events.
    #[allow(non_snake_case)]
    pub async fn importLegacyV1Snapshot(
        &self,
        archive: StagedArchive,
        sections: Option<Vec<String>>,
    ) -> Result<LegacyV1SnapshotImportResult, String> {
        let source = self.archiveTransferManager.openStagedArchive(&archive)?;
        let importer = self.legacyV1Importer();
        let (resultSender, resultReceiver) = tokio::sync::oneshot::channel();
        // Keep the synchronous migration on the host-owned scheduler. The
        // importer performs blocking storage/SQLite work, and the scheduler
        // is the runtime's supported boundary for that work; do not create a
        // task/thread directly here.
        defaultHostRuntimeTaskSchedulerHost()
            .scheduleHostRuntimeAsyncTask(
                "legacy-v1-snapshot-import",
                Box::new(move || {
                    Box::pin(async move {
                        publishLegacyV1SnapshotImportProgress(LegacyV1SnapshotImportProgress {
                            stage: "parse".to_string(),
                            title: "解析快照".to_string(),
                            detail: "正在读取 legacy v1 快照内容。".to_string(),
                            progress: 0.04,
                            active: true,
                        });
                        let _ = resultSender.send(importer.importSnapshotSource(source, sections.unwrap_or_else(|| ["model_config", "speech", "preferences", "files", "characters", "chats", "statistics"].map(str::to_string).to_vec())));
                    })
                }),
            )
            .map_err(|error| format!("无法调度 legacy v1 快照导入任务：{error}"))?;
        resultReceiver
            .await
            .map_err(|error| format!("legacy v1 快照导入任务未返回结果：{error}"))?
    }

    /// Observes the latest legacy v1 snapshot import progress state.
    #[allow(non_snake_case)]
    pub fn legacyV1SnapshotImportProgressFlow(
        &self,
    ) -> animabot_store::PreferencesDataStore::StateFlow<LegacyV1SnapshotImportProgress> {
        observeLegacyV1SnapshotImportProgress()
    }

    /// Creates the portable legacy v1 consumer over this runtime owner's storage hosts.
    fn legacyV1Importer(&self) -> LegacyV1SnapshotImportManager {
        LegacyV1SnapshotImportManager::new(
            RuntimeStorePaths::default(),
            self.storageHost.clone(),
            self.storageWriteHost.clone(),
            self.sqliteHost.clone(),
        )
    }
}
