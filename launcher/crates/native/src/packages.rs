//! Reading system package lists (dpkg, rpm, pacman, Flatpak) and matching them to XDTools apps.
//!
//! Pure functions over the tools' text output, so they're tested on every platform; only Linux
//! runs the tools (`detect::linux`).

use xdtools_launcher_core::{CraftApp, InstallSource, version};

/// One installed package that belongs to a XDTools app.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Package {
    pub manager: InstallSource,
    /// The package's name (`xdphoto-bin`) or Flatpak app id.
    pub name: String,
    /// As the package manager reports it (`0.5.0-1`); empty when it doesn't say.
    pub version: String,
    /// A per-user Flatpak install (`flatpak --user`), which the launcher installs and updates.
    pub user: bool,
    /// The origin remote (`flatpark`, `<app>-origin`, `flathub`), when known.
    pub origin: Option<String>,
    /// The installation scope or name (`user`, `system`, or a named installation), for Flatpak installs.
    pub installation: Option<String>,
}

/// `dpkg-query -W -f '${Package}|${db:Status-Status}|${Version}\n'`: installed packages only.
pub fn parse_dpkg(text: &str) -> Vec<(String, String)> {
    text.lines()
        .filter_map(|line| {
            let mut f = line.split('|');
            match (f.next(), f.next(), f.next()) {
                (Some(name), Some("installed"), Some(ver)) => {
                    let name = name.split_once(':').map(|(n, _)| n).unwrap_or(name);
                    Some((name.to_string(), ver.to_string()))
                }
                _ => None,
            }
        })
        .collect()
}

/// `rpm -qa --qf '%{NAME}|%{VERSION}\n'`.
pub fn parse_rpm(text: &str) -> Vec<(String, String)> {
    text.lines().filter_map(|line| line.split_once('|').map(|(n, v)| (n.to_string(), v.to_string()))).collect()
}

/// `dpkg-query -S <path>`: the package that owns `path`, from the line that names `path` itself.
/// An owning line starts with the package (a multiarch arch qualifier like `art-craft:amd64`
/// included, stripped here), while `diversion by … from:`/`to:` lines name the path without owning
/// it — and a package name never contains a space or a colon beyond that qualifier.
pub fn parse_dpkg_search(text: &str, path: &str) -> Option<String> {
    text.lines().find_map(|line| {
        let (package, file) = line.split_once(": ")?;
        let package = package.split(':').next().filter(|p| !p.is_empty() && !p.contains(char::is_whitespace))?;
        (file == path).then(|| package.to_string())
    })
}

/// `rpm -qf <path> --qf '%{NAME}|%{VERSION}\n'`: the package that owns the path, with its
/// version. A path no package owns makes `rpm` exit with an error, so no line ever arrives.
pub fn parse_rpm_owner(text: &str) -> Option<(String, String)> {
    let (name, version) = text.lines().next()?.split_once('|')?;
    (!name.is_empty() && !version.is_empty()).then(|| (name.to_string(), version.to_string()))
}

/// `pacman -Qo <path>`: `<path> is owned by <package> <version>`. A path no package owns makes
/// `pacman` exit with an error, so no line ever arrives.
pub fn parse_pacman_owner(text: &str) -> Option<(String, String)> {
    let (name, version) = text.lines().next()?.split_once(" is owned by ")?.1.split_once(' ')?;
    (!name.is_empty() && !version.is_empty()).then(|| (name.to_string(), version.to_string()))
}

/// `pacman -Q`: `name version` per line.
pub fn parse_pacman(text: &str) -> Vec<(String, String)> {
    text.lines()
        .filter_map(|line| {
            let mut f = line.split_whitespace();
            Some((f.next()?.to_string(), f.next()?.to_string()))
        })
        .collect()
}

/// `flatpak list --app --columns=application,version,origin,installation`: parses id, version, origin, and installation.
pub fn parse_flatpak_list_with_origin(text: &str) -> Vec<(String, String, Option<String>, Option<String>)> {
    text.lines()
        .filter_map(|line| {
            let mut f = line.split('\t');
            let id = f.next()?.trim();
            if id.is_empty() {
                return None;
            }
            let version = f.next().unwrap_or("").trim().to_string();
            let origin = f.next().map(str::trim).filter(|o| !o.is_empty()).map(ToString::to_string);
            // A named installation lists as `system (<name>)`, but `--installation=` takes the bare name.
            let installation = f
                .next()
                .map(str::trim)
                .filter(|i| !i.is_empty())
                .map(|i| i.strip_prefix("system (").and_then(|n| n.strip_suffix(')')).unwrap_or(i).to_string());
            Some((id.to_string(), version, origin, installation))
        })
        .collect()
}

/// `flatpak list --app --columns=application,version`: the version column is often empty for
/// bundles built from a release tarball.
pub fn parse_flatpak_list(text: &str) -> Vec<(String, String)> {
    parse_flatpak_list_with_origin(text).into_iter().map(|(id, v, _, _)| (id, v)).collect()
}

/// Whether an origin string indicates an install from FlatPark.
pub fn is_flatpark_origin(origin: &str) -> bool {
    origin.trim().eq_ignore_ascii_case("flatpark")
}

/// The `flatpak` argument that selects an installation (`user`, `system`, or a named one).
pub fn flatpak_scope(installation: Option<&str>) -> String {
    match installation {
        Some("user") => "--user".into(),
        Some("system") | None => "--system".into(),
        Some(name) => format!("--installation={name}"),
    }
}

/// The `Version:` line of `flatpak info <id>`.
pub fn parse_flatpak_info(text: &str) -> Option<String> {
    text.lines().find_map(|l| l.trim().strip_prefix("Version:").map(|v| v.trim().to_string())).filter(|v| !v.is_empty())
}

/// The deployment folder printed by `flatpak info --show-location <id>`.
pub fn parse_flatpak_location(output: &str) -> Option<std::path::PathBuf> {
    let trimmed = output.trim();
    // Flatpak reports Linux paths. Windows' host Path::is_absolute requires a drive or UNC
    // prefix, even for the valid Linux paths exercised by this parser's cross-platform tests.
    (trimmed.starts_with('/') && !trimmed.contains(['\n', '\r', '\0'])).then(|| trimmed.into())
}

/// Resolves the deployment folder of a Flatpak app via `flatpak info --show-location`.
#[cfg(target_os = "linux")]
pub fn flatpak_location(id: &str, installation: Option<&str>) -> Option<std::path::PathBuf> {
    let scope = flatpak_scope(installation);
    let output = crate::process::capture_flatpak(&["info", &scope, "--show-location", id], std::time::Duration::from_secs(5))?;
    parse_flatpak_location(&output)
}

/// The installed size in bytes printed by `flatpak info --show-size <id>`.
pub fn parse_flatpak_size(output: &str) -> Option<u64> {
    output.trim().parse::<u64>().ok()
}

/// Resolves the installed size in bytes of a Flatpak app via `flatpak info --show-size`. Runs on
/// the host when the launcher is inside its own Flatpak sandbox, so system-wide deployments under
/// `/var/lib/flatpak` can still be measured without granting sandbox access to them.
#[cfg(target_os = "linux")]
pub fn flatpak_size(id: &str, installation: Option<&str>) -> Option<u64> {
    let scope = flatpak_scope(installation);
    let output = crate::process::capture_flatpak(&["info", &scope, "--show-size", id], std::time::Duration::from_secs(5))?;
    parse_flatpak_size(&output)
}

/// The package names a XDTools app may be installed under with `manager`. On Arch the AUR carries
/// each app three ways: built from source (`xdphoto`), the release binary (`xdphoto-bin`)
/// and the latest commit (`xdphoto-git`). Debian and RPM packages may use either the short stem
/// (`xdphoto`) or the reverse-DNS bundle id (`io.xdtools.xdphoto`).
pub fn candidate_names(app: &CraftApp, manager: InstallSource) -> Vec<String> {
    match manager {
        InstallSource::Flatpak => app.bundle_ids().collect(),
        InstallSource::Pacman => {
            app.stems().flat_map(|s| [s.to_string(), format!("{s}-bin"), format!("{s}-git")]).chain(std::iter::once(app.bundle_id())).collect()
        }
        InstallSource::Deb | InstallSource::Rpm => app.stems().map(str::to_string).chain(std::iter::once(app.bundle_id())).collect(),
        _ => app.stems().map(str::to_string).collect(),
    }
}

/// The package of `app` among `installed`, preferring the manager listed first in `order`. A user
/// install beats a system one under any of the app's ids (#881); within a scope the current id wins.
pub fn find<'a>(app: &CraftApp, installed: &'a [Package], order: &[InstallSource]) -> Option<&'a Package> {
    order.iter().find_map(|manager| {
        let names = candidate_names(app, *manager);
        [true, false]
            .into_iter()
            .find_map(|user| names.iter().find_map(|n| installed.iter().find(|p| p.manager == *manager && p.user == user && p.name == *n)))
    })
}

/// A package's version, read the package-manager way (`0.5.0-1` is 0.5.0).
pub fn version_of(p: &Package) -> Option<version::Version> {
    version::parse_package(&p.version)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pkgs(manager: InstallSource, list: Vec<(String, String)>) -> Vec<Package> {
        list.into_iter().map(|(name, version)| Package { manager, name, version, user: false, origin: None, installation: None }).collect()
    }

    #[test]
    fn reads_each_package_managers_listing() {
        assert_eq!(
            parse_dpkg("xdphoto|installed|0.5.0-1\nxdphoto:amd64|installed|0.6.0-1\nxdwriter|config-files|0.3.0-1\n"),
            [("xdphoto".into(), "0.5.0-1".into()), ("xdphoto".into(), "0.6.0-1".into())]
        );
        assert_eq!(parse_rpm("xdsheets|0.3.0\n"), [("xdsheets".into(), "0.3.0".into())]);
        assert_eq!(parse_pacman("xdphoto-bin 0.5.0-1\nlinux 6.11.1.arch1-1\n").len(), 2);
        assert_eq!(
            parse_flatpak_list("io.xdtools.xdwriter\t\nio.xdtools.xdcad\t0.3.0\n"),
            [("io.xdtools.xdwriter".into(), String::new()), ("io.xdtools.xdcad".into(), "0.3.0".into())]
        );
        let info = "\nXDWriter - Word processor\n\n          ID: io.xdtools.xdwriter\n     Version: 0.3.0\n      Branch: master\n";
        assert_eq!(parse_flatpak_info(info).as_deref(), Some("0.3.0"));
        assert_eq!(parse_flatpak_info("Version: \n"), None);
    }

    #[test]
    fn an_ownership_search_names_only_a_line_that_owns_the_path() {
        assert_eq!(parse_dpkg_search("art-craft: /usr/bin/xdtools\n", "/usr/bin/xdtools").as_deref(), Some("art-craft"));
        assert_eq!(parse_dpkg_search("art-craft:amd64: /usr/bin/xdtools\n", "/usr/bin/xdtools").as_deref(), Some("art-craft"));
        // A diversion names the path without owning it — a package diversion says who, a local
        // one doesn't (dpkg 1.22.6 wording, as observed on Ubuntu 24.04).
        assert_eq!(parse_dpkg_search("diversion by art-craft from: /usr/bin/xdtools\n", "/usr/bin/xdtools"), None);
        assert_eq!(
            parse_dpkg_search("local diversion from: /usr/bin/xdtools\nlocal diversion to: /usr/bin/xdtools.real\n", "/usr/bin/xdtools.real"),
            None
        );
        assert_eq!(parse_dpkg_search("other: /usr/bin/other\n", "/usr/bin/xdtools"), None);
        assert_eq!(parse_dpkg_search("", "/usr/bin/xdtools"), None);
        assert_eq!(parse_rpm_owner("art-craft|0.41.1-1.fc44\n"), Some(("art-craft".into(), "0.41.1-1.fc44".into())));
        assert_eq!(parse_rpm_owner("art-craft|\n"), None);
        assert_eq!(parse_rpm_owner(""), None);
        assert_eq!(parse_pacman_owner("/usr/bin/xdtools is owned by art-craft 0.41.1-1\n"), Some(("art-craft".into(), "0.41.1-1".into())));
        assert_eq!(parse_pacman_owner("error: No package owns /usr/bin/xdtools\n"), None);
    }

    #[test]
    fn xdsolid_flatpak_is_found_under_its_older_ids_current_first() {
        let sc = CraftApp::by_id("xdsolid").unwrap();
        let old = pkgs(InstallSource::Flatpak, parse_flatpak_list("io.xdtools.solvecraft\t0.7.0\n"));
        assert_eq!(find(sc, &old, &[InstallSource::Flatpak]).map(|p| p.name.as_str()), Some("io.xdtools.solvecraft"));
        let both = pkgs(InstallSource::Flatpak, parse_flatpak_list("io.xdtools.xdsolid\t0.8.0\nio.tangencylabs.xdsolid\t0.25.1\n"));
        assert_eq!(find(sc, &both, &[InstallSource::Flatpak]).map(|p| p.name.as_str()), Some("io.tangencylabs.xdsolid"));
        // Another app's old id never matches XDSolid.
        let other = pkgs(InstallSource::Flatpak, parse_flatpak_list("io.xdtools.xdcad\t0.3.0\n"));
        assert!(find(sc, &other, &[InstallSource::Flatpak]).is_none());
    }

    #[test]
    fn a_user_flatpak_beats_a_system_one_under_any_id() {
        let sc = CraftApp::by_id("xdsolid").unwrap();
        let mut installed = pkgs(InstallSource::Flatpak, parse_flatpak_list("io.tangencylabs.xdsolid\t0.25.1\n"));
        installed.push(Package {
            manager: InstallSource::Flatpak,
            name: "io.xdtools.xdsolid".into(),
            version: "0.26.0".into(),
            user: true,
            origin: None,
            installation: None,
        });
        assert_eq!(find(sc, &installed, &[InstallSource::Flatpak]).map(|p| p.name.as_str()), Some("io.xdtools.xdsolid"));
        // Within the user scope the current id still wins.
        installed.push(Package {
            manager: InstallSource::Flatpak,
            name: "io.tangencylabs.xdsolid".into(),
            version: "0.26.1".into(),
            user: true,
            origin: None,
            installation: None,
        });
        assert_eq!(find(sc, &installed, &[InstallSource::Flatpak]).map(|p| (p.name.as_str(), p.user)), Some(("io.tangencylabs.xdsolid", true)));
    }

    #[test]
    fn candidate_names_cover_bundle_ids_for_deb_rpm_and_pacman() {
        let photo = CraftApp::by_id("xdphoto").unwrap();
        let deb_names = candidate_names(photo, InstallSource::Deb);
        assert!(deb_names.contains(&"xdphoto".to_string()));
        assert!(deb_names.contains(&"io.xdtools.xdphoto".to_string()));

        let rpm_names = candidate_names(photo, InstallSource::Rpm);
        assert!(rpm_names.contains(&"xdphoto".to_string()));
        assert!(rpm_names.contains(&"io.xdtools.xdphoto".to_string()));

        let pacman_names = candidate_names(photo, InstallSource::Pacman);
        assert!(pacman_names.contains(&"xdphoto".to_string()));
        assert!(pacman_names.contains(&"xdphoto-bin".to_string()));
        assert!(pacman_names.contains(&"io.xdtools.xdphoto".to_string()));
    }

    #[test]
    fn finds_aur_packages_in_every_flavour() {
        let photo = CraftApp::by_id("xdphoto").unwrap();
        let pdf = CraftApp::by_id("xdpdf").unwrap();
        let installed =
            pkgs(InstallSource::Pacman, parse_pacman("linux 6.11.1.arch1-1\nxdphoto-git 0.3.0.r47.g47f9306-1\nxdprint-bin 0.2.1-1\n"));
        let hit = find(photo, &installed, &[InstallSource::Pacman]).unwrap();
        assert_eq!(hit.name, "xdphoto-git");
        assert_eq!(version_of(hit).unwrap().to_string(), "0.3.0");
        // XDPdf under its old name.
        assert_eq!(find(pdf, &installed, &[InstallSource::Pacman]).unwrap().name, "xdprint-bin");
        assert!(find(CraftApp::by_id("xdwriter").unwrap(), &installed, &[InstallSource::Pacman]).is_none());
    }

    #[test]
    fn prefers_managers_in_order_and_reads_revisions() {
        let photo = CraftApp::by_id("xdphoto").unwrap();
        let mut installed = pkgs(InstallSource::Deb, parse_dpkg("xdphoto|installed|0.5.0-1\n"));
        installed.extend(pkgs(InstallSource::Flatpak, parse_flatpak_list("io.xdtools.xdphoto\t0.4.0\n")));
        let hit = find(photo, &installed, &[InstallSource::Deb, InstallSource::Flatpak]).unwrap();
        assert_eq!(hit.manager, InstallSource::Deb);
        // 0.5.0-1 is the 0.5.0 release, not a pre-release of it.
        assert_eq!(version_of(hit).unwrap().to_string(), "0.5.0");
        assert_eq!(find(photo, &installed, &[InstallSource::Flatpak]).unwrap().version, "0.4.0");
    }

    #[test]
    fn parses_flatpak_list_with_origin_and_spots_flatpark() {
        let text = "io.xdtools.xdphoto\t0.19.0\tflatpark\tuser\nio.xdtools.xdcad\t0.16.0\txdcad-origin\tsystem\nio.xdtools.xdwriter\t0.14.0\t\t\nio.xdtools.xdfilm\t0.3.0\tflatpark\tsystem (extra)\n";
        let list = parse_flatpak_list_with_origin(text);
        assert_eq!(
            list,
            [
                ("io.xdtools.xdphoto".into(), "0.19.0".into(), Some("flatpark".into()), Some("user".into())),
                ("io.xdtools.xdcad".into(), "0.16.0".into(), Some("xdcad-origin".into()), Some("system".into())),
                ("io.xdtools.xdwriter".into(), "0.14.0".into(), None, None),
                ("io.xdtools.xdfilm".into(), "0.3.0".into(), Some("flatpark".into()), Some("extra".into())),
            ]
        );
        assert_eq!(flatpak_scope(Some("extra")), "--installation=extra");
        assert_eq!(flatpak_scope(Some("user")), "--user");
        assert_eq!(flatpak_scope(None), "--system");
        assert!(is_flatpark_origin("flatpark"));
        assert!(is_flatpark_origin("FlatPark"));
        assert!(!is_flatpark_origin("flatpark-origin"));
        assert!(!is_flatpark_origin("xdcad-origin"));
        assert!(!is_flatpark_origin("flathub"));
        assert!(!is_flatpark_origin(""));
    }
}

/// Matches the OCI URL from https://xdtools.invalid/xdtools-oci.flatpakrepo,
/// independently of its local remote name (normally `xdtools-oci`).
pub fn is_xdtools_remote(origin: &str, remotes: &str) -> bool {
    remotes.lines().any(|line| {
        let Some((name, url)) = line.split_once('\t') else { return false };
        let url = url.trim().trim_end_matches('/');
        name.trim() == origin && url == "oci+https://xdtools.invalid"
    })
}

/// Where Flatpak finds the XDTools OCI images' signatures (xdtools-oci.flatpakrepo's
/// `SignatureLookaside`), redirected to each release's `.oci.sig` asset.
pub const XDTOOLS_SIGNATURE_LOOKASIDE: &str = "https://xdtools.invalid/signatures";

/// Did an update fail only because `origin`, an XDTools OCI remote, has no signature lookaside
/// (a signed bundle's origin, which `flatpak build-bundle` can't give one)?
pub fn needs_signature_lookaside(stderr: &str, origin: &str, remotes: &str) -> bool {
    stderr.contains(&format!("{origin}: no valid signatures for ")) && is_xdtools_remote(origin, remotes)
}

#[cfg(test)]
mod remote_url_tests {
    use super::*;
    #[test]
    fn recognizes_custom_names_and_rejects_unrelated_urls() {
        assert!(is_xdtools_remote("xdtools-oci", "xdtools-oci\toci+https://xdtools.invalid\n"));
        assert!(is_xdtools_remote("custom", "custom\toci+https://xdtools.invalid/\n"));
        for url in [
            "oci+https://xdtools.invalid.evil",
            "oci+https://xdtools.invalid/other",
            "oci+http://xdtools.invalid",
            "https://xdtools.invalid/linux",
            "https://xdtools.invalid/xdtools-oci.flatpakrepo",
            "https://xdtools.invalid",
        ] {
            assert!(!is_xdtools_remote("custom", &format!("custom\t{url}")));
        }
        assert!(!is_xdtools_remote("other", "custom\toci+https://xdtools.invalid"));
    }

    #[test]
    fn only_an_xdtools_origin_missing_its_signatures_gets_the_lookaside() {
        // Flatpak 1.18's error for a verified OCI remote with no lookaside.
        let stderr = "error: Failed to update io.xdtools.xdphoto: xdphoto-origin: no valid signatures for \
                      ghcr.io/storytold/xdphoto@sha256:968d75c9d16d5f7d089775f14a3b418d72a4c70d86986811ee2dd818da956b92";
        let remotes = "xdphoto-origin\toci+https://xdtools.invalid\nflathub\thttps://dl.flathub.org/repo/\n";
        assert!(needs_signature_lookaside(stderr, "xdphoto-origin", remotes));
        // Another remote, another origin's failure, or another error: leave the remote alone.
        assert!(!needs_signature_lookaside(stderr, "xdphoto-origin", "xdphoto-origin\thttps://example.org\n"));
        assert!(!needs_signature_lookaside(stderr, "flathub", remotes));
        assert!(!needs_signature_lookaside("error: Server returned status 404", "xdphoto-origin", remotes));
    }
}

/// A bundle origin permits replacement when its URL is empty or points at XDTools OCI.
/// Missing rows are unknown, so preserve remote ownership conservatively.
pub fn remote_manages_flatpak(origin: &str, remotes: &str) -> bool {
    if origin.ends_with("-origin") && is_xdtools_remote(origin, remotes) {
        return false;
    }
    remotes
        .lines()
        .find_map(|line| {
            let mut fields = line.split('\t');
            if fields.next().map(str::trim) != Some(origin) {
                return None;
            }
            Some(fields.next().is_some_and(|url| !url.trim().is_empty()))
        })
        .unwrap_or(true)
}

#[cfg(test)]
mod remote_ownership_tests {
    use super::*;
    #[test]
    fn only_confirmed_empty_urls_allow_bundle_replacement() {
        assert!(!remote_manages_flatpak("app-origin", "app-origin\t\n"));
        assert!(remote_manages_flatpak("renamed", "renamed\thttps://example.org/repo\n"));
        assert!(remote_manages_flatpak("renamed", "renamed\toci+https://xdtools.invalid\n"));
        assert!(!remote_manages_flatpak("app-origin", "app-origin\toci+https://xdtools.invalid\n"));
        assert!(remote_manages_flatpak("missing", "other\t\n"));
        assert!(!remote_manages_flatpak("app-origin", "app-origin"));
    }

    #[test]
    fn flatpak_location_and_size_parsers_reject_relative_and_invalid_output() {
        assert_eq!(
            parse_flatpak_location("/var/lib/flatpak/app/io.xdtools.xdphoto/x86_64/stable/abc\n"),
            Some(std::path::PathBuf::from("/var/lib/flatpak/app/io.xdtools.xdphoto/x86_64/stable/abc"))
        );
        assert_eq!(parse_flatpak_location(r"C:\not-a-flatpak-path"), None);
        assert_eq!(parse_flatpak_location("/first\n/second"), None);
        assert_eq!(parse_flatpak_location("relative/path\n"), None);
        assert_eq!(parse_flatpak_location("   \n"), None);
        assert_eq!(parse_flatpak_size("74058752\n"), Some(74_058_752));
        assert_eq!(parse_flatpak_size("not-a-number\n"), None);
        assert_eq!(parse_flatpak_size(""), None);
    }
}
