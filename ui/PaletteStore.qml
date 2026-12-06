import QtQuick
import Quickshell
import Quickshell.Io

// Reads the palette and the shape tokens the Ryoku daemon publishes, and
// resolves every role through the same chain the Ryoku shell uses:
//
//   wallpaper preview -> static named scheme -> live wallpaper palette
//
// Nothing here invents a colour. If the chain has no value for a role the
// caller gets transparent, and `ready` stays false until at least `primary`
// exists, so the figure can stay hidden instead of painting a wrong colour.
Item {
    id: root
    visible: false
    width: 0
    height: 0

    // Raw sources, kept as whole objects so replacing one retints every binding.
    property var preview: ({})
    property var named: null
    property var wall: ({})
    property bool followWallpaper: true

    // Shape tokens: shell.json is the single writer of these in Ryoku.
    property string fontFamily: "sans-serif"
    property int fontSize: 13
    property real fontScale: 1.0
    property int cornerRadius: 6

    readonly property int fontPixelSize: Math.max(10, Math.round(root.fontSize * root.fontScale))
    readonly property bool ready: root.usable(root.role("primary"))

    // Only complain when the palette is (or becomes) unusable: a missing role
    // is a real problem, not something to paper over with a guessed colour.
    onReadyChanged: {
        if (root.ready)
            console.log("[palette] ready, primary=" + root.role("primary"))
        else
            console.warn("[palette] no primary role in preview, shell.json or colors.json"
                + " — figure stays hidden")
    }

    function usable(v) {
        return typeof v === "string" && v.length > 0
    }

    function parse(t) {
        try {
            const o = JSON.parse(t || "")
            return o && typeof o === "object" ? o : null
        } catch (e) {
            return null
        }
    }

    function role(key) {
        if (root.preview && root.usable(root.preview[key]))
            return root.preview[key]
        if (root.named && root.usable(root.named[key]))
            return root.named[key]
        if (root.followWallpaper && root.wall && root.usable(root.wall[key]))
            return root.wall[key]
        return ""
    }

    function color(key) {
        const v = root.role(key)
        return root.usable(v) ? v : "transparent"
    }

    // Same role with an alpha applied, so every surface/hairline stays on the
    // daemon's palette rather than a hand-picked rgba literal.
    function alpha(key, a) {
        const v = root.role(key)
        if (!root.usable(v))
            return "transparent"
        const h = v.charAt(0) === "#" ? v.substring(1) : v
        if (h.length < 6)
            return v
        const r = parseInt(h.substring(0, 2), 16) / 255
        const g = parseInt(h.substring(2, 4), 16) / 255
        const b = parseInt(h.substring(4, 6), 16) / 255
        if (isNaN(r) || isNaN(g) || isNaN(b))
            return v
        return Qt.rgba(r, g, b, a)
    }

    // --- readers -----------------------------------------------------------

    function refreshWall() {
        root.wall = root.parse(wallFile.text()) || ({})
    }

    function refreshPreview() {
        root.preview = root.parse(previewFile.text()) || ({})
    }

    function refreshShell() {
        const o = root.parse(shellFile.text()) || ({})
        if (typeof o.fontFamily === "string" && o.fontFamily.length > 0)
            root.fontFamily = o.fontFamily
        if (typeof o.fontSize === "number")
            root.fontSize = o.fontSize
        if (typeof o.fontScale === "number")
            root.fontScale = o.fontScale
        const r = o.qsbar ? o.qsbar.barCornerRadius : undefined
        if (typeof r === "number")
            root.cornerRadius = r
        root.named = (o.themePalette && typeof o.themePalette === "object") ? o.themePalette : null
    }

    function refreshTheme() {
        const o = root.parse(themeFile.text())
        // Absent theme.json means follow-the-wallpaper, the same default the
        // Ryoku daemon and the desktop Scheme apply.
        root.followWallpaper = (o && typeof o.followWallpaper === "boolean") ? o.followWallpaper : true
    }

    Component.onCompleted: {
        refreshWall()
        refreshPreview()
        refreshShell()
        refreshTheme()
        console.log("[palette] primary=" + (root.role("primary") || "(none)")
            + " surface=" + (root.role("surface") || "(none)")
            + " font=" + root.fontFamily + " " + root.fontPixelSize + "px"
            + " radius=" + root.cornerRadius
            + " followWallpaper=" + root.followWallpaper)
    }

    // --- watched files -----------------------------------------------------
    // rebuildConfig/fan-out is done by the Ryoku daemon; these files are read
    // only, and FileView reloads them whenever the daemon rewrites them.

    FileView {
        id: wallFile
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/ryoku/colors.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.refreshWall()
    }

    FileView {
        id: previewFile
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/dev/null") + "/ryoku-wall-preview.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.refreshPreview()
    }

    FileView {
        id: shellFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/ryoku/shell.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.refreshShell()
    }

    FileView {
        id: themeFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/ryoku/theme.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.refreshTheme()
    }
}
