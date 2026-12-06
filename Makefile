TARGET := iphone:clang:latest:16.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = ScreenshotFrame
ScreenshotFrame_FILES = Tweak.m Frames.m Video.m
ScreenshotFrame_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations
ScreenshotFrame_FRAMEWORKS = UIKit Photos CoreGraphics AVFoundation CoreImage CoreVideo
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
