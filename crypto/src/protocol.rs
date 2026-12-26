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

use std::fs::{File, OpenOptions, TryLockError};
use std::io;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use matrix_sdk_crypto::{OlmMachine, OlmMachineBuilder};
use matrix_sdk_sqlite::{OpenStoreError, SqliteCryptoStore};
use matrix_sdk_store_encryption::Error as CipherError;
use ruma::{OwnedDeviceId, OwnedUserId};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

/// Version of the protocol, the same as `neoment-crypto-protocol-version`.
pub const PROTOCOL_VERSION: u32 = 1;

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

/// The open key store.  The lock is the last field, so it is released after
/// the store is closed.
struct Session {
    // Read by the tests only, until the commands that use the keys exist.
    #[allow(dead_code)]
    machine: OlmMachine,
    _lock: File,
}

#[derive(Default)]
pub struct Dispatcher {
    greeted: bool,
    session: Option<Session>,
}

impl Dispatcher {
    /// Run the request in LINE.
    pub async fn handle_line(&mut self, line: &[u8]) -> (Reply, Flow) {
        let request: Value = serde_json::from_slice(line).unwrap_or_default();
        let id = request["id"].as_u64();
        let result = match (id, request["command"].as_str()) {
            (Some(_), Some(command)) => self.run(command, &request["args"]).await,
            _ => Err(Error::bad_request()),
        };
        let flow = match (&result, request["command"].as_str()) {
            (Ok(_), Some("shutdown")) => Flow::Exit,
            _ => Flow::Continue,
        };
        let outcome = match result {
            Ok(value) => Outcome::Result(value),
            Err(error) => Outcome::Error(error),
        };
        (Reply { id, outcome }, flow)
    }

    async fn run(&mut self, command: &str, args: &Value) -> Result<Value, Error> {
        if !args.is_object() {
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
            "shutdown" => Ok(json!({})),
            _ => Err(Error::new("unknown_command", "Unknown command")),
        }
    }

    async fn init(&mut self, args: &Value) -> Result<Value, Error> {
        let args = InitArgs::deserialize(args).map_err(|_| Error::bad_request())?;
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

#[cfg(test)]
mod tests {
    use std::path::Path;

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
                json!({"id": 1, "result": {"protocol": 1, "version": "0.1.0"}})
            );
        });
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
            assert_eq!(reply["result"]["protocol"], 1);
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
}
