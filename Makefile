# Jax Configurator: assign actions to buttons, gestures and events, like Activator — for rootless iOS 15–16 (Dopamine).
#
#   bash build-on-mac.sh           build on this Mac (sets up Theos if needed); the .deb lands in packages/
#   make package FINALPACKAGE=1    the same, when Theos is already set up
#   make do FINALPACKAGE=1         build, install over SSH (THEOS_DEVICE_IP) and respring
#
# Four parts go in the package:
#   Tweak/            JaxConfigurator.dylib, loaded into SpringBoard: watches for events and runs actions
#   Apps/             JaxConfiguratorApps.dylib, loaded into apps: scrolls the app in front to the top or bottom
#   Prefs/            Settings › Jax Configurator, where actions are assigned
#   configuratorctl/  a command-line tool: send events, run actions and assign them over SSH or in a terminal
#
# Shared/JCLicenseSecret.h holds the secret registration codes are made with. It's kept out of git; see Registration
# in README.md.

TARGET := iphone:clang:latest:15.0
# arm64e is needed to load into SpringBoard and Settings on iPhone XS (A12) and newer.
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = JaxConfigurator JaxConfiguratorApps

JaxConfigurator_FILES = $(wildcard Tweak/*.x) $(wildcard Tweak/*.m) Shared/JCCatalog.m Shared/JCSettings.m Shared/JCLicense.m
# Theos treats warnings as errors; don't let a newer SDK deprecating an API break the build.
JaxConfigurator_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -IShared
JaxConfigurator_FRAMEWORKS = UIKit CoreMotion AVFoundation

JaxConfiguratorApps_FILES = Apps/JCApps.m
JaxConfiguratorApps_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -IShared
JaxConfiguratorApps_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += Prefs configuratorctl
include $(THEOS_MAKE_PATH)/aggregate.mk

# Everything in the package is installed owned by root, and SpringBoard and Settings read it as the mobile user.
# Theos copies folder permissions from this project, so before packaging, every folder in the package is made
# rwxr-xr-x and every file readable by everyone, whatever permissions they have on this Mac.
before-package::
	$(ECHO_NOTHING)chmod -R u+rwX,go+rX,go-w "$(THEOS_STAGING_DIR)"$(ECHO_END)
