export ARCHS = arm64
export TARGET = iphone:clang:12.4:12.0
INSTALL_TARGET_PROCESSES = Siri
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = SiriAI
SiriAI_FILES = Tweak.x
SiriAI_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
SiriAI_FRAMEWORKS = UIKit AVFoundation
include $(THEOS_MAKE_PATH)/tweak.mk
