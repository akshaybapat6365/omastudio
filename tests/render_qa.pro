QT += core gui qml quick quickcontrols2 quick3d concurrent dbus
CONFIG += c++17 release
TARGET = render_qa
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += \
    ../src/audio_analyzer.h \
    ../src/backend.h \
    ../src/fir_curve.h \
    ../src/gpu_visualizer.h \
    ../src/sonic_mesh_geometry.h \
    ../src/theme.h \
    ../src/theme_catalog.h \
    ../src/translator.h

SOURCES += \
    render_qa.cpp \
    ../src/audio_analyzer.cpp \
    ../src/backend.cpp \
    ../src/fir_curve.cpp \
    ../src/gpu_visualizer.cpp \
    ../src/sonic_mesh_geometry.cpp \
    ../src/theme.cpp \
    ../src/theme_catalog.cpp \
    ../src/translator.cpp

RESOURCES += ../src/resources.qrc
