#!/usr/bin/env bash
# Build a dedicated OpenWrt x86/64 bypass-router image with PassWall.
# - Kernel/base system: official OpenWrt release (ImageBuilder, official packages)
# - PassWall + its non-official deps: compiled here from pinned upstream commits (SDK)
# - xray-core / sing-box: official OpenWrt packages (not compiled, not from PassWall feed)
set -euo pipefail

OPENWRT_VERSION="${OPENWRT_VERSION:-25.12.7}"
PASSWALL_COMMIT="${PASSWALL_COMMIT:-14260baa9c4bc035d7d625ff870a967ca5a2cc09}"
PASSWALL_PACKAGES_COMMIT="${PASSWALL_PACKAGES_COMMIT:-bebbcc24c9d6b2736763d0b35f478ca294d4d52c}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
WORK="$ROOT/work"
BASE="https://downloads.openwrt.org/releases/$OPENWRT_VERSION/targets/x86/64"
mkdir -p "$WORK" "$ROOT/out"
cd "$WORK"

# --- download + verify SDK and ImageBuilder against official sha256sums ---
curl -fsSLO "$BASE/sha256sums"
for f in "openwrt-sdk-$OPENWRT_VERSION-x86-64_gcc-14.3.0_musl.Linux-x86_64.tar.zst" \
         "openwrt-imagebuilder-$OPENWRT_VERSION-x86-64.Linux-x86_64.tar.zst"; do
  [ -f "$f" ] || curl -fsSLO "$BASE/$f"
  grep " \*$f\$" sha256sums | sha256sum -c -
done
rm -rf sdk imagebuilder
mkdir sdk imagebuilder
tar --zstd -xf "openwrt-sdk-$OPENWRT_VERSION-x86-64_gcc-14.3.0_musl.Linux-x86_64.tar.zst" -C sdk --strip-components=1
tar --zstd -xf "openwrt-imagebuilder-$OPENWRT_VERSION-x86-64.Linux-x86_64.tar.zst" -C imagebuilder --strip-components=1

# --- SDK: add PassWall feeds pinned to audited commits, compile only what's needed ---
cd "$WORK/sdk"
cat >> feeds.conf.default <<EOF
src-git passwall_packages https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git^$PASSWALL_PACKAGES_COMMIT
src-git passwall_luci https://github.com/Openwrt-Passwall/openwrt-passwall.git^$PASSWALL_COMMIT
EOF
./scripts/feeds update -a
./scripts/feeds install luci-app-passwall luci-i18n-passwall-zh-cn geoview v2ray-geoip v2ray-geosite
cat > .config <<'EOF'
CONFIG_PACKAGE_luci-app-passwall=y
CONFIG_PACKAGE_luci-i18n-passwall-zh-cn=y
CONFIG_PACKAGE_luci-app-passwall_Nftables_Transparent_Proxy=y
# cores come from official feed at image time, do not compile from passwall feed
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray is not set
CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Geoview=y
CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Geodata=y
CONFIG_PACKAGE_geoview=y
CONFIG_PACKAGE_v2ray-geoip=y
CONFIG_PACKAGE_v2ray-geosite=y
# CONFIG_PACKAGE_luci-app-passwall_Iptables_Transparent_Proxy is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SmartDNS is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Haproxy is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Hysteria is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_NaiveProxy is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Server is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_ShadowsocksR_Libev_Client is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_ShadowsocksR_Libev_Server is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Shadow_TLS is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Simple_Obfs is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_V2ray_Plugin is not set
# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray_Plugin is not set
EOF
make defconfig
# compile PassWall and every dependency that is not in the official feed;
# official-feed deps are taken as official packages by ImageBuilder later.
make package/luci-app-passwall/compile -j"$(nproc)" V=s
# config-selected (not dependency) packages must be compiled explicitly
for pkg in geoview v2ray-geoip v2ray-geosite; do
  make "package/$pkg/compile" -j"$(nproc)" V=s
done

# collect locally built packages (passwall feeds only; skip anything official)
mkdir -p "$WORK/local-packages"
find bin/packages -path '*passwall*' -name '*.apk' -exec cp -v {} "$WORK/local-packages/" \;
ls -l "$WORK/local-packages"

# --- ImageBuilder: assemble image ---
cd "$WORK/imagebuilder"
cp "$WORK"/local-packages/*.apk packages/ 2>/dev/null || true
# allow locally built (unsigned by OpenWrt) packages into the image
sed -i 's/^CONFIG_SIGNATURE_CHECK=y/# CONFIG_SIGNATURE_CHECK is not set/' .config || true
make image PROFILE="generic" \
  PACKAGES="luci luci-i18n-base-zh-cn luci-app-passwall luci-i18n-passwall-zh-cn \
            xray-core sing-box chinadns-ng dns2socks tcping geoview \
            v2ray-geoip v2ray-geosite dnsmasq-full -dnsmasq \
            curl ca-bundle kmod-nft-tproxy kmod-nft-socket" \
  FILES="$ROOT/files" \
  ROOTFS_PARTSIZE=512
cp -v bin/targets/x86/64/*combined*.img.gz "$ROOT/out/" 2>/dev/null || cp -v bin/targets/x86/64/*.img.gz "$ROOT/out/"
cd "$ROOT/out" && sha256sum *.img.gz | tee SHA256SUMS
echo "Done. Images in $ROOT/out"
