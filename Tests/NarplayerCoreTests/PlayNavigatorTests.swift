import XCTest
@testable import NarplayerCore

final class PlayNavigatorTests:XCTestCase {
    // 1 photo, 2 photo, 3 song, 4 video, 5 video, 6 audio, 7 photo, 8 audio
    let items:[PlayItem]=[.photo,.photo,.audio,.video,.video,.audio,.photo,.audio].enumerated().map { PlayItem(url:URL(fileURLWithPath:"/m/\($0.offset+1)"),kind:$0.element) }
    func number(_ n:PlayNavigator)->Int { (n.current ?? -1)+1 }

    func testInOrderFollowsTheListAndWraps() {
        var n=PlayNavigator(items:items)
        XCTAssertEqual(number(n),1)
        n.next();n.next();XCTAssertEqual(number(n),3)
        n.next();XCTAssertEqual(number(n),4)
        n.previous();XCTAssertEqual(number(n),3)
        for _ in 0..<5 { n.next() };XCTAssertEqual(number(n),8)
        n.next();XCTAssertEqual(number(n),1,"Repeat wraps to the start.")
        n.repeats=false;n.previous();XCTAssertEqual(number(n),1,"Without repeat ← stops at the start.")
    }

    func testWithoutRepeatTheListStopsAtItsEnds() {
        var n=PlayNavigator(items:items,repeats:false)
        XCTAssertFalse(n.hasPrevious);XCTAssertTrue(n.hasNext)
        for _ in 0..<7 { n.next() };XCTAssertEqual(number(n),8)
        XCTAssertFalse(n.hasNext);XCTAssertFalse(n.next(),"Without repeat → stops at the end.");XCTAssertEqual(number(n),8)
        XCTAssertTrue(n.hasPrevious)
        n.repeats=true;XCTAssertTrue(n.hasNext);n.next();XCTAssertEqual(number(n),1)
    }

    func testShuffleWalksBackAlongWhatWasShown() {
        // The random picks: 5, then 2, then 8, then 3.
        let picks=Picks([4,1,4,0])
        var n=PlayNavigator(items:items,shuffle:true,random:{ picks.next(below:$0) })
        let start=number(n);n.next();let second=number(n);n.next();let third=number(n)
        n.previous();XCTAssertEqual(number(n),second)
        n.previous();XCTAssertEqual(number(n),start)
        n.next();XCTAssertEqual(number(n),second,"→ follows the same path forward again.")
        n.next();XCTAssertEqual(number(n),third)
        n.next();XCTAssertFalse([start,second,third].contains(number(n)),"A new item comes only after the path ends.")
    }

    func testShuffleShowsEachItemOnceARound() {
        var n=PlayNavigator(items:items,shuffle:true)
        var shown=[number(n)]
        for _ in 0..<7 { n.next();shown.append(number(n)) }
        XCTAssertEqual(Set(shown).count,8,"\(shown)")
    }

    func testFilterSkipsTheOtherKinds() {
        var n=PlayNavigator(items:items)
        n.setFilter(.photos);var seen=[number(n)]
        for _ in 0..<3 { n.next();seen.append(number(n)) }
        XCTAssertEqual(seen,[1,2,7,1])
        n.setFilter(.audio);seen=[number(n)]
        for _ in 0..<3 { n.next();seen.append(number(n)) }
        XCTAssertEqual(seen,[3,6,8,3])
        n.setFilter(.videos);seen=[number(n)]
        for _ in 0..<2 { n.next();seen.append(number(n)) }
        XCTAssertEqual(seen,[4,5,4])
    }

    final class Picks:@unchecked Sendable {
        private var values:[Int];init(_ values:[Int]) { self.values=values }
        func next(below count:Int)->Int { values.isEmpty ? 0:min(count-1,values.removeFirst()) }
    }
    func testFiltersShowOnlyKindsThatAreThere() {
        XCTAssertEqual(PlayNavigator(items:items).filters,[.all,.photos,.audio,.videos])
        let songsAndPhotos=items.filter { $0.kind != .video }
        XCTAssertEqual(PlayNavigator(items:songsAndPhotos).filters,[.all,.photos,.audio])
        XCTAssertEqual(PlayNavigator(items:items.filter { $0.kind == .audio }).filters,[])
    }
    func testSearchIgnoresCaseAndAccentsAndNeedsEveryWord() {
        XCTAssertTrue(PlaySearch.matches("istanbul",["İstanbul – uzun dosya adı"]))
        XCTAssertTrue(PlaySearch.matches("ADI uzun",["İstanbul – uzun dosya adı"]))
        XCTAssertTrue(PlaySearch.matches("paniagua ziryab",["Eduardo Paniagua - Ziryáb","Musica Andalusi"]))
        XCTAssertFalse(PlaySearch.matches("paniagua flamenco",["Eduardo Paniagua - Ziryáb"]))
        XCTAssertTrue(PlaySearch.matches("  ",["anything"]))
        XCTAssertEqual(PlaySearch.pathFields(URL(fileURLWithPath:"/Music/Andalusi/Ibn Baya/03 Song.mp3")),["03 Song.mp3","Andalusi","Ibn Baya"])
        XCTAssertTrue(PlaySearch.matches(PlaySearch.words("istanbul"),folded:PlaySearch.fold("İstanbul – uzun dosya adı")))
    }
    func testAppendKeepsTheCurrentItemAndSkipsDuplicates() {
        var navigator=PlayNavigator(items:Array(items.prefix(3)))
        navigator.next()
        XCTAssertEqual(navigator.append([items[0],items[5],items[6]]),2)
        XCTAssertEqual(navigator.items.count,5)
        XCTAssertEqual(navigator.current,1)
        XCTAssertEqual(navigator.place.count,5)
    }
    func testPlaceIsZeroWhenTheListIsEmpty() {
        var navigator=PlayNavigator(items:Array(items.prefix(1)))
        XCTAssertTrue(navigator.remove([0]))
        XCTAssertEqual(navigator.place.index,0)
        XCTAssertEqual(navigator.place.count,0)
    }
    func testRemoveMovesToTheNextItemWhenTheCurrentOneGoes() {
        var navigator=PlayNavigator(items:items)
        navigator.jump(to:3)
        XCTAssertFalse(navigator.remove([0,1]))
        XCTAssertEqual(navigator.item,items[3])
        XCTAssertTrue(navigator.remove([1]))   // items[3] was at 1 now
        XCTAssertEqual(navigator.item,items[4])
        var atEnd=PlayNavigator(items:items)
        atEnd.jump(to:7)
        XCTAssertTrue(atEnd.remove([7]))
        XCTAssertEqual(atEnd.item,items[6])
        var filtered=PlayNavigator(items:items,filter:.videos)
        XCTAssertTrue(filtered.remove([3,4]))
        XCTAssertEqual(filtered.filter,.all)
        XCTAssertEqual(filtered.items.count,6)
        XCTAssertNotNil(filtered.item)
        var empty=PlayNavigator(items:Array(items.prefix(1)))
        XCTAssertTrue(empty.remove([0]))
        XCTAssertNil(empty.item)
    }
    func testRemovalKeepsCurrentVisitAcrossShuffleRounds() {
        var n=PlayNavigator(items:Array(items.prefix(4)),shuffle:true,random:{ _ in 0 })
        // Visits 1, 2, 3, 4, 1, 2. Go back to the second visit to 1.
        for _ in 0..<5 { XCTAssertTrue(n.next()) }
        XCTAssertTrue(n.previous())
        XCTAssertEqual(n.item,items[0])
        XCTAssertFalse(n.remove([2]))
        XCTAssertTrue(n.previous())
        XCTAssertEqual(n.item,items[3])
        XCTAssertTrue(n.next())
        XCTAssertEqual(n.item,items[0])
        XCTAssertTrue(n.next())
        XCTAssertEqual(n.item,items[1])
    }
    func testRemovalShiftsBothSidesOfShuffleHistory() {
        var n=PlayNavigator(items:items,shuffle:true,random:{ _ in 0 })
        for _ in 0..<6 { n.next() }
        for _ in 0..<3 { n.previous() }
        XCTAssertFalse(n.remove([0,2,4,6]))
        XCTAssertEqual(n.item,items[3])
        n.previous();XCTAssertEqual(n.item,items[1])
        n.next();n.next();XCTAssertEqual(n.item,items[5])
        n.next();XCTAssertEqual(n.item,items[7])
    }
    func testRemovingCurrentSongKeepsTheShuffleRound() {
        var n=PlayNavigator(items:items,shuffle:true,random:{ _ in 0 })
        n.next();n.next()
        XCTAssertTrue(n.remove([2]))
        XCTAssertEqual(n.item,items[3])
        XCTAssertTrue(n.previous())
        XCTAssertEqual(n.item,items[1])
        n.next();n.next()
        XCTAssertEqual(n.item,items[4])
    }
    func testVisibleRowsFollowFilteredEdits() {
        var n=PlayNavigator(items:Array(items.prefix(4)),filter:.audio)
        XCTAssertEqual(n.visible,[2])
        n.append(Array(items.suffix(4)))
        XCTAssertEqual(n.visible,[2,5,7])
        n.remove([0,5])
        XCTAssertEqual(n.visible,[1,5])
        n.next()
        XCTAssertEqual(n.place.index,2)
        n.remove([1,5])
        XCTAssertEqual(n.filter,.all)
        XCTAssertEqual(n.visible,[0,1,2,3])
        n.setFilter(.videos)
        XCTAssertEqual(n.visible,[1,2])
    }
    func testInsertPutsARemovedItemBack() {
        var n=PlayNavigator(items:items)
        n.jump(to:3);n.remove([1])
        XCTAssertEqual(n.item,items[3])
        XCTAssertEqual(n.insert(items[1],at:1),1)
        XCTAssertEqual(n.items,items)
        XCTAssertEqual(n.item,items[3],"The item on screen stays.")
        XCTAssertEqual(n.visible,Array(items.indices))
        XCTAssertEqual(n.insert(items[1],at:5),1,"An item in the list is not added twice.")
        XCTAssertEqual(n.items.count,items.count)
    }
    func testInsertIntoAnEmptyListAndPastTheEnd() {
        var n=PlayNavigator(items:[items[0]])
        n.remove([0]);XCTAssertNil(n.item)
        XCTAssertEqual(n.insert(items[0],at:4),0)
        XCTAssertEqual(n.item,items[0])
    }
    func testInsertKeepsTheShufflePath() {
        var n=PlayNavigator(items:items,shuffle:true,random:{ _ in 0 })
        n.next();n.next();XCTAssertEqual(n.item,items[2])
        n.remove([0]);n.insert(items[0],at:0)
        XCTAssertEqual(n.item,items[2])
        XCTAssertTrue(n.previous());XCTAssertEqual(n.item,items[1])
    }
}
