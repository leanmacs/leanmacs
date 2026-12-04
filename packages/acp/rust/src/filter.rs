//! What the session keeps of the agent's `session/update` notifications,
//! made plain: the one place an SDK update becomes the crate's own data.
//!
//! Kept: a chunk of the agent's reply and of the user's message (text
//! only; a loaded session's history replays the user's prompts as the
//! latter, and the conversation decides when to show them), a tool call and
//! its updates, the context window's usage and cost, the session's title,
//! its current mode, and the agent's configuration options
//! (`config_option_update`), the whole new list as the settings event.
//! Dropped, as no event the editor shows: the agent's list of commands
//! (`available_commands_update`), the agent's thought chunks, plans, and
//! every kind the SDK adds; every `_meta`; any content of a chunk that is
//! not text; and any content of a call that is neither text nor a diff.
//!
//! The configuration options, from an update or from the opening's
//! response, are made plain here alone ([`settings_of`]): each option's
//! kind from its category (`model`, `thought_level` as effort, `mode`, and
//! every other category or none as other), a select's current value and
//! its values in the agent's order, a grouped one flattened, a boolean's
//! value as `true` or `false` with no choices; an option of any other type
//! is dropped, as are descriptions and `_meta`.
//!
//! The agent's non-standard notifications, `auth/status_update` and
//! `_auth/status_update`, never reach here: the session registers no
//! handler for them, and the SDK ignores a notification no handler claims,
//! so nothing formats them; the crate installs no logger, so the SDK's
//! traces go nowhere. `session.rs`'s tests show that no event and no words
//! of the session hold their text.

use agent_client_protocol::v1::schema::{
    ContentBlock, SessionConfigKind, SessionConfigOption, SessionConfigOptionCategory,
    SessionConfigSelectOption, SessionConfigSelectOptions, SessionUpdate, ToolCall,
    ToolCallContent, ToolCallLocation, ToolCallUpdateFields,
};
use serde::Serialize;

use crate::event::{Call, Choice, Content, Event, Setting, SettingKind};
use crate::merge::Update;

/// What the session keeps of one update.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Note {
    /// An event that stands on its own: a chunk of either side's message,
    /// usage, a title, a mode, the agent's settings.
    Event(Event),
    /// A tool call announced, whole.
    Announced(Call),
    /// An update of the tool call of this id.
    Updated(String, Update),
}

/// The protocol's name of `value`, an SDK enum of names (a kind, a status, a
/// stop reason): its serialized text, so the names are the wire's.
pub fn wire_name(value: &impl Serialize) -> String {
    match serde_json::to_value(value) {
        Ok(serde_json::Value::String(name)) => name,
        _ => String::new(),
    }
}

/// The text of a content block, when it is text.
fn text_of(block: &ContentBlock) -> Option<String> {
    match block {
        ContentBlock::Text(text) => Some(text.text.clone()),
        _ => None,
    }
}

/// A call's content, made plain: text and diffs, in order.
pub fn content_of(content: &[ToolCallContent]) -> Vec<Content> {
    content
        .iter()
        .filter_map(|item| match item {
            ToolCallContent::Content(content) => text_of(&content.content).map(Content::Text),
            ToolCallContent::Diff(diff) => Some(Content::Diff {
                path: diff.path.display().to_string(),
                old: diff.old_text.clone(),
                new: diff.new_text.clone(),
            }),
            _ => None,
        })
        .collect()
}

/// A call's locations, made plain.
pub fn locations_of(locations: &[ToolCallLocation]) -> Vec<(String, Option<u32>)> {
    locations
        .iter()
        .map(|location| (location.path.display().to_string(), location.line))
        .collect()
}

/// A raw input as compact JSON text, its keys in the wire's order.
fn raw_text(raw: &serde_json::Value) -> String {
    raw.to_string()
}

/// A tool call as announced, made plain.
pub fn call_of(call: &ToolCall) -> Call {
    Call {
        id: call.tool_call_id.0.to_string(),
        title: call.title.clone(),
        kind: wire_name(&call.kind),
        status: wire_name(&call.status),
        locations: locations_of(&call.locations),
        content: content_of(&call.content),
        raw_input: call.raw_input.as_ref().map(raw_text).unwrap_or_default(),
    }
}

/// A tool call's update, made plain: only the fields it carries.
pub fn update_of(fields: &ToolCallUpdateFields) -> Update {
    Update {
        title: fields.title.clone(),
        kind: fields.kind.as_ref().map(wire_name),
        status: fields.status.as_ref().map(wire_name),
        locations: fields.locations.as_deref().map(locations_of),
        content: fields.content.as_deref().map(content_of),
        raw_input: fields.raw_input.as_ref().map(raw_text),
    }
}

/// The kind of a setting of the category `category`: the enum is not
/// exhaustive, so every category this does not name is other.
fn kind_of(category: Option<&SessionConfigOptionCategory>) -> SettingKind {
    match category {
        Some(SessionConfigOptionCategory::Model) => SettingKind::Model,
        Some(SessionConfigOptionCategory::ThoughtLevel) => SettingKind::Effort,
        Some(SessionConfigOptionCategory::Mode) => SettingKind::Mode,
        _ => SettingKind::Other,
    }
}

/// A select's values, in the agent's order, a grouped one flattened.
fn choices_of(options: &SessionConfigSelectOptions) -> Vec<Choice> {
    let choice = |option: &SessionConfigSelectOption| Choice {
        id: option.value.0.to_string(),
        name: option.name.clone(),
    };
    match options {
        SessionConfigSelectOptions::Ungrouped(options) => options.iter().map(choice).collect(),
        SessionConfigSelectOptions::Grouped(groups) => groups
            .iter()
            .flat_map(|group| group.options.iter().map(choice))
            .collect(),
        _ => Vec::new(),
    }
}

/// The agent's configuration options made plain, in its order: an option
/// of a type this does not read is dropped (the module docs).
pub fn settings_of(options: &[SessionConfigOption]) -> Vec<Setting> {
    options
        .iter()
        .filter_map(|option| {
            let (value, choices) = match &option.kind {
                SessionConfigKind::Select(select) => (
                    select.current_value.0.to_string(),
                    choices_of(&select.options),
                ),
                SessionConfigKind::Boolean(boolean) => {
                    (boolean.current_value.to_string(), Vec::new())
                }
                _ => return None,
            };
            Some(Setting {
                id: option.id.0.to_string(),
                name: option.name.clone(),
                kind: kind_of(option.category.as_ref()),
                value,
                choices,
            })
        })
        .collect()
}

/// What the session keeps of `update`: `None` for a kind it drops.
pub fn note(update: &SessionUpdate) -> Option<Note> {
    match update {
        SessionUpdate::AgentMessageChunk(chunk) => text_of(&chunk.content).map(|text| {
            Note::Event(Event::Chunk {
                message_id: chunk.message_id.as_ref().map(|id| id.0.to_string()),
                text,
            })
        }),
        SessionUpdate::UserMessageChunk(chunk) => text_of(&chunk.content).map(|text| {
            Note::Event(Event::UserChunk {
                message_id: chunk.message_id.as_ref().map(|id| id.0.to_string()),
                text,
            })
        }),
        SessionUpdate::ToolCall(call) => Some(Note::Announced(call_of(call))),
        SessionUpdate::ToolCallUpdate(update) => Some(Note::Updated(
            update.tool_call_id.0.to_string(),
            update_of(&update.fields),
        )),
        SessionUpdate::UsageUpdate(usage) => Some(Note::Event(Event::Usage {
            used: usage.used,
            size: usage.size,
            // The amount in the shortest decimal text that reads back as the
            // same number: the wire's own text for every amount an agent
            // writes with a few decimals.
            cost: usage
                .cost
                .as_ref()
                .map(|cost| (cost.amount.to_string(), cost.currency.clone())),
        })),
        SessionUpdate::SessionInfoUpdate(info) => match &info.title {
            agent_client_protocol::schema::MaybeUndefined::Value(title) => {
                Some(Note::Event(Event::Title(title.clone())))
            }
            _ => None,
        },
        SessionUpdate::CurrentModeUpdate(mode) => {
            Some(Note::Event(Event::Mode(mode.current_mode_id.0.to_string())))
        }
        SessionUpdate::ConfigOptionUpdate(update) => Some(Note::Event(Event::Settings(
            settings_of(&update.config_options),
        ))),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The update a line of a fixture's `session/update` carries.
    fn update(json: &str) -> SessionUpdate {
        serde_json::from_str(json).expect("an update")
    }

    #[test]
    fn the_commands_list_and_thought_chunks_are_dropped() {
        for dropped in [
            r#"{"sessionUpdate":"available_commands_update","availableCommands":[{"name":"example-command","description":"An example command.","input":null}]}"#,
            r#"{"sessionUpdate":"agent_thought_chunk","content":{"type":"text","text":"thinking"}}"#,
            r#"{"sessionUpdate":"user_message_chunk","content":{"type":"image","data":"AA==","mimeType":"image/png"}}"#,
        ] {
            assert_eq!(note(&update(dropped)), None, "{dropped}");
        }
    }

    /// A setting of `kind` made plain, with `choices` as id and name.
    fn setting(
        id: &str,
        name: &str,
        kind: SettingKind,
        value: &str,
        choices: &[(&str, &str)],
    ) -> Setting {
        Setting {
            id: id.into(),
            name: name.into(),
            kind,
            value: value.into(),
            choices: choices
                .iter()
                .map(|(id, name)| Choice {
                    id: (*id).into(),
                    name: (*name).into(),
                })
                .collect(),
        }
    }

    #[test]
    fn a_config_option_update_is_kept_as_the_settings_event_with_the_whole_list_in_the_agent_s_order()
     {
        let kept = note(&update(
            r#"{"sessionUpdate":"config_option_update","configOptions":[
                {"id":"model","name":"Model","description":"AI model to use","category":"model","type":"select","currentValue":"model-small","options":[{"value":"model-large","name":"Large","description":"An example model."},{"value":"model-small","name":"Small"}],"_meta":{"example":1}},
                {"id":"effort","name":"Effort","category":"thought_level","type":"select","currentValue":"low","options":[{"value":"default","name":"Default"},{"value":"low","name":"Low"}]},
                {"id":"mode","name":"Mode","category":"mode","type":"select","currentValue":"mode-ask","options":[{"value":"mode-ask","name":"Ask"},{"value":"mode-auto","name":"Auto"}]},
                {"id":"ultracode","name":"Ultracode","category":"model_config","type":"boolean","currentValue":true},
                {"id":"fast","name":"Fast mode","category":"speed","type":"boolean","currentValue":false},
                {"id":"agent","name":"Agent","type":"select","currentValue":"default","options":[{"group":"built-in","name":"Built in","options":[{"value":"default","name":"Default"}]},{"group":"mine","name":"Mine","options":[{"value":"example-agent","name":"example-agent"},{"value":"other-agent","name":"other-agent"}]}]}
            ]}"#,
        ));
        assert_eq!(
            kept,
            Some(Note::Event(Event::Settings(vec![
                setting(
                    "model",
                    "Model",
                    SettingKind::Model,
                    "model-small",
                    &[("model-large", "Large"), ("model-small", "Small")]
                ),
                setting(
                    "effort",
                    "Effort",
                    SettingKind::Effort,
                    "low",
                    &[("default", "Default"), ("low", "Low")]
                ),
                setting(
                    "mode",
                    "Mode",
                    SettingKind::Mode,
                    "mode-ask",
                    &[("mode-ask", "Ask"), ("mode-auto", "Auto")]
                ),
                setting("ultracode", "Ultracode", SettingKind::Other, "true", &[]),
                setting("fast", "Fast mode", SettingKind::Other, "false", &[]),
                setting(
                    "agent",
                    "Agent",
                    SettingKind::Other,
                    "default",
                    &[
                        ("default", "Default"),
                        ("example-agent", "example-agent"),
                        ("other-agent", "other-agent")
                    ]
                ),
            ])))
        );
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"config_option_update","configOptions":[]}"#
            )),
            Some(Note::Event(Event::Settings(vec![]))),
            "an empty list replaces the held one too"
        );
    }

    #[test]
    fn a_chunk_of_the_user_s_message_is_kept_with_its_message_id_when_given() {
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"Read notes.txt."},"messageId":"msg-u1","_meta":{"example":1}}"#
            )),
            Some(Note::Event(Event::UserChunk {
                message_id: Some("msg-u1".into()),
                text: "Read notes.txt.".into()
            }))
        );
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"mine"}}"#
            )),
            Some(Note::Event(Event::UserChunk {
                message_id: None,
                text: "mine".into()
            }))
        );
    }

    #[test]
    fn a_chunk_usage_a_title_and_a_mode_are_kept_as_events_their_meta_dropped() {
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Done."},"messageId":"msg-1","_meta":{"example":1}}"#
            )),
            Some(Note::Event(Event::Chunk {
                message_id: Some("msg-1".into()),
                text: "Done.".into()
            }))
        );
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"usage_update","used":1300,"size":200000,"cost":{"amount":0.0123,"currency":"USD"},"_meta":{"example":1}}"#
            )),
            Some(Note::Event(Event::Usage {
                used: 1300,
                size: 200_000,
                cost: Some(("0.0123".into(), "USD".into()))
            }))
        );
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"session_info_update","title":"Example title","updatedAt":"2026-01-01T00:00:00Z"}"#
            )),
            Some(Note::Event(Event::Title("Example title".into())))
        );
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"current_mode_update","currentModeId":"mode-auto"}"#
            )),
            Some(Note::Event(Event::Mode("mode-auto".into())))
        );
    }

    #[test]
    fn a_tool_call_with_a_name_and_meta_outside_the_schema_is_announced_and_an_update_carries_only_its_fields()
     {
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"tool_call","toolCallId":"call-read-1","title":"Read","kind":"read","status":"pending","rawInput":{},"content":[],"locations":[],"name":"Read","_meta":{"example":1}}"#
            )),
            Some(Note::Announced(Call {
                title: "Read".into(),
                kind: "read".into(),
                raw_input: "{}".into(),
                ..Call::empty("call-read-1")
            }))
        );
        assert_eq!(
            note(&update(
                r#"{"sessionUpdate":"tool_call_update","toolCallId":"call-edit-1","status":"completed","content":[{"type":"content","content":{"type":"text","text":"Edited."}},{"type":"diff","path":"/work/example/notes.txt","oldText":"a","newText":"b"}]}"#
            )),
            Some(Note::Updated(
                "call-edit-1".into(),
                Update {
                    status: Some("completed".into()),
                    content: Some(vec![
                        Content::Text("Edited.".into()),
                        Content::Diff {
                            path: "/work/example/notes.txt".into(),
                            old: Some("a".into()),
                            new: "b".into()
                        }
                    ]),
                    ..Update::default()
                }
            ))
        );
    }

    #[test]
    fn a_raw_input_keeps_its_keys_in_the_wire_s_order() {
        let Some(Note::Updated(_, update)) = note(&update(
            r#"{"sessionUpdate":"tool_call_update","toolCallId":"c","rawInput":{"zeta":1,"alpha":"two"}}"#,
        )) else {
            panic!("an update");
        };
        assert_eq!(
            update.raw_input.as_deref(),
            Some(r#"{"zeta":1,"alpha":"two"}"#)
        );
    }
}
