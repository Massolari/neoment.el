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
