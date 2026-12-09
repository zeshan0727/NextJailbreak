ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = NexaFloatingRemote
NexaFloatingRemote_FILES = Tweak.m
NexaFloatingRemote_CFLAGS = -fobjc-arc
NexaFloatingRemote_FRAMEWORKS = UIKit Foundation QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk
