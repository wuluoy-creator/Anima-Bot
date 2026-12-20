use animabot_link::{
    CoreEvent, CoreLinkError, CoreLinkWatchResponse, CoreWatchRequest,
};
use serde::Serialize;

/// Decodes native tuples directly with Link's existing request types.
pub(crate) fn decode_native_request<T: serde::de::DeserializeOwned>(
    request_bytes: &[u8],
) -> Result<T, CoreLinkError> {
    animabot_link::decodeLink(request_bytes).map_err(|error| {
        CoreLinkError::new(
            "flutter-bridge-invalid-request",
            format!("invalid compact core request: {error}"),
        )
    })
}

/// Decodes one compact CoreProxy watch stream open request.
pub(crate) fn decode_native_watch_stream_request(
    request_bytes: &[u8],
) -> Result<(String, CoreWatchRequest), CoreLinkError> {
    let (subscription_id, request_id, object_id, property_name, args): (
        String,
        String,
        String,
        String,
        animabot_link::CoreValue,
    ) = decode_native_request(request_bytes)?;
    Ok((
        subscription_id,
        CoreWatchRequest::new(request_id, object_id, property_name, args),
    ))
}

/// Owns native control metadata and retained shared binary allocations.
pub(crate) struct NativeFrame(Vec<u8>, Vec<animabot_link::CoreBytes>);

impl NativeFrame {
    /// Encodes only control metadata while retaining referenced source allocations.
    fn retained<T: Serialize>(kind: u8, request: i64, value: impl FnOnce() -> T) -> Self {
        let mut frame = Self::empty(kind, request);
        let (_, buffers) = animabot_link::codec::captureLinkBuffers(|| {
            animabot_link::codec::appendLink(value(), &mut frame.0)
                .expect("encoded Link response carrier must encode");
        });
        frame.1 = buffers;
        frame
    }

    /// Relays routing bytes and all original attachment indices without re-encoding data.
    pub(crate) fn relay_frame(
        kind: u8,
        request: i64,
        subscription: Option<&str>,
        frame: animabot_link::CoreLinkResponseFrame,
    ) -> Self {
        let mut output = Self::empty(kind, request);
        let sources = frame.buffers.to_vec();
        let bytes = animabot_link::CoreBuffer(frame.snapshot.bytes);
        let (_, buffers) = animabot_link::codec::captureLinkBuffersFrom(sources, || {
            match subscription {
                Some(id) => animabot_link::codec::appendLink((id, bytes), &mut output.0),
                None => animabot_link::codec::appendLink(bytes, &mut output.0),
            }
            .expect("retained Link frame must encode");
        });
        output.1 = buffers;
        output
    }

    /// Creates the unchanged nine-byte header for one delivery.
    pub(crate) fn empty(kind: u8, request: i64) -> Self {
        let mut bytes = Vec::with_capacity(128);
        bytes.push(kind);
        bytes.extend_from_slice(&request.to_le_bytes());
        Self(bytes, Vec::new())
    }

    /// Encodes one reply directly into the allocation transferred to Dart.
    pub(crate) fn result<T: Serialize>(
        kind: u8,
        request: i64,
        result: Result<T, CoreLinkError>,
    ) -> Self {
        Self::retained(kind, request, || {
            animabot_link::CoreBuffer(
                animabot_link::snapshot::encodeIndexedLink(result)
                    .expect("indexed native result must encode"),
            )
        })
    }

    /// Encodes an explicit operation failure into its final reply frame.
    pub(crate) fn error(kind: u8, request: i64, code: &str, message: impl Into<String>) -> Self {
        Self::result(
            kind,
            request,
            Err::<(), _>(CoreLinkError::new(code, message.into())),
        )
    }

    /// Encodes one watch event into its final shared allocation.
    pub(crate) fn watch(request: i64, subscription_id: &str, event: CoreEvent) -> Self {
        Self::retained(1, request, || {
            (
                subscription_id,
                animabot_link::CoreBuffer(
                    animabot_link::snapshot::encodeIndexedLink(Ok::<_, CoreLinkError>(
                        CoreLinkWatchResponse::Event(event),
                    ))
                    .expect("indexed native event must encode"),
                ),
            )
        })
    }

    /// Transfers the complete allocation without moving its payload bytes.
    pub(crate) fn into_parts(self) -> (Vec<u8>, Vec<animabot_link::CoreBytes>) {
        (self.0, self.1)
    }
}

/// Decodes the indexed native payload while retaining the caller's buffer context.
#[cfg(test)]
pub(crate) fn decode_snapshot<T: serde::de::DeserializeOwned>(
    buffer: animabot_link::CoreBuffer,
) -> T {
    let snapshot = animabot_link::CoreLinkSnapshot::new(buffer.0).unwrap();
    animabot_link::codec::decodeLinkOwned(snapshot.payload().unwrap()).unwrap()
}

#[cfg(test)]
mod frame_tests {
    use super::*;
    use animabot_link::CoreEventKind;

    /// Verifies direct frame encoding preserves every ABI header and result byte.
    #[test]
    fn direct_frames_preserve_success_error_and_watch_bytes() {
        let source: animabot_link::CoreBytes =
            animabot_link::encodeLink(Ok::<_, ()>(vec!["unchanged"; 10000]))
                .unwrap()
                .into();
        let (metadata, retained) =
            NativeFrame::retained(0, 1, || animabot_link::CoreBuffer(source.clone())).into_parts();
        assert!(metadata.len() < 64);
        assert_eq!(retained[0].as_ptr(), source.as_ptr());
        let bytes: animabot_link::CoreBuffer =
            animabot_link::codec::withLinkBuffers(retained.into(), || {
                animabot_link::decodeLink(&metadata[9..]).unwrap()
            });
        assert_eq!(bytes.0.as_ptr(), source.as_ptr());
        let value = animabot_link::CoreValue::Bytes(vec![0xa5; 1024 * 1024].into());
        let (frame, buffers) = NativeFrame::result(0, -17, Ok(&value)).into_parts();
        assert_eq!(frame[0], 0);
        assert_eq!(&frame[1..9], &(-17i64).to_le_bytes());
        assert!(frame.len() < 64);
        let decoded: Result<animabot_link::CoreValue, CoreLinkError> =
            animabot_link::codec::withLinkBuffers(buffers.clone().into(), || {
                decode_snapshot(animabot_link::decodeLink(&frame[9..]).unwrap())
            });
        assert_eq!(decoded, Ok(value.clone()));
        let animabot_link::CoreValue::Bytes(original) = &value else {
            unreachable!()
        };
        assert_eq!(buffers[0].as_ptr(), original.as_ptr());
        let (error, buffers) = NativeFrame::error(2, 23, "TEST", "failure").into_parts();
        assert_eq!(error[0], 2);
        assert_eq!(&error[1..9], &23i64.to_le_bytes());
        let decoded: Result<(), CoreLinkError> =
            animabot_link::codec::withLinkBuffers(buffers.into(), || {
                decode_snapshot(animabot_link::decodeLink(&error[9..]).unwrap())
            });
        assert_eq!(decoded.unwrap_err().code, "TEST");
        let event = CoreEvent {
            requestId: None,
            target: "test".into(),
            propertyName: "bytes".into(),
            kind: CoreEventKind::Changed,
            value,
        };
        let (frame, buffers) = NativeFrame::watch(31, "watch", event.clone()).into_parts();
        assert_eq!(frame[0], 1);
        assert_eq!(&frame[1..9], &31i64.to_le_bytes());
        let decoded: (String, Result<CoreLinkWatchResponse, CoreLinkError>) =
            animabot_link::codec::withLinkBuffers(buffers.into(), || {
                let (id, buffer): (String, animabot_link::CoreBuffer) =
                    animabot_link::decodeLink(&frame[9..]).unwrap();
                (id, decode_snapshot(buffer))
            });
        assert_eq!(decoded.0, "watch");
        assert_eq!(decoded.1.unwrap(), CoreLinkWatchResponse::Event(event));
        assert_eq!(NativeFrame::empty(3, 31).into_parts().0.len(), 9);
    }
}

#[cfg(test)]
mod compact_protocol_tests {
    use super::*;

    /// Verifies the compact request tuple decodes without a Link envelope map.
    #[test]
    fn decodes_compact_request_tuple() {
        let bytes = animabot_link::encodeLink((
            "request-1",
            "6",
            "getCards",
            animabot_link::CoreValue::Bool(true),
        ))
        .expect("compact request must encode");

        let request = decode_native_request::<animabot_link::CoreCallRequest>(&bytes)
            .expect("compact request must decode");

        assert_eq!(request.requestId.0, "request-1");
        assert_eq!(request.target, "6");
        assert_eq!(request.methodName, "getCards");
        assert_eq!(request.args, animabot_link::CoreValue::Bool(true));
    }

    /// Verifies every local stream request decodes from a compact tuple.
    #[test]
    fn decodes_compact_push_and_watch_tuples() {
        let push_open =
            animabot_link::encodeLink(("push-1", "7", "interact", animabot_link::CoreValue::Null))
                .expect("compact push open must encode");
        let push_request = decode_native_request::<animabot_link::CorePushRequest>(&push_open)
            .expect("compact push open must decode");
        assert_eq!(push_request.requestId.0, "push-1");
        assert_eq!(push_request.target, "7");
        assert_eq!(push_request.methodName, "interact");

        let push_item = animabot_link::encodeLink((
            "push-1",
            2u64,
            animabot_link::CoreValue::String("click".to_string()),
        ))
        .expect("compact push item must encode");
        let item = decode_native_request::<animabot_link::CorePushItem>(&push_item)
            .expect("compact push item must decode");
        assert_eq!(item.pushId, "push-1");
        assert_eq!(item.sequence, 2);
        assert_eq!(
            item.args,
            animabot_link::CoreValue::String("click".to_string())
        );

        let snapshot =
            animabot_link::encodeLink(("watch-1", "8", "cards", animabot_link::CoreValue::Null))
                .expect("compact watch snapshot must encode");
        let snapshot_request = decode_native_request::<animabot_link::CoreWatchRequest>(&snapshot)
            .expect("compact watch snapshot must decode");
        assert_eq!(snapshot_request.requestId.0, "watch-1");
        assert_eq!(snapshot_request.propertyName, "cards");

        let stream = animabot_link::encodeLink((
            "subscription-1",
            "watch-1",
            "8",
            "cards",
            animabot_link::CoreValue::Null,
        ))
        .expect("compact watch stream must encode");
        let (subscription_id, stream_request) =
            decode_native_watch_stream_request(&stream).expect("compact watch stream must decode");
        assert_eq!(subscription_id, "subscription-1");
        assert_eq!(stream_request.requestId.0, "watch-1");
        assert_eq!(stream_request.propertyName, "cards");
    }
}
