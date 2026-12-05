#!/bin/bash
# SPDX-License-Identifier: MIT
# Adapted from CloseWRT-CI (Copyright (C) 2026 VIKINGYFY)
#
# Replace the packages-feed rust/host source bootstrap with the build host's
# preinstalled Rust toolchain (rustup). Run after `make defconfig`, because the
# target triple depends on .config, and before `make download`.

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$REPO_ROOT"

RUST_FEED="$REPO_ROOT/feeds/packages/lang/rust"
RUST_MAKEFILE="$RUST_FEED/Makefile"
SCRIPT_DIR="$REPO_ROOT/custom/scripts"

if [ ! -f "$RUST_MAKEFILE" ]; then
	echo "rust feed is not installed, skipping prebuilt Rust toolchain" >&2
	exit 0
fi

if [ ! -f "$REPO_ROOT/.config" ]; then
	echo "missing .config, run make defconfig first" >&2
	exit 1
fi

# Ask the feed for its target triple so the bootstrap and OpenWrt agree.
RUST_TARGET=$(make --no-print-directory -s -f - TOPDIR="$REPO_ROOT" ci-rust-target <<'MAKE'
include $(TOPDIR)/rules.mk
include $(TOPDIR)/feeds/packages/lang/rust/rust-values.mk
.PHONY: ci-rust-target
ci-rust-target:
	@printf '%s\n' '$(RUSTC_TARGET_ARCH)'
MAKE
)
if [ -z "$RUST_TARGET" ]; then
	echo "failed to determine the OpenWrt Rust target triple" >&2
	exit 1
fi

RUSTUP_BIN=$(command -v rustup || true)
if [ -z "$RUSTUP_BIN" ]; then
	for candidate in "$HOME/.cargo/bin/rustup" /usr/bin/rustup; do
		if [ -x "$candidate" ]; then
			RUSTUP_BIN=$candidate
			break
		fi
	done
fi
if [ -z "$RUSTUP_BIN" ]; then
	echo "rustup is missing; install a Rust toolchain or let rust/host build" >&2
	exit 1
fi

PATH="$(dirname "$RUSTUP_BIN"):$PATH"
export PATH
RUST_TOOLCHAIN=$(rustup show active-toolchain | awk '{print $1}')
printf 'Rust toolchain: %s\nRust target: %s\n' "$RUST_TOOLCHAIN" "$RUST_TARGET"

rustup target add --toolchain "$RUST_TOOLCHAIN" "$RUST_TARGET"
RUST_ROOT=$(rustup run "$RUST_TOOLCHAIN" rustc --print sysroot)
test -d "$RUST_ROOT/lib/rustlib/$RUST_TARGET/lib"
for tool in cargo rustc rustdoc; do
	test -x "$RUST_ROOT/bin/$tool"
done

# Replace the source bootstrap before OpenWrt expands its host build rules.
{
	printf 'CI_RUST_ROOT:=%s\n' "$RUST_ROOT"
	cat "$SCRIPT_DIR/rust-prebuilt.mk"
} > "$RUST_FEED/ci-prebuilt.mk"

sed -i '/^include \.\/ci-prebuilt\.mk$/d; /^\$(eval \$(call HostBuild))$/i include ./ci-prebuilt.mk' "$RUST_MAKEFILE"
grep -Fxq 'include ./ci-prebuilt.mk' "$RUST_MAKEFILE"

"$RUST_ROOT/bin/rustc" --version
echo "Using prebuilt Rust $RUST_TOOLCHAIN for $RUST_TARGET"
