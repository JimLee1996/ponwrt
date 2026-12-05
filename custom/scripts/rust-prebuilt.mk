# SPDX-License-Identifier: MIT
# Adapted from CloseWRT-CI (Copyright (C) 2026 VIKINGYFY)
#
# Use the build host's preinstalled Rust toolchain for rust/host instead of
# building rustc from source. Included by prepare-rust.sh right before
# $(eval $(call HostBuild)) in feeds/packages/lang/rust/Makefile, so these
# definitions replace the feed's source bootstrap.

# Keep OpenWrt's normal host stamps, without source download or bootstrap.
PKG_SOURCE:=
PKG_SOURCE_URL:=

define Host/Prepare
endef

define Host/Configure
endef

define Host/Compile
	"$(CI_RUST_ROOT)/bin/rustc" --version
endef

define Host/Install
	$(INSTALL_DIR) $(STAGING_DIR)/host/bin
	ln -sfn "$(CI_RUST_ROOT)/bin/cargo" "$(STAGING_DIR)/host/bin/cargo"
	ln -sfn "$(CI_RUST_ROOT)/bin/rustc" "$(STAGING_DIR)/host/bin/rustc"
	ln -sfn "$(CI_RUST_ROOT)/bin/rustdoc" "$(STAGING_DIR)/host/bin/rustdoc"
endef

define Host/Uninstall
	rm -f $(addprefix $(STAGING_DIR)/host/bin/,cargo rustc rustdoc)
endef
