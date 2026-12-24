//! The host of the platform: what a SpacetimeDB module has to export, given in terms of the
//! compiled Roc app, and what that app may ask of SpacetimeDB.
//!
//! It is linked with the app into one WebAssembly module. The parts that decide anything are
//! plain functions, tested on the machine that builds them; `abi` is what only exists there.

pub mod describe;
pub mod row;

#[cfg(target_arch = "wasm32")]
mod abi;
#[cfg(target_arch = "wasm32")]
mod roc_platform_abi {
    // Written by `scripts/generate_glue.sh`. Included, so that `cargo fmt` leaves it as it is.
    include!("roc_platform_abi.rs");
}
