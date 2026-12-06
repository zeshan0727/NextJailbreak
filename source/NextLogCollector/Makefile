ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = NextLogOverlay
NextLogOverlay_FILES = Overlay.m
NextLogOverlay_CFLAGS = -fobjc-arc
NextLogOverlay_FRAMEWORKS = UIKit Foundation QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += app worker
include $(THEOS_MAKE_PATH)/aggregate.mk
