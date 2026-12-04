# The Settings pane links against Apple's private Preferences framework. Xcode's SDK leaves private
# frameworks out, so this part always builds with Theos' iOS 16.5 SDK (in ~/theos/sdks), which has it.
TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = JaxConfiguratorPrefs

JaxConfiguratorPrefs_FILES = $(wildcard *.m) ../Shared/JCCatalog.m ../Shared/JCSettings.m ../Shared/JCLicense.m
JaxConfiguratorPrefs_FRAMEWORKS = UIKit
JaxConfiguratorPrefs_PRIVATE_FRAMEWORKS = Preferences
JaxConfiguratorPrefs_INSTALL_PATH = /Library/PreferenceBundles
JaxConfiguratorPrefs_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -I../Shared

include $(THEOS_MAKE_PATH)/bundle.mk
