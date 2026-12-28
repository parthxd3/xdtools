//! XDTools: updating a launcher that its installer put in Program Files.
//!
//! `craft_update` replaces only the per-user, Authenticode-signed launcher. Ours is installed for
//! everyone, and the signed app list vouches for its installer, as it does for every app's. The
//! new installer is downloaded, a copy of this program ([`FLAG`]) waits for the launcher to quit,
//! checks the package against the signed list while nobody can change it, runs it (Windows asks
//! for approval) and opens the launcher again, updated or not.

use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use xdtools_launcher_core::PackageKind;
use xdtools_launcher_core::catalog::LAUNCHER_ID;
use xdtools_launcher_core::platform::{Platform, pick_asset};
use xdtools_launcher_core::protocol::JobPhase;
use xdtools_launcher_core::release::Release;

use crate::http::{Http, Stop, Transfer};
use crate::paths::Paths;

const FLAG: &str = "--finish-installer-update";
/// Named apart from the launcher, whose name says whether it still runs.
const COPY: &str = "xdtools-launcher-update.exe";
/// The extension of the signed list left beside the installer.
const LIST: &str = "list.json";
const FAILURE: &str = "installer-update-error.txt";
const QUIT_WAIT: Duration = Duration::from_secs(60);

/// This program, when its installer put it where it is (the folder it records for all users).
pub(crate) fn installed_exe() -> Option<PathBuf> {
    let key = winreg::RegKey::predef(winreg::enums::HKEY_LOCAL_MACHINE).open_subkey(r"SOFTWARE\Parthxd3.in\XDTools Launcher").ok()?;
    let folder: String = key.get_value("InstallDir").ok()?;
    let exe = std::env::current_exe().ok()?;
    is_in(&exe, Path::new(&folder)).then_some(exe)
}

fn is_in(exe: &Path, folder: &Path) -> bool {
    let (Ok(exe), Ok(folder)) = (dunce::canonicalize(exe), dunce::canonicalize(folder)) else { return false };
    exe.parent() == Some(folder.as_path())
}

/// Downloads the new installer and starts the copy that installs it. The caller then quits.
#[allow(clippy::too_many_arguments)]
pub(crate) fn update(
    exe: &Path,
    release: &Release,
    platform: Platform,
    http: &Http,
    paths: &Paths,
    stop: &Stop,
    phase: &mut dyn FnMut(JobPhase),
    last: &dyn Fn() -> Result<(), String>,
) -> Result<(), String> {
    let (asset, _) =
        pick_asset(release, &[LAUNCHER_ID], platform, &[PackageKind::Msi]).ok_or("the new release has no installer for this system")?;
    let sha256 = asset.sha256.as_deref().ok_or("the new release publishes no checksum for its installer")?;
    if !xdtools_launcher_core::release::valid_file_name(&asset.name) {
        return Err("the release has an unexpected file name".into());
    }
    let list = xdtools_launcher_core::signed_list::current().ok_or("the signed app list isn't loaded")?;
    list.check(LAUNCHER_ID, sha256)?;
    let msi = paths.downloads().join(&asset.name);
    http.download(&asset.url, &msi, asset.size, sha256, stop, &mut |t| match t {
        Transfer::Bytes { done, total } => phase(JobPhase::Downloading { done, total }),
        Transfer::Reconnecting { done, total } => phase(JobPhase::Reconnecting { done, total }),
    })?;
    phase(JobPhase::Verifying);
    let copy = paths.downloads().join(COPY);
    std::fs::copy(exe, &copy).map_err(|e| format!("couldn't prepare the update ({e})"))?;
    // The list this launcher holds now: the one saved when it started may not name this version.
    let bytes = serde_json::to_vec(&list).map_err(|e| e.to_string())?;
    crate::paths::write_atomic(&msi.with_extension(LIST), &bytes).map_err(|e| format!("couldn't prepare the update ({e})"))?;
    last()?;
    phase(JobPhase::Installing);
    let _ = std::fs::remove_file(paths.data.join(FAILURE));
    std::process::Command::new(&copy)
        .arg(FLAG)
        .args([msi.as_os_str(), sha256.as_ref(), exe.as_os_str()])
        .spawn()
        .map(drop)
        .map_err(|e| format!("couldn't start the update ({e})"))
}

/// The other half, in the copy: `None` when `args` ask for something else.
pub(crate) fn finish(args: &[OsString]) -> Option<Result<(), String>> {
    let [flag, msi, sha256, exe] = args else { return None };
    if flag != FLAG {
        return None;
    }
    let exe = Path::new(exe);
    let paths = Paths::new().ok()?;
    let result = install(Path::new(msi), &sha256.to_string_lossy(), exe);
    if let Err(error) = &result {
        let _ = std::fs::write(paths.data.join(FAILURE), error);
    } else {
        let _ = std::fs::remove_file(msi);
    }
    let opened = std::process::Command::new(exe).spawn().map(drop).map_err(|e| format!("couldn't open XDTools Launcher again ({e})"));
    Some(result.and(opened))
}

fn install(msi: &Path, sha256: &str, exe: &Path) -> Result<(), String> {
    let start = Instant::now();
    while crate::process::is_running(exe) {
        if start.elapsed() > QUIT_WAIT {
            return Err("XDTools Launcher didn't quit, so it wasn't updated".into());
        }
        std::thread::sleep(Duration::from_millis(250));
    }
    // Its signature is verified again before it is believed.
    let saved = msi.with_extension(LIST);
    let bytes = crate::hosted_catalog::read_capped(&saved, xdtools_launcher_core::signed_list::MAX_JSON_BYTES);
    let _ = std::fs::remove_file(saved);
    let list = bytes.and_then(|b| serde_json::from_slice(&b).ok()).ok_or("the signed app list couldn't be read, so nothing was updated")?;
    crate::install::windows::install_listed(&list, LAUNCHER_ID, msi, sha256)
}

/// Why the last update didn't finish, once.
pub(crate) fn take_failure(paths: &Paths) -> Option<String> {
    let file = paths.data.join(FAILURE);
    let error = std::fs::read_to_string(&file).ok()?;
    let _ = std::fs::remove_file(file);
    Some(error).filter(|e| !e.trim().is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_program_in_the_recorded_folder_counts_as_installed() {
        let dir = tempfile::tempdir().unwrap();
        let exe = dir.path().join("xdtools-launcher.exe");
        std::fs::write(&exe, b"").unwrap();
        std::fs::create_dir(dir.path().join("other")).unwrap();
        assert!(is_in(&exe, dir.path()));
        assert!(!is_in(&exe, &dir.path().join("other")) && !is_in(&exe, &dir.path().join("missing")));
        assert_eq!(installed_exe(), None, "a test program");
    }

    #[test]
    fn other_arguments_are_left_alone() {
        for args in [&[][..], &["--hidden"], &["--x", "a", "b", "c"], &[FLAG, "a"]] {
            assert!(finish(&args.iter().map(OsString::from).collect::<Vec<_>>()).is_none());
        }
    }

    #[test]
    fn a_package_the_signed_list_does_not_name_is_not_run() {
        let dir = tempfile::tempdir().unwrap();
        let msi = dir.path().join("xdtools-launcher-9.0.0-windows-x64.msi");
        std::fs::write(&msi, b"not ours").unwrap();
        let sha256 = crate::http::sha256_file(&msi).unwrap();
        let list = serde_json::from_str(r#"{"catalog":"","signature":""}"#).unwrap();
        assert!(crate::install::windows::install_listed(&list, LAUNCHER_ID, &msi, &sha256).is_err());
        assert!(!msi.with_extension("log").exists(), "Windows Installer was started");
    }
}
