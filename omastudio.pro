QT += core gui qml quick quickcontrols2 dbus

CONFIG += c++17 release
TARGET = omastudio
TEMPLATE = app

HEADERS += \
    src/audio_analyzer.h \
    src/backend.h \
    src/cli.h \
    src/fir_curve.h \
    src/soundstage_item.h \
    src/spectrum_item.h \
    src/theme.h \
    src/translator.h

SOURCES += \
    src/audio_analyzer.cpp \
    src/backend.cpp \
    src/cli.cpp \
    src/fir_curve.cpp \
    src/main.cpp \
    src/soundstage_item.cpp \
    src/spectrum_item.cpp \
    src/theme.cpp \
    src/translator.cpp

RESOURCES += src/resources.qrc
