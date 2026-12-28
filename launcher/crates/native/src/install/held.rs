//! A downloaded Windows Installer package, held from its last check until `msiexec` is done with it.
//!
//! A download is checked against its release checksum as it arrives, but it then waits in the
//! person's own downloads folder, which their programs can change. `msiexec` asks for permission
//! itself for an all-users install, so a package swapped after that check would run with
//! administrator rights. So the launcher opens the package so nobody can change, move or delete it
//! (Windows Installer only needs to read it: checked with a real install on Windows 11), hashes it
//! again, checks an all-users package is in the signed app list, and keeps it open until `msiexec` exits.

#![cfg_attr(not(windows), allow(dead_code))]

use std::path::Path;

use xdtools_launcher_core::catalog::{AppKind, CraftApp};
use xdtools_launcher_core::signed_list;

use super::elevated::{hash_through, open_unchangeable};

/// A package nobody can change, move or delete while this is alive.
#[derive(Debug)]
pub(super) struct Held(#[allow(dead_code)] std::fs::File);

/// Holds `file` and checks it still has its release checksum.
pub(super) fn hold(file: &Path, sha256: &str) -> Result<Held, String> {
    let shown = file.display();
    let mut held = open_unchangeable(file).map_err(|e| format!("couldn't read {shown} ({e})"))?;
    let digest = hash_through(&mut held, None).map_err(|e| format!("couldn't read {shown} ({e})"))?;
    if !digest.eq_ignore_ascii_case(sha256.trim()) {
        return Err(format!("{shown} changed after it was downloaded, so it wasn't installed. Try again."));
    }
    Ok(Held(held))
}

/// XDTools: whether an install of `app` must be in the signed app list: an all-users install of one
/// of our own apps. Its packages carry no Authenticode signature; the list, signed with our key and
/// holding each package's checksum, is what vouches for them ([`signed_list`]).
fn needs_listing(app: &CraftApp, all_users: bool) -> bool {
    all_users && app.kind == AppKind::Official
}

/// Checks that the package with `sha256` (the held file's own, see [`hold`]) is in the signed app
/// list when [`needs_listing`] says so.
#[cfg_attr(not(windows), allow(dead_code))]
pub(super) fn check_listed(app: &CraftApp, sha256: &str, all_users: bool) -> Result<(), String> {
    if !needs_listing(app, all_users) {
        return Ok(());
    }
    signed_list::current().ok_or("XDTools' signed app list isn't loaded yet. Check for updates, then try again.")?.check(app.id, sha256)
}

#[cfg(test)]
#[path = "held_tests.rs"]
mod tests;
