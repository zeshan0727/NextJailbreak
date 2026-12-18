TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ModuleGlass
ModuleGlass_FILES = Tweak.m
ModuleGlass_CFLAGS = -fobjc-arc
ModuleGlass_FRAMEWORKS = Foundation UIKit CoreFoundation CoreGraphics QuartzCore ImageIO
ModuleGlass_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
