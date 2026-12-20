use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::convert::TryInto;
use std::io::{Read, Write};
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};

use chrono::TimeZone;
use animabot_host_api::{
    RuntimeSqliteConnection, RuntimeSqliteHost, RuntimeStorageHost, RuntimeStorageWriteHost,
    RuntimeStorageWriteSession, SqliteRow, SqliteValue,
};
use animabot_store::PreferencesDataStore::{
    mutableStateFlow, stringPreferencesKey, MutableStateFlow, PreferencesDataStore, StateFlow,
};
use animabot_store::RuntimeStorePaths::RuntimeStorePaths;
use animabot_util::AppLogger::AppLogger;
use animabot_util::RuntimeStorageLayout::{
    ANDROID_PERMISSION_PREFERENCES_PATH, API_PREFERENCES_PATH,
    CUSTOM_EMOJI_SETTINGS_PREFERENCES_PATH, DATABASE_BACKUP_SETTINGS_PREFERENCES_PATH,
    DISPLAY_PREFERENCES_PATH,
    LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_PATH, LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_SHM_PATH,
    LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_WAL_PATH, RUNTIME_IMPORTED_LEGACY_V1_EXTERNAL_FILES_DIR_PATH,
    RUNTIME_IMPORTED_LEGACY_V1_FILES_DIR_PATH, UI_PREFERENCES_PATH, USER_PREFERENCES_PATH,
    WAIFU_SETTINGS_PREFERENCES_PATH, WAKE_WORD_PREFERENCES_PATH, VFS_WORKSPACE_ROOT, WORKSPACE_DIR_PATH, WORKSPACE_ROOT_PATH_PREFIX,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use uuid::Uuid;

use crate::data::archive::ArchiveSource::ArchiveSource;
use crate::data::backup::LegacyV1LmdbReader::visitLmdbRecords;
use crate::data::backup::LegacyV1RoomSchemaMigration::{
    prepareLegacyV1RoomImport, LegacyV1RoomSchemaVersion,
};
use crate::data::backup::LegacyV1SnapshotArchive::{
    validateRelativePath, LegacyV1PreferenceValue, LegacyV1SnapshotArchive, LegacyV1SnapshotEntry,
};

use super::CharacterPluginLegacyData::sanitizeMemoryOwnerId;
use super::CharacterPluginLegacyData::{
    CharacterCard, CharacterCardChatModelBindingMode, CharacterCardMemoryBindingMode,
    CharacterCardToolAccessConfig,
};
use super::CharacterPluginLegacyData::{CharacterGroupCard, GroupMemberConfig};
use super::CharacterPluginLegacyData::{PromptTag, TagType};
use crate::data::preferences::FunctionalConfigManager::FunctionalConfigManager;
use crate::data::preferences::ModelConfigManager::ModelConfigManager;
use crate::data::preferences::TtsConfigManager::{
    normalizeConfig as normalizeTtsConfig, TtsConfigManager,
};
use animabot_model::ApiKeyInfo::{ApiKeyAvailabilityStatus, ApiKeyInfo};
use animabot_model::ChatMessage::ChatMessage;
use animabot_model::ChatMessageDisplayMode::ChatMessageDisplayMode;
use animabot_model::FunctionType::FunctionType;
use animabot_model::MessagePart::MessagePart;
use animabot_model::MessagePartCodec::MessagePartCodec;
use animabot_model::ModelCatalog::ModelCatalog;
use animabot_model::ModelConfigData::{
    ApiProviderType, ModelCapabilityOverrides, ModelConfigDefaults, ModelContextSpec, ModelProfile,
    ModelRequestOverrides, ModelSummarySettings, ProviderProfile,
};
use animabot_model::ModelParameter::{ModelParameter, ParameterCategory};
use animabot_model::AnimaBotChatArchive::{
    AnimaBotArchivedChat, AnimaBotArchivedMessage, AnimaBotArchivedMessageVariant, AnimaBotChatArchive,
    ARCHIVE_TYPE, CURRENT_FORMAT_VERSION,
};
use animabot_model::StandardModelParameters::StandardModelParameters;
use animabot_model::TtsCatalog::TtsCatalog;
use animabot_model::TtsConfig::{
    TtsConfig, TtsHttpHeader, TtsHttpResponsePipelineStep, TtsProviderType,
};
use animabot_store::repository::ChatHistoryManager::ChatHistoryManager;
use animabot_store::repository::UsageStatisticsStore::{TokenStatsModel, UsageStatisticsStore};

const FORMAT_VERSION: i32 = 1;
const ENTRY_MANIFEST: &str = "manifest.json";
const ENTRY_MODEL_CONFIGS: &str = "payload/files/datastore/model_configs.preferences_pb";
const ENTRY_FUNCTIONAL_CONFIGS: &str = "payload/files/datastore/functional_configs.preferences_pb";
const ENTRY_CHARACTER_CARDS: &str = "payload/files/datastore/character_cards.preferences_pb";
const ENTRY_CHARACTER_GROUPS: &str = "payload/files/datastore/character_groups.preferences_pb";
const ENTRY_PROMPT_TAGS: &str = "payload/files/datastore/prompt_tags.preferences_pb";
const ENTRY_SPEECH_SERVICES: &str =
    "payload/files/datastore/speech_services_preferences.preferences_pb";
const ENTRY_USER_PREFERENCES: &str = "payload/files/datastore/user_preferences.preferences_pb";
const ENTRY_DATABASE: &str = "payload/databases/app_database";
const ENTRY_DATABASE_WAL: &str = "payload/databases/app_database-wal";
const ENTRY_DATABASE_SHM: &str = "payload/databases/app_database-shm";
const ENTRY_OBJECTBOX_DEFAULT_DATA: &str = "payload/files/objectbox/data.mdb";
const ENTRY_DATASTORE_PREFIX: &str = "payload/files/datastore/";
const ENTRY_FILES_PREFIX: &str = "payload/files/";
const LEGACY_V1_WORKSPACE_PREFIX: &str = "workspace/";
const ENTRY_EXTERNAL_FILES_PREFIX: &str = "payload/external_files/";
const KEY_CONFIG_LIST: &str = "config_list";
const KEY_FUNCTION_CONFIG_MAPPING: &str = "function_config_mapping";
const KEY_ACTIVE_MEMORY_SPACE_ID: &str = "active_memory_space_id";
const KEY_MEMORY_SPACE_LIST: &str = "memory_space_list";
const KEY_MEMORY_SPACE_PREFIX: &str = "memory_space_";
const LEGACY_V1_DEFAULT_PROFILE_ID: &str = "default";
// This identifier belongs only to the preserved legacy source decoder, never the imported chat target.
const LEGACY_V1_SOURCE_DEFAULT_CHARACTER_CARD_ID: &str = "default_character";
const LEGACY_V1_SHARED_MEMORY_STORE_ID_PREFIX: &str = "legacy-v1-profile-";
const ARCHIVE_ENTRY_COPY_BUFFER_BYTES: usize = 256 * 1024;
const LEGACY_V1_PROGRESS_REPORT_INTERVAL_MS: i64 = 250;
const LEGACY_V1_INTERNAL_FILES_PREFIXES: [&str; 4] = [
    "/data/user/0/com.animabot/files/",
    "/data/data/com.animabot/files/",
    "/data/user/0/com.animabot.debug/files/",
    "/data/data/com.animabot.debug/files/",
];
const LEGACY_V1_EXTERNAL_FILES_PREFIXES: [&str; 4] = [
    "/storage/emulated/0/Android/data/com.animabot/files/",
    "/sdcard/Android/data/com.animabot/files/",
    "/storage/emulated/0/Android/data/com.animabot.debug/files/",
    "/sdcard/Android/data/com.animabot.debug/files/",
];
const LEGACY_V1_DOWNLOAD_PREFIXES: [&str; 2] = ["/storage/emulated/0/Download/Anima-Bot/", "/sdcard/Download/Anima-Bot/"];
const LEGACY_V1_DEFAULT_AI_AVATAR_URI: &str = "file:///android_asset/animabot.png";

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[allow(non_snake_case)]
/// Preview of an legacy v1 snapshot before import.
pub struct LegacyV1SnapshotPreview {
    pub formatVersion: i32,
    pub packageName: String,
    pub createdAt: i64,
    pub modelConfig: LegacyV1ModelConfigSnapshotPreview,
    pub datastoreFiles: Vec<LegacyV1DataStoreFilePreview>,
    pub chatCount: i32,
    pub messageCount: i32,
    pub importedFileCount: i32,
    pub importedExternalFileCount: i32,
    /// Reports domains actually detected in the source, including legacy domains that restoration never adopts.
    pub detectedDomains: Vec<String>,
    pub issues: Vec<String>,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[allow(non_snake_case)]
/// Summary for a datastore preference file inside an legacy v1 snapshot.
pub struct LegacyV1DataStoreFilePreview {
    pub fileName: String,
    pub keyCount: i32,
}

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Eq, Serialize)]
#[allow(non_snake_case)]
/// Counters returned after importing a full legacy v1 snapshot.
pub struct LegacyV1SnapshotImportResult {
    pub modelConfig: Option<LegacyV1ModelConfigImportResult>,
    pub completedSections: Vec<String>,
    pub issues: Vec<String>,
    pub importedDatastoreFiles: i32,
    pub importedDatastoreKeys: i32,
    pub importedChats: i32,
    pub importedMessages: i32,
    pub importedTokenUsageRecords: i32,
    pub importedTokenStatsModels: i32,
    /// Counts actual memory records adopted by the character plugin.
    pub importedMemories: i32,
    /// Counts adopted memory links, not the number of links present in the source snapshot.
    pub importedMemoryLinks: i32,
    pub importedFiles: i32,
    pub importedExternalFiles: i32,
    pub importedWorkspaces: i32,
    pub importedWorkspaceFiles: i32,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[allow(non_snake_case)]
/// Progress state published while an legacy v1 snapshot import is running.
pub struct LegacyV1SnapshotImportProgress {
    pub stage: String,
    pub title: String,
    pub detail: String,
    pub progress: f32,
    pub active: bool,
}

impl LegacyV1SnapshotImportProgress {
    fn idle() -> Self {
        Self {
            stage: "idle".to_string(),
            title: "等待导入".to_string(),
            detail: "选择 legacy v1 快照后开始迁移。".to_string(),
            progress: 0.0,
            active: false,
        }
    }

    fn stage(stage: &str, title: &str, detail: &str, progress: f32) -> Self {
        Self {
            stage: stage.to_string(),
            title: title.to_string(),
            detail: detail.to_string(),
            progress,
            active: true,
        }
    }

    fn completed(result: &LegacyV1SnapshotImportResult) -> Self {
        Self {
            stage: "completed".to_string(),
            title: "导入完成".to_string(),
            detail: format!(
                "已迁移 {} 个聊天、{} 条消息、{} 条统计记录和 {} 个资源文件。请查看各部分的导入结果。",
                result.importedChats,
                result.importedMessages,
                result.importedTokenUsageRecords,
                result.importedFiles + result.importedExternalFiles + result.importedWorkspaceFiles
            ),
            progress: 1.0,
            active: false,
        }
    }
}

static LEGACY_V1_SNAPSHOT_IMPORT_PROGRESS_FLOW: OnceLock<
    MutableStateFlow<LegacyV1SnapshotImportProgress>,
> = OnceLock::new();

fn legacyV1SnapshotImportProgressFlow() -> &'static MutableStateFlow<LegacyV1SnapshotImportProgress> {
    LEGACY_V1_SNAPSHOT_IMPORT_PROGRESS_FLOW
        .get_or_init(|| mutableStateFlow(LegacyV1SnapshotImportProgress::idle()))
}

/// Observes legacy v1 snapshot import progress.
pub fn observeLegacyV1SnapshotImportProgress() -> StateFlow<LegacyV1SnapshotImportProgress> {
    legacyV1SnapshotImportProgressFlow().asStateFlow()
}

/// Publishes legacy v1 snapshot import progress.
pub fn publishLegacyV1SnapshotImportProgress(progress: LegacyV1SnapshotImportProgress) {
    AppLogger::trace_detail(
        "LegacyV1SnapshotImport",
        &format!(
            "stage={} progress={:.0}% active={} title={} detail={}",
            progress.stage,
            progress.progress * 100.0,
            progress.active,
            progress.title,
            progress.detail,
        ),
    );
    legacyV1SnapshotImportProgressFlow().set_value(progress);
}

/// Publishes progress for a stage whose work is measured in completed units.
fn publishLegacyV1SnapshotCountedProgress(
    stage: &str,
    title: &str,
    detail: String,
    stageStart: f32,
    stageEnd: f32,
    completed: usize,
    total: usize,
) {
    let stageFraction = completed as f32 / total.max(1) as f32;
    let progress = stageStart + (stageEnd - stageStart) * stageFraction;
    publishLegacyV1SnapshotImportProgress(LegacyV1SnapshotImportProgress::stage(
        stage, title, &detail, progress,
    ));
}

/// Limits high-frequency counted progress reports while preserving first and final updates.
struct LegacyV1SnapshotProgressThrottle {
    hasPublished: bool,
    lastPublishedAt: i64,
}

impl LegacyV1SnapshotProgressThrottle {
    /// Creates a progress-report throttle with no previously published unit.
    fn new() -> Self {
        Self {
            hasPublished: false,
            lastPublishedAt: 0,
        }
    }

    /// Returns whether a completed-unit update should be published now.
    fn shouldPublish(&mut self, completed: usize, total: usize) -> bool {
        let now = currentTimeMillis();
        let mustPublish = completed >= total
            || !self.hasPublished
            || now.saturating_sub(self.lastPublishedAt) >= LEGACY_V1_PROGRESS_REPORT_INTERVAL_MS;
        if mustPublish {
            self.hasPublished = true;
            self.lastPublishedAt = now;
        }
        mustPublish
    }
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[allow(non_snake_case)]
/// Preview of model configuration data inside an legacy v1 snapshot.
pub struct LegacyV1ModelConfigSnapshotPreview {
    pub formatVersion: i32,
    pub packageName: String,
    pub createdAt: i64,
    pub configs: Vec<LegacyV1ModelConfigPreview>,
    pub chatConfigId: Option<String>,
    pub chatModelId: Option<String>,
    pub chatModelIndex: Option<i32>,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[allow(non_snake_case)]
/// Preview of one legacy v1 model configuration entry.
pub struct LegacyV1ModelConfigPreview {
    pub configId: String,
    pub name: String,
    pub providerTypeId: String,
    pub providerDisplayName: String,
    pub endpoint: String,
    pub modelIds: Vec<String>,
    pub selectedModelId: Option<String>,
    pub selectedModelIndex: Option<i32>,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq, Serialize)]
#[allow(non_snake_case)]
/// Result returned after importing legacy v1 model configuration.
pub struct LegacyV1ModelConfigImportResult {
    pub providerId: String,
    pub providerTypeId: String,
    pub providerName: String,
    pub modelId: String,
    pub importedModelCount: i32,
    pub chatBindingUpdated: bool,
    pub skippedFields: Vec<String>,
}

#[derive(Clone)]
/// Imports legacy v1 backup snapshots into the current runtime storage layout.
pub struct LegacyV1SnapshotImportManager {
    paths: RuntimeStorePaths,
    storageHost: Arc<dyn RuntimeStorageHost>,
    storageWriteHost: Arc<dyn RuntimeStorageWriteHost>,
    sqliteHost: Arc<dyn RuntimeSqliteHost>,
}

impl LegacyV1SnapshotImportManager {
    /// Creates an importer targeting one runtime owner's portable storage hosts.
    pub fn new(
        paths: RuntimeStorePaths,
        storageHost: Arc<dyn RuntimeStorageHost>,
        storageWriteHost: Arc<dyn RuntimeStorageWriteHost>,
        sqliteHost: Arc<dyn RuntimeSqliteHost>,
    ) -> Self {
        Self {
            paths,
            storageHost,
            storageWriteHost,
            sqliteHost,
        }
    }

    #[allow(non_snake_case)]
    /// Reads an legacy v1 snapshot from a range-readable source and returns preview metadata.
    pub(crate) fn inspectSnapshotSource(
        &self,
        source: Arc<dyn ArchiveSource>,
    ) -> Result<LegacyV1SnapshotPreview, String> {
        let result = (|| {
            let mut parsed = ParsedLegacyV1Snapshot::fromSource(source)?;
            let databaseCounts = match self.databaseCounts(&parsed) {
                Ok(counts) => counts,
                Err(error) => { parsed.archive.issues.push(format!("chats: {error}")); (0, 0) }
            };
            parsed.preview(databaseCounts)
        })();
        match &result {
            Ok(preview) => AppLogger::i(
                "LegacyV1SnapshotImport",
                &format!(
                    "inspection completed formatVersion={} configs={} chats={} messages={} files={}",
                    preview.formatVersion,
                    preview.modelConfig.configs.len(),
                    preview.chatCount,
                    preview.messageCount,
                    preview.importedFileCount + preview.importedExternalFileCount,
                ),
            ),
            Err(error) => AppLogger::e(
                "LegacyV1SnapshotImport",
                &format!("inspection failed: {error}"),
            ),
        };
        result
    }

    #[allow(non_snake_case)]
    /// Imports a full legacy v1 snapshot from a range-readable source into runtime storage.
    pub(crate) fn importSnapshotSource(
        &self,
        source: Arc<dyn ArchiveSource>,
        sections: Vec<String>,
    ) -> Result<LegacyV1SnapshotImportResult, String> {
        AppLogger::i("LegacyV1SnapshotImport", "full snapshot import started");
        let result = self.importSnapshotSourceInner(source, sections);
        match &result {
            Ok(imported) => AppLogger::i(
                "LegacyV1SnapshotImport",
                &format!(
                    "snapshot sections processed chats={} messages={} adoptedMemories={} files={}",
                    imported.importedChats,
                    imported.importedMessages,
                    imported.importedMemories,
                    imported.importedFiles
                        + imported.importedExternalFiles
                        + imported.importedWorkspaceFiles,
                ),
            ),
            Err(error) => {
                publishLegacyV1SnapshotImportProgress(LegacyV1SnapshotImportProgress {
                    stage: "failed".to_string(), title: "导入失败".to_string(), detail: error.clone(), progress: 0.0, active: false,
                });
                AppLogger::e("LegacyV1SnapshotImport", &format!("full snapshot import failed: {error}"))
            },
        };
        result
    }

    /// Runs the full legacy v1 snapshot migration after its start has been logged.
    fn importSnapshotSourceInner(
        &self,
        source: Arc<dyn ArchiveSource>,
        sections: Vec<String>,
    ) -> Result<LegacyV1SnapshotImportResult, String> {
        const SECTIONS: [&str; 7] = ["model_config", "speech", "preferences", "files", "characters", "chats", "statistics"];
        if sections.is_empty() || sections.iter().any(|section| !SECTIONS.contains(&section.as_str())) {
            return Err("请选择有效的导入部分".to_string());
        }
        let parsed = ParsedLegacyV1Snapshot::fromSource(source)?;
        let plan = SnapshotFileImportPlan::forSnapshot(&parsed);
        let mut result = LegacyV1SnapshotImportResult { issues: parsed.archive.issues.clone(), ..Default::default() };
        for (index, section) in SECTIONS.iter().enumerate() {
            if !sections.iter().any(|selected| selected == section) { continue; }
            publishLegacyV1SnapshotImportProgress(LegacyV1SnapshotImportProgress::stage(
                section, ["迁移模型配置", "迁移语音配置", "迁移偏好设置", "迁移资源文件", "迁移角色和记忆", "迁移聊天记录", "迁移用量统计"][index], "正在导入所选部分，异常内容将跳过并记录。", index as f32 / SECTIONS.len() as f32,
            ));
            let outcome = (|| -> Result<(), String> {
                match *section {
                    "model_config" => result.modelConfig = Some(self.importAllModelConfigsFromParsed(&parsed, &mut result.issues)?),
                    "speech" => self.importSpeechPreferences(&parsed)?,
                    "preferences" => (result.importedDatastoreFiles, result.importedDatastoreKeys) =
                        self.importDataStorePreferences(&parsed, &plan, &mut result.issues)?,
                    "files" => {
                        let files = self.importSnapshotFiles(&parsed, &plan, &mut result.issues)?;
                        result.importedFiles = files.importedFiles;
                        result.importedExternalFiles = files.importedExternalFiles;
                        result.importedWorkspaces = files.importedWorkspaces;
                        result.importedWorkspaceFiles = files.importedWorkspaceFiles;
                    }
                    "characters" => {
                        let mut references = AnimaBotChatArchive { archiveType: ARCHIVE_TYPE.to_string(), formatVersion: CURRENT_FORMAT_VERSION,
                            exportedAt: currentTimeMillis(), workspaces: Vec::new(), chats: Vec::new() };
                        if parsed.archive.hasEntry(ENTRY_DATABASE) {
                            match self.withStagedLegacyV1ChatDatabase(&parsed, |connection, schema| {
                                buildChatArchiveFromLegacyV1Database(schema, connection, &plan, &mut |_| {}, &mut result.issues)
                            }) {
                                Ok(archive) => references = archive,
                                Err(error) => result.issues.push(format!("characters/chat_references: {error}")),
                            }
                        }
                        (result.importedMemories, result.importedMemoryLinks) = self.importCharactersAndMemory(&parsed, &plan, &references)?;
                        crate::data::preferences::BuiltinPluginPreferences::enableImportedCharacters(self.storageHost.clone())?;
                    }
                    "chats" => (result.importedChats, result.importedMessages) = self.importChatDatabase(&parsed, &plan, &mut result.issues)?,
                    "statistics" => (result.importedTokenUsageRecords, result.importedTokenStatsModels) = self.importTokenStatistics(&parsed, &mut result.issues)?,
                    _ => unreachable!(),
                }
                Ok(())
            })();
            match outcome {
                Ok(()) => result.completedSections.push(section.to_string()),
                Err(error) => result.issues.push(format!("{section}: {error}（本部分可能已有内容写入，请核对结果）")),
            }
        }
        publishLegacyV1SnapshotImportProgress(LegacyV1SnapshotImportProgress::completed(&result));
        Ok(result)
    }

    /// Adopts speech configuration only; legacy character, group, tag and memory records remain source data.
    #[allow(non_snake_case)]
    fn importSpeechPreferences(&self, parsed: &ParsedLegacyV1Snapshot) -> Result<(), String> {
        if let Some(config) = buildAnimaBotTtsConfig(parsed)? {
            let manager =
                TtsConfigManager::newWithStorage(self.paths.clone(), self.storageHost.clone());
            importLegacyV1TtsConfig(&manager, config)?;
        }
        Ok(())
    }

    #[allow(non_snake_case)]
    /// Reads model configuration preview metadata from a range-readable legacy v1 source.
    pub(crate) fn inspectModelConfigSnapshotSource(
        &self,
        source: Arc<dyn ArchiveSource>,
    ) -> Result<LegacyV1ModelConfigSnapshotPreview, String> {
        ParsedLegacyV1Snapshot::fromSource(source)?.modelConfigPreview()
    }

    #[allow(non_snake_case)]
    /// Imports one selected model configuration from a range-readable legacy v1 source.
    pub(crate) fn importModelConfigSnapshotSource(
        &self,
        source: Arc<dyn ArchiveSource>,
        configId: String,
        modelId: String,
    ) -> Result<LegacyV1ModelConfigImportResult, String> {
        let result = (|| {
            let parsed = ParsedLegacyV1Snapshot::fromSource(source)?;
            self.importModelConfigFromParsed(&parsed, configId, modelId)
        })();
        if let Err(error) = &result {
            AppLogger::e(
                "LegacyV1SnapshotImport",
                &format!("model configuration import failed: {error}"),
            );
        }
        result
    }

    #[allow(non_snake_case)]
    fn importModelConfigFromParsed(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        configId: String,
        modelId: String,
    ) -> Result<LegacyV1ModelConfigImportResult, String> {
        let config = parsed.configById(&configId)?;
        let modelIds = splitModelIds(&config.modelName);
        if !modelIds.iter().any(|current| current == &modelId) {
            return Err(format!(
                "模型配置「{}」不包含模型：{}",
                config.name, modelId
            ));
        }
        if config.apiEndpoint.trim().is_empty() {
            return Err(format!("模型配置「{}」缺少服务地址", config.name));
        }
        let provider = buildLegacyV1ProviderProfile(
            &config,
            ModelConfigDefaults::DEFAULT_PROVIDER_ID.to_string(),
        )?;

        let modelConfigManager = ModelConfigManager::withStorage(self.storageHost.clone());
        modelConfigManager
            .replaceDefaultProviderProfile(provider.clone())
            .map_err(|error| error.to_string())?;

        let functionalConfigManager =
            FunctionalConfigManager::withStorage(self.storageHost.clone());
        functionalConfigManager
            .setModelForFunction(
                FunctionType::CHAT,
                ModelConfigDefaults::DEFAULT_PROVIDER_ID.to_string(),
                modelId.clone(),
            )
            .map_err(|error| error.to_string())?;

        Ok(legacyV1ModelImportResult(&provider, modelId, provider.models.len() as i32))
    }

    #[allow(non_snake_case)]
    /// Imports mapped legacy v1 DataStore preferences and reports each written file.
    fn importDataStorePreferences(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        fileImportPlan: &SnapshotFileImportPlan,
        issues: &mut Vec<String>,
    ) -> Result<(i32, i32), String> {
        let mappings = datastorePreferenceMappings(&self.paths);
        let mappedFileCount = mappings.keys().filter(|entry| {
            parsed.archive.datastorePreferences.get(*entry).is_some_and(|preferences|
                preferences.keys().any(|key| !isLegacyV1UnadoptedPreferenceKey(key)))
        }).count();
        let mut fileCount = 0;
        let mut keyCount = 0;
        for (entryName, filePath) in mappings {
            let Some(preferences) = parsed.archive.datastorePreferences.get(&entryName) else {
                continue;
            };
            let outcome = (|| -> Result<usize, String> {
                let encodedPreferences = adoptedLegacyV1PreferenceEntries(preferences, fileImportPlan)?;
                if encodedPreferences.is_empty() { return Ok(0); }
                let mut adopted = animabot_store::PreferencesDataStore::emptyPreferences();
                for (key, value) in &encodedPreferences {
                    adopted.set(&stringPreferencesKey(key), value.clone());
                }
                let store = match entryName.as_str() {
                    "payload/files/datastore/user_preferences.preferences_pb" => {
                        use crate::data::preferences::UserPreferencesManager::UserPreferencesManager;
                        UserPreferencesManager::migratePreferences(1, &mut adopted)
                            .map_err(|error| error.to_string())?;
                        UserPreferencesManager::store(self.storageHost.clone())
                    }
                    "payload/files/datastore/api_settings.preferences_pb" => {
                        use crate::data::preferences::ApiPreferences::ApiPreferences;
                        ApiPreferences::migratePreferences(1, &mut adopted)
                            .map_err(|error| error.to_string())?;
                        ApiPreferences::store(self.storageHost.clone())
                    }
                    _ => PreferencesDataStore::newWithStoragePath(self.storageHost.clone(), filePath),
                };
                for (key, value) in preferences
                    .iter()
                    .filter(|(key, _)| !isLegacyV1UnadoptedPreferenceKey(key))
                {
                    if !matches!(value, LegacyV1PreferenceValue::String(_)) {
                        let (key, value) = value.toTargetNativePreferenceEntry(key, fileImportPlan)?;
                        adopted.set(&stringPreferencesKey(&key), value);
                    }
                }
                if entryName == ENTRY_USER_PREFERENCES {
                    use crate::data::preferences::UserPreferencesManager::UserPreferencesManager;
                    use crate::data::preferences::ThemePreferenceSnapshot::{migrationThemeDefaults, readThemePreferenceSnapshot, snapshotFields};
                    crate::data::preferences::ThemePreferenceSnapshot::migrateLegacyThemePreferences(&mut adopted, true)
                        .map_err(|error| error.to_string())?;
                    if let Err(error) = readThemePreferenceSnapshot(&adopted, &migrationThemeDefaults().map_err(|error| error.to_string())?) {
                        issues.push(format!("preferences/theme: {error}（已跳过不兼容的外观设置）"));
                        for field in snapshotFields() {
                            adopted.remove(&stringPreferencesKey(field.preference_key));
                        }
                        adopted.remove(&stringPreferencesKey("use_system_theme"));
                    }
                    for version in [2, 3] {
                        UserPreferencesManager::migratePreferences(version, &mut adopted)
                            .map_err(|error| error.to_string())?;
                    }
                }
                store
                    .edit(|target| {
                        for (key, value) in adopted.iterEntries() {
                            target.set(&stringPreferencesKey(key), value.clone());
                        }
                        if entryName == ENTRY_USER_PREFERENCES {
                            // Imported ordinary appearance does not belong to the target's selected saved theme.
                            target.set(&stringPreferencesKey("active_theme_config_id"), Value::Null);
                        }
                    })
                    .map_err(|error| error.to_string())?;
                Ok(encodedPreferences.len())
            })();
            match outcome {
                Ok(0) => continue,
                Ok(count) => { fileCount += 1; keyCount += count as i32; }
                Err(error) => { issues.push(format!("preferences/{entryName}: {error}")); continue; }
            }
            publishLegacyV1SnapshotCountedProgress(
                "preferences",
                "迁移偏好设置",
                format!(
                    "已写入 {fileCount}/{mappedFileCount} 个偏好文件，累计 {keyCount} 个配置项。"
                ),
                2.0 / 7.0,
                3.0 / 7.0,
                fileCount as usize,
                mappedFileCount,
            );
        }
        if mappedFileCount == 0 {
            publishLegacyV1SnapshotCountedProgress(
                "preferences",
                "迁移偏好设置",
                "快照没有可迁移的数据存储偏好文件。".to_string(),
                2.0 / 7.0,
                3.0 / 7.0,
                0,
                0,
            );
        }
        Ok((fileCount, keyCount))
    }

    #[allow(non_snake_case)]
    /// Imports legacy v1 chats while reporting parsed messages and persisted chats.
    fn importChatDatabase(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        fileImportPlan: &SnapshotFileImportPlan,
        issues: &mut Vec<String>,
    ) -> Result<(i32, i32), String> {
        self.withStagedLegacyV1ChatDatabase(parsed, |connection, sourceSchema| {
            let (totalChatCount, totalMessageCount) = legacyV1ChatDatabaseCounts(connection)?;
            let mut parsedMessageCount = 0usize;
            let mut parsedMessageProgressThrottle = LegacyV1SnapshotProgressThrottle::new();
            let mut onMessageParsed = |parsedChatCount: usize| {
                parsedMessageCount += 1;
                if parsedMessageProgressThrottle
                    .shouldPublish(parsedMessageCount, totalMessageCount as usize)
                {
                    publishLegacyV1SnapshotCountedProgress(
                        "chats",
                        "迁移聊天记录",
                        format!(
                            "正在解析聊天：{parsedChatCount}/{totalChatCount} 个会话，{parsedMessageCount}/{totalMessageCount} 条消息。"
                        ),
                        5.0 / 7.0,
                        0.79,
                        parsedMessageCount,
                        totalMessageCount as usize,
                    );
                }
            };
            let mut archive = buildChatArchiveFromLegacyV1Database(
                sourceSchema,
                connection,
                fileImportPlan,
                &mut onMessageParsed,
                issues,
            )?;
            if let Err(error) = resolveLegacyV1ArchiveBindings(&mut archive, self.sqliteHost.clone(), self.storageHost.clone()) {
                issues.push(format!("chats/character_bindings: {error}"));
            }
            let manager = ChatHistoryManager::getInstanceWithStorage(self.storageHost.clone(), self.sqliteHost.clone(), self.paths.clone())
                .map_err(|error| error.to_string())?;
            let importedChatIds = archive.chats.iter().map(|chat| chat.id.clone()).collect::<Vec<_>>();
            let mut skipped = HashSet::new();
            let mut chatCount = 0;
            let mut messageCount = 0;
            let mut progressThrottle = LegacyV1SnapshotProgressThrottle::new();
            manager.importChatArchiveWithSkipped(archive, |processed, total, messages| {
                chatCount += 1;
                messageCount += messages as i32;
                if progressThrottle.shouldPublish(processed, total) {
                    publishLegacyV1SnapshotCountedProgress("chats", "迁移聊天记录", format!("已处理 {processed}/{total} 个会话，已导入 {messageCount} 条消息"), 0.79, 0.85, processed, total);
                }
            }, |id, error| {
                issues.push(format!("chats/{id}: {error}（可能已部分写入，请核对）"));
                skipped.insert(id);
            }).map_err(|error| error.to_string())?;
            for id in importedChatIds.into_iter().filter(|id| !skipped.contains(id)) {
                if let Err(error) = publishLegacyV1ArchiveBindings(&[id.clone()], self.sqliteHost.clone(), self.storageHost.clone()) {
                    issues.push(format!("chats/{id}/bindings: {error}"));
                }
            }
            Ok((chatCount, messageCount))
        })
    }

    #[allow(non_snake_case)]
    /// Imports the OP1 v21 token ledger and pricing identities without deriving usage from chats.
    fn importTokenStatistics(&self, parsed: &ParsedLegacyV1Snapshot, issues: &mut Vec<String>) -> Result<(i32, i32), String> {
        self.withStagedLegacyV1ChatDatabase(parsed, |connection, sourceSchema| {
            if sourceSchema != LegacyV1RoomSchemaVersion::V21 {
                return Ok((0, 0));
            }
            let usageRows = connection
                .query(
                    r#"
                    SELECT importKey, occurredAtMs, configId, provider, model, requestCount,
                        uncachedInputTokens, cachedInputTokens, cacheWriteTokens,
                        totalInputTokens, outputTokens
                    FROM token_usage_records
                    ORDER BY id ASC
                    "#,
                    Vec::new(),
                )
                .map_err(|error| error.to_string())?;
            let pricingRows = connection
                .query(
                    r#"
                    SELECT configId, provider, model, billingMode, currency,
                        inputPricePerMillion, cachedInputPricePerMillion,
                        cacheWritePricePerMillion, outputPricePerMillion, pricePerRequest
                    FROM token_stats_models
                    ORDER BY provider ASC, model ASC, configId ASC
                    "#,
                    Vec::new(),
                )
                .map_err(|error| error.to_string())?;
            let statisticsStore = UsageStatisticsStore::new(self.storageHost.clone(), self.sqliteHost.clone());
            let mut usageCount = 0;
            let mut pricingCount = 0;
            for (index, row) in usageRows.iter().enumerate() {
                let outcome = (|| statisticsStore.recordTokenUsage(
                    sqliteRowOptionalString(row, 0, "token_usage_records.importKey")?,
                    sqliteRowOptionalI64(row, 1, "token_usage_records.occurredAtMs")?,
                    sqliteRowString(row, 2, "token_usage_records.configId")?,
                    sqliteRowString(row, 3, "token_usage_records.provider")?,
                    sqliteRowString(row, 4, "token_usage_records.model")?,
                    sqliteRowI64(row, 5, "token_usage_records.requestCount")?,
                    sqliteRowOptionalI64(row, 6, "token_usage_records.uncachedInputTokens")?,
                    sqliteRowOptionalI64(row, 7, "token_usage_records.cachedInputTokens")?,
                    sqliteRowOptionalI64(row, 8, "token_usage_records.cacheWriteTokens")?,
                    sqliteRowOptionalI64(row, 9, "token_usage_records.totalInputTokens")?,
                    sqliteRowOptionalI64(row, 10, "token_usage_records.outputTokens")?,
                ))();
                match outcome {
                    Ok(_) => usageCount += 1,
                    Err(error) => issues.push(format!("statistics/usage/{index}: {error}")),
                }
            }
            for (index, row) in pricingRows.iter().enumerate() {
                let outcome = (|| statisticsStore.upsertTokenStatsModel(TokenStatsModel {
                    configId: sqliteRowString(row, 0, "token_stats_models.configId")?,
                    provider: sqliteRowString(row, 1, "token_stats_models.provider")?,
                    model: sqliteRowString(row, 2, "token_stats_models.model")?,
                    billingMode: sqliteRowOptionalString(row, 3, "token_stats_models.billingMode")?,
                    currency: sqliteRowOptionalString(row, 4, "token_stats_models.currency")?,
                    inputPricePerMillion: sqliteRowOptionalF64(
                        row,
                        5,
                        "token_stats_models.inputPricePerMillion",
                    )?,
                    cachedInputPricePerMillion: sqliteRowOptionalF64(
                        row,
                        6,
                        "token_stats_models.cachedInputPricePerMillion",
                    )?,
                    cacheWritePricePerMillion: sqliteRowOptionalF64(
                        row,
                        7,
                        "token_stats_models.cacheWritePricePerMillion",
                    )?,
                    outputPricePerMillion: sqliteRowOptionalF64(
                        row,
                        8,
                        "token_stats_models.outputPricePerMillion",
                    )?,
                    pricePerRequest: sqliteRowOptionalF64(
                        row,
                        9,
                        "token_stats_models.pricePerRequest",
                    )?,
                }))();
                match outcome {
                    Ok(_) => pricingCount += 1,
                    Err(error) => issues.push(format!("statistics/pricing/{index}: {error}")),
                }
            }
            Ok((usageCount, pricingCount))
        })
    }

    #[allow(non_snake_case)]
    /// Imports workspace, internal, and external snapshot files one entry at a time.
    fn importSnapshotFiles(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        destinations: &SnapshotFileImportPlan,
        issues: &mut Vec<String>,
    ) -> Result<LegacyV1SnapshotFileImportResult, String> {
        let copyPlan = buildSnapshotFileCopyPlan(parsed, destinations)?;
        let totalFileCount = copyPlan.items.len();
        let mut imported = LegacyV1SnapshotFileImportResult { importedFiles: 0, importedExternalFiles: 0, importedWorkspaces: 0, importedWorkspaceFiles: 0 };
        let mut workspaceIds = BTreeSet::new();
        let mut progressThrottle = LegacyV1SnapshotProgressThrottle::new();
        for (index, item) in copyPlan.items.iter().enumerate() {
            match writeArchiveEntryToStorage(self.storageWriteHost.as_ref(), parsed, &item.sourceEntry, &item.targetPath) {
                Ok(()) => {
                    if item.targetPath.starts_with(WORKSPACE_ROOT_PATH_PREFIX) {
                        imported.importedWorkspaceFiles += 1;
                        if let Some(id) = item.targetPath.split('/').nth(1) { workspaceIds.insert(id.to_string()); }
                    } else if item.sourceEntry.starts_with(ENTRY_EXTERNAL_FILES_PREFIX) { imported.importedExternalFiles += 1; }
                    else { imported.importedFiles += 1; }
                }
                Err(error) => issues.push(format!("files/{}: {error}", item.sourceEntry)),
            }
            if progressThrottle.shouldPublish(index + 1, totalFileCount) { publishLegacyV1SnapshotCountedProgress("files", "迁移资源文件", format!("已处理 {}/{} 个资源文件", index + 1, totalFileCount), 3.0 / 7.0, 4.0 / 7.0, index + 1, totalFileCount); }
        }
        imported.importedWorkspaces = workspaceIds.len() as i32;
        if totalFileCount == 0 {
            publishLegacyV1SnapshotCountedProgress(
                "files",
                "迁移资源文件",
                "快照没有可迁移的资源文件。".to_string(),
                3.0 / 7.0,
                4.0 / 7.0,
                0,
                0,
            );
        }
        Ok(imported)
    }

    /// Stages one snapshot entry for an operation and removes it after that operation completes.
    fn withStagedArchiveEntry<T>(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        entryName: &str,
        storagePath: &str,
        operation: impl FnOnce() -> Result<T, String>,
    ) -> Result<T, String> {
        writeArchiveEntryToStorage(
            self.storageWriteHost.as_ref(),
            parsed,
            entryName,
            storagePath,
        )?;
        let result = operation();
        self.storageHost
            .delete(storagePath, false)
            .map_err(|error| error.to_string())?;
        result
    }

    /// Stages one SQLite sidecar entry when that sidecar exists in the snapshot.
    fn withStagedSqliteSidecarEntry<T>(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        entryName: &str,
        storagePath: &str,
        operation: impl FnOnce() -> Result<T, String>,
    ) -> Result<T, String> {
        if parsed.archive.hasEntry(entryName) {
            return self.withStagedArchiveEntry(parsed, entryName, storagePath, operation);
        }
        operation()
    }

    /// Stages, validates, opens, and removes the legacy v1 chat database for one operation.
    fn withStagedLegacyV1ChatDatabase<T>(
        &self,
        parsed: &ParsedLegacyV1Snapshot,
        operation: impl FnOnce(
            &mut dyn RuntimeSqliteConnection,
            LegacyV1RoomSchemaVersion,
        ) -> Result<T, String>,
    ) -> Result<T, String> {
        self.withStagedArchiveEntry(
            parsed,
            ENTRY_DATABASE,
            LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_PATH,
            || {
                self.withStagedSqliteSidecarEntry(
                    parsed,
                    ENTRY_DATABASE_WAL,
                    LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_WAL_PATH,
                    || {
                        self.withStagedSqliteSidecarEntry(
                            parsed,
                            ENTRY_DATABASE_SHM,
                            LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_SHM_PATH,
                            || {
                                let mut connection = self
                                    .sqliteHost
                                    .openSqliteDatabase(LEGACY_V1_SNAPSHOT_SQLITE_INSPECTION_PATH)
                                    .map_err(|error| error.to_string())?;
                                let sourceSchema = prepareLegacyV1RoomImport(connection.as_mut())?;
                                operation(connection.as_mut(), sourceSchema)
                            },
                        )
                    },
                )
            },
        )
    }

    /// Counts chat and message rows through the runtime owner's SQLite host.
    fn databaseCounts(&self, parsed: &ParsedLegacyV1Snapshot) -> Result<(i32, i32), String> {
        self.withStagedLegacyV1ChatDatabase(parsed, |connection, _| {
            legacyV1ChatDatabaseCounts(connection)
        })
    }
}

include!("legacy_v1/LegacyV1ModelMigration.rs");
include!("legacy_v1/LegacyV1PreferenceMigration.rs");
include!("legacy_v1/LegacyV1CharacterCards.rs");
include!("legacy_v1/LegacyV1ChatMigration.rs");
include!("legacy_v1/LegacyV1MemoryStorage.rs");
include!("legacy_v1/LegacyV1Parsing.rs");

#[cfg(test)]
#[path = "legacy_v1/LegacyV1SnapshotImportTests.rs"]
mod snapshot_import_tests;

include!("legacy_v1/LegacyV1CharacterPluginMigration.rs");
