use std::sync::Arc;

use animabot_host_api::HostManager::HostManager;
use animabot_host_native_filesystem::PosixFileSystemHost;
use animabot_host_native_scheduler::{
    NativeHostJavaScriptRuntimeHost, NativeHostRuntimeTaskSchedulerHost,
};
use animabot_host_native_storage::NativeRuntimeStorageHost;
use animabot_providers::chat::EnhancedAIService::EnhancedAIService;
use animabot_runtime::core::application::AnimaBotApplication::AnimaBotApplication;
use animabot_tools::tools::packTool::RuntimePackageManager::RuntimePackageManager;

/// Exercises plain and source-based creation with real lifecycle hooks, persistence, and deletion facts.
#[tokio::test]
async fn new_chat_creation_replaces_empty_drafts_with_fresh_ids() {
    use animabot_runtime::services::core::ChatHistoryDelegate::{
        ChatHistoryDelegate, ChatSelectionMode,
    };
    use animabot_store::repository::ChatHistoryManager::ChatHistoryManager;
    use animabot_store::RuntimeStorageHost::{defaultRuntimeSqliteHost, defaultRuntimeStorageHost};
    use animabot_store::RuntimeStorePaths::RuntimeStorePaths;

    let root = std::env::temp_dir().join(format!("animabot-fresh-chat-{}", uuid::Uuid::new_v4()));
    let storage = Arc::new(NativeRuntimeStorageHost::new(
        root.join("runtime"),
        root.join("workspaces"),
    ));
    let mut context = HostManager::withFileSystemHost(Arc::new(PosixFileSystemHost::new()))
        .withRuntimeStorageHost(storage.clone())
        .withHostRuntimeTaskSchedulerHost(Arc::new(NativeHostRuntimeTaskSchedulerHost::new()))
        .withHostJavaScriptRuntimeHost(Arc::new(NativeHostJavaScriptRuntimeHost::new()));
    context.runtimeSqliteHost = Some(storage);
    let application = AnimaBotApplication::newWithContext(context);
    RuntimePackageManager::reloadRegistry(application.toolHandler.getOrCreatePackageManager())
        .await
        .unwrap();
    let service = &EnhancedAIService::new(
        application.toolHandler.clone(),
        application.providerRuntimeContext.clone(),
    );
    let manager = ChatHistoryManager::getInstanceWithStorage(
        defaultRuntimeStorageHost(),
        defaultRuntimeSqliteHost(),
        RuntimeStorePaths::default(),
    )
    .unwrap();
    let mut delegate = ChatHistoryDelegate::withManager(ChatSelectionMode::FOLLOW_GLOBAL, manager);
    let first = delegate
        .createNewChat(service, true, None, None, None, None)
        .await
        .unwrap();
    let second = delegate
        .createNewChat(service, true, None, None, None, None)
        .await
        .unwrap();
    assert_ne!(first, second);
    assert!(delegate.chatHistoryManager.chatIsDeleted(&first).unwrap());
    assert!(!delegate.chatHistoryManager.chatExists(first).unwrap());
    assert_eq!(delegate.currentChatIdFlow.value(), Some(second.clone()));
    assert_eq!(
        delegate.chatHistoryManager.currentChatIdFlow().unwrap(),
        Some(second.clone())
    );

    let third = delegate
        .createNewChat(service, true, Some(second.clone()), None, None, None)
        .await
        .unwrap();
    assert_ne!(second, third);
    assert!(delegate.chatHistoryManager.chatIsDeleted(&second).unwrap());
    assert!(!delegate.chatHistoryManager.chatExists(second).unwrap());
    assert!(delegate
        .chatHistoryManager
        .chatExists(third.clone())
        .unwrap());

    let background = delegate
        .createNewChat(service, false, None, None, None, None)
        .await
        .unwrap();
    assert_ne!(background, third);
    assert_eq!(delegate.currentChatIdFlow.value(), Some(third.clone()));
    let fourth = delegate
        .createNewChat(service, true, None, None, None, None)
        .await
        .unwrap();
    assert_ne!(fourth, third);
    assert_ne!(fourth, background);
    for obsolete in [&third, &background] {
        assert!(delegate.chatHistoryManager.chatIsDeleted(obsolete).unwrap());
        assert!(!delegate
            .chatHistoryManager
            .chatExists(obsolete.clone())
            .unwrap());
    }
    assert_eq!(delegate.currentChatIdFlow.value(), Some(fourth.clone()));
    assert_eq!(
        delegate.chatHistoryManager.currentChatIdFlow().unwrap(),
        Some(fourth.clone())
    );

    delegate
        .chatHistoryManager
        .updateChatTitle(fourth.clone(), "Keep named empty chat".into())
        .unwrap();
    let fifth = delegate
        .createNewChat(service, true, None, None, None, None)
        .await
        .unwrap();
    assert_ne!(fourth, fifth);
    assert!(delegate.chatHistoryManager.chatExists(fourth).unwrap());
    assert!(!delegate.chatHistoryManager.chatIsDeleted(&fifth).unwrap());
}
