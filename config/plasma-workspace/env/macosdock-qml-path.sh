#!/bin/sh

QML_LOCAL_DIR="$HOME/.local/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH)/qt6/qml"

if [ -d "$QML_LOCAL_DIR" ]; then
    export QML_IMPORT_PATH="$QML_LOCAL_DIR${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
fi
