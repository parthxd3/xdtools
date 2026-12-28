//! XDTools: which packages may be installed for all users.
//!
//! XDTools packages carry no Authenticode signature. What vouches for one is the launcher catalog:
//! it is signed with the Ed25519 key whose public half is compiled in, and it names every package
//! with its SHA-256. So a package is ours when a catalog that verifies lists its checksum for its
//! app. The elevated installer helper makes the same check itself, on the catalog it is handed, so
//! nothing the person's own programs can write (a cache, a command line) is taken on trust.

use std::sync::{Mutex, PoisonError};

use crate::feed::Feed;
use crate::hosted_catalog::{MAX_CATALOG_BYTES, MAX_SIGNATURE_BYTES};

/// The most a [`SignedList`] takes as JSON: escaping can make each byte six.
pub const MAX_JSON_BYTES: usize = (MAX_CATALOG_BYTES + MAX_SIGNATURE_BYTES) * 6 + 64;

/// A catalog and its signature, exactly as published.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct SignedList {
    catalog: String,
    signature: String,
}

/// The newest catalog this run has verified, with the time it was generated.
static CURRENT: Mutex<Option<(i64, SignedList)>> = Mutex::new(None);

/// Keeps a catalog that has just been verified against the compiled-in key, unless a newer one is
/// already kept.
pub(crate) fn remember(feed: &Feed, catalog: &[u8], signature: &[u8]) {
    let (Ok(catalog), Ok(signature)) = (std::str::from_utf8(catalog), std::str::from_utf8(signature)) else { return };
    let at = feed.last_fetched.unwrap_or_default();
    let mut current = CURRENT.lock().unwrap_or_else(PoisonError::into_inner);
    if current.as_ref().is_none_or(|(kept, _)| *kept <= at) {
        *current = Some((at, SignedList { catalog: catalog.to_owned(), signature: signature.to_owned() }));
    }
}

/// The newest catalog this run has verified.
pub fn current() -> Option<SignedList> {
    CURRENT.lock().unwrap_or_else(PoisonError::into_inner).as_ref().map(|(_, list)| list.clone())
}

impl SignedList {
    /// Checks the signature again and that the catalog lists an installer of `app` with `sha256`.
    pub fn check(&self, app: &str, sha256: &str) -> Result<(), String> {
        let feed = Feed::parse_signed_catalog(self.catalog.as_bytes(), self.signature.as_bytes())?;
        listed(&feed, app, sha256)
    }
}

fn listed(feed: &Feed, app: &str, sha256: &str) -> Result<(), String> {
    let wanted = sha256.trim();
    let prefix = format!("{app}-");
    let found = feed.apps.get(app).into_iter().flat_map(|entry| entry.release.iter()).flat_map(|release| &release.assets).any(
        |(name, _, _, digest)| {
            name.starts_with(&prefix) && name.ends_with(".msi") && digest.as_deref().is_some_and(|d| d.trim().eq_ignore_ascii_case(wanted))
        },
    );
    if found { Ok(()) } else { Err(format!("this {app} package isn't in XDTools' signed app list, so it wasn't installed")) }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SHA: &str = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";

    fn feed(name: &str) -> Feed {
        Feed::parse_catalog_toml(&format!(
            "generated_at = \"2026-12-28T00:00:00Z\"\n[[apps]]\nid = \"xdsheets\"\nrepo = \"parthxd3/xdtools\"\n[apps.releases.stable]\ntag = \"t\"\nversion = \"0.20.0\"\nname = \"n\"\nhtml_url = \"https://github.com/parthxd3/xdtools/releases/tag/t\"\nprerelease = false\npublished_at = \"2026-12-28T00:00:00Z\"\n[[apps.releases.stable.assets]]\nname = \"{name}\"\ndownload_url = \"https://github.com/parthxd3/xdtools/releases/download/t/{name}\"\nsize_bytes = 1\nsha256 = \"{SHA}\"\n"
        ))
        .unwrap()
    }

    #[test]
    fn only_a_listed_installer_of_the_same_app_passes() {
        let ours = feed("xdsheets-0.20.0-windows-x64.msi");
        assert_eq!(listed(&ours, "xdsheets", &SHA.to_uppercase()), Ok(()));
        assert!(listed(&ours, "xdsheets", &"b".repeat(64)).is_err(), "another file");
        assert!(listed(&ours, "xdpdf", SHA).is_err(), "another app");
        assert!(listed(&feed("xdsheets-0.20.0-windows-x64-portable.exe"), "xdsheets", SHA).is_err(), "not an installer");
    }

    #[test]
    fn a_list_that_is_not_signed_with_our_key_is_refused() {
        let list = SignedList { catalog: "generated_at = \"2026-12-28T00:00:00Z\"\n".into(), signature: "AAAA".into() };
        assert!(list.check("xdsheets", SHA).is_err());
    }
}
