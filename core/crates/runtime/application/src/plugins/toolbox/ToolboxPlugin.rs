use crate::plugins::PluginRegistry::AnimaBotPlugin;

pub struct ToolboxPlugin;

impl AnimaBotPlugin for ToolboxPlugin {
    fn id(&self) -> &str {
        "builtin.toolbox"
    }

    fn register(&self) {}
}
