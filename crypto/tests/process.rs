// SPDX-License-Identifier: GPL-3.0-or-later

//! Tests that run the program itself.

use std::io::Write;
use std::process::{Command, Output, Stdio};

use serde_json::{Value, json};

fn run(input: &str) -> Output {
    let mut child = Command::new(env!("CARGO_BIN_EXE_neoment-crypto"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    // Dropping stdin sends EOF.
    let mut stdin = child.stdin.take().unwrap();
    stdin.write_all(input.as_bytes()).unwrap();
    drop(stdin);
    child.wait_with_output().unwrap()
}

fn replies(output: &Output) -> Vec<Value> {
    let text = std::str::from_utf8(&output.stdout).unwrap();
    text.lines()
        .map(|line| serde_json::from_str(line).unwrap())
        .collect()
}

const HELLO: &str = "{\"id\":1,\"command\":\"hello\",\"args\":{}}\n";

#[test]
fn eof() {
    let output = run("");
    assert!(output.status.success());
    assert!(output.stdout.is_empty());
    assert!(output.stderr.is_empty());
}

#[test]
fn shutdown() {
    let input = format!(
        "{HELLO}{}\n{HELLO}",
        json!({"id": 2, "command": "shutdown", "args": {}})
    );
    let output = run(&input);
    assert!(output.status.success());
    // The line after `shutdown` is not answered.
    let replies = replies(&output);
    assert_eq!(replies.len(), 2);
    assert_eq!(replies[1], json!({"id": 2, "result": {}}));
}

#[test]
fn whole_session() {
    let directory = tempfile::tempdir().unwrap();
    let init = |passphrase: Value| {
        json!({"id": 2, "command": "init", "args": {
            "user_id": "@me:example.org",
            "device_id": "DEVICE",
            "store_path": directory.path(),
            "passphrase": passphrase,
        }})
    };
    let input = format!(
        "{HELLO}{}\nnot json\n{}\n{}\n",
        init(json!(["SECRET"])),
        init(json!("SECRET")),
        json!({"id": 3, "command": "outgoing_requests", "args": {}})
    );
    let output = run(&input);
    assert!(output.status.success());
    assert!(output.stderr.is_empty());
    assert!(!String::from_utf8_lossy(&output.stdout).contains("SECRET"));
    let replies = replies(&output);
    assert_eq!(replies.len(), 5);
    assert_eq!(replies[1]["error"]["code"], "bad_request");
    assert_eq!(replies[2]["id"], Value::Null);
    assert_eq!(replies[3], json!({"id": 2, "result": {}}));
    assert_eq!(replies[4]["result"]["requests"][0]["type"], "keys_upload");
}

#[test]
fn replaced_store() {
    let directory = tempfile::tempdir().unwrap();
    let init = |passphrase: &str, replace: bool| {
        let request = json!({"id": 2, "command": "init", "args": {
            "user_id": "@me:example.org",
            "device_id": "DEVICE",
            "store_path": directory.path(),
            "passphrase": passphrase,
            "replace": replace,
        }});
        replies(&run(&format!("{HELLO}{request}\n"))).remove(1)
    };
    let done = json!({"id": 2, "result": {}});
    assert_eq!(init("old", false), done);
    assert_eq!(init("new", false)["error"]["code"], "store_passphrase");
    assert_eq!(init("new", true), done);
    assert_eq!(init("new", false), done);
    assert_eq!(init("old", false)["error"]["code"], "store_passphrase");
}

/// The example of matrix-sdk-crypto.
const CIPHERTEXT: [u8; 26] = [
    179, 154, 118, 127, 186, 127, 110, 33, 203, 33, 33, 134, 67, 100, 173, 46, 235, 27, 215, 172,
    36, 26, 75, 47, 33, 160,
];

#[test]
fn attachment_after_a_failure() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path();
    std::fs::write(path.join("bad"), "fake message").unwrap();
    std::fs::write(path.join("good"), CIPHERTEXT).unwrap();
    let request = |source: &str| {
        json!({"id": 2, "command": "decrypt_attachment", "args": {
            "file": {
                "url": "mxc://example.org/file",
                "v": "v2",
                "key": {
                    "kty": "oct",
                    "alg": "A256CTR",
                    "ext": true,
                    "k": "Voq2nkPme_x8no5-Tjq_laDAdxE6iDbxnlQXxwFPgE4",
                    "key_ops": ["decrypt", "encrypt"],
                },
                "iv": "i0DovxYdJEcAAAAAAAAAAA",
                "hashes": {"sha256": "ANdt819a8bZl4jKy3Z+jcqtiNICa2y0AW4BBJ/iQRAU"},
            },
            "source": path.join(source),
            "target": path.join("target"),
        }})
    };
    let input = format!("{HELLO}{}\n{}\n", request("bad"), request("good"));
    let output = run(&input);
    assert!(output.status.success());
    let replies = replies(&output);
    assert_eq!(replies[1]["error"]["code"], "wrong_hash");
    assert_eq!(replies[2], json!({"id": 2, "result": {}}));
    let text = std::fs::read_to_string(path.join("target")).unwrap();
    assert_eq!(text, "It's a secret to everybody");
}
