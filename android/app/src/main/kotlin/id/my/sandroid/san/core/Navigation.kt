package id.my.sandroid.san.core

/** The four top-level tabs: Home, Sync (Mac Files/Copies/Notifs/Screen), Chat, and Settings. */
enum class Tab { HOME, SYNC, CHAT, SETTINGS }

/** Every screen of the app. Tabs are the roots; the rest are one level down. */
enum class Screen { HOME, CHAT, SETTINGS, HISTORY, GALLERY, WARDROBE, DIAGNOSTICS, LICENCES, SESSION, SCAN, SYNC, TRANSLATE, VPN }

/**
 * Where the user is and where Back goes. Pure, so every rule is a unit test:
 * - the bar always has Home, Sync, Chat and Settings;
 * - the bar shows on the four tab roots, and hides on every page below them and while the keyboard is open;
 * - Back goes up one level; on Home it is the system's (leave the app).
 */
object Nav {
    /** Home, Sync, Chat and Settings, always: Sync puts Mac Files & Copies one tap away. */
    fun tabs(): List<Tab> = listOf(Tab.HOME, Tab.SYNC, Tab.CHAT, Tab.SETTINGS)

    fun screenOf(tab: Tab): Screen = when (tab) {
        Tab.HOME -> Screen.HOME
        Tab.SYNC -> Screen.SYNC
        Tab.CHAT -> Screen.CHAT
        Tab.SETTINGS -> Screen.SETTINGS
    }

    /** The tab a screen belongs to, so the bar can highlight it; null for full-screen tasks. */
    fun tabOf(screen: Screen): Tab? = when (screen) {
        Screen.HOME -> Tab.HOME
        Screen.SYNC -> Tab.SYNC
        Screen.CHAT -> Tab.CHAT
        Screen.SETTINGS, Screen.HISTORY, Screen.GALLERY, Screen.WARDROBE, Screen.DIAGNOSTICS, Screen.LICENCES -> Tab.SETTINGS
        Screen.VPN -> Tab.SETTINGS
        Screen.TRANSLATE -> Tab.CHAT
        Screen.SESSION, Screen.SCAN -> null
    }

    fun barVisible(screen: Screen, keyboardOpen: Boolean): Boolean =
        !keyboardOpen && screen in setOf(Screen.HOME, Screen.SYNC, Screen.CHAT, Screen.SETTINGS)

    /** One level up, or null when Back should leave the app. */
    fun back(screen: Screen): Screen? = when (screen) {
        Screen.HOME -> null
        Screen.SYNC, Screen.CHAT, Screen.SETTINGS, Screen.SESSION, Screen.SCAN -> Screen.HOME
        Screen.HISTORY, Screen.GALLERY, Screen.WARDROBE, Screen.DIAGNOSTICS, Screen.LICENCES -> Screen.SETTINGS
        Screen.VPN -> Screen.SETTINGS
        Screen.TRANSLATE -> Screen.CHAT
    }
}
