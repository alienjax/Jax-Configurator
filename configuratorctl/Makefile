TARGET := iphone:clang:latest:15.0
# A command-line tool runs as arm64 on every device; it needs no arm64e slice.
ARCHS = arm64
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TOOL_NAME = configuratorctl

configuratorctl_FILES = main.m ../Shared/JCCatalog.m ../Shared/JCSettings.m ../Shared/JCLicense.m
configuratorctl_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations -I../Shared
configuratorctl_INSTALL_PATH = /usr/bin

include $(THEOS_MAKE_PATH)/tool.mk
