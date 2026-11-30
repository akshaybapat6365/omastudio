QT += core gui qml quick quickcontrols2 quick3d concurrent testlib dbus
CONFIG += c++17 testcase
TARGET = omastudio_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += \
    ../src/audio_analyzer.h \
    ../src/backend.h \
    ../src/cli.h \
    ../src/fir_curve.h \
    ../src/gpu_visualizer.h \
    ../src/sonic_mesh_geometry.h \
    ../src/theme.h \
    ../src/theme_catalog.h \
    ../src/translator.h

SOURCES += \
    omastudio_tests.cpp \
    ../src/audio_analyzer.cpp \
    ../src/backend.cpp \
    ../src/cli.cpp \
    ../src/fir_curve.cpp \
    ../src/gpu_visualizer.cpp \
    ../src/sonic_mesh_geometry.cpp \
    ../src/theme.cpp \
    ../src/theme_catalog.cpp \
    ../src/translator.cpp
