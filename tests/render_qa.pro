QT += core gui qml quick quickcontrols2 dbus
CONFIG += c++17 release
TARGET = render_qa
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += \
    ../src/audio_analyzer.h \
    ../src/backend.h \
    ../src/fir_curve.h \
    ../src/soundstage_item.h \
    ../src/spectrum_item.h \
    ../src/theme.h \
    ../src/translator.h

SOURCES += \
    render_qa.cpp \
    ../src/audio_analyzer.cpp \
    ../src/backend.cpp \
    ../src/fir_curve.cpp \
    ../src/soundstage_item.cpp \
    ../src/spectrum_item.cpp \
    ../src/theme.cpp \
    ../src/translator.cpp

RESOURCES += ../src/resources.qrc
