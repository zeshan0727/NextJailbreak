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
TOOL_NAME = NexioWorker
NexioWorker_FILES = Worker.m
NexioWorker_FRAMEWORKS = Foundation
NexioWorker_CFLAGS = -fobjc-arc
NexioWorker_CODESIGN_FLAGS = -Sentitlements.plist
NexioWorker_INSTALL_PATH = /Applications/Nexio.app
include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/tool.mk

after-stage::
	@bash build-action.sh "$(THEOS_STAGING_DIR)"
