// One monitor's art, a still or a looping video: the desktop's clip when `forced`, else picked from
// its pools (not one of the last few shown), cropped to COVER the screen. None means the palette.
import Quickshell
import Quickshell.Io
import QtQuick
import "root:/"

Item {
    id: wall

    property var pools: [] // directories, searched one level deep unless `match` is set
    property string match: "" // a `find -path` pattern (e.g. "*/landscape/*"): then searched at any depth
    property string forced: "" // a file to show instead of a draw: what the desktop plays now
    property string historyFile: "" // this role's recently shown, so two monitors never race
    property int avoid: 5 // how many recent prints to skip while the pool is larger than that
    property string path: ""
    property var meta: ({}) // the sidecar `<name>.json`: artist, title, focus…
    readonly property bool isVideo: /\.(mp4|webm|mkv)$/i.test(wall.path)
    property bool videoShown: false
    property bool videoFailed: false
    readonly property bool ready: wall.isVideo ? wall.videoShown : img.status === Image.Ready
    readonly property bool failed: (wall.isVideo ? wall.videoFailed : img.status === Image.Error) || (wall.listed && wall.path === "")
    property bool listed: false
    property real dim: 0.55 // the user's pick from four levels (21/10/2026): night, the type leaps
    readonly property var focal: {
        const f = wall.meta.focus;
        return Array.isArray(f) && f.length === 2 ? [Math.min(1, Math.max(0, f[0])), Math.min(1, Math.max(0, f[1]))] : [0.5, 0.5];
    }
    signal shown

    clip: true

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Theme.colBgSolid
            }
            GradientStop {
                position: 1
                color: Theme.colTrack
            }
        }
    }

    Image {
        id: img
        source: wall.path && !wall.isVideo ? "file://" + wall.path : ""
        // Decoded straight to cover the screen: a 100 Mpx print never lands in memory at full size.
        sourceSize: Qt.size(wall.width, wall.height)
        fillMode: Image.PreserveAspectCrop
        width: Math.max(wall.width, implicitWidth)
        height: Math.max(wall.height, implicitHeight)
        x: Math.min(0, Math.max(wall.width - width, wall.width / 2 - wall.focal[0] * width))
        y: Math.min(0, Math.max(wall.height - height, wall.height / 2 - wall.focal[1] * height))
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.ms(450)
                easing.type: Easing.OutCubic
            }
        }
        onStatusChanged: if (status === Image.Ready)
            wall.shown()
    }
    // A clip, in its own file (VideoArt.qml); a failure leaves the palette, never a blocked lock.
    Loader {
        id: vid
        anchors.fill: parent
        active: wall.isVideo
        source: "VideoArt.qml"
        opacity: wall.videoShown ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.ms(450)
                easing.type: Easing.OutCubic
            }
        }
        onLoaded: item.source = "file://" + wall.path
        onStatusChanged: if (status === Loader.Error)
            wall.videoFailed = true
    }
    Connections {
        target: vid.item
        ignoreUnknownSignals: true
        function onFirstFrame() {
            if (!wall.videoShown) {
                wall.videoShown = true;
                wall.shown();
            }
        }
        function onFailed() {
            wall.videoFailed = true;
        }
    }
    // The print, dimmed for the type and the night. Inside the Wallpaper on purpose: the ink and the
    // glass measure what is SHOWN, so their contrast already counts the dimming.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: wall.dim
    }

    FileView {
        id: history
        path: wall.historyFile
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: sidecar
        path: wall.path ? wall.path.replace(/\.[^./]+$/, ".json") : ""
        printErrors: false
        onLoaded: {
            try {
                wall.meta = JSON.parse(sidecar.text()) || {};
            } catch (e) {
                wall.meta = {};
            }
        }
    }

    Component.onCompleted: if (wall.forced) {
        wall.path = wall.forced;
        wall.listed = true;
    }

    Process {
        running: wall.pools.length > 0 && !wall.forced
        command: ["find", "-L"].concat(wall.pools).concat(wall.match ? ["-path", wall.match] : ["-maxdepth", "1"]).concat(["-type", "f", "(", "-iname", "*.jpg", "-o", "-iname", "*.jpeg", "-o", "-iname", "*.png", "-o", "-iname", "*.webp", "-o", "-iname", "*.mp4", "-o", "-iname", "*.webm", "-o", "-iname", "*.mkv", ")"])
        stdout: StdioCollector {
            onStreamFinished: {
                const files = text.split("\n").filter(f => f);
                let seen = [];
                try {
                    seen = JSON.parse(history.text() || "[]");
                } catch (e) {}
                const keep = Math.min(wall.avoid, Math.max(0, files.length - 1));
                const recent = seen.slice(-keep);
                const fresh = files.filter(f => recent.indexOf(f) < 0);
                const pool = fresh.length ? fresh : files;
                wall.path = pool.length ? pool[Math.floor(Math.random() * pool.length)] : "";
                wall.listed = true;
                if (wall.path && wall.historyFile)
                    history.setText(JSON.stringify(seen.concat([wall.path]).slice(-20)));
            }
        }
    }
}
