//! XDTools: the published catalog must be signed with the pinned key and must give every listed
//! app a release the launcher accepts, with a package for this platform.

use xdtools_launcher_core::CraftApp;
use xdtools_launcher_core::feed::{Feed, FeedAnswer};

#[test]
fn published_catalog_offers_installable_releases() {
    let dir = concat!(env!("CARGO_MANIFEST_DIR"), "/../../catalog/");
    let catalog = std::fs::read(format!("{dir}launcher-catalog.toml")).unwrap();
    let signature = std::fs::read(format!("{dir}launcher-catalog.toml.sig")).unwrap();
    let feed = Feed::parse_signed_catalog(&catalog, &signature).expect("signed with the pinned key");
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs() as i64;

    let text = String::from_utf8(catalog).unwrap();
    let mut offered = 0;
    for id in text.lines().filter_map(|l| l.strip_prefix("id = \"")).filter_map(|l| l.strip_suffix('"')) {
        let Some(app) = CraftApp::by_id(id) else { continue };
        // An app that has no package yet has no entry: the launcher shows it without a download.
        let FeedAnswer::Fresh(found) = feed.answer(app, now) else { continue };
        let Some(release) = found else { continue };
        let package = format!("{id}-{}-windows-x64-portable.exe", release.version.as_ref().unwrap());
        let asset = release.assets.iter().find(|a| a.name == package).unwrap_or_else(|| panic!("{id}: no accepted asset {package}"));
        assert!(asset.sha256.is_some() && asset.size > 0, "{id}: checksum and size");
        println!("{id} {} from {}", release.version.as_ref().unwrap(), release.tag);
        offered += 1;
    }
    assert_eq!(offered, text.matches("[apps.releases.stable]").count(), "every published package must be accepted");
}
