import QtQuick
import QtCore
import org.kde.kwin

Item {
    id: root

    property double osdX: 0.5
    property double osdY: 0.88
    readonly property string configPath: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/kwinrc"

    // Read kwinrc directly on every OSD appearance. KWin.readConfig() caches the
    // value at script-load time and never refreshes when the user changes the
    // position and clicks Apply, so we parse the file ourselves instead.
    // Note: file:// XHR requires QML_XHR_ALLOW_FILE_READ=1 in KWin's environment
    // (see README) — without it the OSD only moves to the configured position
    // after the next login.
    function parseConfig(text) {
        var x = 50, y = 88, inSection = false;
        var lines = text.split('\n');
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line === "[Script-osd-reposition]") {
                inSection = true;
            } else if (line.length > 0 && line[0] === '[') {
                if (inSection) break;
            } else if (inSection) {
                if (line.startsWith("OsdX=")) x = parseInt(line.substring(5));
                else if (line.startsWith("OsdY=")) y = parseInt(line.substring(5));
            }
        }
        root.osdX = x / 100.0;
        root.osdY = y / 100.0;
    }

    function reposition(window) {
        if (!window.onScreenDisplay) return;
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status === 0 || xhr.status === 200) parseConfig(xhr.responseText);
            var screen = Workspace.clientArea(KWin.ScreenArea, window.output, Workspace.currentDesktop);
            var geo = window.frameGeometry;
            window.frameGeometry = Qt.rect(
                screen.x + screen.width  * root.osdX - geo.width  / 2,
                screen.y + screen.height * root.osdY - geo.height / 2,
                geo.width,
                geo.height
            );
            console.log("[osd-reposition] repositioned OSD to "
                + Math.round(root.osdX * 100) + "%," + Math.round(root.osdY * 100) + "%");
        };
        xhr.open("GET", root.configPath);
        xhr.send();
    }

    Component.onCompleted: {
        Workspace.windowAdded.connect(function(window) {
            if (!window.onScreenDisplay) return;
            Qt.callLater(function() { reposition(window); });
        });
    }
}
