ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = NexaLens
NexaLens_FILES = Tweak.xm WorkerClient.m
NexaLens_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
NexaLens_FRAMEWORKS = UIKit Foundation Vision ImageIO Security QuartzCore
NexaLens_LDFLAGS = -Wl,-segalign,4000
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += SettingsApp Worker
include $(THEOS_MAKE_PATH)/aggregate.mk
