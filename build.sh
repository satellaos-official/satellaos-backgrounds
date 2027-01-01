#!/usr/bin/env bash
#
# build.sh - build and package script for satellaos-backgrounds
#
# The wallpapers are installed to /usr/share/satellaos-backgrounds/{root,user}.
# There is nothing to compile: --build-binary stages the data files into build/,
# and the packages are architecture independent.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---- project settings ------------------------------------------------------------------
PKG_NAME="satellaos-backgrounds"
SUMMARY="SatellaOS default wallpapers"
DESCRIPTION="Default user and root wallpapers (PNG and SVG) for SatellaOS."
SRC_DIR="$SCRIPT_DIR/data/backgrounds"
SRC_SUBDIRS=(root user)

MAINTAINER="${MAINTAINER:-SatellaOS Project <satellaos-official@users.noreply.github.com>}"
HOMEPAGE="https://github.com/satellaos-official"
OS_RELEASE="${OS_RELEASE:-/etc/os-release}"

BUILD_DIR="$SCRIPT_DIR/build"
STAGE_DIR="$BUILD_DIR/stage"
STAMP="$BUILD_DIR/.staged"
DIST_DIR="$SCRIPT_DIR/dist"

VERSION=""
FAMILY=""
FORMAT=""

# ---- helpers ---------------------------------------------------------------------------
die()  { echo "ERROR: $*" >&2; exit 1; }
warn() { echo "WARNING: $*" >&2; }
info() { echo ">> $*"; }

usage() {
    cat <<EOT
Usage: $0 [OPTIONS]

Options:
  --depends           Install the build dependencies
  --build-binary      Stage the release files into build/ (nothing to compile)
  --package           Create a package in dist/ (host format by default)
      --deb           Debian family package (requires --package)
      --rpm           RHEL family package (requires --package)
      --pkg           Arch family package (requires --package)
  --install           Purge the old package, then install the new one
  --reinstall         Build a new package, remove the old one, install the new one
                      (requires --package; cannot be combined with --install)
  --remove            Purge the installed package
  --clean             Remove build/, dist/ and package files
  -h, --help          Show this help

Options can be combined. They run in this order:
  --remove, --depends, --clean, --build-binary, --package, --install/--reinstall

Environment:
  MAINTAINER          Package maintainer
  OS_RELEASE          Path of the os-release file (default: /etc/os-release)
EOT
}

as_root() {
    if [[ "$(id -u)" -eq 0 ]]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        die "root privileges or sudo are required."
    fi
}

read_version() {
    local file="$SCRIPT_DIR/VERSION"
    [[ -f "$file" ]] || die "VERSION file not found."
    # Accepts both 'X.Y.Z' and 'satellaos-backgrounds = X.Y.Z'.
    VERSION="$(sed -e 's/#.*//' -e "s/^[[:space:]]*${PKG_NAME}[[:space:]]*=//" -e 's/[[:space:]]//g' -e '/^$/d' "$file" | head -n1)"
    [[ "$VERSION" =~ ^[0-9][A-Za-z0-9.+~]*$ ]] || die "could not read a valid version from the VERSION file."
}

family_of() {
    case "$1" in
        debian|satellaos|ubuntu|ubuntu/debian|debian/ubuntu|kali) echo debian ;;
        arch|manjaro|endeavouros|cachyos)                          echo arch ;;
        fedora|rhel|rocky|almalinux|centos)                        echo rhel ;;
        *) return 1 ;;
    esac
}

detect_family() {
    [[ -n "$FAMILY" ]] && return 0
    [[ -r "$OS_RELEASE" ]] || die "cannot read $OS_RELEASE"

    local id id_like candidate
    # shellcheck source=/dev/null
    id="$(. "$OS_RELEASE" && printf '%s' "${ID:-}")"
    # shellcheck source=/dev/null
    id_like="$(. "$OS_RELEASE" && printf '%s' "${ID_LIKE:-}")"

    # shellcheck disable=SC2086  # ID_LIKE is a space separated list
    for candidate in $id $id_like; do
        if FAMILY="$(family_of "$candidate")"; then
            return 0
        fi
    done

    warn "unknown distribution (ID='$id', ID_LIKE='$id_like')."
    die "refusing to continue on an unsupported distribution."
}

native_format() {
    case "$FAMILY" in
        debian) echo deb ;;
        rhel)   echo rpm ;;
        arch)   echo pkg ;;
    esac
}

resolve_format() {
    detect_family
    local native
    native="$(native_format)"
    [[ -z "$FORMAT" ]] && FORMAT="$native"

    if [[ "$FORMAT" != "$native" ]]; then
        local image
        case "$FORMAT" in
            deb) image="debian:trixie" ;;
            rpm) image="fedora:latest" ;;
            pkg) image="archlinux:latest" ;;
        esac
        die "cannot build a .$FORMAT package on a $FAMILY family host.
       Use a matching container, for example:
         distrobox create --name $PKG_NAME-build --image $image
         docker run --rm -it -v \"$SCRIPT_DIR:/src\" -w /src $image bash"
    fi
}

package_path() {
    case "$FORMAT" in
        deb) echo "$DIST_DIR/${PKG_NAME}_${VERSION}_all.deb" ;;
        rpm) echo "$DIST_DIR/${PKG_NAME}-${VERSION}-1.noarch.rpm" ;;
        pkg) echo "$DIST_DIR/${PKG_NAME}-${VERSION}-1-any.pkg.tar.zst" ;;
    esac
}

is_installed() {
    case "$FAMILY" in
        debian)
            local status
            status="$(dpkg-query -W -f='${db:Status-Status}' "$PKG_NAME" 2>/dev/null || true)"
            [[ -n "$status" && "$status" != "not-installed" ]]
            ;;
        rhel) rpm -q "$PKG_NAME" >/dev/null 2>&1 ;;
        arch) pacman -Qq "$PKG_NAME" >/dev/null 2>&1 ;;
    esac
}

# ---- actions ---------------------------------------------------------------------------
do_remove() {
    detect_family
    info "Removing $PKG_NAME (purge)..."
    if ! is_installed; then
        info "$PKG_NAME is not installed."
        return 0
    fi
    case "$FAMILY" in
        debian) as_root apt-get purge -y "$PKG_NAME" ;;
        rhel)   as_root dnf remove -y "$PKG_NAME" ;;
        arch)   as_root pacman -Rns --noconfirm "$PKG_NAME" ;;
    esac
}

do_depends() {
    detect_family
    info "Installing build dependencies for the $FAMILY family..."
    case "$FAMILY" in
        debian)
            if ! command -v dpkg-deb >/dev/null 2>&1; then
                as_root apt-get update
                as_root apt-get install -y dpkg
            fi
            ;;
        rhel)
            if ! command -v rpmbuild >/dev/null 2>&1; then
                as_root dnf install -y rpm-build
            fi
            ;;
        arch)
            if ! command -v makepkg >/dev/null 2>&1 || ! command -v fakeroot >/dev/null 2>&1; then
                as_root pacman -S --needed --noconfirm base-devel
            fi
            ;;
    esac
}

do_clean() {
    info "Cleaning build output..."
    rm -rf "${BUILD_DIR:?}" "${DIST_DIR:?}"
    rm -f "${SCRIPT_DIR:?}"/*.deb "${SCRIPT_DIR:?}"/*.rpm "${SCRIPT_DIR:?}"/*.pkg.tar.*
    info "Clean."
}

do_build_binary() {
    local d
    for d in "${SRC_SUBDIRS[@]}"; do
        [[ -d "$SRC_DIR/$d" ]] || die "missing directory: $SRC_DIR/$d"
    done

    info "Staging $SRC_DIR..."
    rm -rf "${STAGE_DIR:?}" "${STAMP:?}"
    mkdir -p "$STAGE_DIR/usr/share/$PKG_NAME"
    cp -r "$SRC_DIR/." "$STAGE_DIR/usr/share/$PKG_NAME/"
    find "$STAGE_DIR" -type d -exec chmod 755 {} +
    find "$STAGE_DIR" -type f -exec chmod 644 {} +
    touch "$STAMP"
    info "Done. Output: $STAGE_DIR"
}

# Stage again when the staged files are missing or older than the sources.
ensure_binary() {
    if [[ ! -f "$STAMP" ]] || [[ -n "$(find "$SRC_DIR" "$SCRIPT_DIR/VERSION" -newer "$STAMP" -print -quit)" ]]; then
        info "$STAGE_DIR not found or out of date; running --build-binary first..."
        do_build_binary
    fi
}

package_deb() {
    command -v dpkg-deb >/dev/null 2>&1 || die "dpkg-deb not found, run: $0 --depends"

    local root="$BUILD_DIR/deb"
    rm -rf "${root:?}"
    mkdir -p "$root"
    cp -a "$STAGE_DIR/." "$root/"
    install -D -m 644 "$SCRIPT_DIR/LICENSE" "$root/usr/share/doc/$PKG_NAME/copyright"
    install -d -m 755 "$root/DEBIAN"

    local size
    size="$(du -sk "$root/usr" | cut -f1)"
    cat > "$root/DEBIAN/control" <<EOT
Package: $PKG_NAME
Version: $VERSION
Section: graphics
Priority: optional
Architecture: all
Maintainer: $MAINTAINER
Homepage: $HOMEPAGE
Installed-Size: $size
Description: $SUMMARY
 $DESCRIPTION
EOT
    find "$root" -type d -exec chmod 755 {} +
    chmod 644 "$root/DEBIAN/control"

    dpkg-deb --root-owner-group --build "$root" "$(package_path)"
}

package_rpm() {
    command -v rpmbuild >/dev/null 2>&1 || die "rpmbuild not found, run: $0 --depends"

    local top="$BUILD_DIR/rpm"
    rm -rf "${top:?}"
    mkdir -p "$top"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
    cp "$SCRIPT_DIR/LICENSE" "$top/SOURCES/LICENSE"

    cat > "$top/SPECS/$PKG_NAME.spec" <<EOT
Name:      $PKG_NAME
Version:   $VERSION
Release:   1
Summary:   $SUMMARY
License:   MIT
URL:       $HOMEPAGE
Packager:  $MAINTAINER
BuildArch: noarch

%description
$DESCRIPTION

%install
mkdir -p %{buildroot}
cp -a "$STAGE_DIR/." %{buildroot}/
install -D -m 644 %{_sourcedir}/LICENSE %{buildroot}/usr/share/licenses/$PKG_NAME/LICENSE

%files
%defattr(-,root,root,-)
/usr/share/$PKG_NAME
%license /usr/share/licenses/$PKG_NAME/LICENSE
EOT

    rpmbuild --define "_topdir $top" -bb "$top/SPECS/$PKG_NAME.spec"
    cp "$top/RPMS/noarch/$(basename "$(package_path)")" "$(package_path)"
}

package_arch() {
    command -v makepkg >/dev/null 2>&1 || die "makepkg not found, run: $0 --depends"
    [[ "$(id -u)" -ne 0 ]] || die "makepkg cannot run as root, run this script as a regular user."

    local work="$BUILD_DIR/arch"
    rm -rf "${work:?}"
    mkdir -p "$work"
    cp "$SCRIPT_DIR/LICENSE" "$work/LICENSE"

    cat > "$work/PKGBUILD" <<EOT
# Maintainer: $MAINTAINER
pkgname=$PKG_NAME
pkgver=$VERSION
pkgrel=1
pkgdesc="$SUMMARY"
arch=('any')
url="$HOMEPAGE"
license=('MIT')
options=('!strip' '!debug')

package() {
    cp -r --preserve=mode "$STAGE_DIR/." "\$pkgdir/"
    install -D -m 644 "$work/LICENSE" "\$pkgdir/usr/share/licenses/$PKG_NAME/LICENSE"
}
EOT

    (
        cd "$work"
        PKGDEST="$DIST_DIR" BUILDDIR="$work" PKGEXT=".pkg.tar.zst" PACKAGER="$MAINTAINER" \
            makepkg --force --nodeps
    )
}

do_package() {
    resolve_format
    ensure_binary
    [[ -f "$SCRIPT_DIR/LICENSE" ]] || die "LICENSE file not found."
    mkdir -p "$DIST_DIR"
    local out
    out="$(package_path)"
    rm -f "${out:?}"

    info "Packing $STAGE_DIR"
    case "$FORMAT" in
        deb) package_deb ;;
        rpm) package_rpm ;;
        pkg) package_arch ;;
    esac
    info "Done: $out"
}

do_install() {
    resolve_format
    local pkg
    pkg="$(package_path)"
    if [[ ! -f "$pkg" ]]; then
        info "No package in dist/; building one first..."
        do_package
    fi

    do_remove
    info "Installing $pkg"
    case "$FAMILY" in
        debian) as_root apt-get install -y "$pkg" ;;
        rhel)   as_root dnf install -y "$pkg" ;;
        arch)   as_root pacman -U --noconfirm "$pkg" ;;
    esac
    info "Installed."
}

# ---- argument parsing ------------------------------------------------------------------
main() {
    if [[ $# -eq 0 ]]; then
        usage
        exit 1
    fi

    local opt_remove=0 opt_depends=0 opt_clean=0 opt_build=0 opt_package=0 opt_install=0 opt_reinstall=0
    local arg
    for arg in "$@"; do
        case "$arg" in
            --remove)       opt_remove=1 ;;
            --depends)      opt_depends=1 ;;
            --clean)        opt_clean=1 ;;
            --build-binary) opt_build=1 ;;
            --package)      opt_package=1 ;;
            --install)      opt_install=1 ;;
            --reinstall)    opt_reinstall=1 ;;
            --deb|--rpm|--pkg)
                [[ -z "$FORMAT" || "$FORMAT" == "${arg#--}" ]] || die "only one package format can be selected."
                FORMAT="${arg#--}"
                ;;
            -h|--help)      usage; exit 0 ;;
            *)
                echo "ERROR: unknown option: $arg" >&2
                usage >&2
                exit 1
                ;;
        esac
    done

    [[ -z "$FORMAT" || "$opt_package" -eq 1 ]] || die "--$FORMAT requires --package."
    [[ "$opt_reinstall" -eq 0 || "$opt_package" -eq 1 ]] || die "--reinstall requires --package."
    [[ "$opt_reinstall" -eq 0 || "$opt_install" -eq 0 ]] || die "--install and --reinstall cannot be used together."

    # Fail early on an unsupported host or format, before anything is changed.
    if (( opt_package || opt_install )); then
        resolve_format
    elif (( opt_remove || opt_depends )); then
        detect_family
    fi
    if (( opt_build || opt_package || opt_install )); then
        read_version
    fi

    if (( opt_remove ));  then do_remove; fi
    if (( opt_depends )); then do_depends; fi
    if (( opt_clean ));   then do_clean; fi
    if (( opt_build ));   then do_build_binary; fi
    if (( opt_package )); then do_package; fi
    if (( opt_install )); then do_install; fi
    if (( opt_reinstall )); then do_install; fi   # installs the package built above
}

main "$@"
