pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.private.mpris as Mpris

Rectangle {
    id: root

    required property var playerData

    readonly property bool isPlaying:
        playerData?.playbackStatus === Mpris.PlaybackStatus.Playing

    property real displayedPosition: playerData?.position ?? 0
    property bool seeking: false

    readonly property real progress:
        playerData && playerData.length > 0
        ? Math.max(0, Math.min(1, displayedPosition / playerData.length))
        : 0

    implicitWidth: 230
    implicitHeight: 52

    radius: 16
    color: "#CC202126"
    border.width: 1
    border.color: "#45FFFFFF"

    function formatTime(value) {
        const seconds = Math.floor(Math.max(0, value) / 1000000)
        return Math.floor(seconds / 60) + ":" +
            String(seconds % 60).padStart(2, "0")
    }

    function seekTo(fraction) {
        if (!playerData || playerData.length <= 0)
            return

        const target = Math.max(0, Math.min(1, fraction)) * playerData.length
        const difference = target - playerData.position

        seeking = true
        displayedPosition = target
        playerData.Seek(difference)
        seeking = false
    }

    Connections {
        target: root.playerData

        function onPositionChanged() {
            if (!root.seeking)
                root.displayedPosition = root.playerData.position
        }

        function onMetadataChanged() {
            root.displayedPosition = root.playerData.position
        }
    }

    Timer {
        interval: 1000
        running: root.isPlaying && !root.seeking
        repeat: true

        onTriggered: {
            if (root.playerData) {
                root.displayedPosition = Math.min(
                    root.displayedPosition + 1000000,
                    root.playerData.length
                )
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 7
        spacing: 7

        Item {
            Layout.preferredWidth: 36
            Layout.preferredHeight: 36
            Layout.alignment: Qt.AlignVCenter

            Image {
                id: artwork
                anchors.fill: parent
                source: root.playerData?.artUrl ?? ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: false
            }

            Rectangle {
                id: artworkMask
                anchors.fill: parent
                radius: 11
                color: "white"
                visible: false
                layer.enabled: true
            }

            MultiEffect {
                anchors.fill: parent
                source: artwork
                maskEnabled: true
                maskSource: artworkMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignVCenter
            spacing: 1

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                Layout.preferredHeight: 14
                text: root.playerData?.track ?? "Spotify"
                elide: Text.ElideRight
                font.bold: true
                font.pixelSize: 10
                verticalAlignment: Text.AlignVCenter
                color: "#FFFFFF"
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                Layout.preferredHeight: 12
                text: root.playerData?.artist ?? ""
                elide: Text.ElideRight
                font.pixelSize: 9
                verticalAlignment: Text.AlignVCenter
                color: "#B8BBC2"
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 12
                spacing: 4

                PlasmaComponents3.Label {
                    Layout.preferredWidth: 25
                    text: root.formatTime(root.displayedPosition)
                    font.pixelSize: 8
                    color: "#AEB2BA"
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 12

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: 4
                        radius: 2
                        color: "#555961"

                        Rectangle {
                            width: parent.width * root.progress
                            height: parent.height
                            radius: 2
                            color: "#1DB954"
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: root.seekTo(mouse.x / width)
                        onPositionChanged: {
                            if (pressed)
                                root.seekTo(mouse.x / width)
                        }
                    }
                }

                PlasmaComponents3.Label {
                    Layout.preferredWidth: 25
                    text: root.formatTime(root.playerData?.length ?? 0)
                    font.pixelSize: 8
                    color: "#AEB2BA"
                    horizontalAlignment: Text.AlignRight
                }
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            PlasmaComponents3.ToolButton {
                icon.color: "#FFFFFF"
                icon.name: "media-skip-backward"
                implicitWidth: 24
                implicitHeight: 28
                onClicked: root.playerData?.Previous()
            }

            PlasmaComponents3.ToolButton {
                icon.color: "#FFFFFF"
                icon.name: root.isPlaying
                    ? "media-playback-pause"
                    : "media-playback-start"
                implicitWidth: 27
                implicitHeight: 28
                onClicked: {
                    if (root.isPlaying)
                        root.playerData?.Pause()
                    else
                        root.playerData?.Play()
                }
            }

            PlasmaComponents3.ToolButton {
                icon.color: "#FFFFFF"
                icon.name: "media-skip-forward"
                implicitWidth: 24
                implicitHeight: 28
                onClicked: root.playerData?.Next()
            }
        }
    }
}
