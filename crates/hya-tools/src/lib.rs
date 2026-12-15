//! Tool runtime, providers, plugins, and code-mode sandbox for `hya`.
#![recursion_limit = "256"]

pub mod code_mode;
pub mod plugin;
pub mod provider;
pub mod tool;

pub(crate) use hya_version as version;

/// Local CI invalidation probe.
pub const CI_CACHE_PROBE: &str = "hya-tools";
