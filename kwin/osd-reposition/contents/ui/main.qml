import QtQuick
import org.kde.kwin

Item {
    id: root

    property double osdX: 0.5
    property double osdY: 0.88

    // Lit la configuration du script KWin dans le groupe
    // [Script-osd-reposition] via l'API native KWin.readConfig().
    // Aucun accès fichier XHR ni QML_XHR_ALLOW_FILE_READ n'est nécessaire.
    // KWin peut mettre en cache la configuration jusqu'au rechargement du
    // script ou à la prochaine ouverture de session.
    function refreshConfig() {
        var x = Number(KWin.readConfig("OsdX", 50));
        var y = Number(KWin.readConfig("OsdY", 88));

        if (!isFinite(x)) {
            x = 50;
        }
        if (!isFinite(y)) {
            y = 88;
        }

        x = Math.max(0, Math.min(100, Math.round(x)));
        y = Math.max(0, Math.min(100, Math.round(y)));

        root.osdX = x / 100.0;
        root.osdY = y / 100.0;
    }

    function reposition(window) {
        if (!window.onScreenDisplay) return;

        refreshConfig();

        var screen = Workspace.clientArea(KWin.ScreenArea, window.output, Workspace.currentDesktop);
        var geo = window.frameGeometry;
        window.frameGeometry = Qt.rect(
            screen.x + screen.width  * root.osdX - geo.width  / 2,
            screen.y + screen.height * root.osdY - geo.height / 2,
            geo.width,
            geo.height
        );
    }

    Component.onCompleted: {
        refreshConfig();
        Workspace.windowAdded.connect(function(window) {
            if (!window.onScreenDisplay) return;
            Qt.callLater(function() { reposition(window); });
        });
    }
}
