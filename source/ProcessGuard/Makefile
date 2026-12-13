ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = ProcessGuard
ProcessGuard_FILES = Tweak.xm
ProcessGuard_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ProcessGuard_FRAMEWORKS = UIKit Foundation QuartzCore
ProcessGuard_LDFLAGS = -Wl,-segalign,4000
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += SettingsApp
include $(THEOS_MAKE_PATH)/aggregate.mk
