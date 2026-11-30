import AppKit

/// The menu bar: Narplayer, File, View, Window, Help.
@MainActor enum Menus {
    static func make()->NSMenu {
        let main=NSMenu()
        main.addItem(submenu(app()))
        main.addItem(submenu(file()))
        main.addItem(submenu(view()))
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
        menu.addItem(item("Make Narplayer the Default Player…",#selector(AppDelegate.makeDefault)))
        menu.addItem(.separator())
        let services=NSMenuItem(title:"Services",action:nil,keyEquivalent:"");let list=NSMenu(title:"Services");services.submenu=list;NSApp.servicesMenu=list
        menu.addItem(services)
        menu.addItem(.separator())
        menu.addItem(item("Hide Narplayer",#selector(NSApplication.hide(_:)),"h"))
        let others=item("Hide Others",#selector(NSApplication.hideOtherApplications(_:)),"h");others.keyEquivalentModifierMask=[.command,.option];menu.addItem(others)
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
        let add=item("Add to List…",#selector(AppDelegate.addToList),"o");add.keyEquivalentModifierMask=[.command,.shift];menu.addItem(add)
        menu.addItem(.separator())
        menu.addItem(item("Close",#selector(NSWindow.performClose(_:)),"w"))
        return menu
    }
    private static func view()->NSMenu {
        let menu=NSMenu(title:"View")
        let full=item("Enter Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f");full.keyEquivalentModifierMask=[.command,.control];menu.addItem(full)
        return menu
    }
    private static func window()->NSMenu {
        let menu=NSMenu(title:"Window")
        menu.addItem(item("Minimize",#selector(NSWindow.performMiniaturize(_:)),"m"))
        menu.addItem(item("Zoom",#selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front",#selector(NSApplication.arrangeInFront(_:))))
        return menu
    }
    private static func item(_ title:String,_ action:Selector,_ key:String="")->NSMenuItem { NSMenuItem(title:title,action:action,keyEquivalent:key) }
    private static func submenu(_ menu:NSMenu)->NSMenuItem { let item=NSMenuItem(title:menu.title,action:nil,keyEquivalent:"");item.submenu=menu;return item }
}
