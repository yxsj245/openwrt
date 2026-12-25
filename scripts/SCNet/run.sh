#!/usr/bin/env bash
set -Ee -o pipefail
exec 2>&1
expected_branch=x86_j6412-Specialized
build_mode=build
jobs="${SCNET_BUILD_JOBS:-16}"
if [[ ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
    printf 'Invalid SCNET_BUILD_JOBS: %s\n' "$jobs" >&2
    exit 1
fi

phase=startup
trap 'rc=$?; printf "OpenWrt job failed during %s at line %s (exit %s)\n" "$phase" "$LINENO" "$rc" >&2' ERR
export LC_ALL=C GIT_TERMINAL_PROMPT=0
umask 022
script_path="$(realpath -e -- "${BASH_SOURCE[0]}")"
cd -P -- "${script_path%/*}/../.."
job_id="${SLURM_JOB_ID:-$(date +%s)}"
log_suffix="${expected_branch}-${job_id}"
log_dir=/public/home/acnlmbsejg/OpenWrt/log
mkdir -p "$log_dir"
lto_dropbear_file=package/network/services/dropbear/Makefile
lto_glib2_file=feeds/packages/libs/glib2/Makefile
lto_dropbear_backup=tmp/.scnet-dropbear.Makefile.before-lto-disable
lto_glib2_backup=tmp/.scnet-glib2.Makefile.before-lto-disable
lto_dropbear_old='PKG_BUILD_FLAGS:=no-mips16 gc-sections lto'
lto_dropbear_new='PKG_BUILD_FLAGS:=no-mips16 gc-sections no-lto'
lto_glib2_old='MESON_ARGS += $(COMP_ARGS) -Dxattr=true -Db_lto=true -Dnls=$(if $(CONFIG_BUILD_NLS),en,dis)abled'
lto_glib2_new='MESON_ARGS += $(COMP_ARGS) -Dxattr=true -Db_lto=false -Dnls=$(if $(CONFIG_BUILD_NLS),en,dis)abled'

restore_lto_file() {
    local file="$1" backup="$2" old="$3" new="$4"
    if [ ! -f "$backup" ]; then
        return 0
    fi
    if grep -Fqx -- "$new" "$file"; then
        cp -p -- "$backup" "$file" && rm -f -- "$backup"
    elif grep -Fqx -- "$old" "$file"; then
        rm -f -- "$backup"
    else
        printf 'Cannot safely restore temporary LTO patch: %s\n' "$file" >&2
        return 1
    fi
    printf 'Restored package Makefile: %s\n' "$file"
}

recover_lto_overrides() {
    restore_lto_file "$lto_dropbear_file" "$lto_dropbear_backup" \
        "$lto_dropbear_old" "$lto_dropbear_new"
    restore_lto_file "$lto_glib2_file" "$lto_glib2_backup" \
        "$lto_glib2_old" "$lto_glib2_new"
}

restore_lto_overrides_on_exit() {
    local rc=$?
    trap - EXIT
    if ! recover_lto_overrides; then
        rc=1
    fi
    exit "$rc"
}
trap restore_lto_overrides_on_exit EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

apply_lto_override() {
    local file="$1" backup="$2" old="$3" new="$4" tmpfile
    if grep -Fqx -- "$new" "$file"; then
        if [ -f "$backup" ]; then
            printf 'Package LTO override already active: %s\n' "$file"
            return 0
        fi
        printf 'Unexpected pre-existing LTO override without backup: %s\n' "$file" >&2
        return 1
    fi
    grep -Fqx -- "$old" "$file"
    [[ ! -e "$backup" ]]
    cp -p -- "$file" "$backup"
    tmpfile="$(mktemp "${file}.scnet-no-lto.XXXXXX")"
    if ! awk -v old="$old" -v new="$new" \
        '$0 == old { print new; count++; next } { print } END { if (count != 1) exit 1 }' \
        "$file" > "$tmpfile"; then
        rm -f -- "$tmpfile"
        return 1
    fi
    chmod --reference="$file" "$tmpfile"
    mv -f -- "$tmpfile" "$file"
    grep -Fqx -- "$new" "$file"
    printf 'Disabled package-specific LTO: %s\n' "$file"
}

normalize_host_library_path() {
    local root="$1" raw entry resolved clean='' dropped=0
    local -a entries=()
    raw="${LD_LIBRARY_PATH:-}"
    if [[ -n "$raw" ]]; then
        raw="${raw//;/:}"
        IFS=: read -r -a entries <<< "${raw}:_"
        unset 'entries[${#entries[@]}-1]'
        for entry in "${entries[@]}"; do
            if [[ "$entry" != /* ]] || ! resolved="$(realpath -m -- "$entry")"; then
                dropped=$((dropped + 1))
                continue
            fi
            case "$resolved" in
                "$root"/build_dir|"$root"/build_dir/target-*|"$root"/build_dir/toolchain-*|\
                "$root"/staging_dir|"$root"/staging_dir/target-*|"$root"/staging_dir/toolchain-*)
                    dropped=$((dropped + 1))
                    ;;
                *) clean="${clean:+$clean:}$resolved" ;;
            esac
        done
    fi
    if [[ -n "$clean" ]]; then
        export LD_LIBRARY_PATH="$clean"
    else
        unset LD_LIBRARY_PATH
    fi
    printf 'Host library path normalized; removed entries: %s\n' "$dropped"
}

probe_host_install() (
    local root="$1" src target_staging install_bin
    local -a probe_dirs=("$root"/build_dir/target-*/libselinux-*/src)
    if [[ ! -d "${probe_dirs[0]}" ]]; then
        probe_dirs=("$root")
    fi
    for src in "${probe_dirs[@]}"; do
        target_staging=''
        if [[ "$src" != "$root" ]]; then
            target_staging="${src#"$root/build_dir/"}"
            target_staging="$root/staging_dir/${target_staging%%/*}/host/bin:"
        fi
        (
            cd -- "$src"
            export PATH="${target_staging}$root/staging_dir/hostpkg/bin:$root/staging_dir/host/bin:$PATH"
            install_bin="$(type -P install)"
            printf 'Checking host install: %s (cwd: %s)\n' "$install_bin" "$PWD"
            "$install_bin" --version >/dev/null
            printf 'Host install runtime check passed.\n'
        )
    done
)

recover_lto_overrides

module load apps/git/2.30.2
module load compiler/gcc/12.2.0
module load apps/python/3.8.13
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH
phase=host-library-path
normalize_host_library_path "$(pwd -P)"
hash -r
build_make="$(command -v gmake || command -v make)"

git --version
gcc --version
python3 --version || python3.8 --version
"$build_make" --version
ld.lld --version
hostname
host_libc="$(getconf GNU_LIBC_VERSION 2>/dev/null || true)"
printf 'Host libc: %s\n' "${host_libc:-unknown}"

phase=source-check
repo_root="$(git rev-parse --show-toplevel)"
test "$(pwd -P)" = "$(cd "$repo_root" && pwd -P)"
actual_ref="$(git symbolic-ref -q HEAD || true)"
if [ "$actual_ref" != "refs/heads/$expected_branch" ]; then
    printf 'Expected branch %s in %s, found %s\n' \
        "$expected_branch" "$PWD" "${actual_ref:-NONE}" >&2
    exit 1
fi

phase=host-install-probe
probe_host_install "$(pwd -P)" | tee "$log_dir/host-install-${log_suffix}.log"

case "$build_mode" in
    build)
        phase=source-sync
        remote_ref="refs/remotes/origin/$expected_branch"
        git fetch --no-tags origin "+refs/heads/$expected_branch:$remote_ref"
        if ! git merge-base --is-ancestor HEAD "$remote_ref"; then
            printf 'Cannot fast-forward %s to %s; sync the checkout before building.\n' "$expected_branch" "$remote_ref" >&2
            exit 1
        fi
        git -c merge.autoStash=false merge --ff-only "$remote_ref"
        git log -1 --format='Source %H %s'
        ;;
    check) ;;
    *)
        printf 'Invalid build_mode: %s\n' "$build_mode" >&2
        exit 1
        ;;
esac

phase=source-permissions
# The job directory can be private, but base-files preserves source modes in the firmware.
if [[ "$(stat -c '%a' package/base-files/files/sbin)" != 755 ||
      "$(stat -c '%a' package/base-files/files/etc/passwd)" != 644 ]]; then
    printf '%s\n' 'Unexpected source permissions. Check out or extract the source with umask 022 inside a private job directory; do not apply chmod recursively to the source tree.' >&2
    exit 1
fi

phase=host-prerequisites
mkdir -p tmp
recover_lto_overrides
rm -f -- ./tmp/.prereq-error
host_staging="$PWD/staging_dir/host"
"$build_make" -r -j1 -f include/prereq-build.mk prereq \
    TOPDIR="$PWD" STAGING_DIR_HOST="$host_staging" HOST_OS="$(uname -s)"
printf 'Host prerequisite check passed.\n'

phase=host-compiler-probes
host_gxx="$host_staging/bin/g++"
"$host_gxx" -std=c++17 -I"$host_staging/include" -L"$host_staging/lib" \
    -x c++ - -o /dev/null <<'CXX_PROBE'
#include <filesystem>
int main() { return std::filesystem::is_regular_file(".") ? 0 : 1; }
CXX_PROBE
printf 'Host C++17 filesystem compile/link probe passed.\n'

host_gcc="$host_staging/bin/gcc"
fakeroot_fts_compat=0
if fts_error="$(printf '#include <fts.h>\n' | "$host_gcc" \
    -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64 -x c -fsyntax-only - 2>&1)"; then
    printf 'Host fts.h accepts the fakeroot time64 flags.\n'
else
    if [[ "$(uname -m)" != x86_64 || "$(getconf LONG_BIT)" != 64 ||
          "$fts_error" != *'cannot be used with -D_FILE_OFFSET_BITS==64'* ]]; then
        printf '%s\n' "$fts_error" >&2
        exit 1
    fi
    printf '#include <fts.h>\n' | "$host_gcc" -x c -fsyntax-only -
    fakeroot_fts_compat=1
    printf 'Host fts.h requires the x86_64 fakeroot flag workaround.\n'
fi

mtd_stat_compat=0
if ! mtd_stat_error="$("$host_gcc" -D_GNU_SOURCE -std=gnu99 \
    -x c -fsyntax-only - 2>&1 <<'STAT_PROBE'
#define __unused __attribute__((__unused__))
#include <fcntl.h>
STAT_PROBE
)"; then
    if [[ "$mtd_stat_error" != *'__unused[3]'* || "$mtd_stat_error" != *'bits/stat.h'* ]]; then
        printf '%s\n' "$mtd_stat_error" >&2
        exit 1
    fi
    printf '#include <fcntl.h>\n' | "$host_gcc" -D_GNU_SOURCE -std=gnu99 -x c -fsyntax-only -
    mtd_stat_compat=1
    printf 'Host glibc has the UBIFS __unused macro conflict.\n'
fi

printf 'GCC assembler: %s\n' "$("$host_gcc" -print-prog-name=as)"
libdeflate_flags=()
while IFS='|' read -r feature instruction; do
    if printf '%s\n' '.text' "$instruction" |
        "$host_gcc" -x assembler -c -o /dev/null - 2>/dev/null; then
        printf 'Assembler supports %s\n' "$feature"
    else
        printf 'Using libdeflate fallback for %s\n' "$feature"
        libdeflate_flags+=("-DLIBDEFLATE_ASSEMBLER_DOES_NOT_SUPPORT_$feature")
    fi
done <<'ASM_PROBES'
AVX_VNNI|{vex} vpdpbusd %ymm0, %ymm0, %ymm0
AVX512VNNI|vpdpbusd %zmm0, %zmm0, %zmm0
VPCLMULQDQ|vpclmulqdq $0, %zmm0, %zmm0, %zmm0
ASM_PROBES

if [ "$build_mode" = check ]; then
    exit 0
fi

phase=feeds
refresh_feeds=0
if [ -e feeds.conf ] || [ -L feeds.conf ]; then
    if ! cmp -s feeds.conf feeds.conf.default; then
        mv -- feeds.conf "feeds.conf.before-${log_suffix}"
        refresh_feeds=1
    fi
fi

feed_names=()
declare -A feed_pins=()
while read -r feed_type feed feed_source extra; do
    if [ "$feed_type" != src-git ]; then
        continue
    fi
    feed_names+=("$feed")
    if [[ "$feed_source" == *^* ]]; then
        feed_pins[$feed]="${feed_source##*^}"
        if [ -d "feeds/$feed" ]; then
            actual=""
            if [ -e "feeds/$feed/.git" ]; then
                actual="$(git -C "feeds/$feed" rev-parse --verify HEAD 2>/dev/null || true)"
            fi
            if [ "$actual" != "${feed_pins[$feed]}" ]; then
                printf 'Refreshing feeds because %s is %s, expected %s\n' \
                    "$feed" "${actual:-MISSING}" "${feed_pins[$feed]}"
                refresh_feeds=1
            fi
        fi
    fi
done < feeds.conf.default

if [ "$refresh_feeds" = 1 ]; then
    ./scripts/feeds clean
fi
./scripts/feeds update -a

for feed in "${feed_names[@]}"; do
    test -e "feeds/$feed/.git"
    actual="$(git -C "feeds/$feed" rev-parse --verify HEAD)"
    expected="${feed_pins[$feed]:-}"
    if [ -n "$expected" ] && [ "$actual" != "$expected" ]; then
        printf 'Feed %s expected %s, found %s\n' "$feed" "$expected" "$actual" >&2
        exit 1
    fi
    printf '%s %s\n' "$feed" "$actual"
done | tee "$log_dir/feeds-${log_suffix}.txt"

phase=feeds-install
./scripts/feeds install -a

phase=package-lto-overrides
apply_lto_override "$lto_dropbear_file" "$lto_dropbear_backup" \
    "$lto_dropbear_old" "$lto_dropbear_new"
apply_lto_override "$lto_glib2_file" "$lto_glib2_backup" \
    "$lto_glib2_old" "$lto_glib2_new"

phase=defconfig
if [ -f .config ]; then
    cp -p .config ".config.before-${job_id}"
fi
cp config-temp .config
"$build_make" defconfig
grep -Fx 'CONFIG_TARGET_x86_64_DEVICE_generic=y' .config
grep -Fx 'CONFIG_CCACHE=y' .config

phase=libdeflate
if [ "${#libdeflate_flags[@]}" -gt 0 ]; then
    host_flags="$(sed -n 's/^CONFIG_HOST_EXTRA_CFLAGS="\(.*\)"$/\1/p' .config)"
    "$build_make" -j1 V=s "HOST_EXTRA_CFLAGS=$host_flags ${libdeflate_flags[*]}" \
        tools/libdeflate/compile 2>&1 | tee "$log_dir/libdeflate-${log_suffix}.log"
fi

phase=download
"$build_make" -j4 download V=s 2>&1 | tee "$log_dir/download-${log_suffix}.log"

phase=ccache
ccache_version="$(sed -n 's/^PKG_VERSION:=[[:space:]]*//p' tools/ccache/Makefile)"
if [[ "$ccache_version" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    ccache_build="build_dir/host/ccache-$ccache_version"
    if [ -f "$ccache_build/CMakeCache.txt" ] && [ ! -e "$ccache_build/.configured" ]; then
        ccache_backup="${ccache_build}.failed-${job_id}"
        [[ ! -e "$ccache_backup" && ! -L "$ccache_backup" ]]
        mv -T -- "$ccache_build" "$ccache_backup"
        printf 'Saved failed ccache configuration in %s\n' "$ccache_backup"
    fi
fi
"$build_make" -j"$jobs" V=s tools/ccache/compile 2>&1 | tee "$log_dir/ccache-${log_suffix}.log"
"$host_staging/bin/ccache" --version

phase=fakeroot
if [ "$fakeroot_fts_compat" = 1 ]; then
    "$build_make" -j"$jobs" V=s tools/libtool/compile 2>&1 | tee "$log_dir/libtool-${log_suffix}.log"
    "$build_make" -j1 V=s NO_DEPS=1 'HOST_MAKE_FLAGS=libfakeroot_time64_la_CPPFLAGS=' \
        tools/fakeroot/compile 2>&1 | tee "$log_dir/fakeroot-${log_suffix}.log"
else
    "$build_make" -j"$jobs" V=s tools/fakeroot/compile 2>&1 | tee "$log_dir/fakeroot-${log_suffix}.log"
fi
STAGING_DIR_HOST="$host_staging" "$host_staging/bin/fakeroot" -- /bin/sh -c 'test "$(id -u)" = 0'
printf 'Host fakeroot smoke test passed.\n'

phase=mtd-prepare
if [ "$mtd_stat_compat" = 1 ]; then
    mtd_version="$(sed -n 's/^PKG_VERSION:=[[:space:]]*//p' tools/mtd-utils/Makefile)"
    [[ "$mtd_version" =~ ^[0-9]+(\.[0-9]+)+$ ]]
    "$build_make" -j1 V=s tools/mtd-utils/prepare 2>&1 | tee "$log_dir/mtd-prepare-${log_suffix}.log"
    mtd_ubifs="build_dir/host/mtd-utils-$mtd_version/ubifs-utils"

    phase=mtd-rename
    perl - "$mtd_ubifs" <<'UBIFS_RENAME'
use strict;
use warnings;
use File::Basename qw(dirname);
use File::Find qw(find);
use File::Temp qw(tempfile);

my ($dir) = @ARGV;
my $header = "$dir/common/compiler_attributes.h";
die "Missing UBIFS header: $header\n" unless -f $header;

my ($changed, $renamed, $definition) = (0, 0, 0);
find({
    no_chdir => 1,
    wanted => sub {
        my $path = $File::Find::name;
        return unless $path =~ /\.[ch]\z/ && -f $path && !-l $path;
        open my $in, '<:raw', $path or die "Read $path: $!\n";
        my $text = do { local $/; <$in> } // '';
        close $in or die "Close $path: $!\n";
        my $count = ($text =~ s/\b__unused\b/MTD_UBIFS_ATTR_UNUSED/g);
        if ($count) {
            my ($out, $tmp) = tempfile('.scnet-ubifs-XXXXXX', DIR => dirname($path), UNLINK => 1);
            binmode $out, ':raw' or die "Binary mode $tmp: $!\n";
            print {$out} $text or die "Write $tmp: $!\n";
            close $out or die "Close $tmp: $!\n";
            chmod((stat($path))[2] & 0777, $tmp) or die "Set mode $tmp: $!\n";
            rename $tmp, $path or die "Replace $path: $!\n";
            ++$changed;
            $renamed += $count;
        }
        if ($path eq $header && $text =~ /^\s*#\s*define\s+MTD_UBIFS_ATTR_UNUSED\s+__attribute__\s*\(\(__unused__\)\)/m) {
            $definition = 1;
        }
    },
}, $dir);
die "Expected UBIFS attribute definition missing in $header\n" unless $definition;
printf "UBIFS macro rename: %d tokens across %d files\n", $renamed, $changed;
UBIFS_RENAME
fi

phase=mtd-compile
"$build_make" -j"$jobs" V=s tools/mtd-utils/compile 2>&1 | tee "$log_dir/mtd-utils-${log_suffix}.log"
test -x "$host_staging/bin/mkfs.ubifs"
printf 'Host mtd-utils build passed.\n'

phase=package-host-flags
pkg_make_args=()
if [ "$host_libc" = 'glibc 2.17' ]; then
    pkg_make_args+=('HOST_EXTRA_CPPFLAGS=$(call qstrip,$(CONFIG_HOST_EXTRA_CPPFLAGS)) $(if $(filter package/boot/grub2 package/system/apk,$(BUILD_SUBDIR)),-D__NO_STRING_INLINES) $(if $(filter package/system/apk,$(BUILD_SUBDIR)),-Werror=implicit-function-declaration)')
fi

phase=toolchain-prepare
"$build_make" -j"$jobs" V=s "${pkg_make_args[@]}" prepare 2>&1 | tee "$log_dir/prepare-${log_suffix}.log"

phase=apk-host
if [ "$host_libc" = 'glibc 2.17' ]; then
    apk_version="$(sed -nE 's/^PKG_VERSION[[:space:]]*:?=[[:space:]]*([0-9]+(\.[0-9]+)+)[[:space:]]*$/\1/p' package/system/apk/Makefile)"
    [[ "$apk_version" =~ ^[0-9]+(\.[0-9]+)+$ ]]
    apk_build="build_dir/hostpkg/apk-$apk_version"
    apk_native="$apk_build/openwrt-native.txt"
    if [ -d "$apk_build" ] && { [ ! -f "$apk_build/.configured" ] ||
        ! grep -Fq -- "'-D__NO_STRING_INLINES'" "$apk_native" ||
        ! grep -Fq -- "'-Werror=implicit-function-declaration'" "$apk_native"; }; then
        "$build_make" -j1 V=s NO_DEPS=1 "${pkg_make_args[@]}" package/system/apk/host/clean 2>&1 |
            tee "$log_dir/apk-host-clean-${log_suffix}.log"
    fi
fi
"$build_make" -j"$jobs" V=s "${pkg_make_args[@]}" package/system/apk/host/compile 2>&1 |
    tee "$log_dir/apk-host-${log_suffix}.log"
"$host_staging/bin/apk" --version

phase=apk-timestamp-smoke
(
    scratch="$(mktemp -d "$PWD/tmp/.scnet-apk-smoke.XXXXXXXX")"
    trap 'rm -rf -- "$scratch"' EXIT
    mkdir "$scratch/files"
    printf 'OpenWrt APK timestamp check\n' > "$scratch/files/probe.txt"
    SOURCE_DATE_EPOCH="$(git log -1 --format=%ct)" \
        "$host_staging/bin/apk" mkpkg --info 'name:scnet-apk-probe' \
        --info 'version:1-r0' --info 'arch:x86_64' --info 'description:Timestamp check' \
        --info 'license:MIT' --files "$scratch/files" --output "$scratch/probe.apk"
    test -s "$scratch/probe.apk"
    printf 'Host APK mkpkg with SOURCE_DATE_EPOCH passed.\n'
) 2>&1 | tee "$log_dir/apk-timestamp-${log_suffix}.log"

phase=libgcc-package
"$build_make" -j1 V=s "${pkg_make_args[@]}" package/libs/toolchain/compile 2>&1 |
    tee "$log_dir/libgcc-package-${log_suffix}.log"

phase=grub-host
if [ "$host_libc" = 'glibc 2.17' ]; then
    grub_version="$(sed -n 's/^PKG_VERSION:=[[:space:]]*//p' package/boot/grub2/Makefile)"
    [[ "$grub_version" =~ ^[0-9]+(\.[0-9]+)+$ ]]
    grub_build="build_dir/hostpkg/grub-$grub_version"
    if [ -f "$grub_build/.configured" ] && [ ! -e "$grub_build/.built" ]; then
        rm -f -- "$grub_build/.configured"
    fi
fi
"$build_make" -j"$jobs" V=s "${pkg_make_args[@]}" package/boot/grub2/host/compile 2>&1 |
    tee "$log_dir/grub-host-${log_suffix}.log"

phase=firmware-build
shared_tmp_cleanup_busy() {
    SCNET_SHARED_TMP="$PWD/tmp/" awk '
        BEGIN {
            stage = "rm: cannot remove \047" ENVIRON["SCNET_SHARED_TMP"] "stage-"
            go = "go: unlinkat " ENVIRON["SCNET_SHARED_TMP"] "go-build"
        }
        index($0, stage) && /\047: Device or resource busy$/ { found = 1; exit }
        index($0, go) == 1 && substr($0, length(go) + 1) ~ /^[0-9]+(\/[^[:cntrl:]]+)?: device or resource busy$/ { found = 1; exit }
        END { exit !found }
    ' "$1"
}

setup_miniupnpd_install_compat() {
    local native_install
    native_install="$host_staging/bin/install"
    test -x "$native_install"
    install_compat_dir="$(mktemp -d "$PWD/tmp/.scnet-install.XXXXXXXX")"
    printf 'SCNet install probe\n' > "$install_compat_dir/probe"
    if "$native_install" -D -m 0644 "$install_compat_dir/probe" -t "$install_compat_dir/auto/dest" 2>/dev/null; then
        test -s "$install_compat_dir/auto/dest/probe"
        return 0
    fi
    "$native_install" -d -- "$install_compat_dir/manual/dest"
    "$native_install" -m 0644 "$install_compat_dir/probe" -t "$install_compat_dir/manual/dest"
    test -s "$install_compat_dir/manual/dest/probe"
    cat > "$install_compat_dir/install" <<'INSTALL_COMPAT'
#!/bin/bash
case "$(pwd -P)" in
    "$SCNET_INSTALL_BUILD_ROOT"/build_dir/target-*/miniupnpd-*/miniupnpd-*)
        if (( $# >= 6 )) && [[ "$1" = -D && "$2" = -m && "${@: -2:1}" = -t ]]; then
            target="${@: -1}"
            case "$target" in
                "$(pwd -P)/ipkg-install/"*)
                    "$SCNET_NATIVE_INSTALL" -d -- "$target" || exit $?
                    shift
                    ;;
            esac
        fi
        ;;
esac
exec "$SCNET_NATIVE_INSTALL" "$@"
INSTALL_COMPAT
    chmod 700 "$install_compat_dir/install"
    export SCNET_NATIVE_INSTALL="$native_install" SCNET_INSTALL_BUILD_ROOT="$PWD"
    export SCNET_INSTALL_COMPAT_DIR="$install_compat_dir"
    pkg_make_args+=('TARGET_PATH_PKG=$(if $(filter $(TOPDIR)/feeds/packages/net/miniupnpd $(TOPDIR)/package/feeds/packages/miniupnpd,$(CURDIR)),$(SCNET_INSTALL_COMPAT_DIR):)$(STAGING_DIR)/host/bin:$(STAGING_DIR_HOSTPKG)/bin:$(TARGET_PATH)')
    printf 'Enabled miniupnpd install compatibility for %s\n' "$native_install"
}

run_firmware_build() (
    local attempt=1 attempt_log build_log local_go_tmp='' install_compat_dir='' fs_type=''
    local -a build_status
    trap 'for scratch in "$local_go_tmp" "$install_compat_dir"; do
        if [[ -n "$scratch" ]]; then rm -rf -- "$scratch" || printf "Cannot clean build scratch directory: %s\n" "$scratch" >&2; fi
    done' EXIT
    trap 'exit 143' TERM
    trap 'exit 130' INT

    if [[ -n "${SLURM_JOB_ID:-}" && -z "${GOTMPDIR:-}" ]]; then
        fs_type="$(findmnt -n -o FSTYPE -T /tmp 2>/dev/null || true)"
        case "$fs_type" in
            ext4|xfs|btrfs)
                if local_go_tmp="$(mktemp -d /tmp/openwrt-go.XXXXXXXX)"; then
                    export GOTMPDIR="$local_go_tmp"
                    # The Go feed unexports GOTMPDIR; recipes fall back to TMPDIR.
                    pkg_make_args+=("TMPDIR=$local_go_tmp")
                    printf 'Go scratch directory on node-local %s: %s\n' "$fs_type" "$GOTMPDIR"
                fi
                ;;
        esac
        if [[ -z "$local_go_tmp" ]]; then
            printf 'No verified node-local Go scratch directory; using the OpenWrt default.\n' >&2
        fi
    fi

    if grep -Eq '^CONFIG_PACKAGE_miniupnpd-(iptables|nftables)=[ym]$' .config; then
        setup_miniupnpd_install_compat
    fi
    build_log="$log_dir/build-${log_suffix}.log"
    while (( attempt <= 3 )); do
        attempt_log="$log_dir/build-${log_suffix}-attempt${attempt}.log"
        printf 'Firmware build attempt %s/3\n' "$attempt"
        if LDFLAGS="-fuse-ld=lld" "$build_make" -j"$jobs" V=s "${pkg_make_args[@]}" 2>&1 |
            tee "$attempt_log" | tee -a "$build_log"; then
            return 0
        else
            build_status=("${PIPESTATUS[@]}")
        fi
        if (( build_status[2] != 0 )); then return "${build_status[2]}"; fi
        if (( build_status[1] != 0 )); then return "${build_status[1]}"; fi
        if (( attempt >= 3 )) || ! shared_tmp_cleanup_busy "$attempt_log"; then
            return "${build_status[0]}"
        fi
        printf 'Detected shared temporary-directory EBUSY; retrying from saved build state.\n'
        sleep $((attempt * 5))
        attempt=$((attempt + 1))
    done
)
run_firmware_build
printf 'Firmware output: %s/bin/targets/x86/64/\n' "$PWD"
