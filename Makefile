export TARGET = iphone:clang:16.5:16.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = EncoreRHFix
EncoreRHFix_FILES = EncoreRHFix.c ClassNames.c Generics.c Screens.m
EncoreRHFix_CFLAGS = -Wall -Wextra -Werror -fblocks
Screens.m_CFLAGS = -fobjc-arc
EncoreRHFix_FRAMEWORKS = UIKit QuartzCore CoreGraphics Foundation
EncoreRHFix_LOGOS_DEFAULT_GENERATOR = internal
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += helper
include $(THEOS_MAKE_PATH)/aggregate.mk
