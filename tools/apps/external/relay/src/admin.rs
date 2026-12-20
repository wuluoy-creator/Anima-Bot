//! Authenticated, opt-in standalone administration and bounded observability.
use super::{constant_time_equal, wire, Relay, RelayAccess, MAX_GROUPS, MAX_SOCKETS};
use axum::{
    extract::{Path, State},
    http::{header, HeaderMap, StatusCode},
    response::IntoResponse,
    routing::{get, put},
    Json, Router,
};
use std::sync::Arc;

#[derive(Clone)]
struct Administration {
    relay: Relay,
    authorization: Arc<str>,
}

impl Relay {
    /// Mounts the management API only with a separate operator credential.
    pub fn admin_router(mut self, token: &str) -> Result<Router, String> {
        let admin = self.admin_only(token)?;
        Ok(self.router().merge(admin))
    }

    /// Configures monitoring before serving and returns a separate management router.
    pub fn admin_only(&mut self, token: &str) -> Result<Router, String> {
        let RelayAccess::Deployment(access) = self.access.as_ref() else {
            return Err("Administration requires standalone relay mode".into());
        };
        if !wire::valid_id(token) || token == access {
            return Err(
                "ANIMABOT_RELAY_ADMIN_TOKEN must be 64 lowercase hex digits distinct from the server token"
                    .into(),
            );
        }
        let registry = Arc::get_mut(&mut self.registry)
            .ok_or("Configure administration before cloning the relay")?
            .get_mut();
        registry.monitor.enabled = true;
        registry.monitor.started = super::now();
        self.monitored = true;
        let admin = Administration {
            relay: self.clone(),
            authorization: format!("Bearer {token}").into(),
        };
        Ok(Router::new()
            .route("/admin/details", get(|State(admin): State<Administration>, headers: HeaderMap| async move { admin.details(headers).await }))
            .route("/admin/status", get(|State(admin): State<Administration>, headers: HeaderMap| async move { admin.snapshot(headers, None).await }))
            .route("/admin/paused/:paused", put(|State(admin): State<Administration>, headers: HeaderMap, Path(paused): Path<bool>| async move { admin.snapshot(headers, Some(paused)).await }))
            .with_state(admin))
    }
}

impl Administration {
    /// Checks the operator credential before reading any telemetry.
    fn authorize(&self, headers: &HeaderMap) -> Result<(), StatusCode> {
        if !headers
            .get(header::AUTHORIZATION)
            .is_some_and(|value| constant_time_equal(value.as_bytes(), self.authorization.as_bytes()))
        {
            return Err(StatusCode::UNAUTHORIZED);
        }
        Ok(())
    }

    /// Returns totals and drill-down data at one point in time.
    async fn details(&self, headers: HeaderMap) -> Result<impl IntoResponse, StatusCode> {
        self.authorize(&headers)?;
        let registry = self.relay.registry.lock().await;
        let mut result = registry.monitor.details();
        result["summary"] = self.summary(&registry);
        drop(registry);
        Ok(([(header::CACHE_CONTROL, "no-store")], Json(result)))
    }

    /// Applies an explicit admission policy and reads aggregate counts under the same lock.
    async fn snapshot(
        &self,
        headers: HeaderMap,
        paused: Option<bool>,
    ) -> Result<impl IntoResponse, StatusCode> {
        self.authorize(&headers)?;
        let mut registry = self.relay.registry.lock().await;
        if let Some(paused) = paused {
            registry.paused = paused;
            registry
                .monitor
                .event(serde_json::json!({"at":super::now(),"kind":if paused {"pause"} else {"resume"}}));
        }
        Ok((
            [(header::CACHE_CONTROL, "no-store")],
            Json(self.summary(&registry)),
        ))
    }

    /// Preserves the original aggregate status contract for existing clients.
    fn summary(&self, registry: &super::Registry) -> serde_json::Value {
        let groups = &registry.groups;
        serde_json::json!({
            "paused": registry.paused, "groups": groups.len(), "groupLimit": MAX_GROUPS,
            "sockets": MAX_SOCKETS - self.relay.sockets.available_permits(), "socketLimit": MAX_SOCKETS,
            "receivers": groups.values().map(|group| group.receivers.len()).sum::<usize>(),
            "pending": groups.values().map(|group| group.pending.len()).sum::<usize>(),
        })
    }
}
