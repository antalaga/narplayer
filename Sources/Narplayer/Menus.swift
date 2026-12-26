import AppKit

/// The menu bar: Narplayer, File, Edit, View, Controls, Window, Help. The player's own actions go to the
/// front player window (see PlayerWindow), which turns them off while the search field has the cursor.
@MainActor enum Menus {
    static func make()->NSMenu {
        let main=NSMenu()
        main.addItem(submenu(app()))
        main.addItem(submenu(file()))
        main.addItem(submenu(edit()))
        main.addItem(submenu(view()))
        main.addItem(submenu(controls()))
        let window=window();main.addItem(submenu(window));NSApp.windowsMenu=window
        let help=NSMenu(title:"Help")
        help.addItem(item("Narplayer Keys",#selector(AppDelegate.showShortcuts),"/"))
        main.addItem(submenu(help));NSApp.helpMenu=help
        return main
    }
    private static func app()->NSMenu {
        let menu=NSMenu(title:"Narplayer")
        menu.addItem(item("About Narplayer",#selector(AppDelegate.showAbout)))
        menu.addItem(.separator())
        menu.addItem(item("Settings…",#selector(PlayerWindow.toggleSettings(_:)),","))
        menu.addItem(item("Make Narplayer the Default Player…",#selector(AppDelegate.makeDefault)))
        menu.addItem(.separator())
        let services=NSMenuItem(title:"Services",action:nil,keyEquivalent:"");let list=NSMenu(title:"Services");services.submenu=list;NSApp.servicesMenu=list
        menu.addItem(services)
        menu.addItem(.separator())
        menu.addItem(item("Hide Narplayer",#selector(NSApplication.hide(_:)),"h"))
        menu.addItem(item("Hide Others",#selector(NSApplication.hideOtherApplications(_:)),"h",[.command,.option]))
        menu.addItem(item("Show All",#selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Quit Narplayer",#selector(NSApplication.terminate(_:)),"q"))
        return menu
    }
    private static func file()->NSMenu {
        let menu=NSMenu(title:"File")
        menu.addItem(item("Open…",#selector(AppDelegate.showOpenPanel),"o"))
        // AppKit fills this menu with recent items because it holds "Clear Menu".
        let recent=NSMenuItem(title:"Open Recent",action:nil,keyEquivalent:"")
        let recentMenu=NSMenu(title:"Open Recent")
        recentMenu.addItem(item("Clear Menu",#selector(NSDocumentController.clearRecentDocuments(_:))))
        recent.submenu=recentMenu;menu.addItem(recent)
        menu.addItem(item("Add to List…",#selector(AppDelegate.addToList),"o",[.command,.shift]))
        menu.addItem(.separator())
        menu.addItem(item("Save…",#selector(PlayerWindow.savePicture(_:)),"s"))
        menu.addItem(.separator())
        menu.addItem(item("Show in Finder",#selector(PlayerWindow.showInFinder(_:)),"r",[.command,.shift]))
        menu.addItem(item("Metadata",#selector(PlayerWindow.showInfo(_:)),"i"))
        menu.addItem(item("Move to Trash",#selector(PlayerWindow.moveToTrash(_:)),"\u{8}"))
        menu.addItem(.separator())
        menu.addItem(item("Close",#selector(NSWindow.performClose(_:)),"w"))
        return menu
    }
    /// The usual text commands, for the search field. ⌘C outside it copies the file on screen.
    private static func edit()->NSMenu {
        let menu=NSMenu(title:"Edit")
        menu.addItem(item("Undo",Selector(("undo:")),"z"))
        menu.addItem(item("Redo",Selector(("redo:")),"z",[.command,.shift]))
        menu.addItem(.separator())
        menu.addItem(item("Cut",#selector(NSText.cut(_:)),"x"))
        menu.addItem(item("Copy",#selector(NSText.copy(_:)),"c"))
        menu.addItem(item("Paste",#selector(NSText.paste(_:)),"v"))
        menu.addItem(item("Select All",#selector(NSText.selectAll(_:)),"a"))
        menu.addItem(.separator())
        menu.addItem(item("Find",#selector(PlayerWindow.findInList(_:)),"f"))
        return menu
    }
    private static func view()->NSMenu {
        let menu=NSMenu(title:"View")
        menu.addItem(item("Show Playlist",#selector(PlayerWindow.togglePlaylist(_:)),"s",[.command,.control]))
        menu.addItem(.separator())
        menu.addItem(item("Zoom In",#selector(PlayerWindow.zoomInPicture(_:)),"+"))
        menu.addItem(item("Zoom Out",#selector(PlayerWindow.zoomOutPicture(_:)),"-"))
        menu.addItem(item("Zoom to Fit",#selector(PlayerWindow.wholePicture(_:)),"0"))
        menu.addItem(.separator())
        menu.addItem(item("Rotate Left",#selector(PlayerWindow.rotateLeft(_:)),"l"))
        menu.addItem(item("Rotate Right",#selector(PlayerWindow.rotateRight(_:)),"r"))
        menu.addItem(item("Show Adjust",#selector(PlayerWindow.toggleAdjust(_:))))
        menu.addItem(.separator())
        // The colour mood of the song views. C also moves to the next one.
        let colours=NSMenuItem(title:"Song Colours",action:nil,keyEquivalent:""),list=NSMenu(title:"Song Colours")
        for mood in SongColours.allCases {
            let choice=item(mood.name,#selector(PlayerWindow.chooseSongColours(_:)));choice.tag=mood.rawValue;list.addItem(choice)
        }
        colours.submenu=list;menu.addItem(colours)
        menu.addItem(.separator())
        menu.addItem(item("Enter Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.command,.control]))
        return menu
    }
    /// Playing. Space, the arrow keys and F also work without ⌘ (see PlayerKeys).
    private static func controls()->NSMenu {
        let menu=NSMenu(title:"Controls")
        menu.addItem(item("Play",#selector(PlayerWindow.togglePlayback(_:))))
        menu.addItem(item("Next",#selector(PlayerWindow.nextItem(_:)),arrow(NSRightArrowFunctionKey)))
        menu.addItem(item("Previous",#selector(PlayerWindow.previousItem(_:)),arrow(NSLeftArrowFunctionKey)))
        menu.addItem(.separator())
        menu.addItem(item("Volume Up",#selector(PlayerWindow.volumeUp(_:)),arrow(NSUpArrowFunctionKey)))
        menu.addItem(item("Volume Down",#selector(PlayerWindow.volumeDown(_:)),arrow(NSDownArrowFunctionKey)))
        menu.addItem(item("Mute",#selector(PlayerWindow.toggleMute(_:)),arrow(NSDownArrowFunctionKey),[.command,.option]))
        menu.addItem(.separator())
        menu.addItem(item("Shuffle",#selector(PlayerWindow.toggleShuffle(_:))))
        return menu
    }
    private static func arrow(_ key:Int)->String { String(Character(UnicodeScalar(UInt16(key))!)) }
    private static func window()->NSMenu {
        let menu=NSMenu(title:"Window")
        menu.addItem(item("Minimize",#selector(NSWindow.performMiniaturize(_:)),"m"))
        menu.addItem(item("Zoom",#selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front",#selector(NSApplication.arrangeInFront(_:))))
        return menu
    }
    private static func item(_ title:String,_ action:Selector,_ key:String="",_ modifiers:NSEvent.ModifierFlags = .command)->NSMenuItem {
        let item=NSMenuItem(title:title,action:action,keyEquivalent:key);item.keyEquivalentModifierMask=modifiers;return item
    }
    private static func submenu(_ menu:NSMenu)->NSMenuItem { let item=NSMenuItem(title:menu.title,action:nil,keyEquivalent:"");item.submenu=menu;return item }
}
