QT += core gui qml quick quickcontrols2 testlib dbus
CONFIG += c++17 testcase
TARGET = omastudio_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += \
    ../src/audio_analyzer.h \
    ../src/backend.h \
    ../src/cli.h \
    ../src/fir_curve.h \
    ../src/soundstage_item.h \
    ../src/spectrum_item.h \
    ../src/theme.h \
    ../src/translator.h

SOURCES += \
    omastudio_tests.cpp \
    ../src/audio_analyzer.cpp \
    ../src/backend.cpp \
    ../src/cli.cpp \
    ../src/fir_curve.cpp \
    ../src/soundstage_item.cpp \
    ../src/spectrum_item.cpp \
    ../src/theme.cpp \
    ../src/translator.cpp
