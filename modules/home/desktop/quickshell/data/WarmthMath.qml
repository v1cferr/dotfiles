// The night light's scale, for a slider: 0 is the warmest color, 1 is no filter. Even in MIRED
// (1e6 / K), the unit in which equal steps look equal: in kelvin the whole evening, 2000 to 3800,
// would be squeezed into 40% of the track. Pure functions, tested by tests/tst_warmth.qml.
// docs/notes/desktop/nixos-center.md#the-levels
import QtQml

QtObject {
    readonly property int warmest: 2000 // the same ends hyprsunset.nix clamps to
    readonly property int neutral: 6500

    function mired(k) {
        return 1e6 / k;
    }
    function frac(kelvin) {
        const k = Math.max(warmest, Math.min(neutral, kelvin));
        return (mired(warmest) - mired(k)) / (mired(warmest) - mired(neutral));
    }
    // To the nearest 50 K: a finer number is noise under the hand.
    function kelvin(frac) {
        const f = Math.max(0, Math.min(1, frac));
        return Math.round(1e6 / (mired(warmest) - f * (mired(warmest) - mired(neutral))) / 50) * 50;
    }
}
