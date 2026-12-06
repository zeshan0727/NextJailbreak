ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = NextLogCollector
NextLogCollector_FILES = main.m
NextLogCollector_CFLAGS = -fobjc-arc
NextLogCollector_FRAMEWORKS = UIKit Foundation
NextLogCollector_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
NextLogCollector_INSTALL_PATH = /Applications
include $(THEOS_MAKE_PATH)/application.mk
