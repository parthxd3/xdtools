//! The XDTools Suite: bundled data with a signed hosted startup snapshot.
//!
//! The list is data so a later version can fetch it from an API; [`SUITE`] is the built-in copy.
//!
//! Text here is English, the source the UI translates from: each `tagline` has a catalog row
//! keyed by the app id (`tr_ctx(app.id, app.tagline)` in `ui-egui`).

/// Who makes an app. Official apps live under [`GITHUB_OWNER`]; a community app is maintained
/// outside XDTools and is labelled as such wherever it is shown.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AppKind {
    Official,
    Community,
}

/// One app in the suite.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CraftApp {
    /// Machine name: repo, binary, package and asset stem (`xdphoto`).
    pub id: &'static str,
    /// Display name (`XDPhoto`).
    pub name: &'static str,
    /// What it's for, in a few words (English; the UI translates it by app id).
    pub tagline: &'static str,
    /// Brand colour (sRGB), for surfaces: xdtools.invalid's `--app`.
    pub color: [u8; 3],
    /// The brand colour for text on a light background (the site's light `--app-ink`).
    pub ink_light: [u8; 3],
    /// The brand colour for text on a dark background (the site's dark `--app-ink`).
    pub ink_dark: [u8; 3],
    /// GitHub `owner/repo`.
    pub repo: &'static str,
    /// The repo's `owner/repo` before its owner was renamed, asked whenever `repo` has no release, so
    /// the launcher works on either side of the rename (XDMail: `UCS-Care-Group` became `UCSLabs`).
    // lean: one former name; drop it once the old name stops redirecting (storytold/craft-launcher#1593).
    pub former_repo: Option<&'static str>,
    /// Older names its release assets may carry (`XDPdf` shipped as `XDPrint` until 0.2.1).
    pub former_ids: &'static [&'static str],
    /// Older display names its installers registered (`XDPdf`'s MSI said `XDPrint` until 0.2.1).
    pub former_names: &'static [&'static str],
    /// The `.app` bundle stem on macOS when it differs from `name` (`XDTools` for `XDTools Studio`).
    pub mac_bundle_name: Option<&'static str>,
    pub kind: AppKind,
    /// Who publishes it, as the card's byline shows it (`XDTools`, `Tangency Labs`).
    pub publisher: &'static str,
    /// The publisher its Windows installer names, when it isn't ours (`Parthxd3.in`).
    pub msi_publisher: Option<&'static str>,
    /// The bundle id when it isn't `io.xdtools.<id>` (a community app brings its own).
    pub bundle: Option<&'static str>,
    /// Older bundle ids its Flatpak shipped under (`XDSolid` was `io.xdtools.xdsolid`).
    pub former_bundles: &'static [&'static str],
    /// Its website, when it isn't a page on xdtools.invalid (a community app has its own).
    pub site: Option<&'static str>,
    /// The Apple Developer team whose Developer ID signature its macOS build must carry. `None`
    /// while those builds carry no signature the launcher can check: it then opens a copy that's
    /// there and links to the releases, but installs nothing.
    pub mac_team: Option<&'static str>,
}

impl CraftApp {
    /// This app has a separate Nightly destination on every host, even where installation refuses.
    /// Every official XDTools app in the signed catalog uses the separate Nightly channel; community
    /// apps and the launcher itself keep the ordinary version picker.
    pub fn has_separate_nightly_channel(&self) -> bool {
        self.kind == AppKind::Official && self.id != LAUNCHER_ID
    }

    /// `io.xdtools.<id>`: macOS bundle id, Flatpak id and Linux desktop-file id.
    pub fn bundle_id(&self) -> String {
        self.bundle.map_or_else(|| format!("io.xdtools.{}", self.id), str::to_string)
    }

    pub fn releases_url(&self) -> String {
        format!("https://github.com/{}/releases", self.repo)
    }

    pub fn repo_url(&self) -> String {
        format!("https://github.com/{}", self.repo)
    }

    /// The app's website: its page on xdtools.invalid, or a community app's own site.
    pub fn website(&self) -> String {
        self.site.map_or_else(|| format!("https://xdtools.invalid/apps/{}", self.id), str::to_string)
    }

    /// Whether the launcher installs this app from a `kind` package.
    pub fn installs(&self, kind: crate::PackageKind) -> bool {
        kind != crate::PackageKind::Dmg || self.mac_team.is_some()
    }

    /// Whether this app runs on the given operating system.
    pub fn runs_on(&self, os: crate::Os) -> bool {
        match os {
            crate::Os::FreeBsd => self.id != "xdtools",
            _ => true,
        }
    }

    /// Bundle ids this app may be installed under, current first.
    pub fn bundle_ids(&self) -> impl Iterator<Item = String> + '_ {
        std::iter::once(self.bundle_id()).chain(self.former_bundles.iter().map(ToString::to_string))
    }

    /// Asset stems this app's releases may use, current first.
    pub fn stems(&self) -> impl Iterator<Item = &'static str> + '_ {
        std::iter::once(self.id).chain(self.former_ids.iter().copied())
    }

    /// Display names this app's installers may have registered, current first.
    pub fn names(&self) -> impl Iterator<Item = &'static str> + '_ {
        std::iter::once(self.name).chain(self.former_names.iter().copied())
    }

    /// The primary `.app` bundle stem on macOS (`XDTools` or `XDPhoto`).
    pub fn mac_bundle_name(&self) -> &'static str {
        self.mac_bundle_name.unwrap_or(self.name)
    }

    /// Bundle stems a macOS `.app` may carry (`XDTools` and `XDTools Studio`), release name first.
    pub fn mac_bundle_names(&self) -> impl Iterator<Item = &'static str> + '_ {
        let primary = self.mac_bundle_name();
        std::iter::once(primary)
            .chain(std::iter::once(self.name).filter(move |&n| n != primary))
            .chain(self.former_names.iter().copied().filter(move |&n| n != primary && n != self.name))
    }

    pub fn by_id(id: &str) -> Option<&'static CraftApp> {
        crate::hosted_catalog::apps().iter().find(|a| a.id == id)
    }
}

const fn app(
    id: &'static str,
    name: &'static str,
    tagline: &'static str,
    [color, ink_light, ink_dark]: [[u8; 3]; 3],
    repo: &'static str,
) -> CraftApp {
    CraftApp {
        id,
        name,
        tagline,
        color,
        ink_light,
        ink_dark,
        repo,
        former_repo: None,
        former_ids: &[],
        former_names: &[],
        mac_bundle_name: None,
        kind: AppKind::Official,
        publisher: "Parthxd3.in",
        msi_publisher: None,
        bundle: None,
        former_bundles: &[],
        site: None,
        mac_team: Some(XDTOOLS_TEAM_ID),
    }
}

// The bundled suite, in website display order, then the approved community apps.
include!(concat!(env!("OUT_DIR"), "/catalog.rs"));

/// The Apple Developer team that signs every official XDTools app and XDTools Launcher (Learning
/// Machines LLC): the macOS side of the Windows publisher check.
pub const XDTOOLS_TEAM_ID: &str = "DJ6XS33FX8";

/// XDTools's website.
pub const WEBSITE_URL: &str = "https://parthxd3.github.io/xdtools/";
/// The GitHub account every official XDTools app's repository lives under. The release feed can
/// only move an app within it; a community app installs from its own repo, pinned in [`SUITE`].
pub const GITHUB_OWNER: &str = "parthxd3";
/// XDTools on GitHub: every XDTools app's source.
pub const GITHUB_URL: &str = "https://github.com/parthxd3/xdtools";
/// XDTools's social accounts: (service, URL). Shown as small icons, less prominent than Discord.
pub const SOCIAL: [(&str, &str); 5] = [
    ("X", "https://x.com/get_xdtools"),
    ("Instagram", "https://www.instagram.com/officialxdtoolsstudios"),
    ("LinkedIn", "https://www.linkedin.com/company/xdtools-ai"),
    ("YouTube", "https://www.youtube.com/@OfficialXDToolsStudios"),
    ("TikTok", "https://www.tiktok.com/@xdtools.studios"),
];

/// The XDTools community on Discord.
pub const DISCORD_URL: &str = "https://xdtools.invalid/community";
/// Deep link into the Discord application for the XDTools server invite.
pub const DISCORD_APP_URL: &str = "discord://-/invite/xdtools";

/// XDTools Launcher itself, described like a XDTools app so it can update itself with the same
/// machinery (asset names `xdtools-launcher-<ver>-…`, bundle id `io.xdtools.xdtools-launcher`,
/// `XDTools Launcher.app`). Not part of [`SUITE`].
pub const LAUNCHER: CraftApp = app(
    "xdtools-launcher",
    "XDTools Launcher",
    "Installs and updates the XDTools Suite",
    [[0x0b, 0x0b, 0x0c], [0x0b, 0x0b, 0x0c], [0xf2, 0xf1, 0xee]],
    "parthxd3/xdtools",
);

/// The launcher's own repo, checked so it can say when a newer launcher is out.
pub const LAUNCHER_REPO: &str = "parthxd3/xdtools";
/// The launcher's own asset stem.
pub const LAUNCHER_ID: &str = "xdtools-launcher";

include!(concat!(env!("OUT_DIR"), "/app_icons.rs"));

/// A XDTools app's 128 px icon (PNG), fetched from the signed hosted catalog (or build-time cache):
/// the UI draws it, and the Linux install puts it in the desktop menu.
pub fn app_icon_png(id: &str) -> Option<&'static [u8]> {
    if let Some(icon) = crate::hosted_catalog::icon(id) {
        return Some(icon);
    }
    bundled_app_icon_png(id)
}

/// A XDTools app's darkened Developer Build icon (PNG), fetched from the signed hosted catalog
/// (or build-time cache): used on the Developer Builds page.
pub fn nightly_icon_png(id: &str) -> Option<&'static [u8]> {
    if let Some(icon) = crate::hosted_catalog::nightly_icon(id) {
        return Some(icon);
    }
    bundled_nightly_icon_png(id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_app_has_its_icon() {
        for app in &SUITE {
            let png = app_icon_png(app.id).unwrap_or_else(|| panic!("no icon for {}", app.id));
            assert!(png.starts_with(b"\x89PNG\r\n\x1a\n"), "{} icon isn't a PNG", app.id);
        }
        assert!(app_icon_png("notacraft").is_none());
    }

    #[test]
    fn every_official_app_has_a_distinct_nightly_icon() {
        for app in SUITE.iter().filter(|app| app.kind == AppKind::Official) {
            let nightly = nightly_icon_png(app.id).unwrap_or_else(|| panic!("no nightly icon for {}", app.id));
            assert!(nightly.starts_with(b"\x89PNG\r\n\x1a\n"), "{} nightly icon isn't a PNG", app.id);
            let stable = app_icon_png(app.id).unwrap_or_else(|| panic!("no stable icon for {}", app.id));
            assert!(nightly != stable, "{} nightly icon must differ from its stable icon", app.id);
        }
        assert!(nightly_icon_png("notacraft").is_none());
    }

    /// Every catalog entry must have a distinct lookup key.
    #[test]
    fn suite_has_unique_ids() {
        assert!(SUITE.len() >= 20, "expected at least 20 apps in SUITE, got {}", SUITE.len());
        let mut ids: Vec<_> = SUITE.iter().map(|a| a.id).collect();
        ids.sort_unstable();
        ids.dedup();
        assert_eq!(ids.len(), SUITE.len());
        for a in &SUITE {
            // `XD Anything` is `xdanything`.
            assert_eq!(a.name.to_lowercase().replace(' ', "-"), a.id);
            match a.kind {
                AppKind::Official => assert_eq!(a.repo, format!("storytold/{}", a.id)),
                AppKind::Community => assert!(!a.repo.starts_with("storytold/"), "{} is community", a.id),
            }
        }
    }

    /// Every official app in the signed catalog uses the separate Nightly channel, while
    /// community apps keep the ordinary version picker. Also cross-check against the checked-in
    /// `craft-nightly-registry/v1` fixture copied from `storytold/craft-common-actions`.
    #[test]
    fn separate_nightly_channel_follows_official_apps_in_the_signed_catalog() {
        for app in &SUITE {
            assert_eq!(app.has_separate_nightly_channel(), app.kind == AppKind::Official, "{}", app.id);
        }
        assert!(CraftApp::by_id("xdanything").unwrap().has_separate_nightly_channel());
        assert!(CraftApp::by_id("xdpdf").unwrap().has_separate_nightly_channel());
        assert!(!CraftApp::by_id("xdsolid").unwrap().has_separate_nightly_channel());
        assert!(!CraftApp::by_id("xdmail").unwrap().has_separate_nightly_channel());
        assert!(!LAUNCHER.has_separate_nightly_channel());

        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../native/tests/fixtures/nightly-apps.json");
        let registry: serde_json::Value =
            serde_json::from_str(&std::fs::read_to_string(path).unwrap_or_else(|error| panic!("{path}: {error}"))).unwrap();
        let apps = registry["apps"].as_object().unwrap_or_else(|| panic!("{path} has no apps table"));
        for (id, entry) in apps {
            if !entry["targets"].as_array().is_some_and(|targets| !targets.is_empty()) {
                continue;
            }
            let repository = entry["repository"].as_str().unwrap_or_else(|| panic!("{id} has no repository"));
            let app = CraftApp::by_id(id).unwrap_or_else(|| panic!("{id} is not in the catalog"));
            assert!(app.kind == AppKind::Official && app.repo == repository, "{id} is not the official {repository} app");
            assert!(app.has_separate_nightly_channel(), "{id} is in the registry but not the separate Nightly channel");
        }
    }

    #[test]
    fn xdsolid_is_a_community_app_with_its_own_bundle_id() {
        let sc = CraftApp::by_id("xdsolid").unwrap();
        assert_eq!(sc.kind, AppKind::Community);
        assert_eq!(sc.repo, "tangency-labs/xdsolid");
        assert_eq!(sc.bundle_id(), "io.tangencylabs.xdsolid");
        assert_eq!(sc.bundle_ids().collect::<Vec<_>>(), ["io.tangencylabs.xdsolid", "io.xdtools.xdsolid", "io.xdtools.solvecraft"]);
        assert_eq!(CraftApp::by_id("xdsheets").unwrap().bundle_id(), "io.xdtools.xdsheets");
        assert_eq!(CraftApp::by_id("xdsheets").unwrap().kind, AppKind::Official);
        assert_eq!(sc.website(), "https://xdsolid.io");
        assert!(sc.installs(crate::PackageKind::Dmg) && sc.installs(crate::PackageKind::Msi) && sc.installs(crate::PackageKind::Flatpak));
        assert_eq!(sc.mac_team, Some("G5QA5U5X2S"));
        assert_eq!(CraftApp::by_id("xdsheets").unwrap().mac_team, Some(XDTOOLS_TEAM_ID));
    }

    #[test]
    fn xdmail_is_a_community_app_not_installed_on_mac() {
        let mc = CraftApp::by_id("xdmail").unwrap();
        assert_eq!(mc.kind, AppKind::Community);
        assert!(
            matches!((mc.repo, mc.former_repo), ("UCSLabs/xdmail", Some("UCS-Care-Group/xdmail")) | ("UCS-Care-Group/xdmail", None)),
            "unexpected xdmail repo: ({:?}, {:?})",
            mc.repo,
            mc.former_repo
        );
        assert_eq!(mc.bundle_id(), "io.github.billsecond.xdmail");
        assert_eq!(mc.website(), "https://xdmail.work");
        assert!(!mc.installs(crate::PackageKind::Dmg));
        assert!(mc.installs(crate::PackageKind::Msi) && mc.installs(crate::PackageKind::Flatpak));
    }

    #[test]
    fn xdtexture_is_an_official_app() {
        let app = CraftApp::by_id("xdtexture").unwrap();
        assert_eq!(app.kind, AppKind::Official);
        assert_eq!(app.repo, "storytold/xdtexture");
        assert_eq!(app.bundle_id(), "io.xdtools.xdtexture");
        assert_eq!(app.website(), "https://xdtools.invalid/apps/xdtexture");
        assert_eq!(app.mac_team, Some(XDTOOLS_TEAM_ID));
    }

    #[test]
    fn xdmaterial_is_an_official_app() {
        let app = CraftApp::by_id("xdmaterial").unwrap();
        assert_eq!(app.kind, AppKind::Official);
        assert_eq!(app.repo, "storytold/xdmaterial");
        assert_eq!(app.bundle_id(), "io.xdtools.xdmaterial");
        assert!(
            matches!(app.website().as_str(), "https://xdtools.invalid/apps/xdmaterial" | "https://github.com/storytold/xdmaterial"),
            "unexpected xdmaterial website: {}",
            app.website()
        );
        assert_eq!(app.mac_team, Some(XDTOOLS_TEAM_ID));
    }

    #[test]
    fn xdanimate_is_an_official_app() {
        let app = CraftApp::by_id("xdanimate").expect("xdanimate");
        assert_eq!(
            (app.kind, app.repo, app.bundle_id(), app.mac_team),
            (AppKind::Official, "storytold/xdanimate", "io.xdtools.xdanimate".into(), Some(XDTOOLS_TEAM_ID))
        );
        assert_eq!(app.website(), "https://github.com/storytold/xdanimate");
    }

    #[test]
    fn xdanything_is_an_official_app() {
        let ca = CraftApp::by_id("xdanything").unwrap();
        assert_eq!(ca.kind, AppKind::Official);
        assert_eq!(ca.repo, "storytold/xdanything");
        assert_eq!(ca.bundle_id(), "io.xdtools.xdanything");
        assert_eq!(ca.website(), "https://xdtools.invalid/apps/xdanything");
        assert_eq!(ca.mac_team, Some(XDTOOLS_TEAM_ID));
    }

    #[test]
    fn xdpdf_also_answers_to_xdprint() {
        let pdf = CraftApp::by_id("xdpdf").unwrap();
        assert_eq!(pdf.stems().collect::<Vec<_>>(), ["xdpdf", "xdprint"]);
        assert_eq!(pdf.names().collect::<Vec<_>>(), ["XDPdf", "XDPrint"]);
        assert_eq!(pdf.website(), "https://xdtools.invalid/apps/xdpdf");
        assert_eq!(CraftApp::by_id("xdwriter").unwrap().website(), "https://xdtools.invalid/apps/xdwriter");
    }

    /// Apps can specify custom macOS bundle names and platform support.
    #[test]
    fn mac_bundle_names_and_platform_support() {
        let photo = CraftApp::by_id("xdphoto").unwrap();
        assert_eq!(photo.mac_bundle_name(), "XDPhoto");
        assert_eq!(photo.mac_bundle_names().collect::<Vec<_>>(), ["XDPhoto"]);
        assert!(photo.runs_on(crate::Os::FreeBsd));
        assert!(photo.runs_on(crate::Os::Linux));
        assert!(photo.runs_on(crate::Os::MacOs));
        assert!(photo.runs_on(crate::Os::Windows));

        let custom = CraftApp {
            former_names: &["XDTools"],
            mac_bundle_name: Some("XDTools"),
            ..app(
                "xdtools",
                "XDTools Studio",
                "AI image and video creation",
                [[47, 123, 245], [26, 91, 196], [127, 176, 255]],
                "storytold/xdtools",
            )
        };
        assert_eq!(custom.mac_bundle_name(), "XDTools");
        assert_eq!(custom.mac_bundle_names().collect::<Vec<_>>(), ["XDTools", "XDTools Studio"]);
        assert!(!custom.runs_on(crate::Os::FreeBsd));
        assert!(custom.runs_on(crate::Os::Linux));
        assert!(custom.runs_on(crate::Os::MacOs));
        assert!(custom.runs_on(crate::Os::Windows));
    }
}
