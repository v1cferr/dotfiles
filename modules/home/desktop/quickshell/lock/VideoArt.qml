// The lock's art when it is a clip: looping, muted, decoded on the GPU (VA-API). Its own file so a
// shell without QtMultimedia only loses this Loader, never the lock: docs/notes/desktop/lockscreen.md
import QtQuick
import QtMultimedia

Video {
    id: vid
    signal firstFrame
    signal failed

    muted: true
    loops: MediaPlayer.Infinite
    fillMode: VideoOutput.PreserveAspectCrop
    autoPlay: true
    onErrorOccurred: vid.failed()
    onPlaybackStateChanged: if (playbackState === MediaPlayer.PlayingState)
        settle.start()

    Timer {
        id: settle
        interval: 250 // playing is not yet a frame on screen; the ink grab must see one
        onTriggered: vid.firstFrame()
    }
}
