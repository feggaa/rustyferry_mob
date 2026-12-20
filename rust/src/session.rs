#[cfg(target_os = "ios")]
use rf_nearby_ios as rf_nearby;
use rf_nearby::{Config, Nearby, NearbyListener, NetStatus, Offer, Peer, SpeedResult, TransferResult, Visibility};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use crate::outbox::Job;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "lowercase")]
enum Command {
    Start { name: String, state: String, inbox: String, enabled: bool, alias: String, auto_accept: bool },
    Forget { peer: String },
    Stop,
    Poll,
    Progress,
    Retry { job: String },
    Discard { job: String },
    Refresh,
    #[cfg(target_os = "ios")]
    Bonjour {
        id: String, port: u16, addrs: Vec<std::net::IpAddr>,
        txt: std::collections::HashMap<String, String>,
    },
    #[cfg(target_os = "ios")]
    BonjourError { reason: Option<String> },
    Visible { everyone: bool },
    Pair { peer: String },
    Confirm { peer: String, code: String, yes: bool },
    Answer { offer: u64, yes: bool },
    Send { peer: String, paths: Vec<String> },
    Cancel { id: u64 },
    Inbox,
}

#[derive(Serialize, Default)]
struct Activity {
    codes: BTreeMap<String, String>,
    offers: BTreeMap<u64, Value>,
    transfers: BTreeMap<u64, Transfer>,
    pending: BTreeMap<String, Job>,
    #[serde(skip)]
    sending: BTreeMap<u64, Job>,
    received: Vec<String>,
    notice: Option<String>,
    discovery_error: Option<String>,
}

#[derive(Serialize, Default)]
struct Transfer {
    label: String,
    incoming: bool,
    done: u64,
    total: u64,
    result: Option<String>,
    success: bool,
}

#[derive(Default)]
struct Listener(Mutex<Activity>);

impl Listener {
    fn activity(&self) -> MutexGuard<'_, Activity> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl NearbyListener for Listener {
    fn peers_changed(&self, _: Vec<Peer>) {}
    fn visibility_changed(&self, _: Visibility) {}
    fn speed_measured(&self, _: String, _: SpeedResult) {}
    fn receiving(&self, offer: Offer) {
        self.activity().transfers.insert(offer.transfer, Transfer {
            incoming: true, label: format!("From {}", offer.from_name),
            total: offer.total_bytes, ..Transfer::default()
        });
    }

    fn status(&self, status: NetStatus) {
        self.activity().discovery_error = match status {
            NetStatus::Ready => None,
            NetStatus::DiscoveryUnavailable { reason } => Some(reason),
        };
    }

    fn pairing_code(&self, peer: String, code: String) {
        self.activity().codes.insert(peer, code);
    }

    fn paired(&self, peer: String, ok: bool) {
        let mut activity = self.activity();
        activity.codes.remove(&peer);
        activity.notice = Some(if ok { "Device paired" } else { "Pairing declined or timed out" }.into());
    }

    fn offer(&self, offer: Offer) {
        self.activity().offers.insert(offer.id, json!({
            "id":offer.id, "transfer":offer.transfer, "peer":offer.from_id,
            "name":offer.from_name, "trusted":offer.trusted, "names":offer.names,
            "bytes":offer.total_bytes, "count":offer.file_count
        }));
    }

    fn progress(&self, id: u64, done: u64, total: u64) {
        let mut activity = self.activity();
        let transfer = activity.transfers.entry(id).or_default();
        transfer.done = done;
        transfer.total = total;
    }

    fn finished(&self, id: u64, result: TransferResult) {
        let mut activity = self.activity();
        activity.offers.retain(|_, offer| offer["transfer"] != id);
        if let Some(mut job) = activity.sending.remove(&id) {
            let reason = result.error.as_deref().unwrap_or_default().to_ascii_lowercase();
            if result.ok || result.cancelled || reason.contains("declin") || reason.contains("cancel") {
                if let Err(error) = job.discard() { activity.notice = Some(error.to_string()); }
            } else {
                job.manual |= !["timed out", "timeout", "connection lost", "connection reset", "network",
                    "unreachable", "broken pipe", "unexpected end", "connection closed", "did not answer",
                    "announced no address", "connection was lost", "closed by peer"]
                    .iter().any(|message| reason.contains(*message));
                job.schedule();
                if let Err(error) = job.save() { activity.notice = Some(error.to_string()); }
                activity.pending.insert(job.id(), job);
            }
        }
        let transfer = activity.transfers.entry(id).or_default();
        transfer.success = result.ok;
        transfer.result = Some(if result.ok {
            if transfer.incoming { "Received" } else { "Sent" }.into()
        } else if result.cancelled {
            "Cancelled".into()
        } else {
            result.error.unwrap_or_else(|| "Transfer failed".into())
        });
        if transfer.incoming && result.ok {
            activity.received.extend(result.paths);
        }
    }
}

pub struct Session {
    ferry: Option<Arc<Nearby>>,
    listener: Arc<Listener>,
    name: String,
    inbox: String,
    outbox: PathBuf,
}

impl Session {
    fn start(config: Config, enabled: bool) -> Result<Self> {
        let name = config.name.clone();
        let inbox = config.inbox.clone();
        std::fs::create_dir_all(&inbox)?;
        let listener = Arc::new(Listener::default());
        let outbox = Path::new(&config.state_dir).join("outbox");
        match Job::restore(&outbox) {
            Ok(jobs) => listener.activity().pending.extend(jobs.into_iter().map(|job| (job.id(), job))),
            Err(error) => listener.activity().notice = Some(format!("Cannot restore transfers: {error}")),
        }
        let ferry = enabled.then(|| Nearby::start(config, listener.clone())).transpose()?;
        Ok(Self { ferry, listener, name, inbox, outbox })
    }

    fn launch(&self, mut job: Job) -> Result<u64> {
        let ferry = self.ferry.as_ref().ok_or("Ferry is turned off")?;
        let mut activity = self.listener.activity();
        // Register the job before a worker can report an immediate failure.
        let result = job.paths().map_err(|e| e.to_string()).and_then(|paths| {
            ferry.send(job.peer.clone(), paths).map_err(|e| e.to_string())
        });
        match result {
            Ok(id) => {
                activity.transfers.entry(id).or_default().label = job.label.clone();
                activity.sending.insert(id, job);
                Ok(id)
            }
            Err(error) => {
                job.manual = true;
                let saved = job.save();
                activity.pending.insert(job.id(), job);
                saved?;
                Err(error.into())
            }
        }
    }

    fn retry(&self, key: &str, automatic: bool) -> Result<u64> {
        let ferry = self.ferry.as_ref().ok_or("Ferry is turned off")?;
        let peers = ferry.peers();
        let mut activity = self.listener.activity();
        let job = activity.pending.get_mut(key).ok_or("Transfer no longer pending")?;
        if !peers.iter().any(|p| p.trusted && p.id == job.peer) {
            return Err("Paired device unavailable".into());
        }
        if automatic {
            if !job.due() { return Err("Transfer is not ready to retry".into()); }
            job.retries += 1;
        }
        job.manual = !automatic;
        if let Err(error) = job.save() {
            job.manual = true;
            return Err(error.into());
        }
        let job = activity.pending.remove(key).unwrap();
        drop(activity);
        self.launch(job)
    }

    fn resume_ready(&self) {
        let Some(ferry) = &self.ferry else { return };
        let due: Vec<_> = self.listener.activity().pending.iter()
            .filter(|(_, job)| job.due()).map(|(key, job)| (key.clone(), job.peer.clone())).collect();
        if due.is_empty() { return; }
        let peers = ferry.peers();
        for (key, peer) in due {
            if peers.iter().any(|p| p.trusted && p.id == peer) {
                if let Err(error) = self.retry(&key, true) {
                    self.listener.activity().notice = Some(error.to_string());
                }
            }
        }
    }

    fn snapshot(&self) -> Value {
        let peers: Vec<_> = self.ferry.iter().flat_map(|f| f.peers()).map(|p| {
            json!({"id":p.id, "name":p.name, "os":p.os, "trusted":p.trusted})
        }).collect();
        let trusted: Vec<_> = self.ferry.iter().flat_map(|f| f.trusted()).map(|p| {
            json!({"id":p.id, "name":p.name})
        }).collect();
        let everyone = self.ferry.as_ref().is_some_and(|f| f.visibility() == Visibility::Everyone);
        let mut activity = self.listener.activity();
        let mut completed = 0;
        let expired: Vec<_> = activity.transfers.iter().rev().filter_map(|(&id, t)| {
            if t.result.is_some() { completed += 1; }
            (completed > 20 && t.result.is_some()).then_some(id)
        }).collect();
        for id in expired { activity.transfers.remove(&id); }
        let snapshot = json!({"name":self.name, "peers":peers, "trusted":trusted, "everyone":everyone, "activity":&*activity});
        activity.received.clear();
        activity.notice = None;
        snapshot
    }
}

pub fn request(current: &mut Option<Session>, input: &str) -> Result<Value> {
    let command: Command = serde_json::from_str(input)?;
    match command {
        Command::Start { name, state, inbox, enabled, alias, auto_accept } => {
            if current.is_none() {
                let config = Config {
                    name: if alias.is_empty() { name } else { alias },
                    os: std::env::consts::OS.into(), state_dir: state, inbox,
                    auto_accept_trusted: auto_accept, port: 0, discovery: !cfg!(target_os = "ios"),
                    everyone_minutes: 10, local_only: false,
                };
                *current = Some(Session::start(config, enabled)?);
            }
            #[cfg(target_os = "ios")]
            if let Some(session) = current.as_ref() && let Some(ferry) = &session.ferry {
                return Ok(json!({"id":ferry.id(), "port":ferry.port(), "name":session.name}));
            }
            return Ok(json!({}));
        }
        Command::Stop => {
            if let Some(ferry) = current.take().and_then(|session| session.ferry) { ferry.stop(); }
            return Ok(json!({}));
        }
        _ => {}
    }
    let session = current.as_ref().ok_or("Ferry is offline")?;
    if matches!(command, Command::Poll) {
        session.resume_ready();
        return Ok(session.snapshot());
    }
    if matches!(command, Command::Progress) {
        let activity = session.listener.activity();
        let active: BTreeMap<_, _> = activity.transfers.iter().filter(|(_, transfer)| transfer.result.is_none()).collect();
        return Ok(json!({"transfers":active}));
    }
    if let Command::Discard { ref job } = command {
        let mut activity = session.listener.activity();
        activity.pending.get(job).ok_or("Transfer no longer pending")?.discard()?;
        activity.pending.remove(job);
        return Ok(json!({}));
    }
    if matches!(command, Command::Inbox) { return inbox_files(&session.inbox); }
    let ferry = session.ferry.as_ref().ok_or("Ferry is turned off")?;
    let listener = &session.listener;
    match command {
        Command::Start { .. } | Command::Stop | Command::Poll | Command::Progress | Command::Discard { .. } | Command::Inbox => unreachable!(),
        Command::Retry { job } => return Ok(json!({"id":session.retry(&job, false)?})),
        Command::Forget { peer } => {
            let mut activity = listener.activity();
            for job in activity.pending.values_mut().filter(|job| job.peer == peer) {
                job.manual = true;
                job.save()?;
            }
            drop(activity);
            ferry.forget(peer)?;
        }
        Command::Refresh => ferry.refresh(),
        #[cfg(target_os = "ios")]
        Command::Bonjour { id, port, addrs, txt } => ferry.bonjour_service(id, port, addrs, txt),
        #[cfg(target_os = "ios")]
        Command::BonjourError { reason } => listener.activity().discovery_error = reason,
        Command::Visible { everyone } => ferry.set_visibility(if everyone { Visibility::Everyone } else { Visibility::Trusted }),
        Command::Pair { peer } => ferry.pair(peer)?,
        Command::Confirm { peer, code, yes } => {
            let mut activity = listener.activity();
            if activity.codes.get(&peer) != Some(&code) { return Err("Pairing code expired".into()); }
            activity.codes.remove(&peer);
            drop(activity);
            ferry.confirm_pairing(peer, yes);
        }
        Command::Answer { offer, yes } => {
            let mut activity = listener.activity();
            let pending = activity.offers.remove(&offer).ok_or("Offer expired")?;
            if yes {
                let id = pending["transfer"].as_u64().ok_or("Missing transfer ID")?;
                activity.transfers.insert(id, Transfer {
                    incoming: true, label: format!("From {}", pending["name"].as_str().unwrap_or("device")),
                    total: pending["bytes"].as_u64().unwrap_or_default(), ..Transfer::default()
                });
                drop(activity);
                ferry.accept(offer, session.inbox.clone());
            } else {
                drop(activity);
                ferry.reject(offer);
            }
        }
        Command::Send { peer, paths } => {
            let target = ferry.peers().into_iter().find(|p| p.id == peer && p.trusted).ok_or("Paired device unavailable")?;
            if paths.is_empty() { return Err("Choose files first".into()); }
            let label = format!("To {} · {}", target.name, Path::new(&paths[0]).file_name().unwrap_or_default().to_string_lossy());
            let job = Job::create(&session.outbox, peer, label, &paths)?;
            match session.launch(job) {
                Ok(id) => return Ok(json!({"id":id})),
                Err(error) => listener.activity().notice = Some(error.to_string()),
            }
        }
        Command::Cancel { id } => {
            let mut activity = listener.activity();
            if let Some(job) = activity.sending.get_mut(&id) {
                job.manual = true;
                if let Err(error) = job.save() { activity.notice = Some(error.to_string()); }
            }
            drop(activity);
            ferry.cancel(id);
        }
    }
    Ok(json!({}))
}

fn inbox_files(inbox: &str) -> Result<Value> {
    let mut paths = Vec::new();
    let mut directories = vec![std::path::PathBuf::from(inbox)];
    while let Some(dir) = directories.pop() {
        for item in std::fs::read_dir(dir)? {
            let item = item?;
            if item.file_name().to_string_lossy().ends_with(".ferrying") { continue; }
            let kind = item.file_type()?;
            if kind.is_dir() { directories.push(item.path()); }
            if kind.is_file() { paths.push(item.path()); }
        }
    }
    paths.sort();
    Ok(json!({"paths":paths}))
}
