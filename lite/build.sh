#!/usr/bin/env bash
# Build dist/dotfiles-lite.tar.gz: an offline bundle for Linux servers
# (x86_64 and aarch64) with tmux, nvim, fzf, rg, jq, zoxide and the configs.
# Runs on a workstation or in CI (.github/workflows/lite.yml); the servers
# never download anything.
#
# Needs curl, shasum or sha256sum, and Docker: tmux and Neovim are compiled
# statically in Alpine for both CPUs, so they run on any Linux, old glibc
# included (the official Neovim build needs glibc 2.34+). Downloads are cached
# in lite/.cache and checked against the SHA-256 sums pinned below.
#
#   lite/build.sh                    build everything, then the bundle
#   lite/build.sh --compile x86_64   only compile tmux and Neovim for one CPU
#                                    into lite/.cache (CI runs one per CPU)
set -euo pipefail

COMPILE_ONLY=""
case "${1:-}" in
  "") ;;
  --compile)
    case "${2:-}" in
      x86_64|aarch64) COMPILE_ONLY="$2" ;;
      *) echo "Usage: $0 [--compile x86_64|aarch64]" >&2; exit 2 ;;
    esac
    ;;
  *) echo "Usage: $0 [--compile x86_64|aarch64]" >&2; exit 2 ;;
esac

LITE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$LITE_DIR")"
CACHE="$LITE_DIR/.cache"
DIST="$LITE_DIR/dist"
STAGE="$DIST/stage/dotfiles-lite"

TMUX_VERSION=3.8
NVIM_VERSION=0.12.6
ALPINE_IMAGE=alpine:3.22

# name|url|sha256
ASSETS=(
  "tmux-$TMUX_VERSION.tar.gz|https://github.com/tmux/tmux/releases/download/$TMUX_VERSION/tmux-$TMUX_VERSION.tar.gz|e79c699c7e949dccd0a4a125e17b8d1261e311b16979dbc8eb34542f3966d82e"
  "fzf-x86_64.tar.gz|https://github.com/junegunn/fzf/releases/download/v0.75.0/fzf-0.75.0-linux_amd64.tar.gz|0d6640f83582d991cf429754baad64b07e3a4e439a6019670f4b91da1314141c"
  "fzf-aarch64.tar.gz|https://github.com/junegunn/fzf/releases/download/v0.75.0/fzf-0.75.0-linux_arm64.tar.gz|bd0717badb6a5620387e014bb94209aac4d9eab6ab77b5348eabb0833aeb4d59"
  "rg-x86_64.tar.gz|https://github.com/BurntSushi/ripgrep/releases/download/15.2.0/ripgrep-15.2.0-x86_64-unknown-linux-musl.tar.gz|33e15bcf1624b25cdd2a55813a47a2f95dbe126268203e76aa6a585d1e7b149c"
  "rg-aarch64.tar.gz|https://github.com/BurntSushi/ripgrep/releases/download/15.2.0/ripgrep-15.2.0-aarch64-unknown-linux-musl.tar.gz|800b1e7206afe799dfb5a6901f23147cfaabe0e52210538100f61e86e1740915"
  "jq-x86_64|https://github.com/jqlang/jq/releases/download/jq-1.8.2/jq-linux-amd64|b1c22172dd303f3be49e935aa56aa48a8b7a46e0bc838b4997d3bb451495870f"
  "jq-aarch64|https://github.com/jqlang/jq/releases/download/jq-1.8.2/jq-linux-arm64|8b85c817833814ddca00a144c33705546355afccf0cf39b188f3cdb48b852309"
  "zoxide-x86_64.tar.gz|https://github.com/ajeetdsouza/zoxide/releases/download/v0.10.0/zoxide-0.10.0-x86_64-unknown-linux-musl.tar.gz|2d93385b99f3e82cf2701609a1bffcad863fbeb75aa3fe7eb6be4d29be68b1ae"
  "zoxide-aarch64.tar.gz|https://github.com/ajeetdsouza/zoxide/releases/download/v0.10.0/zoxide-0.10.0-aarch64-unknown-linux-musl.tar.gz|f1f16c5d6298d63dee467eedea1cdcd8490e43e493bea43acd416dc9033ef641"
  "neovim-$NVIM_VERSION.tar.gz|https://github.com/neovim/neovim/archive/refs/tags/v$NVIM_VERSION.tar.gz|8629fdc5eb951daf89a76f68cad12f2f1e03fab0d539150ba3fe6d177d254b7f"
)

# Terminal types to ship terminfo for, in case the server lacks them.
TERMINFO_ENTRIES="xterm-256color tmux-256color screen-256color alacritty xterm-kitty xterm-ghostty"

log() { printf '==> %s\n' "$*"; }

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

fetch() {
  local name="$1" url="$2" want="$3" file="$CACHE/$1"
  if [ ! -f "$file" ] || [ "$(sha256 "$file")" != "$want" ]; then
    log "Downloading $name"
    curl -fsSL -o "$file.part" "$url"
    mv "$file.part" "$file"
  fi
  local got
  got="$(sha256 "$file")"
  if [ "$got" != "$want" ]; then
    echo "Checksum mismatch for $name: got $got, want $want" >&2
    rm -f "$file"
    exit 1
  fi
}

# Compile a static tmux for one CPU in an Alpine container. Also copies the
# terminfo entries (identical for both CPUs, written once).
build_tmux() {
  local arch="$1" platform="$2" out="$CACHE/tmux-build-$1"
  if [ -x "$out/tmux" ]; then
    log "tmux $TMUX_VERSION for $arch: cached"
    return
  fi
  log "Compiling static tmux $TMUX_VERSION for $arch (Docker, $platform)"
  rm -rf "$out"
  mkdir -p "$out"
  docker run --rm --platform "$platform" \
    -v "$CACHE/tmux-$TMUX_VERSION.tar.gz:/src/tmux.tar.gz:ro" \
    -v "$out:/out" \
    -e TERMINFO_ENTRIES="$TERMINFO_ENTRIES" \
    "$ALPINE_IMAGE" sh -euc '
      apk add --no-cache build-base bison libevent-dev libevent-static ncurses-dev ncurses-static ncurses-terminfo >/dev/null
      mkdir /build && tar xzf /src/tmux.tar.gz -C /build --strip-components=1 && cd /build
      ./configure --enable-static >/dev/null
      make -j"$(nproc)" >/dev/null
      strip tmux && cp tmux /out/tmux
      for t in $TERMINFO_ENTRIES; do
        f=$(find /usr/share/terminfo -name "$t" | head -n 1)
        [ -n "$f" ] || continue
        d=/out/terminfo/$(basename "$(dirname "$f")")
        mkdir -p "$d" && cp "$f" "$d/"
      done'
}

# Compile a static Neovim for one CPU in an Alpine container. Neovim's own
# build fetches its dependencies and checks them against its pinned hashes.
build_nvim() {
  local arch="$1" platform="$2" out="$CACHE/nvim-build-$1"
  if [ -x "$out/bin/nvim" ]; then
    log "Neovim $NVIM_VERSION for $arch: cached"
    return
  fi
  log "Compiling static Neovim $NVIM_VERSION for $arch (Docker, $platform; slow when emulated)"
  rm -rf "$out"
  mkdir -p "$out"
  docker run --rm --platform "$platform" \
    -v "$CACHE/neovim-$NVIM_VERSION.tar.gz:/src/nvim.tar.gz:ro" \
    -v "$out:/out" \
    "$ALPINE_IMAGE" sh -euc '
      apk add --no-cache build-base cmake ninja gettext-dev gettext-static curl unzip coreutils linux-headers >/dev/null
      mkdir /build && tar xzf /src/nvim.tar.gz -C /build --strip-components=1 && cd /build
      make CMAKE_BUILD_TYPE=Release CMAKE_INSTALL_PREFIX=/opt/nvim \
        CMAKE_EXTRA_FLAGS="-DCMAKE_EXE_LINKER_FLAGS=-static -DLIBINTL_LIBRARY=/usr/lib/libintl.a" >/tmp/build.log 2>&1 \
        || { tail -n 40 /tmp/build.log; exit 1; }
      make install >/dev/null
      strip /opt/nvim/bin/nvim
      cp -R /opt/nvim/. /out/'
}

mkdir -p "$CACHE"
for entry in "${ASSETS[@]}"; do
  IFS='|' read -r name url sum <<<"$entry"
  fetch "$name" "$url" "$sum"
done

if [ -n "$COMPILE_ONLY" ]; then
  platform=linux/amd64
  [ "$COMPILE_ONLY" = aarch64 ] && platform=linux/arm64
  build_tmux "$COMPILE_ONLY" "$platform"
  build_nvim "$COMPILE_ONLY" "$platform"
  exit 0
fi

build_tmux x86_64 linux/amd64
build_tmux aarch64 linux/arm64
build_nvim x86_64 linux/amd64
build_nvim aarch64 linux/arm64

log "Assembling bundle"
rm -rf "$DIST/stage"
mkdir -p "$STAGE"
cp -R "$LITE_DIR/files/." "$STAGE/"
cp "$REPO_DIR/tmux/.tmux.conf" "$STAGE/config/tmux-base.conf"
cp "$REPO_DIR/shell/shell.sh" "$STAGE/config/shell.sh"
cp -R "$CACHE/tmux-build-aarch64/terminfo" "$STAGE/terminfo"

for arch in x86_64 aarch64; do
  bin="$STAGE/$arch/bin"
  mkdir -p "$bin" "$STAGE/$arch/nvim"
  cp "$CACHE/tmux-build-$arch/tmux" "$bin/tmux"
  tar xzf "$CACHE/fzf-$arch.tar.gz" -C "$bin" fzf
  mkdir "$DIST/stage/rg" && tar xzf "$CACHE/rg-$arch.tar.gz" -C "$DIST/stage/rg" --strip-components=1
  cp "$DIST/stage/rg/rg" "$bin/rg" && rm -rf "$DIST/stage/rg"
  tar xzf "$CACHE/zoxide-$arch.tar.gz" -C "$bin" zoxide
  cp "$CACHE/jq-$arch" "$bin/jq"
  cp -R "$CACHE/nvim-build-$arch/." "$STAGE/$arch/nvim/"
  # A static Neovim cannot load tree-sitter parsers, and the help ftplugin
  # asserts that the vimdoc parser exists. Skip its parser-only extras instead.
  help="$STAGE/$arch/nvim/share/nvim/runtime/ftplugin/help.lua"
  grep -q "^local parser = assert(vim.treesitter.get_parser(0, 'vimdoc'))$" "$help"
  sed -i.orig "s/^local parser = assert(vim.treesitter.get_parser(0, 'vimdoc'))$/if not vim.F.npcall(vim.treesitter.get_parser, 0, 'vimdoc') then return end\n&/" "$help"
  rm -f "$help.orig"
done
chmod 755 "$STAGE"/*/bin/* "$STAGE/bin"/* "$STAGE/start"

{
  echo "dotfiles-lite built $(date +%Y-%m-%d) from $(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "tmux $TMUX_VERSION and Neovim $NVIM_VERSION (static, $ALPINE_IMAGE)"
  for entry in "${ASSETS[@]}"; do
    IFS='|' read -r _ url _ <<<"$entry"
    echo "${url##*/download/}"
  done
} >"$STAGE/VERSION"

# No macOS extended attributes: GNU tar on the server warns about each one.
tar_flags=()
if tar --version 2>/dev/null | grep -q bsdtar; then
  tar_flags=(--no-xattrs --no-mac-metadata)
fi
COPYFILE_DISABLE=1 tar "${tar_flags[@]}" -czf "$DIST/dotfiles-lite.tar.gz" -C "$DIST/stage" dotfiles-lite
rm -rf "$DIST/stage"
(cd "$DIST" && printf '%s  %s\n' "$(sha256 dotfiles-lite.tar.gz)" dotfiles-lite.tar.gz >dotfiles-lite.tar.gz.sha256)
log "Built $DIST/dotfiles-lite.tar.gz ($(du -h "$DIST/dotfiles-lite.tar.gz" | cut -f1)) and its .sha256"
