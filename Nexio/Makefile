ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = Nexio
include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = Nexio NexioShare
Nexio_FILES = main.m
Nexio_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers
Nexio_CFLAGS = -fobjc-arc
Nexio_CODESIGN_FLAGS = -Sentitlements.plist
Nexio_INSTALL_PATH = /Applications
Nexio_RESOURCE_DIRS = Resources
NexioShare_FILES = main.m
NexioShare_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers
NexioShare_CFLAGS = -fobjc-arc -DNX_SHARE_EXTENSION=1
NexioShare_CODESIGN_FLAGS = -Sentitlements.plist
NexioShare_RESOURCE_DIRS = ShareResources
NexioShare_INSTALL_PATH = /Applications
include $(THEOS_MAKE_PATH)/application.mk

after-stage::
	@set -e; app="$(find "$(THEOS_STAGING_DIR)" -type d -name Nexio.app -print -quit)"; ext="$(find "$(THEOS_STAGING_DIR)" -type d -name NexioShare.app -print -quit)"; test -n "$app"; test -n "$ext"; mkdir -p "$app/PlugIns"; mv "$ext" "$app/PlugIns/NexioShare.appex"

