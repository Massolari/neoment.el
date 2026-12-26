// SPDX-License-Identifier: GPL-3.0-or-later

//! The encryption helper of Neoment.
//!
//! It holds the encryption keys and answers the requests Emacs sends on
//! standard input, one JSON object per line.  See `protocol` for the
//! messages.  It never uses the network, and standard output carries
//! nothing but replies.

#![deny(clippy::print_stdout)]

mod protocol;

use std::io::{self, BufRead, Write};

use protocol::{Dispatcher, Flow, Reply};

/// Exit on any panic, saying only where it happened: the message could
/// hold a secret.  Aborting could write the keys to a core dump.
fn set_panic_hook() {
    std::panic::set_hook(Box::new(|info| {
        match info.location() {
            Some(location) => eprintln!("neoment-crypto: panic at {location}"),
            None => eprintln!("neoment-crypto: panic"),
        }
        std::process::exit(101);
    }));
}

/// Write REPLY as one line.  Nothing else writes to standard output.
fn write_reply(reply: &Reply) -> io::Result<()> {
    let mut line = serde_json::to_vec(reply)?;
    line.push(b'\n');
    let mut stdout = io::stdout().lock();
    stdout.write_all(&line)?;
    stdout.flush()
}

fn main() -> io::Result<()> {
    set_panic_hook();
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    // The store closes its connections on the runtime when it is dropped.
    let _guard = runtime.enter();
    let mut dispatcher = Dispatcher::default();
    let mut stdin = io::stdin().lock();
    let mut line = Vec::new();
    loop {
        line.clear();
        if stdin.read_until(b'\n', &mut line)? == 0 {
            return Ok(());
        }
        let (reply, flow) = runtime.block_on(dispatcher.handle_line(&line));
        write_reply(&reply)?;
        if flow == Flow::Exit {
            return Ok(());
        }
    }
}

#[cfg(test)]
mod tests {
    use std::process::Command;

    /// Run by `panic_exits` in another process.
    #[test]
    #[ignore]
    fn panicking() {
        super::set_panic_hook();
        panic!("SECRET");
    }

    #[test]
    fn panic_exits() {
        let output = Command::new(std::env::current_exe().unwrap())
            .args(["--exact", "tests::panicking", "--ignored", "--nocapture"])
            .output()
            .unwrap();
        // None when it was aborted.
        assert_eq!(output.status.code(), Some(101));
        let stderr = String::from_utf8(output.stderr).unwrap();
        assert!(stderr.contains("neoment-crypto: panic at"), "{stderr}");
        assert!(!stderr.contains("SECRET"), "{stderr}");
    }
}
