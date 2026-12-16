ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
include $(THEOS)/makefiles/common.mk
TOOL_NAME = NexaLensAPIWorker
NexaLensAPIWorker_FILES = main.m
NexaLensAPIWorker_CFLAGS = -fobjc-arc
NexaLensAPIWorker_FRAMEWORKS = Foundation Security
NexaLensAPIWorker_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
NexaLensAPIWorker_INSTALL_PATH = /usr/bin
include $(THEOS_MAKE_PATH)/tool.mk
