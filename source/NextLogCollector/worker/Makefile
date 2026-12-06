ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
include $(THEOS)/makefiles/common.mk
TOOL_NAME = NextLogWorker
NextLogWorker_FILES = Worker.m
NextLogWorker_CFLAGS = -fobjc-arc
NextLogWorker_FRAMEWORKS = Foundation
NextLogWorker_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
NextLogWorker_INSTALL_PATH = /usr/bin
include $(THEOS_MAKE_PATH)/tool.mk
