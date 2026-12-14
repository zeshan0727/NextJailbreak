ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = NexaBuildBullet
NexaBuildBullet_FILES = Tweak.xm
NexaBuildBullet_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
NexaBuildBullet_FRAMEWORKS = UIKit Foundation QuartzCore AudioToolbox
NexaBuildBullet_LDFLAGS = -Wl,-segalign,4000
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += SettingsApp
include $(THEOS_MAKE_PATH)/aggregate.mk
