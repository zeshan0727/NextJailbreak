TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NSAdminHelper
NSAdminHelper_FILES = Tweak.m
NSAdminHelper_CFLAGS = -fobjc-arc
NSAdminHelper_FRAMEWORKS = Foundation UIKit AudioToolbox
NSAdminHelper_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
