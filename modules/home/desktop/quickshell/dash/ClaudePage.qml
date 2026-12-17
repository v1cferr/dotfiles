// The CLAUDE page of the rotating column: the FAI account's session and weekly limits, one clear
// block each (what it is, how much is used, when it renews), and the week as one picture. The
// per-model shares and the plan live in the blocks' tip. All from ClaudeUsage.qml: docs/notes/desktop/dash.md
import QtQuick
import QtQuick.Layouts
import "root:/"
import "root:/widgets"

ColumnLayout {
    id: page
    spacing: 18

    // When a window renews: the exact day and minute, and the countdown to it down to the minute.
    function renews(t) {
        if (!t)
            return "";
        return "renews " + Qt.formatDateTime(new Date(t * 1000), "ddd dd/MM HH:mm") + "  ·  in " + ClaudeUsage.left(t);
    }
    // What the tip adds: the models' shares of the week, the plan, extra usage.
    readonly property var details: ClaudeUsage.scoped.map(s => s.label + " " + Math.round(s.pct || 0) + "% of the week").concat([ClaudeUsage.plan, ClaudeUsage.extra.enabled ? "extra usage on" : "extra usage off"].filter(x => x))

    // One limit, three lines: what it is and how much is used; the bar; when it renews.
    component Meter: Item {
        id: m
        property string label
        property string period
        property var win
        property color tone: Theme.colPeach
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight
        Tip {
            title: m.label.toLowerCase() + " limit"
            lines: [m.win.resets ? "renews " + new Date(m.win.resets * 1000).toLocaleString(Qt.locale(), "ddd dd/MM HH:mm") : "no active window"].concat(page.details)
        }
        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: m.label
                    color: Theme.colText
                    font.family: Theme.uiFont
                    font.pixelSize: 15
                    font.weight: Theme.weightStrong
                }
                Text {
                    text: m.period
                    color: Theme.colDim
                    font.family: Theme.uiFont
                    font.pixelSize: 13
                }
                Item {
                    Layout.fillWidth: true
                }
                Text {
                    text: isNaN(m.win.pct) ? "–" : Math.round(m.win.pct) + "% used"
                    color: ClaudeUsage.color(m.win, m.tone)
                    font.family: Theme.uiFont
                    font.pixelSize: 22
                    font.weight: Theme.weightStrong
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 8
                radius: 4
                color: Theme.colTrack
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, (m.win.pct || 0) / 100))
                    height: parent.height
                    radius: parent.radius
                    color: ClaudeUsage.color(m.win, m.tone)
                    Behavior on width {
                        NumberAnimation {
                            duration: Theme.motionSlow
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }
            Text {
                text: m.win.resets ? page.renews(m.win.resets) : "idle: no window open"
                color: Theme.colSecondaryGlass
                font.family: Theme.uiFont
                font.pixelSize: 13
            }
        }
    }

    Text {
        visible: !ClaudeUsage.ok
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: ({
                "no-credentials": "No Claude login for the FAI account yet: run claude-fai once.",
                loading: "loading…"
            })[ClaudeUsage.error] || ClaudeUsage.error
        color: Theme.colDim
        font.family: Theme.uiFont
        font.pixelSize: 14
    }

    Meter {
        visible: ClaudeUsage.ok
        label: "Session"
        period: "5-hour window"
        win: ClaudeUsage.session
    }
    Meter {
        visible: ClaudeUsage.ok
        label: "Week"
        period: "7-day limit"
        tone: Theme.colMauve
        win: ClaudeUsage.weekly
    }

    // The week as one picture: the share used as a step line across the limit's own week.
    ColumnLayout {
        visible: ClaudeUsage.ok
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 6
        // Where the week is heading, in words: the average pace since the renewal, carried to the next.
        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: {
                const w = ClaudeUsage.weekly, now = ClaudeUsage.now;
                if (!(w.resets > now))
                    return "No week open: the next use starts one";
                const t0 = w.resets - 7 * 86400, gone = now - t0;
                if (gone < 3600 || !(w.pct > 0))
                    return "Week just started: " + Math.round(w.pct || 0) + "% used";
                const end = w.pct * 7 * 86400 / gone;
                if (end < 100)
                    return "At this pace the week ends at " + Math.round(end) + "%, " + Math.round(100 - end) + "% left";
                const full = t0 + 100 * gone / w.pct;
                return "At this pace 100% by " + new Date(full * 1000).toLocaleString(Qt.locale("en_US"), "ddd HH") + "h, " + Math.round((w.resets - full) / 3600) + " h before the renewal";
            }
            color: Theme.colText
            style: Theme.liquidTextStyle
            styleColor: Theme.colBarShade
            font.family: Theme.uiFont
            font.pixelSize: 15
            font.weight: Theme.weightStrong
        }
        ClaudeWeek {
            pace: true // the even-spending line the step line is read against
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 90
        }
    }
}
