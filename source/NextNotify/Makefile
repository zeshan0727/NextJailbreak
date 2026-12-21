ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NextNotify
NextNotify_FILES = Island.xm Glow.xm License.m
NextNotify_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextNotify_FRAMEWORKS = AudioToolbox CoreFoundation CoreMotion Foundation QuartzCore UIKit
NextNotify_LDFLAGS = -Wl,-segalign,4000

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
NextNotify_CFLAGS += -DNN_ROOTLESS=1
endif

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
