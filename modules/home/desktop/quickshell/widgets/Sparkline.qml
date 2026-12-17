// The history graph: one sample per column, the most recent on the RIGHT, and the scale ALWAYS starts
// at zero (or at the log floor). Why zero, why log for throughput, and why a hole is a full red bar:
// docs/notes/desktop/bar.md
import QtQuick
import "root:/"

Item {
    id: spark
    property var series: []
    property real scaleTop: 100
    property color fill: Theme.colTeal
    property string placeholder: "measuring…"
    property bool downward: false // the bars hang from the top (the mirrored half of a graph)
    // A second series MIRRORED below a center axis, on the SAME scale: series grows up, series2 down.
    property var series2: null
    property color fill2: Theme.colPeach
    // At rest, every bar but the newest at this alpha: the past recedes and "now" stands out (bars only).
    property real restAlpha: 1
    // "log" spreads idle and burst over the same height; the floor is the axis (a sample at or below
    // it draws nothing). "area" is a filled curve with a stroke on top instead of bars.
    property string scale: "linear"
    property real logFloor: 1
    property string style: "bars"
    property var gridValues: []
    property var gridLabel: null // v => text, drawn at the left of each grid line
    // Dashed marks on the same scale, [{v, color, lower}]: lower puts it in the mirrored half.
    property var refLines: []
    // The readout under the pointer: the nearest sample lit, a label with its value, and its time when
    // the caller says how far apart the samples are (stepS seconds, the last one now). format(v, v2, i)
    // replaces the plain number.
    property real stepS: 0
    property string unit: ""
    property int decimals: 0
    property var format: null
    property int hover: -1
    // Written ON the chart, so it reads without the pointer (all off by default, the bar's popovers
    // keep their plain look): markPeak writes the highest sample's value and time over it, markNow the
    // newest value in a gutter at the right, a refLine's `label` sits at its left end, and ticks
    // [{i, label}] write a time under the sample i. markFormat(v) replaces the number plus `unit`.
    property bool markPeak: false
    property bool markNow: false
    property var ticks: []
    property var markFormat: null
    property int markSize: Theme.fontSmall

    function markText(v) {
        return spark.dead(v) ? "–" : (spark.markFormat ? spark.markFormat(v) : Number(v).toFixed(spark.decimals) + spark.unit);
    }
    readonly property var lastValue: spark.count > 0 ? spark.series[spark.count - 1] : NaN
    readonly property real nowGutter: spark.markNow && spark.count >= 2 ? Math.ceil(nowMetrics.advanceWidth) + 8 : 0
    readonly property real footH: (spark.ticks || []).length > 0 ? spark.markSize + 5 : 0
    readonly property real plotW: Math.max(1, spark.width - spark.nowGutter)
    TextMetrics {
        id: nowMetrics
        font.family: Theme.uiFont
        font.pixelSize: spark.markSize
        font.weight: Theme.weightStrong
        text: spark.markText(spark.lastValue)
    }

    readonly property int count: spark.series ? spark.series.length : 0
    readonly property bool mirrored: spark.series2 !== null && spark.series2 !== undefined
    implicitHeight: 40

    function dead(v) {
        return v === null || v === undefined || isNaN(v);
    }
    // The share of the height a value takes, 0..1.
    function frac(v) {
        if (spark.scale === "log") {
            if (!(v > spark.logFloor))
                return 0;
            return Math.min(1, Math.log(v / spark.logFloor) / Math.log(spark.scaleTop / spark.logFloor));
        }
        return Math.min(1, Math.max(0, v / spark.scaleTop));
    }

    Text {
        anchors.centerIn: parent
        visible: spark.count < 2
        text: spark.placeholder
        color: Theme.colDim
        font.family: Theme.uiFont
        font.pixelSize: Theme.fontSmall
        font.italic: true
    }

    // ONE canvas, repainted when the series changes: a Repeater of 60 bars rebuilt all 60 delegates
    // on every 2 s sample, and at narrow widths landed them on fractional pixels.
    Canvas {
        id: cv
        anchors.fill: parent
        visible: spark.count >= 2
        onPaint: {
            const ctx = cv.getContext("2d");
            ctx.reset();
            const s = spark.series || [];
            const n = s.length;
            if (n < 2)
                return;
            const w = spark.plotW, h = cv.height - spark.footH;
            const axis = spark.mirrored ? Math.round(h / 2) : (spark.downward ? 0 : h);
            const room = spark.mirrored ? axis : h;

            // Grid first, under the data, with its label at the left.
            ctx.globalAlpha = 1;
            ctx.font = Theme.fontMicro + "px '" + Theme.uiFont + "'";
            for (const g of spark.gridValues || []) {
                const d = Math.round(spark.frac(g) * room);
                if (d <= 0 || d >= room)
                    continue;
                const ys = spark.mirrored ? [axis - d, axis + d] : [spark.downward ? d : h - d];
                for (const y of ys) {
                    ctx.fillStyle = Theme.colTrack;
                    ctx.fillRect(0, y, w, 1);
                    if (spark.gridLabel) {
                        ctx.fillStyle = Theme.colDim;
                        // On the axis side of its line: an outer line near the edge keeps its label
                        // inside, and two lines a decade apart never stack their labels.
                        ctx.fillText(spark.gridLabel(g), 1, y < axis ? y + Theme.fontMicro : y - 2);
                    }
                }
            }

            const halves = spark.mirrored ? [[s, spark.fill, -1], [spark.series2 || [], spark.fill2, 1]] : [[s, spark.fill, spark.downward ? 1 : -1]];
            for (const [ser, color, dir] of halves) {
                const m = Math.min(n, ser.length);
                if (spark.style === "area") {
                    // x of sample i spans the full width, first at the left edge, last at the right.
                    const xs = i => i * w / (n - 1);
                    const ys = i => axis + dir * (spark.dead(ser[i]) ? 0 : spark.frac(ser[i]) * room);
                    ctx.beginPath();
                    ctx.moveTo(xs(0), axis);
                    for (let i = 0; i < m; i++)
                        ctx.lineTo(xs(i), ys(i));
                    ctx.lineTo(xs(m - 1), axis);
                    ctx.closePath();
                    ctx.globalAlpha = spark.hover < 0 ? 0.28 : 0.18;
                    ctx.fillStyle = color;
                    ctx.fill();
                    ctx.beginPath();
                    for (let i = 0; i < m; i++)
                        i === 0 ? ctx.moveTo(xs(i), ys(i)) : ctx.lineTo(xs(i), ys(i));
                    ctx.globalAlpha = 1;
                    ctx.strokeStyle = color;
                    ctx.lineWidth = 1.5;
                    ctx.lineJoin = "round";
                    ctx.stroke();
                    if (spark.hover >= 0 && spark.hover < m) {
                        ctx.fillStyle = color;
                        ctx.beginPath();
                        ctx.arc(xs(spark.hover), ys(spark.hover), 2.5, 0, 2 * Math.PI);
                        ctx.fill();
                    }
                    // A sample with no reading is a FULL faded column: the hole has to jump out.
                    for (let i = 0; i < m; i++)
                        if (spark.dead(ser[i])) {
                            ctx.globalAlpha = 0.45;
                            ctx.fillStyle = Theme.colRed;
                            ctx.fillRect(Math.round(xs(i) - w / n / 2), dir < 0 ? axis - room : axis, Math.max(1, Math.round(w / n)), room);
                        }
                    continue;
                }
                const gap = w / n >= 3 ? 1 : 0; // a gutter only where a bar can spare it
                for (let i = 0; i < m; i++) {
                    const x0 = Math.round(i * w / n);
                    const x1 = Math.round((i + 1) * w / n) - gap;
                    if (x1 <= x0)
                        continue;
                    // A sample with no reading is a FULL faded bar: the hole has to jump out, not vanish.
                    const v = ser[i];
                    const isDead = spark.dead(v);
                    const bh = isDead ? room : Math.max(2, Math.round(room * spark.frac(v)));
                    ctx.globalAlpha = isDead ? 0.45 : (spark.hover >= 0 ? (i === spark.hover ? 1 : 0.45) : (i === m - 1 ? 1 : spark.restAlpha));
                    ctx.fillStyle = isDead ? Theme.colRed : color;
                    ctx.fillRect(x0, dir < 0 ? axis - bh : axis, x1 - x0, bh);
                }
            }
            for (const r of spark.refLines || []) {
                const d = Math.round(spark.frac(r.v) * room);
                if (d <= 0)
                    continue;
                const y = spark.mirrored ? (r.lower ? axis + d : axis - d) : (spark.downward ? d : h - d);
                ctx.globalAlpha = 0.8;
                ctx.fillStyle = r.color;
                for (let x = 0; x < w; x += 6)
                    ctx.fillRect(x, Math.min(h - 1, Math.max(0, y)), 3, 1);
            }
            if (spark.mirrored) {
                ctx.globalAlpha = 1;
                ctx.fillStyle = Theme.colEdge;
                ctx.fillRect(0, axis, w, 1);
            }

            // The written marks, last so nothing covers them. A label on the chart sits on a pill of
            // the tip surface: over a bar or the glass alike it keeps its contrast.
            const fs = spark.markSize, ph = fs + 6;
            const font = weight => weight + " " + fs + "px '" + Theme.uiFont + "'";
            ctx.textBaseline = "middle";
            const pill = (text, cx, cy, ink, weight) => {
                ctx.font = font(weight);
                const tw = ctx.measureText(text).width, pw = tw + 10;
                const x = Math.max(0, Math.min(w - pw, cx - pw / 2));
                const y = Math.max(0, Math.min(h - ph, cy - ph / 2));
                ctx.globalAlpha = 0.78;
                ctx.fillStyle = Theme.colSurfaceTip;
                ctx.beginPath();
                ctx.roundedRect(x, y, pw, ph, ph / 2, ph / 2);
                ctx.fill();
                ctx.globalAlpha = 1;
                ctx.fillStyle = ink;
                ctx.fillText(text, x + 5, y + ph / 2);
            };
            const cx = i => spark.style === "area" ? i * w / (n - 1) : (i + 0.5) * w / n;
            const yOf = v => spark.mirrored ? axis - spark.frac(v) * room : (spark.downward ? spark.frac(v) * h : h - spark.frac(v) * h);
            for (const r of spark.refLines || []) {
                if (!r.label || spark.frac(r.v) <= 0)
                    continue;
                ctx.font = font(400);
                const lw = ctx.measureText(r.label).width + 10;
                const y = spark.mirrored && r.lower ? axis + spark.frac(r.v) * room : yOf(r.v);
                pill(r.label, lw / 2, y, r.color, 400); // at the oldest end: the peak and now live right
            }
            if (spark.markPeak) {
                let pk = -1;
                for (let i = 0; i < n; i++)
                    if (!spark.dead(s[i]) && (pk < 0 || s[i] > s[pk]))
                        pk = i;
                // A peak that IS the newest sample is already written by markNow.
                if (pk >= 0 && s[pk] > 0 && !(spark.markNow && pk === n - 1)) {
                    const when = spark.stepS > 0 ? "  ·  " + Qt.formatTime(new Date(Date.now() - (n - 1 - pk) * spark.stepS * 1000), spark.stepS >= 60 ? "HH:mm" : "HH:mm:ss") : "";
                    pill("peak " + spark.markText(s[pk]) + when, cx(pk), yOf(s[pk]) - ph / 2 - 3, Theme.colText, 400);
                }
            }
            if (spark.markNow && !spark.dead(s[n - 1])) {
                ctx.font = font(Theme.weightStrong);
                ctx.globalAlpha = 1;
                ctx.fillStyle = spark.fill;
                ctx.fillText(spark.markText(s[n - 1]), w + 6, Math.max(fs / 2, Math.min(h - fs / 2, yOf(s[n - 1]))));
            }
            if (spark.footH > 0) {
                ctx.font = font(400);
                ctx.globalAlpha = 1;
                ctx.fillStyle = Theme.colHintGlass;
                for (const t of spark.ticks) {
                    const tw = ctx.measureText(t.label).width;
                    ctx.fillText(t.label, Math.max(0, Math.min(w - tw, cx(t.i) - tw / 2)), h + spark.footH / 2 + 2);
                }
            }
            ctx.textBaseline = "alphabetic";
        }
    }
    onSeriesChanged: cv.requestPaint()
    onSeries2Changed: cv.requestPaint()
    onHoverChanged: cv.requestPaint()
    onScaleTopChanged: cv.requestPaint()
    onRefLinesChanged: cv.requestPaint()
    onGridValuesChanged: cv.requestPaint()
    onTicksChanged: cv.requestPaint()
    onMarkPeakChanged: cv.requestPaint()
    onMarkNowChanged: cv.requestPaint()
    onFillChanged: cv.requestPaint()
    onWidthChanged: cv.requestPaint()
    onHeightChanged: cv.requestPaint()

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        enabled: spark.count >= 2
        onPositionChanged: mouse => spark.hover = spark.style === "area" ? Math.max(0, Math.min(spark.count - 1, Math.round(mouse.x / (spark.plotW / (spark.count - 1))))) : Math.max(0, Math.min(spark.count - 1, Math.floor(mouse.x / (spark.plotW / spark.count))))
        onExited: spark.hover = -1
    }
    Rectangle {
        id: tip
        readonly property var v: spark.hover >= 0 ? spark.series[spark.hover] : NaN
        readonly property var v2: spark.hover >= 0 && spark.mirrored ? spark.series2[spark.hover] : NaN
        readonly property real cx: spark.style === "area" ? spark.hover * spark.plotW / Math.max(1, spark.count - 1) : (spark.hover + 0.5) * spark.plotW / Math.max(1, spark.count)
        visible: spark.hover >= 0
        z: 2
        radius: Theme.radiusControl
        color: Theme.colSurfaceTip
        border.width: Theme.hairline
        border.color: Theme.colEdge
        width: tipText.implicitWidth + 2 * Theme.sp2
        height: tipText.implicitHeight + 2 * Theme.sp1
        x: Math.max(0, Math.min(spark.width - width, tip.cx - width / 2))
        y: Theme.sp1
        Text {
            id: tipText
            anchors.centerIn: parent
            text: {
                const when = spark.stepS > 0 ? Qt.formatTime(new Date(Date.now() - (spark.count - 1 - spark.hover) * spark.stepS * 1000), spark.stepS >= 60 ? "HH:mm" : "HH:mm:ss") + "  ·  " : "";
                if (spark.format)
                    return when + spark.format(tip.v, tip.v2, spark.hover);
                return when + (spark.dead(tip.v) ? "no reading" : Number(tip.v).toFixed(spark.decimals) + spark.unit);
            }
            color: Theme.colText
            font.family: Theme.uiFont
            font.pixelSize: Theme.fontSmall
        }
    }
}
