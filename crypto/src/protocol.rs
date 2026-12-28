// SPDX-License-Identifier: GPL-3.0-or-later

//! The messages and the commands.
//!
//! A request is `{"id": 1, "command": "hello", "args": {}}`.  Its reply is
//! `{"id": 1, "result": {...}}` or
//! `{"id": 1, "error": {"code": "...", "message": "..."}}`.
//!
//! `init` opens the key store.  With `"replace": true` it deletes the keys
//! in it first.  Without `passphrase` it opens nothing, and its error is
//! `store_locked` or `store_passphrase`.
//!
//! The other commands need the open store, else their error is
//! `not_initialized`.  `receive_sync_changes` stores the encryption sections
//! of a sync response and names the room keys in them.
//! `outgoing_requests` lists what has to be sent to the server, and
//! `mark_request_as_sent` takes the answer.  The `body` and the `response` of
//! a request are strings holding JSON, so that Emacs passes them on
//! unchanged.  `update_tracked_users` names users whose devices are needed.
//!
//! `decrypt` returns the type and the content of an encrypted event, also as
//! a string holding JSON.  An event that is not decrypted is an error whose
//! code tells why.
//!
//! `encrypt` takes the `content` of an event as a string holding JSON, and
//! the kinds of requests in `done` that were answered for this event.  It
//! returns either `requests` to answer before it is called again, or the
//! encrypted `content`, also a string.
//!
//! `decrypt_attachment` needs no open store.  Given the `file` object of an
//! event, it decrypts the file `source` into the new file `target`.  Its
//! errors are `wrong_hash` and `file_error`, and leave no `target`.
//!
//! `encrypt_attachment` needs no open store either.  It encrypts the file
//! `source` into the new file `target` with a new key, and returns the `file`
//! object without `url`.  Its error is `file_error`, and leaves no `target`.

use std::collections::{BTreeMap, HashMap};
use std::fs::{File, OpenOptions, TryLockError};
use std::io::{self, Read, Write};
use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use matrix_sdk_common::deserialized_responses::{
    UnableToDecryptReason, VerificationLevel, VerificationState, WithheldCode,
};
use matrix_sdk_crypto::types::events::room::encrypted::EncryptedEvent;
use matrix_sdk_crypto::types::requests::AnyOutgoingRequest;
use matrix_sdk_crypto::{
    AttachmentDecryptor, AttachmentEncryptor, CollectStrategy, DecryptionSettings,
    EncryptionSettings, EncryptionSyncChanges, MediaEncryptionInfo, OlmMachine, OlmMachineBuilder,
    RoomEventDecryptionResult, TrustRequirement,
};
use matrix_sdk_sqlite::{OpenStoreError, SqliteCryptoStore};
use matrix_sdk_store_encryption::Error as CipherError;
use ruma::api::client::keys::{claim_keys, get_keys, upload_keys, upload_signatures};
use ruma::api::client::sync::sync_events::DeviceLists;
use ruma::api::client::to_device::send_event_to_device;
use ruma::api::{IncomingResponse, IncomingResponseExt};
use ruma::events::room::history_visibility::HistoryVisibility;
use ruma::events::{AnyMessageLikeEventContent, AnyToDeviceEvent};
use ruma::serde::Raw;
use ruma::{
    OneTimeKeyAlgorithm, OwnedDeviceId, OwnedTransactionId, OwnedUserId, TransactionId, UInt,
    UserId,
};
use serde::de::{DeserializeOwned, IgnoredAny};
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;
use serde_json::{Map, Value, json};

/// Version of the protocol, the same as `neoment-crypto-protocol-version`.
pub const PROTOCOL_VERSION: u32 = 6;

#[derive(Debug, Serialize)]
pub struct Reply {
    /// Id of the request, null when it could not be read.
    id: Option<u64>,
    #[serde(flatten)]
    outcome: Outcome,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "lowercase")]
enum Outcome {
    Result(Value),
    Error(Error),
}

#[derive(Debug, Serialize)]
struct Error {
    code: &'static str,
    message: String,
}

impl Error {
    fn new(code: &'static str, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
        }
    }

    /// The parser's own errors quote the offending value, which could be the
    /// passphrase, so they are not used.
    fn bad_request() -> Self {
        Self::new("bad_request", "Malformed request")
    }
}

/// What to do after a reply was sent.
#[derive(Debug, PartialEq, Eq)]
pub enum Flow {
    Continue,
    Exit,
}

#[derive(Deserialize)]
struct InitArgs {
    user_id: OwnedUserId,
    device_id: OwnedDeviceId,
    store_path: PathBuf,
    passphrase: Option<String>,
    #[serde(default)]
    replace: bool,
}

#[derive(Deserialize)]
struct SyncArgs {
    to_device: Vec<Raw<AnyToDeviceEvent>>,
    device_lists: DeviceLists,
    one_time_keys_count: BTreeMap<OneTimeKeyAlgorithm, UInt>,
    /// None when the server sent no list, which differs from an empty one.
    unused_fallback_key_types: Option<Vec<OneTimeKeyAlgorithm>>,
    next_batch: Option<String>,
}

#[derive(Deserialize)]
struct SentArgs {
    id: OwnedTransactionId,
    #[serde(rename = "type")]
    kind: RequestKind,
    response: String,
}

#[derive(Deserialize)]
struct TrackArgs {
    users: Vec<String>,
}

#[derive(Deserialize)]
struct DecryptArgs {
    room_id: ruma::OwnedRoomId,
    event: Raw<EncryptedEvent>,
}

#[derive(Deserialize)]
struct EncryptArgs {
    room_id: ruma::OwnedRoomId,
    users: Vec<String>,
    settings: RoomSettings,
    event_type: String,
    content: String,
    done: Vec<RequestKind>,
}

/// All but the history visibility is as it was set in the room, so it can be
/// anything.
#[derive(Deserialize)]
struct RoomSettings {
    #[serde(default)]
    algorithm: Value,
    #[serde(default)]
    rotation_period_ms: Value,
    #[serde(default)]
    rotation_period_msgs: Value,
    history_visibility: HistoryVisibility,
}

#[derive(Deserialize)]
struct DecryptAttachmentArgs {
    file: MediaEncryptionInfo,
    source: PathBuf,
    target: PathBuf,
}

#[derive(Deserialize)]
struct EncryptAttachmentArgs {
    source: PathBuf,
    target: PathBuf,
}

/// What is taken from a decrypted event.  Its sender and the like are known
/// from the encrypted one, and anything else is not trusted.
#[derive(Deserialize, Serialize)]
struct DecryptedEvent {
    #[serde(rename = "type")]
    kind: Value,
    content: Value,
}

/// The kinds of requests, in the order they are sent.  Queries are last,
/// since they can be many and slow.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
enum RequestKind {
    KeysUpload,
    KeysClaim,
    ToDevice,
    SignatureUpload,
    KeysQuery,
}

/// The lock of a key store.  Closing the file is not enough to release it: a
/// process that is just being started has a copy of each open file.
struct StoreLock(File);

impl Drop for StoreLock {
    fn drop(&mut self) {
        let _ = self.0.unlock();
    }
}

/// The open key store.  The lock is the last field, so it is released after
/// the store is closed.
struct Session {
    machine: OlmMachine,
    _lock: StoreLock,
}

#[derive(Default)]
pub struct Dispatcher {
    greeted: bool,
    session: Option<Session>,
}

impl Dispatcher {
    /// Run the request in LINE.
    pub async fn handle_line(&mut self, line: &[u8]) -> (Reply, Flow) {
        // The arguments are parsed later, so one event nested too deeply does
        // not make the whole line unreadable.
        let request: HashMap<String, Box<RawValue>> =
            serde_json::from_slice(line).unwrap_or_default();
        let field = |name: &str| -> Value {
            request
                .get(name)
                .and_then(|value| serde_json::from_str(value.get()).ok())
                .unwrap_or_default()
        };
        let id = field("id").as_u64();
        let command = field("command");
        let result = match (id, command.as_str(), request.get("args")) {
            (Some(_), Some(command), Some(args)) => self.run(command, args).await,
            _ => Err(Error::bad_request()),
        };
        let flow = match (&result, command.as_str()) {
            (Ok(_), Some("shutdown")) => Flow::Exit,
            _ => Flow::Continue,
        };
        let outcome = match result {
            Ok(value) => Outcome::Result(value),
            Err(error) => Outcome::Error(error),
        };
        (Reply { id, outcome }, flow)
    }

    async fn run(&mut self, command: &str, args: &RawValue) -> Result<Value, Error> {
        if !args.get().starts_with('{') {
            return Err(Error::bad_request());
        }
        if command == "hello" {
            self.greeted = true;
            return Ok(json!({
                "protocol": PROTOCOL_VERSION,
                "version": env!("CARGO_PKG_VERSION"),
            }));
        }
        if !self.greeted {
            return Err(Error::new(
                "hello_required",
                "The first command must be hello",
            ));
        }
        match command {
            "generate_passphrase" => generate_passphrase(),
            "init" => self.init(args).await,
            "receive_sync_changes" => receive_sync_changes(self.machine()?, args).await,
            "outgoing_requests" => outgoing_requests(self.machine()?).await,
            "mark_request_as_sent" => mark_request_as_sent(self.machine()?, args).await,
            "update_tracked_users" => update_tracked_users(self.machine()?, args).await,
            "decrypt" => decrypt(self.machine()?, args).await,
            "encrypt" => encrypt(self.machine()?, args).await,
            "decrypt_attachment" => decrypt_attachment(args),
            "encrypt_attachment" => encrypt_attachment(args),
            "shutdown" => Ok(json!({})),
            _ => Err(Error::new("unknown_command", "Unknown command")),
        }
    }

    fn machine(&self) -> Result<&OlmMachine, Error> {
        match &self.session {
            Some(session) => Ok(&session.machine),
            None => Err(Error::new("not_initialized", "The key store is not open")),
        }
    }

    async fn init(&mut self, args: &RawValue) -> Result<Value, Error> {
        let args: InitArgs = parse_args(args)?;
        if self.session.is_some() {
            return Err(Error::new(
                "already_initialized",
                "The key store is already open",
            ));
        }
        self.session = Some(open_session(args).await?);
        Ok(json!({}))
    }
}

fn parse_args<T: DeserializeOwned>(args: &RawValue) -> Result<T, Error> {
    serde_json::from_str(args.get()).map_err(|_| Error::bad_request())
}

/// Return 32 random bytes as 64 hexadecimal digits.
fn generate_passphrase() -> Result<Value, Error> {
    let mut bytes = [0; 32];
    getrandom::fill(&mut bytes)
        .map_err(|_| Error::new("random_error", "The system gave no random bytes"))?;
    let passphrase: String = bytes.iter().map(|byte| format!("{byte:02x}")).collect();
    Ok(json!({ "passphrase": passphrase }))
}

fn store_error(message: impl Into<String>) -> Error {
    Error::new("store_error", message)
}

fn wrong_passphrase() -> Error {
    Error::new(
        "store_passphrase",
        "The passphrase does not open the key store",
    )
}

fn open_error(error: OpenStoreError) -> Error {
    match error {
        OpenStoreError::InitCipher(CipherError::Encryption(_)) => wrong_passphrase(),
        // A migration reads decrypted data, which its error could quote.
        OpenStoreError::Migration(_) => store_error("Could not update the key store"),
        error => store_error(error.to_string()),
    }
}

/// Delete the database in DIRECTORY, but not the lock.
fn delete_database(directory: &Path) -> io::Result<()> {
    // The database is last: a log without its database could be applied to a
    // new one.
    for suffix in ["-wal", "-shm", "-journal", ""] {
        let file = directory.join(format!("matrix-sdk-crypto.sqlite3{suffix}"));
        match std::fs::remove_file(file) {
            Err(error) if error.kind() != io::ErrorKind::NotFound => return Err(error),
            _ => {}
        }
    }
    Ok(())
}

/// Lock and open the store of ARGS, creating it when missing.
async fn open_session(args: InitArgs) -> Result<Session, Error> {
    let lock = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(args.store_path.join("lock"))
        .map_err(|error| store_error(error.to_string()))?;
    lock.try_lock().map_err(|error| match error {
        TryLockError::WouldBlock => {
            Error::new("store_locked", "Another process is using the key store")
        }
        TryLockError::Error(error) => store_error(error.to_string()),
    })?;
    let lock = StoreLock(lock);
    let passphrase = args.passphrase.ok_or_else(wrong_passphrase)?;
    if args.replace {
        delete_database(&args.store_path).map_err(|error| store_error(error.to_string()))?;
    }
    let store = SqliteCryptoStore::open(&args.store_path, Some(&passphrase))
        .await
        .map_err(open_error)?;
    let machine = OlmMachineBuilder::new(&args.user_id, &args.device_id)
        .with_crypto_store(Arc::new(store))
        .build()
        .await
        .map_err(|_| store_error("Could not load the keys of this device"))?;
    Ok(Session {
        machine,
        _lock: lock,
    })
}

/// Nothing can be verified yet.
fn decryption_settings() -> DecryptionSettings {
    DecryptionSettings {
        sender_device_trust_requirement: TrustRequirement::Untrusted,
    }
}

/// Store the encryption sections of a sync response.  The decrypted events
/// are dropped.
async fn receive_sync_changes(machine: &OlmMachine, args: &RawValue) -> Result<Value, Error> {
    let args: SyncArgs = parse_args(args)?;
    let changes = EncryptionSyncChanges {
        to_device_events: args.to_device,
        changed_devices: &args.device_lists,
        one_time_keys_counts: &args.one_time_keys_count,
        unused_fallback_keys: args.unused_fallback_key_types.as_deref(),
        next_batch_token: args.next_batch,
    };
    let (_, keys) = machine
        .receive_sync_changes(changes, &decryption_settings())
        .await
        .map_err(|_| store_error("Could not store the encryption data of a sync"))?;
    let keys: Vec<_> = keys
        .iter()
        .map(|key| json!({"room_id": key.room_id, "session_id": key.session_id}))
        .collect();
    Ok(json!({ "room_keys": keys }))
}

async fn outgoing_requests(machine: &OlmMachine) -> Result<Value, Error> {
    let error = |_| store_error("Could not list the requests for the encryption keys");
    let mut requests: Vec<_> = machine
        .outgoing_requests()
        .await
        .map_err(error)?
        .iter()
        .filter_map(|request| describe_request(request.request_id(), request.request()))
        .collect();
    // Without users, these are the claims that repair broken sessions.
    let claim = machine
        .get_missing_sessions(std::iter::empty())
        .await
        .map_err(error)?;
    if let Some((id, claim)) = claim {
        requests.extend(describe_request(&id, &AnyOutgoingRequest::KeysClaim(claim)));
    }
    requests.sort_by_key(|(kind, _)| *kind);
    let requests: Vec<_> = requests.into_iter().map(|(_, request)| request).collect();
    Ok(json!({ "requests": requests }))
}

/// Return the kind of REQUEST and what Emacs needs to send it.
fn describe_request(
    id: &TransactionId,
    request: &AnyOutgoingRequest,
) -> Option<(RequestKind, Value)> {
    let mut event_type = None;
    let (kind, body) = match request {
        AnyOutgoingRequest::KeysUpload(request) => {
            let mut body = json!({
                "one_time_keys": request.one_time_keys,
                "fallback_keys": request.fallback_keys,
            });
            if let Some(keys) = &request.device_keys {
                body["device_keys"] = json!(keys);
            }
            (RequestKind::KeysUpload, body)
        }
        AnyOutgoingRequest::KeysQuery(request) => (
            RequestKind::KeysQuery,
            json!({"device_keys": request.device_keys}),
        ),
        AnyOutgoingRequest::KeysClaim(request) => (
            RequestKind::KeysClaim,
            json!({"one_time_keys": request.one_time_keys}),
        ),
        AnyOutgoingRequest::ToDeviceRequest(request) => {
            event_type = Some(request.event_type.to_string());
            let body = json!({"messages": request.messages});
            (RequestKind::ToDevice, body)
        }
        AnyOutgoingRequest::SignatureUpload(request) => {
            (RequestKind::SignatureUpload, json!(request.signed_keys))
        }
        // Only verification in rooms needs it, which Neoment does not have.
        AnyOutgoingRequest::RoomMessage(_) => return None,
    };
    let mut value = json!({"id": id, "type": kind, "body": body.to_string()});
    if let Some(event_type) = event_type {
        value["event_type"] = json!(event_type);
    }
    Some((kind, value))
}

/// Parse the body of a successful response, which must be a JSON object.
fn parse_response<T: IncomingResponse>(text: &str) -> Result<T, Error> {
    // An empty body would be read as an empty object, and the type of some
    // responses accepts anything.
    serde_json::from_str::<HashMap<String, IgnoredAny>>(text).map_err(|_| Error::bad_request())?;
    T::try_from_http_response(http::Response::new(text.as_bytes()))
        .map_err(|_| Error::bad_request())
}

async fn mark_request_as_sent(machine: &OlmMachine, args: &RawValue) -> Result<Value, Error> {
    let args: SentArgs = parse_args(args)?;
    let (id, text) = (&args.id, args.response.as_str());
    let result = match args.kind {
        RequestKind::KeysUpload => {
            let response: upload_keys::v3::Response = parse_response(text)?;
            machine.mark_request_as_sent(id, &response).await
        }
        RequestKind::KeysClaim => {
            let response: claim_keys::v3::Response = parse_response(text)?;
            machine.mark_request_as_sent(id, &response).await
        }
        RequestKind::ToDevice => {
            let response: send_event_to_device::v3::Response = parse_response(text)?;
            machine.mark_request_as_sent(id, &response).await
        }
        RequestKind::SignatureUpload => {
            let response: upload_signatures::v3::Response = parse_response(text)?;
            machine.mark_request_as_sent(id, &response).await
        }
        RequestKind::KeysQuery => {
            let response: get_keys::v3::Response = parse_response(text)?;
            machine.mark_request_as_sent(id, &response).await
        }
    };
    result.map_err(|_| store_error("Could not store an answer of the server"))?;
    Ok(json!({}))
}

/// Ids that are not valid are skipped.
fn parse_users(users: &[String]) -> Vec<OwnedUserId> {
    users
        .iter()
        .filter_map(|user| UserId::parse(user).ok())
        .collect()
}

async fn track_users(machine: &OlmMachine, users: &[OwnedUserId]) -> Result<(), Error> {
    machine
        .update_tracked_users(users.iter().map(Deref::deref))
        .await
        .map_err(|_| store_error("Could not store the users of the encrypted rooms"))
}

async fn update_tracked_users(machine: &OlmMachine, args: &RawValue) -> Result<Value, Error> {
    let args: TrackArgs = parse_args(args)?;
    track_users(machine, &parse_users(&args.users)).await?;
    Ok(json!({}))
}

/// Return the error of an event that is not decrypted.
fn not_decrypted(code: &'static str) -> Error {
    Error::new(code, "The event could not be decrypted")
}

fn failure_code(reason: &UnableToDecryptReason) -> &'static str {
    match reason {
        UnableToDecryptReason::MissingMegolmSession { withheld_code } => match withheld_code {
            None => "missing_key",
            Some(WithheldCode::Unverified) => "withheld_unverified",
            Some(_) => "withheld",
        },
        UnableToDecryptReason::UnknownMegolmMessageIndex => "unknown_index",
        _ => "undecryptable",
    }
}

async fn decrypt(machine: &OlmMachine, args: &RawValue) -> Result<Value, Error> {
    let args: DecryptArgs = parse_args(args)?;
    let result = machine
        .try_decrypt_room_event(&args.event, &args.room_id, &decryption_settings())
        .await
        .map_err(|_| store_error("Could not read the key of an event"))?;
    let decrypted = match result {
        RoomEventDecryptionResult::Decrypted(decrypted) => decrypted,
        RoomEventDecryptionResult::UnableToDecrypt(info) => {
            return Err(not_decrypted(failure_code(&info.reason)));
        }
    };
    // The server could present the message of one user as that of another.
    if matches!(
        decrypted.encryption_info.verification_state,
        VerificationState::Unverified(VerificationLevel::MismatchedSender)
    ) {
        return Err(not_decrypted("mismatched_sender"));
    }
    let event: DecryptedEvent = serde_json::from_str(decrypted.event.json().get())
        .map_err(|_| not_decrypted("undecryptable"))?;
    Ok(json!({ "event": json!(event).to_string() }))
}

fn encryption_settings(settings: RoomSettings) -> Result<EncryptionSettings, Error> {
    if settings.algorithm != "m.megolm.v1.aes-sha2" {
        return Err(Error::new(
            "unsupported_algorithm",
            "The encryption algorithm of the room is not supported",
        ));
    }
    // The defaults are Megolm, one week and 100 messages.
    let defaults = EncryptionSettings::default();
    Ok(EncryptionSettings {
        rotation_period: settings
            .rotation_period_ms
            .as_u64()
            .map_or(defaults.rotation_period, Duration::from_millis),
        rotation_period_msgs: settings
            .rotation_period_msgs
            .as_u64()
            .unwrap_or(defaults.rotation_period_msgs),
        history_visibility: settings.history_visibility,
        sharing_strategy: CollectStrategy::AllDevices,
        ..defaults
    })
}

/// Encrypt an event, or return the requests that have to be answered first.
///
/// The library panics when the room has no usable key, and does not notice
/// when a key was not sent.  So it encrypts only right after
/// `share_room_key` had nothing left to send.
async fn encrypt(machine: &OlmMachine, args: &RawValue) -> Result<Value, Error> {
    let args: EncryptArgs = parse_args(args)?;
    // The library panics when the content is not an object.
    serde_json::from_str::<Map<String, Value>>(&args.content).map_err(|_| Error::bad_request())?;
    let content: Raw<AnyMessageLikeEventContent> =
        Raw::from_json_string(args.content).map_err(|_| Error::bad_request())?;
    let settings = encryption_settings(args.settings)?;
    let users = parse_users(&args.users);
    track_users(machine, &users).await?;

    let requests = device_requests(machine, &users, &args.done).await?;
    if !requests.is_empty() {
        return Ok(json!({ "requests": requests }));
    }
    let requests: Vec<_> = machine
        .share_room_key(&args.room_id, users.iter().map(Deref::deref), settings)
        .await
        .map_err(|_| store_error("Could not share the key of a room"))?
        .iter()
        .filter_map(|request| {
            let id = &request.txn_id;
            let request = AnyOutgoingRequest::ToDeviceRequest((**request).clone());
            describe_request(id, &request)
        })
        .map(|(_, request)| request)
        .collect();
    if !requests.is_empty() {
        return Ok(json!({ "requests": requests }));
    }
    let encrypted = machine
        .encrypt_room_event_raw(&args.room_id, &args.event_type, &content)
        .await
        .map_err(|_| store_error("Could not store the key of a room"))?;
    Ok(json!({ "content": encrypted.content.json().get() }))
}

/// Return the requests that are needed before a key can be shared with the
/// devices of USERS, without the kinds in DONE.  A device that is still
/// unknown or without a session then gets no key.
async fn device_requests(
    machine: &OlmMachine,
    users: &[OwnedUserId],
    done: &[RequestKind],
) -> Result<Vec<Value>, Error> {
    let error = |_| store_error("Could not list the requests for the keys of a room");
    let requests: Vec<_> = machine
        .outgoing_requests()
        .await
        .map_err(error)?
        .iter()
        .filter(|request| match request.request() {
            // Without device keys, it only adds one-time keys.
            AnyOutgoingRequest::KeysUpload(upload) => upload.device_keys.is_some(),
            AnyOutgoingRequest::KeysQuery(query) => {
                query.device_keys.keys().any(|user| users.contains(user))
            }
            _ => false,
        })
        .filter_map(|request| describe_request(request.request_id(), request.request()))
        .filter(|(kind, _)| !done.contains(kind))
        .map(|(_, request)| request)
        .collect();
    if !requests.is_empty() || done.contains(&RequestKind::KeysClaim) {
        return Ok(requests);
    }
    let claim = machine
        .get_missing_sessions(users.iter().map(Deref::deref))
        .await
        .map_err(error)?;
    Ok(claim
        .and_then(|(id, claim)| describe_request(&id, &AnyOutgoingRequest::KeysClaim(claim)))
        .map(|(_, request)| request)
        .into_iter()
        .collect())
}

/// Return a function that makes the error of a file.  VERB is what could not
/// be done to it.  This is no `store_error`, after which Emacs starts the
/// helper again.
fn file_error(verb: &str) -> impl Fn(io::Error) -> Error {
    move |error| {
        let message = format!("Could not {verb} the file: {error}");
        Error::new("file_error", message)
    }
}

fn decrypt_attachment(args: &RawValue) -> Result<Value, Error> {
    let args: DecryptAttachmentArgs = parse_args(args)?;
    let mut source = File::open(&args.source).map_err(file_error("decrypt"))?;
    // The error quotes the file object.
    let mut decryptor =
        AttachmentDecryptor::new(&mut source, args.file).map_err(|_| Error::bad_request())?;
    create_file(&mut decryptor, &args.target, "decrypt")?;
    Ok(json!({}))
}

fn encrypt_attachment(args: &RawValue) -> Result<Value, Error> {
    let args: EncryptAttachmentArgs = parse_args(args)?;
    let mut source = File::open(&args.source).map_err(file_error("encrypt"))?;
    let mut encryptor = AttachmentEncryptor::new(&mut source);
    create_file(&mut encryptor, &args.target, "encrypt")?;
    Ok(json!({ "file": encryptor.finish() }))
}

/// Write what SOURCE gives to the new file PATH, and delete that after an
/// error.  VERB is as in `file_error`.
fn create_file(source: &mut impl Read, path: &Path, verb: &str) -> Result<(), Error> {
    let mut target = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(file_error(verb))?;
    let result = copy(source, &mut target, verb);
    drop(target);
    if result.is_err() {
        // Emacs deletes it too.
        let _ = std::fs::remove_file(path);
    }
    result
}

/// Write what SOURCE gives to TARGET.  Only a success at the end tells that
/// the hash of a decrypted file is right.
fn copy(source: &mut impl Read, target: &mut File, verb: &str) -> Result<(), Error> {
    let failed = file_error(verb);
    let mut buffer = vec![0; 64 * 1024];
    loop {
        match source.read(&mut buffer) {
            // Some file systems report a failed write only now.
            Ok(0) => return target.sync_all().map_err(failed),
            Ok(count) => target.write_all(&buffer[..count]).map_err(&failed)?,
            Err(error) if error.kind() == io::ErrorKind::Interrupted => {}
            // Only the error for the hash is not one of the system.
            Err(error) if error.raw_os_error().is_some() => return Err(failed(error)),
            Err(_) => {
                return Err(Error::new(
                    "wrong_hash",
                    "The file is damaged or was changed on the server",
                ));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use matrix_sdk_crypto::olm::ExportedRoomKey;
    use matrix_sdk_crypto::types::requests::ToDeviceRequest;
    use matrix_sdk_crypto::vodozemac::megolm::{GroupSession, InboundGroupSession, SessionConfig};
    use ruma::RoomId;
    use ruma::events::AnyToDeviceEventContent;
    use ruma::to_device::DeviceIdOrAllDevices;

    use super::*;

    fn block_on<T>(future: impl Future<Output = T>) -> T {
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap()
            .block_on(future)
    }

    async fn send(dispatcher: &mut Dispatcher, line: &str) -> Value {
        let (reply, _) = dispatcher.handle_line(line.as_bytes()).await;
        serde_json::to_value(reply).unwrap()
    }

    async fn greeted() -> Dispatcher {
        let mut dispatcher = Dispatcher::default();
        send(&mut dispatcher, r#"{"id":1,"command":"hello","args":{}}"#).await;
        dispatcher
    }

    async fn init_with(dispatcher: &mut Dispatcher, path: &Path, extra: Value) -> Value {
        let mut args = json!({
            "user_id": "@me:example.org",
            "device_id": "DEVICE",
            "store_path": path,
        });
        let extra = extra.as_object().unwrap().clone();
        args.as_object_mut().unwrap().extend(extra);
        let request = json!({"id": 2, "command": "init", "args": args});
        send(dispatcher, &request.to_string()).await
    }

    async fn init(dispatcher: &mut Dispatcher, path: &Path, passphrase: &str) -> Value {
        init_with(dispatcher, path, json!({"passphrase": passphrase})).await
    }

    fn identity_keys(dispatcher: &Dispatcher) -> (String, String) {
        let keys = dispatcher.session.as_ref().unwrap().machine.identity_keys();
        (keys.ed25519.to_base64(), keys.curve25519.to_base64())
    }

    #[test]
    fn hello() {
        block_on(async {
            let mut dispatcher = Dispatcher::default();
            let reply = send(&mut dispatcher, r#"{"id":1,"command":"hello","args":{}}"#).await;
            assert_eq!(
                reply,
                json!({"id": 1, "result": {"protocol": 6, "version": "0.6.0"}})
            );
        });
    }

    #[test]
    fn version_names_the_protocol() {
        let prefix = format!("0.{PROTOCOL_VERSION}.");
        assert!(env!("CARGO_PKG_VERSION").starts_with(&prefix));
    }

    #[test]
    fn hello_required() {
        block_on(async {
            for command in ["init", "generate_passphrase", "shutdown", "nope"] {
                let mut dispatcher = Dispatcher::default();
                let request = json!({"id": 1, "command": command, "args": {}});
                let (reply, flow) = dispatcher.handle_line(request.to_string().as_bytes()).await;
                let reply = serde_json::to_value(reply).unwrap();
                assert_eq!(reply["error"]["code"], "hello_required");
                assert_eq!(flow, Flow::Continue);
            }
        });
    }

    #[test]
    fn unknown_command() {
        block_on(async {
            let mut dispatcher = greeted().await;
            let reply = send(&mut dispatcher, r#"{"id":3,"command":"nope","args":{}}"#).await;
            assert_eq!(
                reply,
                json!({"id": 3, "error": {
                    "code": "unknown_command", "message": "Unknown command"}})
            );
        });
    }

    #[test]
    fn shutdown() {
        block_on(async {
            let mut dispatcher = greeted().await;
            let (reply, flow) = dispatcher
                .handle_line(br#"{"id":4,"command":"shutdown","args":{}}"#)
                .await;
            assert_eq!(
                serde_json::to_value(reply).unwrap(),
                json!({"id": 4, "result": {}})
            );
            assert_eq!(flow, Flow::Exit);
        });
    }

    #[test]
    fn malformed_requests() {
        block_on(async {
            let mut dispatcher = greeted().await;
            for (line, id) in [
                ("hello", Value::Null),
                ("", Value::Null),
                ("\u{0}", Value::Null),
                ("[1]", Value::Null),
                (r#"{"command":"hello","args":{}}"#, Value::Null),
                (r#"{"id":"1","command":"hello","args":{}}"#, Value::Null),
                (r#"{"id":5,"args":{}}"#, json!(5)),
                (r#"{"id":5,"command":7,"args":{}}"#, json!(5)),
                (r#"{"id":5,"command":"hello"}"#, json!(5)),
                (r#"{"id":5,"command":"hello","args":[]}"#, json!(5)),
                (r#"{"id":5,"command":"init","args":{}}"#, json!(5)),
            ] {
                let reply = send(&mut dispatcher, line).await;
                assert_eq!(reply["id"], id, "{line}");
                assert_eq!(reply["error"]["code"], "bad_request", "{line}");
            }
            // The next request works.
            let reply = send(&mut dispatcher, r#"{"id":6,"command":"hello","args":{}}"#).await;
            assert_eq!(reply["result"]["protocol"], PROTOCOL_VERSION);
        });
    }

    #[test]
    fn errors_do_not_repeat_values() {
        block_on(async {
            let mut dispatcher = greeted().await;
            for args in [
                json!({"user_id": "SECRET", "device_id": "D", "store_path": "/", "passphrase": "SECRET"}),
                json!({"user_id": "@me:s", "device_id": "D", "store_path": "/", "passphrase": ["SECRET"]}),
                json!({"user_id": "@me:s", "device_id": {"SECRET": "SECRET"}, "store_path": "/", "passphrase": "SECRET"}),
                json!({"user_id": "@me:s", "device_id": "D", "store_path": "/missing/SECRET", "passphrase": "SECRET"}),
            ] {
                let request = json!({"id": 1, "command": "init", "args": args});
                let reply = send(&mut dispatcher, &request.to_string()).await;
                assert!(reply["error"].is_object());
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
            let reply = send(&mut dispatcher, r#"{"id":1,"command":"SECRET","args":{}}"#).await;
            assert!(!reply.to_string().contains("SECRET"));
        });
    }

    #[test]
    fn passphrases() {
        block_on(async {
            let mut dispatcher = greeted().await;
            let mut passphrases = Vec::new();
            for _ in 0..2 {
                let line = r#"{"id":2,"command":"generate_passphrase","args":{}}"#;
                let reply = send(&mut dispatcher, line).await;
                let passphrase = reply["result"]["passphrase"].as_str().unwrap().to_owned();
                assert_eq!(passphrase.len(), 64);
                assert!(passphrase.bytes().all(|byte| byte.is_ascii_hexdigit()));
                passphrases.push(passphrase);
            }
            assert_ne!(passphrases[0], passphrases[1]);
        });
    }

    #[test]
    fn create_and_reopen() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = greeted().await;
            let reply = init(&mut dispatcher, directory.path(), "right").await;
            assert_eq!(reply, json!({"id": 2, "result": {}}));
            assert!(directory.path().join("matrix-sdk-crypto.sqlite3").exists());
            let keys = identity_keys(&dispatcher);
            let reply = init(&mut dispatcher, directory.path(), "right").await;
            assert_eq!(reply["error"]["code"], "already_initialized");
            drop(dispatcher);

            let mut dispatcher = greeted().await;
            init(&mut dispatcher, directory.path(), "right").await;
            assert_eq!(identity_keys(&dispatcher), keys);
        });
    }

    #[test]
    fn wrong_passphrase() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = greeted().await;
            init(&mut dispatcher, directory.path(), "right").await;
            let keys = identity_keys(&dispatcher);
            drop(dispatcher);

            let mut dispatcher = greeted().await;
            let reply = init(&mut dispatcher, directory.path(), "wrong").await;
            assert_eq!(reply["error"]["code"], "store_passphrase");
            let reply = init(&mut dispatcher, directory.path(), "right").await;
            assert_eq!(reply, json!({"id": 2, "result": {}}));
            assert_eq!(identity_keys(&dispatcher), keys);
        });
    }

    #[test]
    fn replace_locked_store() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut first = greeted().await;
            init(&mut first, path, "old").await;
            let mut second = greeted().await;
            let args = json!({"passphrase": "new", "replace": true});
            let reply = init_with(&mut second, path, args).await;
            assert_eq!(reply["error"]["code"], "store_locked");
            drop(first);
            let reply = init(&mut second, path, "old").await;
            assert_eq!(reply, json!({"id": 2, "result": {}}));
        });
    }

    #[test]
    fn delete_only_the_database() {
        let directory = tempfile::tempdir().unwrap();
        for name in ["", "-wal", "-shm"] {
            let name = format!("matrix-sdk-crypto.sqlite3{name}");
            std::fs::write(directory.path().join(name), "x").unwrap();
        }
        std::fs::write(directory.path().join("lock"), "").unwrap();
        delete_database(directory.path()).unwrap();
        let names: Vec<_> = std::fs::read_dir(directory.path())
            .unwrap()
            .map(|entry| entry.unwrap().file_name())
            .collect();
        assert_eq!(names, ["lock"]);
    }

    #[test]
    fn without_passphrase() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut first = greeted().await;
            for args in [json!({}), json!({"replace": true})] {
                let reply = init_with(&mut first, path, args).await;
                assert_eq!(reply["error"]["code"], "store_passphrase");
                assert!(!path.join("matrix-sdk-crypto.sqlite3").exists());
            }
            init(&mut first, path, "right").await;
            let mut second = greeted().await;
            let reply = init_with(&mut second, path, json!({})).await;
            assert_eq!(reply["error"]["code"], "store_locked");
        });
    }

    #[test]
    fn cipher_errors() {
        // Damaged keys are not a wrong passphrase.
        for error in [
            CipherError::Version(1, 2),
            CipherError::Length(1, 2),
            CipherError::KdfMismatch,
        ] {
            assert_eq!(open_error(error.into()).code, "store_error");
        }
    }

    #[test]
    fn locked_store() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut first = greeted().await;
            init(&mut first, directory.path(), "right").await;
            let mut second = greeted().await;
            let reply = init(&mut second, directory.path(), "right").await;
            assert_eq!(reply["error"]["code"], "store_locked");
            drop(first);
            let reply = init(&mut second, directory.path(), "right").await;
            assert_eq!(reply, json!({"id": 2, "result": {}}));
        });
    }

    #[test]
    fn lock_released_with_a_copy() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut first = greeted().await;
            init(&mut first, directory.path(), "right").await;
            let lock = &first.session.as_ref().unwrap()._lock;
            let _copy = lock.0.try_clone().unwrap();
            drop(first);
            let mut second = greeted().await;
            let reply = init(&mut second, directory.path(), "right").await;
            assert_eq!(reply, json!({"id": 2, "result": {}}));
        });
    }

    #[test]
    fn unusable_path() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = greeted().await;
            let reply = init(&mut dispatcher, &directory.path().join("missing"), "p").await;
            assert_eq!(reply["error"]["code"], "store_error");
            // Not a database.
            let database = directory.path().join("matrix-sdk-crypto.sqlite3");
            std::fs::write(&database, "x".repeat(4096)).unwrap();
            let reply = init(&mut dispatcher, directory.path(), "p").await;
            assert_eq!(reply["error"]["code"], "store_error");
            // The lock was released.
            std::fs::remove_file(&database).unwrap();
            let reply = init(&mut dispatcher, directory.path(), "p").await;
            assert_eq!(reply, json!({"id": 2, "result": {}}));
        });
    }

    const ME: &str = "@me:example.org";
    const ROOM: &str = "!r:example.org";

    /// Return a dispatcher with the open store in PATH.
    async fn opened(path: &Path) -> Dispatcher {
        let mut dispatcher = greeted().await;
        let reply = init(&mut dispatcher, path, "p").await;
        assert_eq!(reply, json!({"id": 2, "result": {}}));
        dispatcher
    }

    async fn call(dispatcher: &mut Dispatcher, command: &str, args: Value) -> Value {
        let request = json!({"id": 9, "command": command, "args": args});
        send(dispatcher, &request.to_string()).await
    }

    fn sync_args(to_device: Value) -> Value {
        json!({
            "to_device": to_device,
            "device_lists": {"changed": [], "left": []},
            "one_time_keys_count": {"signed_curve25519": 50},
            "next_batch": "s1",
        })
    }

    async fn requests(dispatcher: &mut Dispatcher) -> Vec<Value> {
        let reply = call(dispatcher, "outgoing_requests", json!({})).await;
        reply["result"]["requests"].as_array().unwrap().clone()
    }

    fn kinds(requests: &[Value]) -> Vec<&str> {
        requests
            .iter()
            .map(|request| request["type"].as_str().unwrap())
            .collect()
    }

    fn body(request: &Value) -> Value {
        serde_json::from_str(request["body"].as_str().unwrap()).unwrap()
    }

    async fn mark(dispatcher: &mut Dispatcher, request: &Value, response: &str) -> Value {
        let args = json!({
            "id": request["id"], "type": request["type"], "response": response,
        });
        call(dispatcher, "mark_request_as_sent", args).await
    }

    /// Answer the first upload and query of DISPATCHER.  Return the upload.
    async fn settle(dispatcher: &mut Dispatcher) -> Value {
        let requests = requests(dispatcher).await;
        assert_eq!(kinds(&requests), ["keys_upload", "keys_query"]);
        let upload = body(&requests[0]);
        let done = json!({"id": 9, "result": {}});
        let response = json!({"one_time_key_counts": {"signed_curve25519": 50}});
        let reply = mark(dispatcher, &requests[0], &response.to_string()).await;
        assert_eq!(reply, done);
        let response = json!({"device_keys": {ME: {"DEVICE": upload["device_keys"]}}});
        let reply = mark(dispatcher, &requests[1], &response.to_string()).await;
        assert_eq!(reply, done);
        upload
    }

    #[test]
    fn not_initialized() {
        block_on(async {
            let mut dispatcher = greeted().await;
            for command in [
                "receive_sync_changes",
                "outgoing_requests",
                "mark_request_as_sent",
                "update_tracked_users",
                "decrypt",
                "encrypt",
            ] {
                let reply = call(&mut dispatcher, command, json!({})).await;
                assert_eq!(reply["error"]["code"], "not_initialized", "{command}");
            }
        });
    }

    #[test]
    fn first_requests() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let query = &requests(&mut dispatcher).await[1];
            assert_eq!(body(query), json!({"device_keys": {ME: []}}));
            let upload = settle(&mut dispatcher).await;
            assert_eq!(upload["device_keys"]["user_id"], ME);
            assert_eq!(upload["device_keys"]["device_id"], "DEVICE");
            assert!(upload["device_keys"]["signatures"][ME].is_object());
            assert!(!upload["one_time_keys"].as_object().unwrap().is_empty());
            assert_eq!(upload["fallback_keys"], json!({}));
            assert!(requests(&mut dispatcher).await.is_empty());
        });
    }

    #[test]
    fn upload_after_reopening() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut uploads = Vec::new();
            for _ in 0..2 {
                let mut dispatcher = opened(directory.path()).await;
                let upload = body(&requests(&mut dispatcher).await[0]);
                let keys = upload["one_time_keys"].as_object().unwrap();
                let ids: Vec<_> = keys.keys().cloned().collect();
                uploads.push((ids, upload["device_keys"]["keys"].clone()));
            }
            assert!(!uploads[0].0.is_empty());
            assert_eq!(uploads[0], uploads[1]);

            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            drop(dispatcher);
            let mut dispatcher = opened(directory.path()).await;
            assert!(requests(&mut dispatcher).await.is_empty());
        });
    }

    #[test]
    fn unusable_responses() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let offered = requests(&mut dispatcher).await;
            for (request, response) in [
                (&offered[0], "<html>SECRET</html>"),
                (&offered[0], ""),
                (&offered[0], "{}"),
                (&offered[0], r#"{"one_time_key_counts":"SECRET"}"#),
                (&offered[1], ""),
                (&offered[1], "[]"),
                (&offered[1], r#"{"device_keys":["SECRET"]}"#),
            ] {
                let reply = mark(&mut dispatcher, request, response).await;
                assert_eq!(reply["error"]["code"], "bad_request", "{response}");
                assert!(!reply.to_string().contains("SECRET"));
            }
            for kind in ["to_device", "keys_claim", "signature_upload", "SECRET"] {
                let request = json!({"id": "t", "type": kind});
                let reply = mark(&mut dispatcher, &request, "SECRET").await;
                assert_eq!(reply["error"]["code"], "bad_request", "{kind}");
                assert!(!reply.to_string().contains("SECRET"));
            }
            settle(&mut dispatcher).await;
        });
    }

    #[test]
    fn tracked_users() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            for _ in 0..2 {
                let args = json!({"users": ["not an id", "@bob:example.org"]});
                let reply = call(&mut dispatcher, "update_tracked_users", args).await;
                assert_eq!(reply, json!({"id": 9, "result": {}}));
                let requests = requests(&mut dispatcher).await;
                assert_eq!(kinds(&requests), ["keys_query"]);
                assert_eq!(
                    body(&requests[0]),
                    json!({"device_keys": {"@bob:example.org": []}})
                );
            }
        });
    }

    #[test]
    fn fallback_keys() {
        block_on(async {
            for (types, created) in [(None, false), (Some(json!([])), true)] {
                let directory = tempfile::tempdir().unwrap();
                let mut dispatcher = opened(directory.path()).await;
                let mut args = sync_args(json!([]));
                if let Some(types) = types {
                    args["unused_fallback_key_types"] = types;
                }
                let reply = call(&mut dispatcher, "receive_sync_changes", args).await;
                assert_eq!(reply, json!({"id": 9, "result": {"room_keys": []}}));
                let upload = body(&requests(&mut dispatcher).await[0]);
                let keys = upload["fallback_keys"].as_object().unwrap();
                assert_ne!(keys.is_empty(), created);
            }
        });
    }

    #[test]
    fn malformed_arguments() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let mut changed = sync_args(json!([]));
            changed["device_lists"] = json!({"changed": ["SECRET"]});
            let mut count = sync_args(json!([]));
            count["one_time_keys_count"] = json!({"signed_curve25519": "SECRET"});
            for (command, args) in [
                ("receive_sync_changes", json!({"SECRET": "SECRET"})),
                ("receive_sync_changes", sync_args(json!("SECRET"))),
                ("receive_sync_changes", changed),
                ("receive_sync_changes", count),
                ("update_tracked_users", json!({"users": "SECRET"})),
                ("mark_request_as_sent", json!({"id": "SECRET"})),
                ("decrypt", json!({"room_id": ROOM})),
                ("decrypt", json!({"room_id": "SECRET", "event": {}})),
            ] {
                let reply = call(&mut dispatcher, command, args).await;
                assert_eq!(reply["error"]["code"], "bad_request", "{command}");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
        });
    }

    #[test]
    fn store_errors() {
        // The errors of the library could quote what was stored.
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let session = dispatcher.session.as_ref().unwrap();
            session.machine.store().close().await.unwrap();
            let args = json!({"users": ["@SECRET:example.org"]});
            let content = json!({"body": "SECRET"});
            for (command, args) in [
                ("update_tracked_users", args),
                ("encrypt", encrypt_args(&["@SECRET:example.org"], &content)),
            ] {
                let reply = call(&mut dispatcher, command, args).await;
                assert_eq!(reply["error"]["code"], "store_error", "{command}");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
        });
    }

    /// Return an event with a room key for the device of UPLOAD, and the
    /// content of an event encrypted with it.
    async fn room_key_event(room: &RoomId, upload: &Value) -> (Value, Value) {
        let me = UserId::parse(ME).unwrap();
        let sender = UserId::parse("@other:example.org").unwrap();
        let other = OlmMachine::new(&sender, &OwnedDeviceId::from("OTHER")).await;
        other
            .update_tracked_users(std::iter::once(&*me))
            .await
            .unwrap();
        let response = json!({"device_keys": {ME: {"DEVICE": upload["device_keys"]}}});
        let response: get_keys::v3::Response = parse_response(&response.to_string()).unwrap();
        for request in other.outgoing_requests().await.unwrap() {
            if let AnyOutgoingRequest::KeysQuery(_) = request.request() {
                other
                    .mark_request_as_sent(request.request_id(), &response)
                    .await
                    .unwrap();
            }
        }
        let (id, _) = other
            .get_missing_sessions(std::iter::once(&*me))
            .await
            .unwrap()
            .unwrap();
        let keys = upload["one_time_keys"].as_object().unwrap();
        let (key_id, key) = keys.iter().next().unwrap();
        let response = json!({"one_time_keys": {ME: {"DEVICE": {key_id: key}}}});
        let response: claim_keys::v3::Response = parse_response(&response.to_string()).unwrap();
        other.mark_request_as_sent(&id, &response).await.unwrap();
        let shared = other
            .share_room_key(room, std::iter::once(&*me), EncryptionSettings::default())
            .await
            .unwrap();
        let device = DeviceIdOrAllDevices::DeviceId("DEVICE".into());
        let event = json!({
            "type": "m.room.encrypted",
            "sender": sender,
            "content": shared[0].messages[&me][&device],
        });
        let content: Raw<AnyMessageLikeEventContent> =
            Raw::from_json_string(r#"{"body":"hi"}"#.to_owned()).unwrap();
        let encrypted = other
            .encrypt_room_event_raw(room, "m.room.message", &content)
            .await
            .unwrap();
        (event, json!(encrypted.content))
    }

    #[test]
    fn room_keys() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let upload = settle(&mut dispatcher).await;
            let room = RoomId::parse(ROOM).unwrap();
            let (event, content) = room_key_event(&room, &upload).await;
            let malformed = json!({"type": "m.room.encrypted", "sender": 7});
            let args = sync_args(json!([7, malformed, "NESTED", event]));
            let line = json!({"id": 9, "command": "receive_sync_changes", "args": args});
            // Too deep for the parser.
            let nested = format!("{}1{}", "[".repeat(500), "]".repeat(500));
            let line = line.to_string().replace("\"NESTED\"", &nested);
            let keys = json!([{"room_id": ROOM, "session_id": content["session_id"]}]);
            // The library refuses the second one as a replay.
            for expected in [keys, json!([])] {
                let reply = send(&mut dispatcher, &line).await;
                assert_eq!(reply, json!({"id": 9, "result": {"room_keys": expected}}));
            }
        });
    }

    fn encrypted_event(content: Value) -> Value {
        json!({
            "type": "m.room.encrypted",
            "event_id": "$e:example.org",
            "sender": "@other:example.org",
            "origin_server_ts": 1,
            "content": content,
        })
    }

    async fn decrypt_event(dispatcher: &mut Dispatcher, event: &Value) -> Value {
        let args = json!({"room_id": ROOM, "event": event});
        call(dispatcher, "decrypt", args).await
    }

    fn decrypted(reply: &Value) -> Value {
        serde_json::from_str(reply["result"]["event"].as_str().unwrap()).unwrap()
    }

    /// Return an event of SESSION with TEXT inside.
    fn event_with(session: &mut GroupSession, text: &str) -> Value {
        let ciphertext = session.encrypt(text).to_base64();
        encrypted_event(json!({
            "algorithm": "m.megolm.v1.aes-sha2",
            "ciphertext": ciphertext,
            "session_id": session.session_id(),
        }))
    }

    /// Give DISPATCHER the key of SESSION, from its next message on.
    async fn import_key(dispatcher: &Dispatcher, session: &GroupSession) {
        let (signing_key, sender_key) = identity_keys(dispatcher);
        let inbound = InboundGroupSession::new(&session.session_key(), SessionConfig::version_1());
        let key = json!({
            "algorithm": "m.megolm.v1.aes-sha2",
            "room_id": ROOM,
            "sender_key": sender_key,
            "sender_claimed_keys": {"ed25519": signing_key},
            "session_id": session.session_id(),
            "session_key": inbound.export_at_first_known_index().to_base64(),
        });
        let key: ExportedRoomKey = serde_json::from_value(key).unwrap();
        let store = dispatcher.session.as_ref().unwrap().machine.store();
        let result = store.import_exported_room_keys(vec![key], |_, _| {}).await;
        assert_eq!(result.unwrap().imported_count, 1);
    }

    #[test]
    fn decrypt_message() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let upload = settle(&mut dispatcher).await;
            let room = RoomId::parse(ROOM).unwrap();
            let (key, content) = room_key_event(&room, &upload).await;
            let mut event = encrypted_event(content);
            let reply = decrypt_event(&mut dispatcher, &event).await;
            assert_eq!(reply["error"]["code"], "missing_key");

            let args = sync_args(json!([key]));
            call(&mut dispatcher, "receive_sync_changes", args).await;
            let reply = decrypt_event(&mut dispatcher, &event).await;
            assert_eq!(
                decrypted(&reply),
                json!({"type": "m.room.message", "content": {"body": "hi"}})
            );

            event["sender"] = json!("@mallory:example.org");
            let reply = decrypt_event(&mut dispatcher, &event).await;
            assert_eq!(reply["error"]["code"], "mismatched_sender");
            assert!(reply.get("result").is_none());
        });
    }

    #[test]
    fn decrypt_only_type_and_content() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let mut session = GroupSession::new(SessionConfig::version_1());
            import_key(&dispatcher, &session).await;
            let text = json!({
                "type": "m.room.name",
                "content": {"name": "x"},
                "room_id": ROOM,
                "state_key": "",
                "sender": "@admin:example.org",
                "redacts": "$1",
            });
            let event = event_with(&mut session, &text.to_string());
            let reply = decrypt_event(&mut dispatcher, &event).await;
            assert_eq!(
                decrypted(&reply),
                json!({"type": "m.room.name", "content": {"name": "x"}})
            );
            for text in [
                r#"{"type":"SECRET","content":{},"room_id":"!other:example.org"}"#,
                r#"{"type":"SECRET","content":{}}"#,
                r#"{"type":"SECRET","room_id":"!r:example.org"}"#,
                "SECRET",
            ] {
                let event = event_with(&mut session, text);
                let reply = decrypt_event(&mut dispatcher, &event).await;
                assert_eq!(reply["error"]["code"], "undecryptable", "{text}");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
        });
    }

    #[test]
    fn unknown_index() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let mut session = GroupSession::new(SessionConfig::version_1());
            let event = event_with(&mut session, "{}");
            import_key(&dispatcher, &session).await;
            let reply = decrypt_event(&mut dispatcher, &event).await;
            assert_eq!(reply["error"]["code"], "unknown_index");
        });
    }

    #[test]
    fn withheld_keys() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            for (withheld, code) in [
                ("m.unverified", "withheld_unverified"),
                ("m.blacklisted", "withheld"),
            ] {
                let mut session = GroupSession::new(SessionConfig::version_1());
                let event = event_with(&mut session, "{}");
                let notice = json!({
                    "type": "m.room_key.withheld",
                    "sender": "@other:example.org",
                    "content": {
                        "algorithm": "m.megolm.v1.aes-sha2",
                        "code": withheld,
                        "reason": "SECRET",
                        "room_id": ROOM,
                        "session_id": session.session_id(),
                        "sender_key": identity_keys(&dispatcher).1,
                    },
                });
                let args = sync_args(json!([notice]));
                call(&mut dispatcher, "receive_sync_changes", args).await;
                let reply = decrypt_event(&mut dispatcher, &event).await;
                assert_eq!(reply["error"]["code"], code);
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
        });
    }

    #[test]
    fn malformed_events() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let mut session = GroupSession::new(SessionConfig::version_1());
            let event = event_with(&mut session, "{}");
            for (field, value) in [
                ("algorithm", json!("SECRET")),
                ("ciphertext", json!(["SECRET"])),
                ("ciphertext", json!("SECRET")),
                ("session_id", json!({"SECRET": 1})),
            ] {
                let mut event = event.clone();
                event["content"][field] = value;
                let reply = decrypt_event(&mut dispatcher, &event).await;
                assert_eq!(reply["error"]["code"], "undecryptable", "{field}");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
            let reply = decrypt_event(&mut dispatcher, &json!({"type": "SECRET"})).await;
            assert_eq!(reply["error"]["code"], "undecryptable");
            assert!(!reply.to_string().contains("SECRET"), "{reply}");
        });
    }

    const BOB: &str = "@bob:example.org";

    /// Return a dispatcher of Bob with the open store in PATH, and its key
    /// upload.
    async fn bob(path: &Path) -> (Dispatcher, Value) {
        let mut dispatcher = greeted().await;
        let args = json!({"passphrase": "p", "user_id": BOB, "device_id": "BOB"});
        init_with(&mut dispatcher, path, args).await;
        let upload = requests(&mut dispatcher).await.remove(0);
        let response = answer(&upload, &[]).to_string();
        mark(&mut dispatcher, &upload, &response).await;
        (dispatcher, body(&upload))
    }

    /// Return the answer to REQUEST of a server that got the key UPLOADS.
    fn answer(request: &Value, uploads: &[Value]) -> Value {
        let body = body(request);
        let mut found = json!({});
        match request["type"].as_str().unwrap() {
            "keys_upload" => json!({"one_time_key_counts": {"signed_curve25519": 50}}),
            "keys_query" => {
                for upload in uploads {
                    let keys = &upload["device_keys"];
                    let user = keys["user_id"].as_str().unwrap();
                    let device = keys["device_id"].as_str().unwrap();
                    if body["device_keys"][user].is_array() {
                        found[user] = json!({device: keys});
                    }
                }
                json!({"device_keys": found})
            }
            "keys_claim" => {
                for upload in uploads {
                    let user = upload["device_keys"]["user_id"].as_str().unwrap();
                    let device = upload["device_keys"]["device_id"].as_str().unwrap();
                    let keys = upload["one_time_keys"].as_object().unwrap();
                    if body["one_time_keys"][user][device].is_string() {
                        for (id, key) in keys.iter().take(1) {
                            found[user] = json!({device: {id: key}});
                        }
                    }
                }
                json!({"one_time_keys": found})
            }
            "to_device" => json!({}),
            kind => panic!("{kind}"),
        }
    }

    fn encrypt_args(users: &[&str], content: &Value) -> Value {
        json!({
            "room_id": ROOM,
            "users": users,
            "settings": {
                "algorithm": "m.megolm.v1.aes-sha2",
                "history_visibility": "shared",
            },
            "event_type": "m.room.message",
            "content": content.to_string(),
            "done": [],
        })
    }

    /// Encrypt an event with ARGS and a server that got the key UPLOADS.
    /// Return the requests and the encrypted content.
    async fn encrypt_with(
        dispatcher: &mut Dispatcher,
        args: &Value,
        uploads: &[Value],
    ) -> (Vec<Value>, Value) {
        let mut args = args.clone();
        let mut sent = Vec::new();
        for _ in 0..8 {
            let reply = call(dispatcher, "encrypt", args.clone()).await;
            let result = reply["result"].as_object().unwrap();
            assert_eq!(result.len(), 1);
            if let Some(content) = result.get("content") {
                let content = serde_json::from_str(content.as_str().unwrap()).unwrap();
                return (sent, content);
            }
            let requests = result["requests"].as_array().unwrap();
            assert!(!requests.is_empty());
            for request in requests {
                let response = answer(request, uploads).to_string();
                let reply = mark(dispatcher, request, &response).await;
                assert_eq!(reply, json!({"id": 9, "result": {}}));
                args["done"]
                    .as_array_mut()
                    .unwrap()
                    .push(request["type"].clone());
                sent.push(request.clone());
            }
        }
        panic!("No content");
    }

    /// Give the messages for Bob in REQUESTS to his DISPATCHER.  Return what
    /// CONTENT then is decrypted to.
    async fn read_by_bob(dispatcher: &mut Dispatcher, requests: &[Value], content: Value) -> Value {
        let events: Vec<_> = requests
            .iter()
            .filter(|request| request["type"] == "to_device")
            .map(|request| {
                json!({
                    "type": request["event_type"],
                    "sender": ME,
                    "content": body(request)["messages"][BOB]["BOB"],
                })
            })
            .collect();
        call(dispatcher, "receive_sync_changes", sync_args(json!(events))).await;
        let mut event = encrypted_event(content);
        event["sender"] = json!(ME);
        decrypt_event(dispatcher, &event).await
    }

    #[test]
    fn encrypt_message() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let directory_of_bob = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            let own = body(&requests(&mut dispatcher).await[0]);
            let (mut bob, upload) = bob(directory_of_bob.path()).await;
            let uploads = [own, upload];

            let text = json!({"body": "hi"});
            let args = encrypt_args(&[ME, BOB, "SECRET"], &text);
            let (sent, first) = encrypt_with(&mut dispatcher, &args, &uploads).await;
            assert_eq!(
                kinds(&sent),
                ["keys_upload", "keys_query", "keys_claim", "to_device"]
            );
            assert_eq!(sent[3]["event_type"], "m.room.encrypted");
            let session = first["session_id"].clone();
            let reply = read_by_bob(&mut bob, &sent, first).await;
            let message = json!({"type": "m.room.message", "content": text});
            assert_eq!(decrypted(&reply), message);

            let (sent, second) = encrypt_with(&mut dispatcher, &args, &uploads).await;
            assert!(sent.is_empty());
            assert_eq!(second["session_id"], session);
            let reply = read_by_bob(&mut bob, &[], second).await;
            assert_eq!(decrypted(&reply), message);
        });
    }

    #[test]
    fn encrypt_reply() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            let relation = json!({"m.in_reply_to": {"event_id": "$1"}});
            let content = json!({
                "body": "yes",
                "formatted_body": "yes",
                "m.mentions": {"user_ids": [BOB]},
                "m.relates_to": relation,
            });
            let args = encrypt_args(&[ME], &content);
            let (sent, encrypted) = encrypt_with(&mut dispatcher, &args, &[]).await;
            assert!(sent.is_empty());
            assert_eq!(encrypted["m.relates_to"], relation);
            for name in ["body", "formatted_body", "m.mentions"] {
                assert!(encrypted.get(name).is_none(), "{name}");
            }
        });
    }

    #[test]
    fn unsent_room_key() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let directory_of_bob = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut dispatcher = opened(path).await;
            let own = settle(&mut dispatcher).await;
            let (mut bob, upload) = bob(directory_of_bob.path()).await;
            let uploads = [own, upload];
            let mut args = encrypt_args(&[ME, BOB], &json!({"body": "hi"}));
            for kind in ["keys_query", "keys_claim"] {
                let reply = call(&mut dispatcher, "encrypt", args.clone()).await;
                let request = &reply["result"]["requests"][0];
                assert_eq!(request["type"], kind);
                let response = answer(request, &uploads).to_string();
                mark(&mut dispatcher, request, &response).await;
            }
            // The key is asked for until it was sent.
            args["done"] = json!(["to_device"]);
            let first = call(&mut dispatcher, "encrypt", args.clone()).await;
            assert_eq!(first["result"]["requests"][0]["type"], "to_device");
            let again = call(&mut dispatcher, "encrypt", args.clone()).await;
            assert_eq!(again, first);
            drop(dispatcher);
            let mut dispatcher = opened(path).await;
            let (sent, content) = encrypt_with(&mut dispatcher, &args, &uploads).await;
            assert_eq!(kinds(&sent), ["to_device"]);
            assert_eq!(sent[0]["id"], first["result"]["requests"][0]["id"]);
            let reply = read_by_bob(&mut bob, &sent, content).await;
            assert_eq!(decrypted(&reply)["content"], json!({"body": "hi"}));
        });
    }

    #[test]
    fn device_without_one_time_keys() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let directory_of_bob = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            let (mut bob, mut upload) = bob(directory_of_bob.path()).await;
            upload["one_time_keys"] = json!({});
            let args = encrypt_args(&[BOB], &json!({"body": "hi"}));
            let (sent, content) = encrypt_with(&mut dispatcher, &args, &[upload]).await;
            assert_eq!(kinds(&sent), ["keys_query", "keys_claim", "to_device"]);
            assert_eq!(sent[2]["event_type"], "m.room_key.withheld");
            let reply = read_by_bob(&mut bob, &[], content).await;
            assert_eq!(reply["error"]["code"], "missing_key");
        });
    }

    #[test]
    fn new_room_keys() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let directory_of_bob = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            let (_, upload) = bob(directory_of_bob.path()).await;
            let uploads = [upload];
            let mut args = encrypt_args(&[ME, BOB], &json!({"body": "hi"}));
            args["settings"]["rotation_period_msgs"] = json!(2);
            let mut sessions = Vec::new();
            for expected in [
                &["keys_query", "keys_claim", "to_device"][..],
                &[],
                &["to_device"],
            ] {
                let (sent, content) = encrypt_with(&mut dispatcher, &args, &uploads).await;
                assert_eq!(kinds(&sent), expected);
                sessions.push(content["session_id"].clone());
            }
            assert_eq!(sessions[0], sessions[1]);
            assert_ne!(sessions[1], sessions[2]);
            // Bob left.
            args["users"] = json!([ME]);
            let (sent, content) = encrypt_with(&mut dispatcher, &args, &uploads).await;
            assert!(sent.is_empty());
            assert!(!sessions.contains(&content["session_id"]));
        });
    }

    #[test]
    fn invalid_settings() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            let mut args = encrypt_args(&[ME], &json!({"body": "SECRET"}));
            for value in [json!("SECRET"), json!(-1), json!(1.5), Value::Null] {
                args["settings"]["rotation_period_ms"] = value.clone();
                args["settings"]["rotation_period_msgs"] = value.clone();
                let settings = serde_json::from_value(args["settings"].clone()).unwrap();
                let settings = encryption_settings(settings).unwrap();
                assert_eq!(settings.rotation_period.as_secs(), 7 * 24 * 60 * 60);
                assert_eq!(settings.rotation_period_msgs, 100);
                let reply = call(&mut dispatcher, "encrypt", args.clone()).await;
                assert!(reply["result"]["content"].is_string(), "{value}");
            }
            for algorithm in [json!("SECRET"), json!(["SECRET"]), Value::Null] {
                args["settings"]["algorithm"] = algorithm;
                let reply = call(&mut dispatcher, "encrypt", args.clone()).await;
                assert_eq!(reply["error"]["code"], "unsupported_algorithm");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
        });
    }

    #[test]
    fn malformed_contents() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let mut dispatcher = opened(directory.path()).await;
            settle(&mut dispatcher).await;
            let args = encrypt_args(&[ME], &json!({"body": "SECRET"}));
            for (name, value) in [
                ("content", json!(r#"["SECRET"]"#)),
                ("content", json!(r#""SECRET""#)),
                ("content", json!(r#"{"SECRET""#)),
                ("content", json!("")),
                ("content", json!({"body": "SECRET"})),
                ("room_id", json!("SECRET")),
                ("users", json!("SECRET")),
                ("settings", json!({"algorithm": "SECRET"})),
                ("done", json!(["SECRET"])),
            ] {
                let mut args = args.clone();
                args[name] = value;
                let reply = call(&mut dispatcher, "encrypt", args).await;
                assert_eq!(reply["error"]["code"], "bad_request", "{name}");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
            }
            let reply = call(&mut dispatcher, "encrypt", args).await;
            assert!(reply["result"]["content"].is_string());
        });
    }

    /// Encrypt DATA into the file `source` of DIRECTORY.  Return the arguments
    /// that decrypt it into the file `target`.
    fn attachment(directory: &Path, mut data: &[u8]) -> Value {
        let mut encryptor = AttachmentEncryptor::new(&mut data);
        let mut encrypted = Vec::new();
        encryptor.read_to_end(&mut encrypted).unwrap();
        let file = encryptor.finish();
        std::fs::write(directory.join("source"), encrypted).unwrap();
        json!({
            "file": file,
            "source": directory.join("source"),
            "target": directory.join("target"),
        })
    }

    async fn decrypt_file(dispatcher: &mut Dispatcher, args: &Value) -> Value {
        call(dispatcher, "decrypt_attachment", args.clone()).await
    }

    fn contents(directory: &Path, name: &str) -> Vec<u8> {
        std::fs::read(directory.join(name)).unwrap()
    }

    #[test]
    fn attachments() {
        block_on(async {
            // The key store is not open.
            let mut dispatcher = greeted().await;
            for size in [0, 1, 1 << 20] {
                let directory = tempfile::tempdir().unwrap();
                let path = directory.path();
                let data: Vec<u8> = (0_u8..=250).cycle().take(size).collect();
                let args = attachment(path, &data);
                let source = contents(path, "source");
                let mut new = Dispatcher::default();
                let reply = decrypt_file(&mut new, &args).await;
                assert_eq!(reply["error"]["code"], "hello_required");
                let reply = decrypt_file(&mut dispatcher, &args).await;
                assert_eq!(reply, json!({"id": 9, "result": {}}));
                assert!(contents(path, "target") == data, "{size}");
                assert!(contents(path, "source") == source, "{size}");
            }
        });
    }

    #[test]
    fn damaged_attachments() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut dispatcher = greeted().await;
            let args = attachment(path, &[7; 200_000]);
            let encrypted = contents(path, "source");
            let mut changed = encrypted.clone();
            changed[100_000] ^= 1;
            for damaged in [&changed[..], &encrypted[..199_999], &encrypted[..0]] {
                std::fs::write(path.join("source"), damaged).unwrap();
                let reply = decrypt_file(&mut dispatcher, &args).await;
                assert_eq!(reply["error"]["code"], "wrong_hash");
                assert!(!path.join("target").exists());
                assert!(contents(path, "source") == damaged);
            }
            std::fs::write(path.join("source"), &encrypted).unwrap();
            let mut other = args.clone();
            other["file"]["hashes"]["sha256"] = json!("A".repeat(43));
            let reply = decrypt_file(&mut dispatcher, &other).await;
            assert_eq!(reply["error"]["code"], "wrong_hash");
            assert!(!path.join("target").exists());
            let reply = decrypt_file(&mut dispatcher, &args).await;
            assert_eq!(reply, json!({"id": 9, "result": {}}));
        });
    }

    #[test]
    fn malformed_attachments() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut dispatcher = greeted().await;
            let args = attachment(path, b"data");
            for (pointer, value) in [
                ("/file", json!("SECRET")),
                ("/file/v", json!("v3")),
                ("/file/key/alg", json!("SECRET")),
                ("/file/key/k", json!("SECRET")),
                ("/file/iv", json!(["SECRET"])),
                ("/file/hashes", Value::Null),
                ("/file/hashes", json!({})),
                ("/source", json!(["SECRET"])),
                ("/target", Value::Null),
            ] {
                let mut args = args.clone();
                *args.pointer_mut(pointer).unwrap() = value;
                let reply = decrypt_file(&mut dispatcher, &args).await;
                assert_eq!(reply["error"]["code"], "bad_request", "{pointer}");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
                assert!(!path.join("target").exists(), "{pointer}");
            }
        });
    }

    #[test]
    fn attachment_file_errors() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut dispatcher = greeted().await;
            let args = attachment(path, b"data");
            let key = args["file"]["key"]["k"].as_str().unwrap();
            std::fs::write(path.join("old"), "old").unwrap();
            for (name, file) in [
                ("source", "missing"),
                ("target", "missing/target"),
                ("target", "old"),
            ] {
                let mut args = args.clone();
                args[name] = json!(path.join(file));
                let reply = decrypt_file(&mut dispatcher, &args).await;
                assert_eq!(reply["error"]["code"], "file_error", "{file}");
                assert!(!reply.to_string().contains(key), "{reply}");
                assert!(!path.join("target").exists(), "{file}");
            }
            assert_eq!(contents(path, "old"), b"old");
        });
    }

    /// Encrypt the file `plain` of DIRECTORY into the file `source` there.
    async fn encrypt_file(dispatcher: &mut Dispatcher, directory: &Path) -> Value {
        let args = json!({
            "source": directory.join("plain"),
            "target": directory.join("source"),
        });
        call(dispatcher, "encrypt_attachment", args).await
    }

    #[test]
    fn encrypt_attachments() {
        block_on(async {
            // The key store is not open.
            let mut dispatcher = greeted().await;
            for size in [0, 1, 1 << 20] {
                let directory = tempfile::tempdir().unwrap();
                let path = directory.path();
                let data: Vec<u8> = (0_u8..=250).cycle().take(size).collect();
                std::fs::write(path.join("plain"), &data).unwrap();
                let reply = encrypt_file(&mut dispatcher, path).await;
                let file = &reply["result"]["file"];
                assert_eq!(file["v"], "v2", "{size}");
                assert_eq!(file["key"]["alg"], "A256CTR", "{size}");
                assert!(file.get("url").is_none(), "{size}");
                assert!(contents(path, "plain") == data, "{size}");
                assert_eq!(contents(path, "source").len(), size);
                let args = json!({
                    "file": file,
                    "source": path.join("source"),
                    "target": path.join("target"),
                });
                let reply = decrypt_file(&mut dispatcher, &args).await;
                assert_eq!(reply, json!({"id": 9, "result": {}}));
                assert!(contents(path, "target") == data, "{size}");
            }
        });
    }

    #[test]
    fn encrypt_attachment_twice() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut dispatcher = greeted().await;
            std::fs::write(path.join("plain"), [7_u8; 1000]).unwrap();
            let first = encrypt_file(&mut dispatcher, path).await;
            let ciphertext = contents(path, "source");
            assert!(ciphertext != [7_u8; 1000]);
            std::fs::remove_file(path.join("source")).unwrap();
            let second = encrypt_file(&mut dispatcher, path).await;
            assert!(contents(path, "source") != ciphertext);
            for part in ["/key/k", "/iv", "/hashes/sha256"] {
                let pointer = format!("/result/file{part}");
                let value = first.pointer(&pointer).unwrap();
                assert!(value.is_string(), "{part}");
                assert_ne!(Some(value), second.pointer(&pointer), "{part}");
            }
        });
    }

    #[test]
    fn encrypt_attachment_errors() {
        block_on(async {
            let directory = tempfile::tempdir().unwrap();
            let path = directory.path();
            let mut dispatcher = greeted().await;
            std::fs::write(path.join("plain"), "data").unwrap();
            std::fs::write(path.join("old"), "old").unwrap();
            for (source, target) in [
                ("missing", "target"),
                ("plain", "missing/target"),
                ("plain", "old"),
            ] {
                let args = json!({"source": path.join(source), "target": path.join(target)});
                let reply = call(&mut dispatcher, "encrypt_attachment", args).await;
                assert_eq!(reply["error"]["code"], "file_error", "{source} {target}");
                let message = reply["error"]["message"].as_str().unwrap();
                assert!(message.starts_with("Could not encrypt the file: "));
                assert!(!path.join("target").exists(), "{source} {target}");
            }
            assert_eq!(contents(path, "old"), b"old");
            for args in [
                json!({}),
                json!({"source": path.join("plain")}),
                json!({"source": ["SECRET"], "target": path.join("target")}),
                json!({"source": path.join("plain"), "target": {"SECRET": 1}}),
            ] {
                let reply = call(&mut dispatcher, "encrypt_attachment", args).await;
                assert_eq!(reply["error"]["code"], "bad_request");
                assert!(!reply.to_string().contains("SECRET"), "{reply}");
                assert!(!path.join("target").exists());
            }
        });
    }

    #[test]
    fn request_bodies() {
        let me = UserId::parse(ME).unwrap();
        let id = TransactionId::new();
        let device = OwnedDeviceId::from("DEVICE");

        let algorithm = OneTimeKeyAlgorithm::SignedCurve25519;
        let devices = BTreeMap::from([(device.clone(), algorithm)]);
        let claim = claim_keys::v3::Request::new(BTreeMap::from([(me.clone(), devices)]));
        let request = AnyOutgoingRequest::KeysClaim(claim);
        let (kind, request) = describe_request(&id, &request).unwrap();
        assert_eq!(kind, RequestKind::KeysClaim);
        assert_eq!(request["id"], id.as_str());
        assert_eq!(request["type"], "keys_claim");
        assert_eq!(
            body(&request),
            json!({"one_time_keys": {ME: {"DEVICE": "signed_curve25519"}}})
        );

        let content: Raw<AnyToDeviceEventContent> =
            Raw::from_json_string(r#"{"list":[]}"#.to_owned()).unwrap();
        let message = ToDeviceRequest::new(&me, device, "m.room_key_request", content);
        let request = AnyOutgoingRequest::ToDeviceRequest(message);
        let (_, request) = describe_request(&id, &request).unwrap();
        assert_eq!(request["type"], "to_device");
        assert_eq!(request["event_type"], "m.room_key_request");
        assert_eq!(
            body(&request),
            json!({"messages": {ME: {"DEVICE": {"list": []}}}})
        );

        let keys = json!({ME: {"DEVICE": {"device_id": "DEVICE"}}});
        let signed_keys = serde_json::from_value(keys.clone()).unwrap();
        let request = upload_signatures::v3::Request::new(signed_keys);
        let request = AnyOutgoingRequest::SignatureUpload(request);
        let (_, request) = describe_request(&id, &request).unwrap();
        assert_eq!(request["type"], "signature_upload");
        assert_eq!(body(&request), keys);
    }

    #[test]
    fn order_of_requests() {
        let order = [
            RequestKind::KeysUpload,
            RequestKind::KeysClaim,
            RequestKind::ToDevice,
            RequestKind::SignatureUpload,
            RequestKind::KeysQuery,
        ];
        assert!(order.is_sorted());
    }
}
