/** Preserves the original root command names while making each plugin parser explicit. */
export type CommandFamily = "character" | "group" | "tag" | "active-prompt" | "memory";

/** Documents the legacy character tree and the complete-record interchange extensions. */
export const CHARACTER_USAGE = [
  "animabot character list",
  "animabot character show <id>",
  "animabot character create <name> [character-setting]",
  "animabot character create --record <character-json>",
  "animabot character update <id> <field> <value>",
  "animabot character update <id> --record <character-json>",
  "animabot character update <id> --patch <changes-json>",
  "animabot character delete <id>",
  "animabot character set-active <id>",
  "animabot character combine <id> [CHAT|VOICE] [tag-id-csv]",
  "animabot character export <id> <animabot|tavern>",
  "animabot character import <animabot|tavern> <json-content|file-path>",
  "animabot character export-backup",
  "animabot character import-backup <json-content>",
  "animabot character choose <name>",
  "/character choose [--default]",
];
/** Documents the legacy group tree and native interchange extensions. */
export const GROUP_USAGE = [
  "animabot group list", "animabot group show <id>",
  "animabot group create <name> [description]", "animabot group create --record <group-json>",
  "animabot group update <id> <field> <value>", "animabot group update <id> --record <group-json>", "animabot group update <id> --patch <changes-json>",
  "animabot group delete <id>", "animabot group set-active <id>", "animabot group duplicate <source-id> [new-name]",
  "animabot group export <id>", "animabot group import <json-content>", "animabot group export-backup", "animabot group import-backup <json-content>",
];
/** Documents the legacy prompt tag tree and complete-record writes. */
export const TAG_USAGE = [
  "animabot tag list", "animabot tag show <id>",
  "animabot tag create <name> [prompt-content] [description] [tag-type]", "animabot tag create --record <tag-json>",
  "animabot tag update <id> <field> <value>", "animabot tag update <id> --record <tag-json>", "animabot tag update <id> --patch <changes-json>",
  "animabot tag delete <id>",
];
/** Documents the active prompt manager's original tree. */
export const ACTIVE_PROMPT_USAGE = [
  "animabot active-prompt show", "animabot active-prompt set-card <id>", "animabot active-prompt set-group <id>",
  "animabot active-prompt activate-for-chat [character-card-name] [character-group-id]", "animabot active-prompt resolved-card", "animabot active-prompt set-model",
  "animabot active-prompt apply <chat-id>",
];
/** Documents the memory root without inventing an alternate command name. */
export const MEMORY_USAGE = [
  "animabot memory <character|shared|mount|unmount>",
  "animabot memory resolve <character-id>",
];
/** Documents the character memory namespace. */
export const CHARACTER_MEMORY_USAGE = [
  "animabot memory character <character-id> user <show|write|path>",
  "animabot memory character <character-id> item <list|search|show|create|update|delete|move>",
  "animabot memory character <character-id> graph [offset]",
  "animabot memory character <character-id> link <create|update|delete>",
  "animabot memory character <character-id> settings <show|write>",
  "animabot memory character <character-id> search-config <show|write>",
  "animabot memory character <character-id> export",
  "animabot memory character <character-id> import <SKIP|UPDATE|CREATE_NEW> <json-content|file-path>",
];
/** Documents shared library management and its owner-scoped subtrees. */
export const SHARED_MEMORY_USAGE = [
  "animabot memory shared <list|create|rename|delete>",
  "animabot memory shared <shared-id> user <show|write|path>",
  "animabot memory shared <shared-id> item <list|search|show|create|update|delete|move>",
  "animabot memory shared <shared-id> graph [offset]",
  "animabot memory shared <shared-id> link <create|update|delete>",
  "animabot memory shared <shared-id> settings <show|write>",
  "animabot memory shared <shared-id> search-config <show|write>",
  "animabot memory shared <shared-id> export",
  "animabot memory shared <shared-id> import <SKIP|UPDATE|CREATE_NEW> <json-content|file-path>",
];
/** Documents USER.md operations with the original content argument semantics. */
export const USER_USAGE = [
  "animabot memory <owner> user show", "animabot memory <owner> user write <content>", "animabot memory <owner> user path",
];
/** Documents string item IDs, title lookup, CSV movement, and complete records with quoted JSON identities. */
export const ITEM_USAGE = [
  "animabot memory <owner> item list [offset]", "animabot memory <owner> item search <query>", "animabot memory <owner> item show <title>",
  "animabot memory <owner> item create <title> <content> [folder] [tags-csv]", "animabot memory <owner> item create --record <memory-json>",
  "animabot memory <owner> item update <title> <field> <value>", "animabot memory <owner> item update <title> --patch <changes-json>", "animabot memory <owner> item update <title> --record <memory-json>",
  "animabot memory <owner> item delete <id>", "animabot memory <owner> item move <ids-csv> <folder>",
];
/** Documents string-addressed relationship mutations without routing to the memory tool. */
export const LINK_USAGE = [
  "animabot memory <owner> link create <source-title> <target-title> <type> <weight> <description>",
  "animabot memory <owner> link update <link-id> <field> <value>", "animabot memory <owner> link update <link-id> --patch <changes-json>",
  "animabot memory <owner> link delete <link-id>",
];
/** Documents explicit permissions required by legacy shared-memory mounts. */
export const MOUNT_USAGE = ["animabot memory mount <character-id> <shared-id> --read <true|false> --write <true|false>"];
/** Documents the legacy shared-memory unmount operation. */
export const UNMOUNT_USAGE = ["animabot memory unmount <character-id> <shared-id>"];
