export TARGET = iphone:clang:16.5:16.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = EncoreRHFix
EncoreRHFix_FILES = EncoreRHFix.c ClassNames.c Generics.c
EncoreRHFix_CFLAGS = -Wall -Wextra -Werror -fblocks
EncoreRHFix_LOGOS_DEFAULT_GENERATOR = internal
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += helper
include $(THEOS_MAKE_PATH)/aggregate.mk
