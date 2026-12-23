ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = MotionPrefs PulsePrefs ThermaPrefs
define prefs
$(1)Prefs_FILES = $(1).m
$(1)Prefs_FRAMEWORKS = UIKit Foundation CoreFoundation
$(1)Prefs_PRIVATE_FRAMEWORKS = Preferences
$(1)Prefs_INSTALL_PATH = /Library/PreferenceBundles
$(1)Prefs_CFLAGS = -fobjc-arc
$(1)Prefs_RESOURCE_DIRS = $(1)
endef
$(foreach t,Motion Pulse Therma,$(eval $(call prefs,$(t))))
include $(THEOS_MAKE_PATH)/bundle.mk
