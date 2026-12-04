#!/bin/bash
# Builds Jax Configurator on this Mac with Theos and puts the .deb in packages/.
#
#   bash build-on-mac.sh
#
# Needs Xcode (or the Command Line Tools) and an internet connection the first
# time. Installs Theos into ~/theos if it isn't there yet; nothing else on the
# Mac is changed and no password is needed. Safe to run again.
# Everything it prints is also saved to build.log next to this script.

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG="$PROJECT_DIR/build.log"
STAGE="$PROJECT_DIR/.theos/_/var/jb"

step() { printf '\n==> %s\n' "$*"; }
fail() {
  printf '\nBUILD FAILED: %s\n' "$*"
  exit 1
}

# Lists the permissions of every folder and file in a package, and stops the
# build if SpringBoard or Settings couldn't open one once it's installed (see
# "File permissions" below).
check_package() {
  local deb="$1" member entries unzip=""
  member="$(ar -t "$deb" 2>/dev/null | grep '^data\.tar' | head -1)"
  case "$member" in
    *.gz) unzip=z ;;
    *.xz) unzip=J ;;
  esac
  if [ -n "$member" ]; then
    entries="$(ar -p "$deb" "$member" 2>/dev/null | tar -tv${unzip}f - 2>/dev/null)"
  fi
  if [ -z "$entries" ]; then
    echo "$(basename "$deb"): couldn't look inside it, so its permissions weren't checked."
    return 0
  fi
  echo "$(basename "$deb"):"
  printf '%s\n' "$entries" | awk '{ print "  " $1 "  " $NF }'
  # Folders: rwxr-xr-x. Files: readable by group and others (rw-r--r-- or rwxr-xr-x).
  if printf '%s\n' "$entries" | grep '^d' | grep -qvE '^d.{3}r.xr.x'; then
    fail "a folder in $(basename "$deb") can only be opened by its owner, so iOS couldn't load what's in it."
  fi
  if printf '%s\n' "$entries" | grep -v '^d' | grep -qvE '^.{4}r..r'; then
    fail "a file in $(basename "$deb") can only be read by its owner, so iOS couldn't load it."
  fi
}

# Prints the architectures in a binary and fails unless each one named is there.
check_archs() {
  local file="$1" name="$2" built arch
  shift 2
  built="$("$(xcrun -f lipo)" -archs "$file" 2>/dev/null)"
  [ -n "$built" ] || fail "couldn't find $name at $file."
  echo "$name: $built"
  for arch in "$@"; do
    case " $built " in
      *" $arch "*) ;;
      *) fail "$name has no $arch slice." ;;
    esac
  done
}

main() {
  cd "$PROJECT_DIR" || fail "can't open $PROJECT_DIR"
  echo "Jax Configurator build, $(date)"
  echo "macOS $(sw_vers -productVersion 2>/dev/null), $(uname -m)"

  step "Registration secret"
  # Registration codes are made with the secret in Shared/JCLicenseSecret.h. It's kept out of git, so a fresh copy
  # of the project doesn't have it (see Registration in README.md).
  [ -f Shared/JCLicenseSecret.h ] ||
    fail "Shared/JCLicenseSecret.h is missing. It holds the secret registration codes are made with: copy it over from the Mac this project was set up on (see Registration in README.md)."
  echo "Shared/JCLicenseSecret.h is there."

  step "Checking Xcode"
  DEV_DIR="$(xcode-select -p 2>/dev/null)" ||
    fail "Xcode isn't installed. Install Xcode or run: xcode-select --install"
  case "$DEV_DIR" in
    */CommandLineTools*)
      # The Command Line Tools are selected. If the full Xcode app is installed,
      # use its newer compiler instead (without changing the Mac's setting).
      XCODE_APP=""
      if [ -d /Applications/Xcode.app/Contents/Developer ]; then
        XCODE_APP=/Applications/Xcode.app
      else
        XCODE_APP="$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" 2>/dev/null | head -1)"
      fi
      if [ -n "$XCODE_APP" ] && [ -d "$XCODE_APP/Contents/Developer" ]; then
        DEV_DIR="$XCODE_APP/Contents/Developer"
        echo "The Command Line Tools are selected, but Xcode is installed, so this uses Xcode."
      fi
      ;;
  esac
  export DEVELOPER_DIR="$DEV_DIR"
  echo "Developer folder: $DEV_DIR"
  CLANG="$(xcrun -f clang 2>/dev/null)" ||
    fail "Xcode's compiler isn't usable. If Xcode asks you to accept its license, open Xcode once."
  CLANG_VERSION="$("$CLANG" --version 2>/dev/null | head -1)"
  echo "Compiler: $CLANG_VERSION"
  CLANG_MAJOR="$(echo "$CLANG_VERSION" | sed -n 's/.*clang version \([0-9][0-9]*\).*/\1/p')"
  if [ -n "$CLANG_MAJOR" ] && [ "$CLANG_MAJOR" -lt 13 ]; then
    fail "this compiler is too old for the iOS SDK. Update Xcode, or the Command Line Tools in System Settings > General > Software Update."
  fi

  export THEOS="${THEOS:-$HOME/theos}"
  step "Theos ($THEOS)"
  if [ -f "$THEOS/makefiles/common.mk" ]; then
    echo "Already installed."
  else
    command -v git >/dev/null 2>&1 || fail "git isn't available (it comes with Xcode)."
    git clone --recursive --depth 1 --shallow-submodules https://github.com/theos/theos.git "$THEOS" ||
      fail "couldn't download Theos from GitHub."
  fi

  EXTRA=()

  step "iOS SDK"
  # The Settings pane always builds with Theos' iOS 16.5 SDK: it has the private Preferences framework that
  # Settings panes link against, which Xcode's SDK leaves out.
  if [ -d "$THEOS/sdks/iPhoneOS16.5.sdk" ]; then
    echo "Theos' iOS 16.5 SDK is installed (for the Settings pane)."
  else
    echo "Downloading Theos' iOS 16.5 SDK (about 80 MB), which the Settings pane needs..."
    "$THEOS/bin/install-sdk" iPhoneOS16.5 >"$PROJECT_DIR/.sdk-download.log" 2>&1 || {
      tail -20 "$PROJECT_DIR/.sdk-download.log"
      fail "couldn't download the iOS 16.5 SDK."
    }
  fi
  if xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    echo "The tweak and configuratorctl use Xcode's iOS $(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null) SDK."
  else
    echo "Xcode has no iOS SDK installed, so everything uses Theos' iOS 16.5 SDK."
    # Without an iOS SDK in Xcode, xcrun can't look up the tools for iOS, so
    # point Theos at them directly. They're the same tools for every platform.
    EXTRA+=(
      "TARGET_CC=$CLANG" "TARGET_CXX=$(xcrun -f clang++)" "TARGET_LD=$CLANG"
      "TARGET_STRIP=$(xcrun -f strip)" "TARGET_LIPO=$(xcrun -f lipo)"
      "TARGET_LIBTOOL=$(xcrun -f libtool)" "TARGET_CODESIGN_ALLOCATE=$(xcrun -f codesign_allocate)"
    )
  fi

  step "Code signing"
  if command -v ldid >/dev/null 2>&1 && ldid 2>&1 | grep -qi usage; then
    echo "Using ldid."
  else
    if command -v ldid >/dev/null 2>&1; then
      echo "The installed ldid doesn't run (a library it needs is missing; 'brew reinstall ldid' fixes it)."
    else
      echo "ldid isn't installed."
    fi
    echo "Signing with Apple's codesign (ad-hoc) instead."
    EXTRA+=("TARGET_CODESIGN=codesign" "TARGET_CODESIGN_FLAGS=--force --sign -")
  fi

  step "File permissions"
  # SpringBoard and Settings run as the mobile user. The package installs every
  # folder and file owned by root with the permissions it has here, so they all
  # have to be readable by everyone (folders rwxr-xr-x, files rw-r--r--), or iOS
  # can't load them. The Makefile also fixes them up in the package itself.
  umask 022
  chmod -R u+rwX,go+rX,go-w JaxConfigurator.plist JaxConfiguratorApps.plist Prefs Tweak Apps Shared configuratorctl ||
    fail "couldn't make the project's folders and files readable."
  ls -ld JaxConfigurator.plist JaxConfiguratorApps.plist Prefs/Resources Prefs/Resources/* Prefs/layout Prefs/layout/Library/PreferenceLoader/Preferences/*.plist | awk '{ print $1 "  " $NF }'

  # Only this build's package should end up in packages/.
  rm -f "$PROJECT_DIR"/packages/*.deb

  step "Building the rootless package"
  make clean >/dev/null 2>&1
  # gzip needs no extra tools on macOS; GO_EASY_ON_ME keeps a newer compiler's
  # warnings from stopping the build (they still show up in this log).
  make package FINALPACKAGE=1 GO_EASY_ON_ME=1 \
    THEOS_PLATFORM_SDK_ROOT="$DEV_DIR" THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip "${EXTRA[@]}" ||
    fail "the build failed (see the messages above)."

  step "Checking the package"
  # SpringBoard and Settings are arm64e on iPhone XS and newer, and only load
  # code that has an arm64e slice; App Store-era devices need arm64.
  check_archs "$STAGE/Library/MobileSubstrate/DynamicLibraries/JaxConfigurator.dylib" "JaxConfigurator.dylib" arm64 arm64e
  check_archs "$STAGE/Library/MobileSubstrate/DynamicLibraries/JaxConfiguratorApps.dylib" "JaxConfiguratorApps.dylib" arm64 arm64e
  check_archs "$STAGE/Library/PreferenceBundles/JaxConfiguratorPrefs.bundle/JaxConfiguratorPrefs" "JaxConfiguratorPrefs" arm64 arm64e
  check_archs "$STAGE/usr/bin/configuratorctl" "configuratorctl" arm64
  for deb in "$PROJECT_DIR"/packages/*.deb; do
    check_package "$deb"
  done

  step "BUILD SUCCEEDED"
  ls -1 "$PROJECT_DIR"/packages/*.deb
  echo
  echo "Open the .deb on your iPhone in Sileo or Filza to install it (Dopamine, rootless), then respring."
  open "$PROJECT_DIR/packages" 2>/dev/null
}

main "$@" 2>&1 | tee "$LOG"
exit "${PIPESTATUS[0]}"
