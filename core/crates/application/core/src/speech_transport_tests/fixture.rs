use animabot_edge_sdk::device::{EdgePushHandler, EdgeWatchHandler};
use animabot_link::{
    CoreEvent, CoreEventKind, CoreEventStream, CoreLinkError, CoreLinkPushSession, CoreValue,
};
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

const TARGET: &str = "animabot.device.speech";
const REQUESTS: &str = "requests";

type Packet = BTreeMap<String, CoreValue>;

#[derive(Default)]
struct State {
    output: Option<(String, tokio::sync::mpsc::Sender<CoreEvent>)>,
    input: bool,
    active: Option<String>,
    text: String,
    error: Option<String>,
    playback: Vec<CoreValue>,
}

#[derive(Clone, Default)]
pub(super) struct SpeechDevice(Arc<Mutex<State>>);

impl SpeechDevice {
    pub(super) fn handlers(&self) -> (Arc<EdgeWatchHandler>, Arc<EdgePushHandler>) {
        let output = self.clone();
        let input = self.clone();
        (
            Arc::new(move |request| {
                let device = output.clone();
                Box::pin(async move {
                    if request.target != TARGET || request.propertyName != REQUESTS {
                        return Err(CoreLinkError::watchNotFound(&request.registryKey()));
                    }
                    let session = text(packet(&request.args)?, "session")?.to_owned();
                    let mut state = device.0.lock().unwrap();
                    if state.output.is_some() {
                        return Err(CoreLinkError::internal("Speech fixture already connected"));
                    }
                    let (sender, stream) = CoreEventStream::boundedChannel(4);
                    sender.try_send(CoreEvent {
                        requestId: Some(request.requestId),
                        target: TARGET.into(),
                        propertyName: REQUESTS.into(),
                        kind: CoreEventKind::Snapshot,
                        value: CoreValue::Map(Packet::from([
                            ("type".into(), CoreValue::String("ready".into())),
                            ("protocol".into(), CoreValue::Unsigned(2)),
                        ])),
                    }).unwrap();
                    state.output = Some((session.clone(), sender));
                    drop(state);
                    Ok(stream.withOnClose(move || device.disconnect(&session)))
                })
            }),
            Arc::new(move |request| {
                let device = input.clone();
                Box::pin(async move {
                    if request.target != TARGET || request.methodName != "results" {
                        return Err(CoreLinkError::methodNotFound(&format!("{}.{}", request.target, request.methodName)));
                    }
                    let session = text(packet(&request.args)?, "session")?.to_owned();
                    let mut state = device.0.lock().unwrap();
                    if state.input || state.output.as_ref().map(|(id, _)| id) != Some(&session) {
                        return Err(CoreLinkError::internal("Speech fixture session mismatch"));
                    }
                    state.input = true;
                    drop(state);
                    let input: Box<dyn CoreLinkPushSession> = Box::new(Input { device, session });
                    Ok(input)
                })
            }),
        )
    }

    fn disconnect(&self, session: &str) {
        let mut state = self.0.lock().unwrap();
        if state.output.as_ref().is_some_and(|(id, _)| id == session) {
            state.output = None;
            state.input = false;
            state.active = None;
        }
    }

    async fn emit(&self, kind: &str, fields: Packet) {
        let (sender, id) = {
            let state = self.0.lock().unwrap();
            assert!(state.input);
            (state.output.as_ref().unwrap().1.clone(), state.active.as_ref().unwrap().clone())
        };
        let mut fields = fields;
        fields.insert("id".into(), CoreValue::String(id));
        fields.insert("type".into(), CoreValue::String(kind.into()));
        sender.send(CoreEvent {
            requestId: None,
            target: TARGET.into(),
            propertyName: REQUESTS.into(),
            kind: CoreEventKind::Changed,
            value: CoreValue::Map(fields),
        }).await.unwrap();
    }

    async fn begin(&self, kind: &str, fields: Packet) {
        {
            let mut state = self.0.lock().unwrap();
            assert!(state.input && state.active.is_none());
            state.active = Some(uuid::Uuid::new_v4().to_string());
            state.text.clear();
            state.error = None;
        }
        self.emit(kind, fields).await;
    }

    pub(super) async fn recognize(&self, pcm: Vec<u8>) {
        self.begin("stt.begin", Packet::from([
            ("sampleRate".into(), CoreValue::Unsigned(16000)),
            ("channels".into(), CoreValue::Unsigned(1)),
            ("bitsPerSample".into(), CoreValue::Unsigned(16)),
        ])).await;
        self.emit("stt.data", Packet::from([("audio".into(), CoreValue::Bytes(pcm.into()))])).await;
        self.emit("stt.end", Packet::new()).await;
    }

    pub(super) async fn synthesize(&self, prompt: &str) {
        self.begin("tts", Packet::from([("text".into(), CoreValue::String(prompt.into()))])).await;
    }

    pub(super) fn snapshot(&self) -> serde_json::Value {
        let state = self.0.lock().unwrap();
        serde_json::json!({
            "ready": state.input, "phase": if state.active.is_some() { 3 } else { 0 },
            "text": state.text, "error": state.error,
        })
    }

    pub(super) fn takePlayback(&self) -> Option<CoreValue> {
        let mut state = self.0.lock().unwrap();
        if state.playback.is_empty() { None } else { Some(state.playback.remove(0)) }
    }
}

struct Input {
    device: SpeechDevice,
    session: String,
}

impl Drop for Input {
    fn drop(&mut self) {
        self.device.disconnect(&self.session);
    }
}

#[async_trait::async_trait]
impl CoreLinkPushSession for Input {
    async fn send(&mut self, value: CoreValue) -> Result<(), CoreLinkError> {
        let fields = packet(&value)?;
        let mut state = self.device.0.lock().unwrap();
        if state.active.as_deref() != Some(text(fields, "id")?) {
            return Err(CoreLinkError::internal("Unexpected speech result identity"));
        }
        match text(fields, "type")? {
            "stt.text" => state.text.push_str(text(fields, "text")?),
            "stt.result" => {
                state.text.push_str(text(fields, "text")?);
                state.active = None;
            }
            "error" => {
                state.error = Some(text(fields, "error")?.to_owned());
                state.active = None;
            }
            "tts.data" | "tts.segment" => state.playback.push(value),
            "tts.end" => {
                state.playback.push(value);
                state.active = None;
            }
            _ => return Err(CoreLinkError::internal("Unexpected speech result")),
        }
        Ok(())
    }

    async fn close(self: Box<Self>) -> Result<(), CoreLinkError> {
        Ok(())
    }
}

fn packet(value: &CoreValue) -> Result<&Packet, CoreLinkError> {
    match value {
        CoreValue::Map(fields) => Ok(fields),
        _ => Err(CoreLinkError::internal("Expected speech packet")),
    }
}

fn text<'a>(fields: &'a Packet, name: &str) -> Result<&'a str, CoreLinkError> {
    match fields.get(name) {
        Some(CoreValue::String(text)) => Ok(text),
        _ => Err(CoreLinkError::internal(format!("Missing speech field {name}"))),
    }
}
