ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = Nexio
include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = Nexio
Nexio_FILES = main.m
Nexio_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers
Nexio_CFLAGS = -fobjc-arc
Nexio_CODESIGN_FLAGS = -Sentitlements.plist
Nexio_INSTALL_PATH = /Applications
Nexio_RESOURCE_DIRS = Resources
TOOL_NAME = NexioBackend
NexioBackend_FILES = Daemon.m
NexioBackend_FRAMEWORKS = Foundation
NexioBackend_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
NexioBackend_CODESIGN_FLAGS = -Sentitlements.plist
NexioBackend_INSTALL_PATH = /usr/libexec
include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/tool.mk

after-stage::
	@bash build-action.sh "$(THEOS_STAGING_DIR)"
