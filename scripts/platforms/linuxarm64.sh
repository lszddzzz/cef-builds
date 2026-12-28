# shellcheck shell=bash disable=SC2034 # the variables are read by scripts/cef-build.sh
# Linux arm64, cross-compiled on GitHub's ubuntu-24.04 runners (x64), as CEF
# builds its own (docs/automated_build_setup.md, "ARM64 Build Commands"):
# Chromium's toolchains are made for x64 Linux machines only.
# Sourced by scripts/cef-build.sh: see load_platform there for what a platform
# sets and may redefine. Adapted from linuxarm64.sh and lib/linux.sh of
# https://github.com/KodeinKoders/BoCEFwPC (MIT, see LICENSE).

ARCH_FLAG=--arm64-build
OUT_CONFIG=Release_GN_arm64
ARCH_ENV=CEF_ENABLE_ARM64
# The arm64 sysroot for CEF, and the x64 one for the tools that the build runs
# (Chromium's hooks install it on an x64 machine anyway).
CEF_INSTALL_SYSROOT=amd64,arm64

# Unlike CEF's official Linux arm64 builds: with ThinLTO, Chromium's PGO profile
# and V8's profile of its builtins, as Chromium itself builds for Linux arm64
# (its builder linux-arm64-official sets is_official_build and target_cpu only).
# Both profiles were recorded on x64: Chromium has none for Linux arm64
# (build/config/compiler/pgo/BUILD.gn takes linux.pgo.txt for every CPU), and V8
# uses its x64 one for arm64 (v8/BUILD.gn).
# VA-API and HEVC are Chromium's defaults on Linux arm64 with proprietary_codecs;
# set all the same, so that a change of default does not go unnoticed.
LINUX_GN_DEFINES="use_thin_lto=true chrome_pgo_phase=2 v8_enable_builtins_optimization=true use_vaapi=true enable_platform_hevc=true enable_hevc_parser_and_hw_decoder=true"

# What fetch checks that gn settled on (check_gn_args).
CHECKED_ARGS=(use_thin_lto=true chrome_pgo_phase=2 v8_enable_builtins_optimization=true
  use_vaapi=true enable_platform_hevc=true
  enable_hevc_parser_and_hw_decoder=true platform_has_optional_hevc_decode_support=true
  proprietary_codecs=true is_official_build=true)

# gn_args.py ignores CEF_ENABLE_* on Linux (ARCH_ENV is set all the same,
# because load_platform requires it): it makes the configuration of a CPU when
# that CPU's Debian sysroot is there. gclient_hook.py installs the sysroots of
# CEF_INSTALL_SYSROOT; they live in the tree, so the next jobs have them.
export CEF_INSTALL_SYSROOT
export DEBIAN_FRONTEND=noninteractive

# cefsimple, not cefclient, as CEF builds for Linux (automate-git.py): with
# use_sysroot, CEF's BUILD.gn gives cefclient no GTK (cef_use_gtk), whose
# headers it includes. cefsimple builds libcef.so all the same, which
# make_distrib.py takes, with chrome-sandbox.
BUILD_TARGETS=(cefsimple chrome_sandbox)
# V8's snapshot first: mksnapshot aborts when the profile of the builtins does not
# match them, which is better known after an hour than after a day.
FIRST_TARGETS=(gen/v8/embedded.S)

# The disk with the most room, which platform_prepare chooses in every job and
# hands to the next steps through GITHUB_ENV.
WORK="${CEF_WORK:-$HOME/cef}"

# Those of the official Linux builds, as CEF's automated build setup gives them
# (docs/automated_build_setup.md), and those of the platform.
platform_gn_defines() { echo "use_sysroot=true is_cfi=false${LINUX_GN_DEFINES:+ $LINUX_GN_DEFINES}"; }

platform_prepare() {
  free_disk_linux
  add_swap
  use_roomiest_disk
  if ! command -v zstd > /dev/null; then
    sudo apt-get update -q
    sudo apt-get install -y -q zstd
  fi
}

# Chromium's build dependencies, from its own script: every job, since each
# runs on a new runner.
platform_after_checkout() {
  sudo "$SRC/build/install-build-deps.sh" --no-prompt --no-chromeos-fonts --no-arm --no-nacl
}

# The SDKs and toolsets of the image that Chromium does not need: tens of GB on
# /. At best; a failure here only costs space.
free_disk_linux() {
  local tool
  sudo rm -rf /usr/share/dotnet /usr/local/lib/android /usr/local/share/boost \
    /usr/local/share/chromium /usr/local/share/powershell /usr/share/swift \
    /opt/ghc /usr/local/.ghcup /opt/microsoft /opt/google /opt/az \
    /usr/local/julia* /usr/local/lib/node_modules || true
  # Keeps Python, which actions/setup-python installs there.
  for tool in "${RUNNER_TOOL_CACHE:-/opt/hostedtoolcache}"/*; do
    if [[ "$(basename "$tool")" != Python ]]; then sudo rm -rf "$tool"; fi
  done
  # The swap stays: the ThinLTO link of libcef.so needs it on a 16 GB runner.
  sudo docker image prune --all --force > /dev/null 2>&1 || true
}

# On top of the image's few GB, for the ThinLTO link of libcef.so. At best.
add_swap() {
  local file=/cef-swap
  if [[ ! -e "$file" ]]; then
    sudo fallocate -l 16G "$file" && sudo chmod 600 "$file" &&
      sudo mkswap "$file" > /dev/null && sudo swapon "$file" || echo "::warning::No more swap."
  fi
  free -h
}

# The tree goes to /mnt when it has more room than /, which keeps / for the
# archive of the tree (RUNNER_TEMP) that save writes and restore reads.
use_roomiest_disk() {
  local root mnt
  root="$(df -k --output=avail / | tail -n 1)"
  mnt=0
  if mountpoint -q /mnt; then mnt="$(df -k --output=avail /mnt | tail -n 1)"; fi
  if (( mnt > root )); then WORK=/mnt/cef; else WORK="$HOME/cef"; fi
  sudo mkdir -p "$WORK"
  sudo chown "$(id -u):$(id -g)" "$WORK"
  df -h / /mnt 2> /dev/null || true
  echo "Working in $WORK"
  if [[ -n "${GITHUB_ENV:-}" ]]; then echo "CEF_WORK=$WORK" >> "$GITHUB_ENV"; fi
}
