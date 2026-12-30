// The hardware the NixOS Center speaks up about: which readings are past their limit, with a margin
// on the way back so a value on the edge never blinks the line in and out. Pure functions, no
// Quickshell imports, so qmltestrunner can test them. docs/notes/desktop/nixos-center.md#hardware
import QtQml

QtObject {
    // The points a reading must come back under its limit before it goes quiet.
    readonly property int margin: 3
    readonly property int gib: 1073741824

    // Percentages, 0 for "no reading": a temperature is a share of ITS OWN sensor's ceiling.
    readonly property var limits: ({
            cpu: 80,
            gpu: 80,
            ram: 90,
            disk: 90
        })
    readonly property int diskFloor: 20 // GiB free

    function past(was, value, limit) {
        return value > 0 && value >= (was ? limit - margin + 1 : limit);
    }
    // The keys that alert now, given the ones that did. `r` is { cpu, gpu, ram, disk, diskFree }.
    function alerts(before, r) {
        return ["cpu", "gpu", "ram", "disk"].filter(k => {
            const was = before.indexOf(k) >= 0;
            if (k === "disk" && r.disk > 0 && r.diskFree < (diskFloor + (was ? margin : 0)) * gib)
                return true;
            return past(was, r[k] || 0, limits[k]);
        });
    }
}
