//! Launcher feature flags backed by `craft-flags` (`XDTools/flags.toml` or `CRAFT_FLAGS`).
//!
//! Optional surfaces that are not ready for Stable stay off by default until explicitly enabled
//! through `XDTools/flags.toml` or `CRAFT_FLAGS`.

use xdtools_launcher_core::protocol::FeatureFlags;
use craft_flags::Flag;

/// Extensions (`craft.ing`) marketplace discovery, Settings category, Search group, and community CTA.
pub const EXTENSIONS: Flag = Flag {
    id: "EXTENSIONS",
    title: "Extensions (craft.ing)",
    description: "Show the Extensions page, Settings category, and search results for craft.ing.",
    default: false,
};

/// Settings -> AI connections category for configuring external AI providers and models.
pub const AI_CONNECTIONS: Flag =
    Flag { id: "AI-CONNECTIONS", title: "AI connections", description: "Show the AI connections category in launcher Settings.", default: false };

/// XDTheme live sync and the Theme selector in Settings -> Appearance.
pub const XDTHEME_SYNC: Flag = Flag {
    id: "XDTHEME-SYNC",
    title: "XDTheme sync",
    description: "Enable XDTheme live theme sync and the Theme selector in Appearance settings.",
    default: false,
};

/// Evaluate the launcher's feature flags from an already-loaded [`craft_flags::Flags`].
pub fn from_flags(flags: &craft_flags::Flags) -> FeatureFlags {
    FeatureFlags {
        extensions: flags.enabled(&EXTENSIONS),
        ai_connections: flags.enabled(&AI_CONNECTIONS),
        xdtheme_sync: flags.enabled(&XDTHEME_SYNC),
    }
}

/// Load the launcher's feature flags from `XDTools/flags.toml` and `CRAFT_FLAGS`.
pub fn load() -> FeatureFlags {
    from_flags(&craft_flags::load())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn launcher_flag_ids_are_valid() {
        for flag in [EXTENSIONS, AI_CONNECTIONS, XDTHEME_SYNC] {
            assert!(craft_flags::valid_id(flag.id), "invalid flag id {}", flag.id);
            assert!(!flag.default, "launcher flag {} must default off on Stable", flag.id);
        }
    }

    #[test]
    fn launcher_flags_default_off_and_respond_to_file_and_env() {
        let empty = craft_flags::Flags::from_parts(None, None);
        assert_eq!(from_flags(&empty), FeatureFlags::default());

        let from_file = craft_flags::Flags::from_parts(Some("[flags]\nEXTENSIONS = true\nXDTHEME-SYNC = true\n"), None);
        assert_eq!(from_flags(&from_file), FeatureFlags { extensions: true, ai_connections: false, xdtheme_sync: true });

        let env_override = craft_flags::Flags::from_parts(Some("[flags]\nEXTENSIONS = true\n"), Some("-EXTENSIONS,AI-CONNECTIONS,XDTHEME-SYNC=1"));
        assert_eq!(from_flags(&env_override), FeatureFlags { extensions: false, ai_connections: true, xdtheme_sync: true });
    }
}
