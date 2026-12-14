import XCTest
import UIKit
import Vision

final class SourceSettingsTests: XCTestCase {
  override func setUpWithError() throws {continueAfterFailure=false}
  private func waitForHittable(_ element:XCUIElement,timeout:TimeInterval)->Bool{
    let deadline=Date().addingTimeInterval(timeout)
    repeat{
      if element.exists{
        let frame=element.frame
        // RN can temporarily publish hidden tabs as {{inf, inf}, {0, 0}}.
        // Asking XCTest for hittability in that state raises a test failure
        // instead of returning false, so wait for a finite frame first.
        if !frame.isNull && !frame.isInfinite && !frame.isEmpty && frame.width>1 && frame.height>1 && element.isHittable{return true}
      }
      RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    }while Date()<deadline
    return false
  }
  private func waitForGone(_ element:XCUIElement,timeout:TimeInterval)->Bool{
    let gone=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:element)
    return XCTWaiter.wait(for:[gone],timeout:timeout) == .completed
  }
  private func hasVisibleFrame(_ element:XCUIElement,in app:XCUIApplication)->Bool{
    guard element.exists else{return false}
    let frame=element.frame
    return !frame.isNull && !frame.isInfinite && !frame.isEmpty
      && frame.width > 1 && frame.height > 1 && app.frame.intersects(frame)
  }
  private func finishPlayerDownload(_ app:XCUIApplication){
    let confirm=app.buttons["download-choice-confirm"]
    if confirm.waitForExistence(timeout:3){XCTAssertTrue(confirm.isEnabled);confirm.tap()}
    let back=app.buttons["download-submission-back"];XCTAssertTrue(back.waitForExistence(timeout:20));back.tap();XCTAssertTrue(waitForGone(back,timeout:10))
  }
  private func dismissNativeShareSheet(_ sharing:XCUIApplication,caption:XCUIElement,in app:XCUIApplication){
    let shareFrame=sharing.windows.firstMatch.frame
    XCTAssertGreaterThan(shareFrame.minY,app.frame.height*0.2)
    // Wait briefly so the iOS 27 share sheet spring transition settles before
    // accepting outside-backdrop dismissal taps.
    RunLoop.current.run(until:Date().addingTimeInterval(0.4))
    for attempt in 0..<3 {
      if !caption.exists { break }
      let closeButton=sharing.buttons.matching(NSPredicate(format:"label IN %@",["Close","关闭","Cancel","取消"])).firstMatch
      if closeButton.exists && closeButton.isHittable {
        closeButton.tap()
      } else {
        let dismiss=app.descendants(matching:.any).matching(identifier:"PopoverDismissRegion").firstMatch
        if attempt == 0 && dismiss.exists {
          dismiss.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.25)).tap()
        } else if attempt == 0 {
          let backdropY=max(80,min(shareFrame.minY-60,app.frame.height*0.25))
          app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0)).withOffset(CGVector(dx:app.frame.width*0.5,dy:backdropY)).tap()
        } else if attempt == 1 {
          let edgeY=max(80,shareFrame.minY-40)
          app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0)).withOffset(CGVector(dx:app.frame.width-22,dy:edgeY)).tap()
        } else {
          let start=app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0)).withOffset(CGVector(dx:app.frame.width*0.5,dy:shareFrame.minY+24))
          let end=app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0)).withOffset(CGVector(dx:app.frame.width*0.5,dy:app.frame.height-40))
          start.press(forDuration:0.05,thenDragTo:end)
        }
      }
      if waitForGone(caption,timeout:4) { break }
    }
    XCTAssertTrue(waitForGone(caption,timeout:10))
  }
  private func cancelPlaybackDiagnosticsShare(_ name:String){
    let host=XCUIApplication(),service=XCUIApplication(bundleIdentifier:"com.apple.SharingUIService")
    let caption=service.descendants(matching:.any).matching(identifier:"LP.CaptionBar.BottomCaption").firstMatch
    XCTAssertTrue(caption.waitForExistence(timeout:15),"The sanitized diagnostics must open the native share sheet")
    let screenshot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());screenshot.name=name;screenshot.lifetime = .keepAlways;add(screenshot)
    let tree=XCTAttachment(string:service.debugDescription+"\nHOST\n"+host.debugDescription);tree.name=name+" hierarchy";tree.lifetime = .keepAlways;add(tree)
    dismissNativeShareSheet(service,caption:caption,in:host)
  }
  private func openSettings(_ app:XCUIApplication,page:String){
    for id in ["background-sheet-close","theme-sheet-close","skins-sheet-close","mini-sheet-close","navigation-sheet-close","icons-sheet-close","typography-sheet-close","globalFont-sheet-close","lyricFont-sheet-close"]{
      let close=app.buttons[id]
      if waitForHittable(close,timeout:0.2){close.tap();_ = waitForGone(close,timeout:5)}
    }
    let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-settings").firstMatch
    let tab=rail.exists ? rail : app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15))
    if !waitForHittable(tab,timeout:1){
      // A previous test can leave the full-screen player above the tab shell.
      // Close only the actual player control, then require the shell to become
      // reachable; this preserves the page under test and does not skip a step.
      let closePlayer=app.buttons["收起播放页"].firstMatch
      if waitForHittable(closePlayer,timeout:1){closePlayer.tap()}
    }
    if waitForHittable(tab,timeout:10){
      tab.tap()
    }else{
      // iOS 27 can report a visible RN tab as unhittable after a list/connection
      // mutation. Activate its actual visible frame, then retain the stronger
      // selected-state and destination assertions below.
      XCTAssertTrue(hasVisibleFrame(tab,in:app),"Settings tab must have a visible frame after closing any presented player")
      tab.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
    }
    // A synthesized first tap can leave the tab unselected. Confirm the actual
    // selection before looking for a page; retry only this same visible control.
    func selected()->Bool{let end=Date().addingTimeInterval(2);repeat{if tab.isSelected{return true};RunLoop.current.run(until:Date().addingTimeInterval(0.1))}while Date()<end;return tab.isSelected}
    if !selected() {XCTContext.runActivity(named:"Settings tab remained unselected; repeat its visible control"){_ in XCTAssertTrue(tab.isHittable);tab.tap()}}
    XCTAssertTrue(selected(),"Settings tab must actually become selected")
    RunLoop.current.run(until:Date().addingTimeInterval(0.25))
    for _ in 0..<3 {
      if app.buttons["settings-open-appearance"].exists { break }
      let back=app.buttons["settings-back"]
      if !back.exists || !back.isHittable { break }
      back.tap()
      RunLoop.current.run(until:Date().addingTimeInterval(0.35))
    }
    var settingsPage="home"
    let sheetIDs=["background":"theme-background-sheet","theme":"theme-mode-sheet","skins":"player-style-sheet","mini":"mini-settings-sheet","navigation":"navigation-style-sheet","icons":"app-icon-sheet","globalFont":"global-font-sheet","lyricFont":"lyric-font-sheet"]
    func pageIsOpen(_ target:String)->Bool{
      let deadline=Date().addingTimeInterval(5)
      repeat{
        if app.staticTexts["settings-title-"+target].exists{return true}
        if let sheetID=sheetIDs[target]{
          let sheet=app.descendants(matching:.any).matching(identifier:sheetID).firstMatch
          let scroll=app.descendants(matching:.any).matching(identifier:target+"-sheet-scroll").firstMatch
          if sheet.exists&&scroll.exists{return true}
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
      }while Date()<deadline
      return false
    }
    func enter(_ target:String){
      let viewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-"+settingsPage).firstMatch
      let viewportReady=viewport.waitForExistence(timeout:5)
      if !viewportReady {
        let screen=XCTAttachment(screenshot:XCUIScreen.main.screenshot());screen.name="Settings navigation viewport failure";screen.lifetime = .keepAlways;add(screen)
        let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Settings navigation viewport failure accessibility";hierarchy.lifetime = .keepAlways;add(hierarchy)
      }
      XCTAssertTrue(viewportReady,"The actual settings viewport must be available before selecting its row")
      let row=app.buttons["settings-open-"+target]
      XCTAssertTrue(row.waitForExistence(timeout:10))
      // Settings preserves each page's scroll position. On returning from a
      // lower row, the next target can be above the visible viewport.
      for _ in 0..<12 {
        if row.isHittable{break};if !row.exists{break}
        let above=row.frame.midY<viewport.frame.midY
        viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25 : 0.75)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75 : 0.25)))
      }
      if !row.isHittable {
        let image=XCTAttachment(screenshot:app.screenshot());image.name="Settings row unreachable: "+target;image.lifetime = .keepAlways;add(image)
        let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Settings navigation failure hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
      }
      XCTAssertTrue(row.isHittable,"Settings row must be reachable: \(target), frame: \(row.frame)");row.tap();XCTAssertTrue(pageIsOpen(target),"Settings page or presented sheet must become active: \(target)");settingsPage=target
    }
    let appearancePages=["theme","background","skins","accent","navigation","mini","icons","globalFont","lyricFont"]
    enter(page=="typography" || page=="equalizer" ? "playback" : appearancePages.contains(page) ? "appearance" : page)
    if page=="typography" || page=="equalizer"{enter(page)}else if appearancePages.contains(page){enter(page)}
  }
  private func openNavidromeSources(_ app:XCUIApplication){
    openSettings(app,page:"sources")
    let navTab=app.descendants(matching:.any).matching(identifier:"sources-tab-navidrome").firstMatch
    if navTab.waitForExistence(timeout:5) && !navTab.isSelected {
      if navTab.isHittable { navTab.tap() } else { navTab.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap() }
    }
  }
  private func openLocalAudioFromLibrary(_ app:XCUIApplication){
    let tab=app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15));tab.tap()
    let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch
    XCTAssertTrue(local.waitForExistence(timeout:15))
    for _ in 0..<14 {
      var bottomLimit=app.frame.height-150
      let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
      if mini.exists && mini.frame.minY > 160 { bottomLimit = min(bottomLimit, mini.frame.minY-12) }
      if local.isHittable && local.frame.maxY < bottomLimit { break }
      app.swipeUp()
    }
    XCTAssertTrue(local.isHittable,"Local audio entry must scroll clear of the floating tab bar")
    let importButton=app.buttons["导入音频文件"]
    for _ in 0..<2 {
      if importButton.exists { break }
      local.tap()
      if importButton.waitForExistence(timeout:8) { break }
    }
    XCTAssertTrue(importButton.waitForExistence(timeout:10),"Local audio modal must finish presenting before file import")
    var lastFrame=CGRect.zero,stable=0
    let settled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard importButton.exists && importButton.isHittable && importButton.isEnabled else{return false}
      let frame=importButton.frame
      stable = (frame == lastFrame && !frame.isEmpty) ? stable+1 : 0
      lastFrame = frame
      return stable >= 2
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:10),.completed,"Local audio modal animation must settle before opening Files picker")
  }
  private func openPhotoLyricSource(_ app:XCUIApplication){
    // IMG_4868 has no inline diagnostic row; the source entry lives in the
    // shared lyric settings panel, which the ellipsis menu opens.
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["歌词显示设置"].firstMatch.waitForExistence(timeout:5))
    app.buttons["歌词显示设置"].firstMatch.tap()
    XCTAssertTrue(app.buttons["选择歌词来源"].firstMatch.waitForExistence(timeout:5),"Photo lyric selection must remain reachable from the lyrics settings panel")
    app.buttons["收起歌词显示设置"].firstMatch.tap()
    XCTAssertTrue(app.buttons["收起播放选项"].firstMatch.waitForExistence(timeout:5))
    app.buttons["收起播放选项"].firstMatch.tap()
  }
  private func verifyLiveSpectrumOnPlayer(_ app:XCUIApplication,timeout:TimeInterval=20,message:String="Playback must expose real native PCM spectrum"){
    let more=app.buttons["更多播放控制"].firstMatch
    XCTAssertTrue(more.waitForExistence(timeout:10),message)
    more.tap()
    let options=app.buttons["队列与播放选项"].firstMatch
    XCTAssertTrue(options.waitForExistence(timeout:5),message)
    options.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:timeout),message)
    let close=app.buttons["收起播放选项"].firstMatch
    XCTAssertTrue(close.waitForExistence(timeout:5))
    close.tap()
    XCTAssertTrue(waitForGone(close,timeout:10))
  }
  private func openClassicFullLyrics(_ app:XCUIApplication){
    let more=app.buttons["更多播放控制"].firstMatch
    XCTAssertTrue(more.waitForExistence(timeout:10))
    more.tap()
    let allLyrics=app.buttons["全部歌词"].firstMatch
    XCTAssertTrue(allLyrics.waitForExistence(timeout:5))
    allLyrics.tap()
    XCTAssertTrue(app.buttons["收起全部歌词"].waitForExistence(timeout:10))
  }
  private func selectAccountTab(_ app:XCUIApplication,platform:String){
    let tab=app.descendants(matching:.any).matching(identifier:"accounts-tab-"+platform).firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:10),"Platform account tab \(platform) must exist")
    tab.tap()
  }
  private func replaceText(_ field:XCUIElement,with value:String){
    for attempt in 0..<4 {
      // A tap can place the caret inside the URL. Backspace alone then leaves
      // its suffix intact, so move to the end before the bounded clear.
      let existing=field.value as? String ?? ""
      guard existing.count<=4096 else {
        XCTFail("Text field contents exceeded the bounded replacement budget");return
      }
      field.tap()
      if !existing.isEmpty && existing != field.placeholderValue {
        field.typeKey("a",modifierFlags:.command)
        field.typeText(XCUIKeyboardKey.delete.rawValue)
      }
      var cleared=field.value as? String ?? ""
      if !cleared.isEmpty && cleared != field.placeholderValue {
        field.typeKey(XCUIKeyboardKey.rightArrow.rawValue,modifierFlags:.command)
        field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:cleared.count+1))
        cleared=field.value as? String ?? ""
      }
      guard cleared.isEmpty || cleared==field.placeholderValue else {
        XCTFail("Text replacement must observe an empty field before retrying");return
      }
      if attempt >= 2 {
        for character in value {field.typeText(String(character))}
      } else {
        field.typeText(value)
      }
      field.typeText("\n")
      if field.value as? String == value {break}
    }
    XCTAssertEqual(field.value as? String,value)
  }
  private func selectClassicSourcePlayback(in app:XCUIApplication) {
    // Source playback assertions use the classic page's PCM and queue controls.
    // Stage/window tests persist their layout, including across app launches.
    openSettings(app,page:"skins")
    let classic=app.descendants(matching:.any).matching(identifier:"player-layout-classic").firstMatch
    XCTAssertTrue(classic.waitForExistence(timeout:5),"Classic layout option must exist in skins sheet")
    let sheetScroll=app.descendants(matching:.any).matching(identifier:"settings-scroll-skins").firstMatch
    let viewport=sheetScroll.exists ? sheetScroll : app
    for _ in 0..<12 {
      if classic.isHittable{break}
      viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.25)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.75)))
    }
    XCTAssertTrue(classic.isHittable,"Classic layout option must be hittable in skins page");classic.tap()
    let dismissed=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !app.staticTexts["settings-title-skins"].exists},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[dismissed],timeout:10),.completed,"Persist the source test's classic layout before playback")
  }
  private func dismissPasswordSuggestion(in container:XCUIElement) -> Bool {
    // iOS 27 can present this remote sheet only after the credential modal closes.
    // Match its title so unrelated alerts (including our removal confirmation) stay visible.
    let title=container.staticTexts.matching(NSPredicate(format:"label IN %@",["Save Password?","存储密码？","储存密码？","保存密码？","儲存密碼？"])).firstMatch
    guard title.exists else{return false}
    let later=container.buttons.matching(NSPredicate(format:"label IN %@",["Not Now","以后","稍后","暫時不要"])).firstMatch
    guard later.isHittable else{return false}
    let evidence=XCTAttachment(screenshot:XCUIScreen.main.screenshot());evidence.name="System password suggestion";evidence.lifetime = .keepAlways;add(evidence)
    later.tap();return true
  }
  private func waitForWebDAVControl(_ control:XCUIElement,in app:XCUIApplication) {
    let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      _=self.dismissPasswordSuggestion(in:app)
      return control.isHittable
    },object:control)
    XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:10),.completed,"WebDAV control must be reachable after dismissing the system password sheet")
  }
  private func selectLocalFixture(_ prefix:String,in app:XCUIApplication,folderName:String="Nexus UITest Fixtures"){
    // iOS 27 Files is a remote accessibility subtree. Reading `.frame` on an
    // element that the provider refreshes between `exists` and the frame query
    // raises kAXErrorInvalidUIElement and aborts the test, so navigate by
    // existence and tap the cells directly.
    let fileCell=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@",prefix)).firstMatch
    let folderCell=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@",folderName)).firstMatch
    let fileRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@ AND NOT (identifier BEGINSWITH %@)",prefix,"local-track-")).firstMatch
    // The navigation title also begins with the folder name; its Actions
    // Menu opens a context menu, not the directory (cloud failure evidence).
    let folderRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@ AND NOT (label CONTAINS[c] %@) AND NOT (label CONTAINS %@)",folderName,"Actions Menu","操作菜单")).firstMatch
    let fixtureRoot=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.browsingRoot Source: com.apple.FileProvider.LocalStorage, Title: \(folderName)")).firstMatch
    let locations=NSPredicate(format:"label IN %@",["我的iPhone","我的 iPhone","在我的 iPhone","On My iPhone"])
    func settle(){RunLoop.current.run(until:Date().addingTimeInterval(2))}
    let cancel=app.buttons.matching(NSPredicate(format:"label IN %@",["取消","Cancel","取消選取"])).firstMatch
    let browse=app.buttons.matching(NSPredicate(format:"label IN %@",["浏览","Browse","瀏覽"])).firstMatch
    // iOS 27 can present the full document manager on Recents (`com.apple.DocumentManager.RecentDocuments`)
    // without a FileProvider browsing root until Browse is tapped.
    let filesRoot=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.browsingRoot")).firstMatch
    let presented=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in browse.exists || cancel.exists || filesRoot.exists || fileCell.exists || fileRow.exists || folderCell.exists},object:nil)
    var didPresent=XCTWaiter.wait(for:[presented],timeout:20) == .completed
    if !didPresent {
      // Only re-tap when the button is still enabled (busy=false), meaning the
      // first tap never entered importFiles(); if busy=true, keep waiting for a
      // cold-starting remote FileProvider without double-presenting.
      let importRetry=app.buttons["导入音频文件"]
      if importRetry.exists && importRetry.isHittable && importRetry.isEnabled { importRetry.tap() }
      let presentedRetry=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in browse.exists || cancel.exists || filesRoot.exists || fileCell.exists || fileRow.exists || folderCell.exists},object:nil)
      didPresent=XCTWaiter.wait(for:[presentedRetry],timeout:40) == .completed
    }
    guard didPresent else{
      let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot());image.name="Files presentation unavailable";image.lifetime = .keepAlways;add(image)
      let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Files presentation hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
      XCTFail("Files picker must be presented before navigation");return
    }
    settle()
    func confirmSelection(){
      let open=app.buttons.matching(NSPredicate(format:"label IN %@",["打开","Open","開啟"])).firstMatch
      if open.waitForExistence(timeout:3){open.tap()}
    }
    for _ in 0..<18 {
      if fileCell.exists{fileCell.tap();confirmSelection();return}
      if folderCell.exists{folderCell.tap();settle();continue}
      if fileRow.exists{fileRow.tap();confirmSelection();return}
      // iOS 27 exposes the local provider title (`Nexus UITest Fixtures`)
      // even while the document manager is still on the Locations root. Move
      // into `On My iPhone` before treating that provider title as "inside".
      let phone=app.cells.matching(locations).allElementsBoundByIndex.first{$0.exists}
      if let phone{phone.tap();settle();continue}
      // Once inside, allow provider enumeration without reopening the title
      // menu or navigating back out to the location list.
      if fixtureRoot.exists{settle();continue}
      if folderRow.exists{folderRow.tap();settle();continue}
      // Files labels its back button with the previous location. Never accept
      // a Button here or navigation moves backwards instead of to On My iPhone.
      if browse.exists{browse.tap()}
      settle()
    }
    // The local FileProvider can take tens of seconds to enumerate a directory
    // that was recreated by the test harness; a re-seeded file restarts that
    // enumeration, so poll in several rounds instead of one wait. Grid view
    // defers the cell's AX element behind a hung thumbnail request, so return
    // to the list view (its toggle is named after the CURRENT mode) first.
    let fileIdCell=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","\(prefix),")).firstMatch
    let gridToggle=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.itemCollectionMenuButton.图标")).firstMatch
    if gridToggle.exists && gridToggle.isHittable{
      gridToggle.tap()
      let listMode=app.buttons.matching(NSPredicate(format:"label IN %@",["列表","List"])).firstMatch
      if listMode.waitForExistence(timeout:5){listMode.tap()}
      settle()
    }
    // The Files remote AX view can enumerate the cell in debugDescription
    // while `exists` keeps returning false for the same query (observed on
    // iOS 26.3.1 with a freshly re-seeded directory). As a last resort,
    // parse the cell's frame out of the hierarchy snapshot and tap its
    // center — the fixture directory holds exactly this one file.
    var selected=false
    for _ in 0..<4 {
      if fileCell.waitForExistence(timeout:30){fileCell.tap();selected=true;break}
      if fileIdCell.waitForExistence(timeout:10){fileIdCell.tap();selected=true;break}
      if fileRow.waitForExistence(timeout:5){fileRow.tap();selected=true;break}
      let tree=app.debugDescription
      let snapshot=XCTAttachment(string:tree);snapshot.name="Files fixture poll";snapshot.lifetime = .keepAlways;add(snapshot)
      if let range=tree.range(of:"\\{\\{([\\d.\\-]+), ([\\d.\\-]+)\\}, \\{([\\d.\\-]+), ([\\d.\\-]+)\\}\\}, identifier: '\(prefix)",options:.regularExpression){
        let frameText=String(tree[range]),expression=try! NSRegularExpression(pattern:"[-\\d.]+")
        let numbers=expression.matches(in:frameText,range:NSRange(frameText.startIndex...,in:frameText)).compactMap{match in
          Range(match.range,in:frameText).flatMap{Double(frameText[$0])}
        }
        if numbers.count>=4{
          let x=numbers[0]+numbers[2]/2,y=numbers[1]+numbers[3]/2
          app.coordinate(withNormalizedOffset:CGVector(dx:x/app.frame.width,dy:y/app.frame.height)).tap()
          selected=true;break
        }
      }
      settle()
    }
    if !selected{
      let image=XCTAttachment(screenshot:app.screenshot());image.name="Files fixture row unreachable";image.lifetime = .keepAlways;add(image)
      let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Files fixture hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
      XCTFail("The actual Files cell/row must be visible before selection")
      return
    }
    confirmSelection()
  }
  private func launchFromHomeIcon(_ app:XCUIApplication) throws {
    XCUIDevice.shared.press(.home)
    let home=XCUIApplication(bundleIdentifier:"com.apple.springboard"),icon=home.icons["音枢"].firstMatch
    // SpringBoard on iOS 27 can expose an empty AX root. Read the exact label
    // from each real screen before paging, including after an icon change.
    func visibleLabel() throws -> CGPoint? {
      guard let image=XCUIScreen.main.screenshot().image.cgImage else{return nil}
      let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate;request.recognitionLanguages=["zh-Hans","en-US"]
      try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
      guard let match=request.results?.first(where:{$0.topCandidates(1).first.map{$0.string=="音枢" && $0.confidence>=0.8} ?? false}) else{return nil}
      return CGPoint(x:match.boundingBox.midX,y:1-match.boundingBox.midY)
    }
    var label=try visibleLabel()
    for _ in 0..<4 {if icon.isHittable || label != nil{break};home.swipeLeft();label=try visibleLabel()}
    let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot());image.name="Home screen icon and exact display label";image.lifetime = .keepAlways;add(image)
    if !icon.isHittable && label == nil {
      let detail=XCTAttachment(string:"home=\(home.frame) icon=\(icon.frame) exists=\(icon.exists) hittable=\(icon.isHittable) OCR=none\n\(home.debugDescription)")
      detail.name="Home icon launch diagnostics";detail.lifetime = .keepAlways;add(detail)
      XCTFail("The actual Home screen must expose or visibly render the 音枢 icon label")
      return
    }
    if let label {home.coordinate(withNormalizedOffset:CGVector(dx:label.x,dy:label.y)).tap()}else{icon.tap()}
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch.waitForExistence(timeout:15),"The app must launch from its actual Home screen icon")
  }
  func testAppIconOnHomeScreen() throws {
    let app=XCUIApplication();app.launch();try launchFromHomeIcon(app)
  }
  func testAppIconSelectionPersistsAndRestoresPrimary() throws {
    let app=XCUIApplication(),home=XCUIApplication(bundleIdentifier:"com.apple.springboard")
    func icon(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:"app-icon-"+id).firstMatch}
    app.launch();openSettings(app,page:"icons")
    XCTAssertTrue(app.staticTexts["settings-title-icons"].waitForExistence(timeout:10))
    let ids=["primary","orange","green","blue","purple","graphite"]
    let icons=ids.map(icon)
    for icon in icons{
      XCTAssertTrue(icon.waitForExistence(timeout:10),"Every bounded icon choice must be present")
      XCTAssertGreaterThanOrEqual(icon.frame.width,44)
      XCTAssertGreaterThanOrEqual(icon.frame.height,44)
      XCTAssertEqual(icon.frame.width/icon.frame.height,0.82,accuracy:0.08,"Each icon item must retain its compact portrait proportion")
    }
    for row in 0..<2{
      let first=icons[row*3],second=icons[row*3+1],third=icons[row*3+2]
      XCTAssertGreaterThanOrEqual(second.frame.minX-first.frame.maxX,11,"The three-column choice grid must keep a real horizontal gap")
      XCTAssertGreaterThanOrEqual(third.frame.minX-second.frame.maxX,11)
      if row==0{XCTAssertGreaterThanOrEqual(icons[3].frame.minY-first.frame.maxY,13,"Icon labels must not overlap the following row")}
    }
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"app-icon-current").firstMatch.label.contains("当前"))

    func dismissSystemIconAlert(timeout:TimeInterval=5)->Bool{
      for host in [app,home]{
        let alert=host.alerts.firstMatch
        if timeout > 0 ? alert.waitForExistence(timeout:timeout) : alert.exists {
          let preferred=alert.buttons.matching(NSPredicate(format:"label IN %@",["好","OK","确定","確認"])).firstMatch
          if preferred.exists{preferred.tap()}else if alert.buttons.firstMatch.exists{alert.buttons.firstMatch.tap()}
          return true
        }
      }
      return false
    }
    func waitForSelected(_ icon:XCUIElement,timeout:TimeInterval=25)->Bool{
      let errorElement=app.descendants(matching:.any).matching(identifier:"app-icon-error").firstMatch
      let deadline=Date().addingTimeInterval(timeout)
      while Date()<deadline {
        if icon.isSelected { return true }
        if errorElement.exists { return false }
        if dismissSystemIconAlert(timeout:0) {
          RunLoop.current.run(until:Date().addingTimeInterval(0.35))
          if icon.isSelected { return true }
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.4))
      }
      return icon.isSelected
    }
    func expectSelected(_ icon:XCUIElement){
      XCTAssertTrue(waitForSelected(icon),"The native module must return the system's applied icon")
    }
    func screenshot(_ name:String){
      let attachment=XCTAttachment(screenshot:XCUIScreen.main.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)
    }
    func recordSystemFailure(_ name:String){
      let error=app.descendants(matching:.any).matching(identifier:"app-icon-error").firstMatch
      XCTAssertTrue(error.waitForExistence(timeout:10),"A failed native call must expose its error instead of selecting the requested icon")
      let attachment=XCTAttachment(string:error.label);attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)
      screenshot(name)
    }

    if !icons[0].isSelected {
      XCTAssertTrue(icons[0].isEnabled,"A restored alternate icon must be resettable from the system")
      icons[0].tap();_=dismissSystemIconAlert();expectSelected(icons[0])
    }
    icons[1].tap();_=dismissSystemIconAlert()
    if !waitForSelected(icons[1]) {
      recordSystemFailure("Simulator icon service rejected or timed out on the native completion")
      app.terminate();app.launch();openSettings(app,page:"icons")
      XCTAssertTrue(icon("orange").waitForExistence(timeout:10))
      if !waitForSelected(icon("orange")) {
#if targetEnvironment(simulator)
        throw XCTSkip("iOS Simulator LaunchServices/CoreServicesUIUpcallEmbedded returned POSIX EIO/EAGAIN or timed out without applying the alternate icon. The strict native call correctly reports failure; icon switching, restart persistence and primary restoration still require a physical iPhone or a working iOS 27 simulator.")
#else
        XCTFail("After relaunch the system must expose the icon it actually applied")
#endif
      }
    }
    screenshot("Nexus warm-orange app icon selected")
    try launchFromHomeIcon(app)

    app.terminate();app.launch();openSettings(app,page:"icons")
    XCTAssertTrue(icon("orange").waitForExistence(timeout:10))
    expectSelected(icon("orange"))

    icon("primary").tap();_=dismissSystemIconAlert()
    if !waitForSelected(icon("primary")) {
      recordSystemFailure("Simulator icon service rejected or timed out on primary-icon restoration")
      app.terminate();app.launch();openSettings(app,page:"icons")
      let orange=icon("orange")
      XCTAssertTrue(orange.waitForExistence(timeout:10))
      XCTAssertTrue(waitForSelected(orange),"The simulator must expose the icon that remains applied after restoration failure")
#if targetEnvironment(simulator)
      throw XCTSkip("iOS Simulator CoreServicesUIUpcallEmbedded cannot restore the primary icon after returning POSIX EIO/EAGAIN or timing out; the strict native call correctly reports failure. Primary restoration still requires a physical iPhone.")
#else
      XCTFail("Primary app icon restoration must succeed when the native call reports success")
#endif
    }
    try launchFromHomeIcon(app)

    app.terminate();app.launch();openSettings(app,page:"icons")
    XCTAssertTrue(icon("primary").waitForExistence(timeout:10))
    expectSelected(icon("primary"))
    screenshot("Nexus primary app icon restored after relaunch")
  }
  func testIPadWindowNavigationAndRotation() throws {
    XCTAssertEqual(UIDevice.current.userInterfaceIdiom,.pad,"Run this dedicated test on an actual iPad simulator target")
    let app=XCUIApplication();XCUIDevice.shared.orientation = .portrait;app.launch()
    defer{XCUIDevice.shared.orientation = .portrait}
    func element(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func wait(_ condition:@escaping()->Bool,_ message:String){let expectation=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in condition()},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:15),.completed,message)}
    func evidence(_ name:String){let item=XCTAttachment(screenshot:app.screenshot());item.name=name;item.lifetime = .keepAlways;add(item)}
    let expanded=element("app-layout-expanded"),searchTab=element("rail-tab-search"),libraryTab=element("rail-tab-library")
    if !expanded.waitForExistence(timeout:3){
      XCTAssertTrue(element("app-layout-compact").exists);XCTAssertTrue(element("tab-search").isHittable);evidence("iPad narrow native window uses bottom navigation")
      let system=XCUIApplication(bundleIdentifier:"com.apple.springboard"),zoom=XCUIApplication(bundleIdentifier:"com.apple.springboard").buttons["Zoom-button"]
      if !zoom.isHittable{let controls=system.buttons["window-controls:com.nexusmusic.app"];XCTAssertTrue(controls.waitForExistence(timeout:5));controls.tap()}
      let item=XCTAttachment(string:system.debugDescription);item.name="iPad system window controls";item.lifetime = .keepAlways;add(item)
      XCTAssertTrue(zoom.waitForExistence(timeout:5));zoom.tap()
    }
    XCTAssertTrue(expanded.waitForExistence(timeout:20));XCTAssertGreaterThanOrEqual(expanded.frame.width,768,"iPhone compatibility windows must not satisfy iPad layout validation")
    XCTAssertTrue(searchTab.isHittable);XCTAssertTrue(libraryTab.isHittable);XCTAssertFalse(element("tab-search").isHittable)
    evidence("iPad portrait native window and rail")
    searchTab.tap();let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:5));query.tap();for character in "Fixture iPad"{query.typeText(String(character))};query.typeText("\n");XCTAssertEqual(query.value as? String,"Fixture iPad")
    XCUIDevice.shared.orientation = .landscapeLeft
    wait({app.frame.width>app.frame.height && searchTab.isHittable},"The actual iPad window must rotate while retaining navigation")
    XCTAssertEqual(query.value as? String,"Fixture iPad");XCTAssertTrue(expanded.exists);evidence("iPad landscape search draft retained")
    libraryTab.tap();let sync=app.buttons["cloud-sync-open"]
    for _ in 0..<18{if sync.isHittable{break};app.swipeUp()};XCTAssertTrue(sync.isHittable);sync.tap()
    let close=app.buttons["收起多设备同步"];XCTAssertTrue(close.waitForExistence(timeout:5));XCTAssertTrue(close.isHittable)
    XCUIDevice.shared.orientation = .portrait
    wait({app.frame.height>app.frame.width && close.isHittable},"A presented modal must rotate with the iPad window")
    evidence("iPad modal portrait after rotation");close.tap();XCTAssertTrue(libraryTab.isHittable)
    element("rail-tab-discover").tap();XCTAssertTrue(element("discovery-content").waitForExistence(timeout:10))
    let discovery=element("discovery-content");XCTAssertGreaterThan(discovery.frame.minX,libraryTab.frame.maxX)
    XCTAssertLessThanOrEqual(discovery.frame.maxX,app.frame.maxX+1);evidence("iPad discovery constrained to content column")
  }
  func testGroupedSettingsNavigationAndDrafts() throws {
    let app=XCUIApplication();app.launch()
    openSettings(app,page:"sources")
    func reveal(_ element:XCUIElement){for _ in 0..<24 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))};XCTAssertTrue(element.isHittable)}
    func evidence(_ name:String){let item=XCTAttachment(screenshot:app.screenshot());item.name=name;item.lifetime = .keepAlways;add(item)}
    let source=app.textFields["音源订阅地址"];reveal(source);source.tap();for character in "https://example.invalid/draft.js"{source.typeText(String(character))};source.typeText("\n")
    XCTAssertEqual(source.value as? String,"https://example.invalid/draft.js");let previousY=source.frame.midY
    XCTAssertTrue(app.buttons["settings-back"].isHittable,"Back must stay above the scroll content")
    app.buttons["settings-back"].tap();XCTAssertFalse(source.exists,"Hidden settings must leave the accessibility tree")
    XCTAssertTrue(app.staticTexts["settings-title-home"].exists);evidence("Grouped mobile settings home")
    XCTAssertFalse(app.buttons["settings-open-equalizer"].exists,"EQ belongs to playback settings, with its retained independent page")
    let group=app.descendants(matching:.any).matching(identifier:"settings-category-group").firstMatch
    XCTAssertTrue(group.exists)
    let categoryRows=["playback","appearance","downloads","storage"].map{app.buttons["settings-open-"+$0]}
    for (index,row) in categoryRows.enumerated(){XCTAssertTrue(row.exists);if index>0{XCTAssertGreaterThan(row.frame.minY,categoryRows[index-1].frame.minY)}}
    let sources=app.buttons["settings-open-sources"];reveal(sources);sources.tap()
    XCTAssertTrue(source.isHittable);XCTAssertEqual(source.value as? String,"https://example.invalid/draft.js");XCTAssertEqual(source.frame.midY,previousY,accuracy:2,"Back must restore the original scroll position")
    openSettings(app,page:"equalizer")
    let name=app.textFields["eq-preset-name"];reveal(name);name.tap();for character in "Retained draft"{name.typeText(String(character))};name.typeText("\n")
    openSettings(app,page:"appearance");XCTAssertFalse(name.exists)
    let fontEntry=app.buttons["settings-open-globalFont"];reveal(fontEntry);fontEntry.tap()
    XCTAssertTrue(app.staticTexts["settings-title-globalFont"].exists);XCTAssertTrue(app.buttons["font-import"].isHittable)
    app.buttons["settings-back"].tap();XCTAssertTrue(app.staticTexts["settings-title-appearance"].exists)
    openSettings(app,page:"equalizer");XCTAssertEqual(name.value as? String,"Retained draft");XCTAssertTrue(name.isHittable);evidence("Settings draft and scroll retained")
    XCTAssertEqual(app.buttons["settings-back"].label,"返回播放与歌词")
    app.buttons["settings-back"].tap();XCTAssertTrue(app.staticTexts["settings-title-playback"].exists)
    openSettings(app,page:"theme")
    XCTAssertTrue(app.staticTexts["settings-title-theme"].exists)
    XCTAssertFalse(app.buttons["settings-open-background"].exists,"The underlying category must leave the accessibility tree while its subpage is open")
    evidence("Theme mode independent page")
    app.buttons["settings-back"].tap()
    XCTAssertTrue(app.staticTexts["settings-title-appearance"].waitForExistence(timeout:5),"Returning from theme must preserve its category")
    openSettings(app,page:"appearance");app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch.tap()
    XCTAssertTrue(app.staticTexts["settings-title-home"].waitForExistence(timeout:5),"Selecting the active settings tab must return to the settings root")
    openSettings(app,page:"downloads");XCTAssertFalse(name.exists)
    let taskEntry=app.buttons["settings-open-downloadTasks"];reveal(taskEntry);taskEntry.tap()
    XCTAssertTrue(app.staticTexts["settings-title-downloadTasks"].waitForExistence(timeout:5));XCTAssertTrue(app.staticTexts["offline-section-pending"].exists)
    app.buttons["settings-back"].tap();XCTAssertTrue(app.staticTexts["settings-title-downloads"].exists);XCTAssertFalse(app.staticTexts["offline-section-pending"].exists)
    openSettings(app,page:"storage");XCTAssertFalse(name.exists);XCTAssertFalse(app.buttons["offline-pause-all"].exists)
    let backup=app.buttons["cloud-backup-open"];reveal(backup);backup.tap();XCTAssertTrue(app.buttons["收起云备份"].waitForExistence(timeout:5));app.buttons["收起云备份"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let sourceLink=app.buttons["音乐来源"];reveal(sourceLink);sourceLink.tap()
    XCTAssertTrue(app.staticTexts["settings-title-sources"].waitForExistence(timeout:5));XCTAssertEqual(app.buttons["settings-back"].label,"返回音乐库")
    app.buttons["settings-back"].tap();XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.isSelected)
    app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch.tap()
    XCTAssertTrue(app.staticTexts["settings-title-home"].waitForExistence(timeout:5),"Selecting the settings tab must return to the settings root")
  }
  func testSystemAudioOutputRouteControl() throws {
    let app=XCUIApplication();app.launch()
    func revealRoute(){
      openSettings(app,page:"playback")
      let viewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-playback").firstMatch
      XCTAssertTrue(viewport.waitForExistence(timeout:10))
      let route=app.buttons["audio-output-route-picker"]
      XCTAssertTrue(route.waitForExistence(timeout:10),"The native AVRoutePickerView must be exposed as a button")
      for _ in 0..<24 {
        let frame=route.frame,window=viewport.frame
        if route.isHittable && frame.minY>=window.minY+8 && frame.maxY<=window.maxY-8 {break}
        let above=route.exists && frame.midY<window.midY
        viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25)))
      }
      let frame=route.frame,window=viewport.frame
      XCTAssertTrue(route.isHittable,"The system route control must be reachable in the normal playback settings viewport")
      XCTAssertTrue(window.contains(frame),"The full route-picker hit target must be visible without clipping")
      XCTAssertGreaterThanOrEqual(frame.width,44)
      XCTAssertGreaterThanOrEqual(frame.height,44)
      XCTAssertEqual(route.label,"选择音频输出")
      XCTAssertTrue(app.staticTexts["系统音频输出"].exists)
      XCTAssertTrue(app.staticTexts["AirPlay、蓝牙和耳机设备由 iOS 提供。"].exists)
    }
    revealRoute()
    let initial=XCTAttachment(screenshot:app.screenshot());initial.name="System AV route picker in normal playback settings";initial.lifetime = .keepAlways;add(initial)
    XCUIDevice.shared.press(.home);app.activate();revealRoute()
    let restored=XCTAttachment(screenshot:app.screenshot());restored.name="System AV route picker restored after foreground";restored.lifetime = .keepAlways;add(restored)
    app.terminate();app.launch();revealRoute()
    let relaunched=XCTAttachment(screenshot:app.screenshot());relaunched.name="System AV route picker reachable after relaunch";relaunched.lifetime = .keepAlways;add(relaunched)
  }
  func testSystemAndAppVolumeControlsPreservePlayback() throws {
    let app=XCUIApplication();app.launch()
    func screen(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reveal(_ element:XCUIElement,in viewport:XCUIElement){
      XCTAssertTrue(viewport.waitForExistence(timeout:10))
      for _ in 0..<24 {
        if element.exists && element.isHittable && viewport.frame.insetBy(dx:0,dy:8).contains(element.frame){break}
        let above=element.exists && element.frame.midY<viewport.frame.midY
        viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25)))
      }
      XCTAssertTrue(element.exists && element.isHittable)
    }
    func type(_ field:XCUIElement,_ value:String){
      XCTAssertTrue(field.waitForExistence(timeout:10));field.tap()
      if let old=field.value as? String,!old.isEmpty,!old.contains("服务器"),!old.contains("用户名"){
        field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count))
      }
      for character in value{field.typeText(String(character))};field.typeText("\n")
    }
    func volumeControls() -> (XCUIElement,XCUIElement){
      openSettings(app,page:"playback")
      let viewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-playback").firstMatch
      let appVolume=app.descendants(matching:.any).matching(identifier:"app-volume").firstMatch
      let deviceVolume=app.descendants(matching:.any).matching(identifier:"device-volume-slider").firstMatch
      let hierarchy=XCTAttachment(string:app.debugDescription)
      hierarchy.name="Playback settings accessibility hierarchy"
      hierarchy.lifetime = .keepAlways
      add(hierarchy)
      reveal(deviceVolume,in:viewport);reveal(appVolume,in:viewport)
      XCTAssertEqual(deviceVolume.label,"设备音量")
      XCTAssertTrue((deviceVolume.value as? String)?.isEmpty == false,"Apple volume slider must expose its current accessible value")
#if targetEnvironment(simulator)
      XCTAssertEqual(deviceVolume.value as? String,"此环境不提供系统音量滑块","The simulator must not expose a mirrored system-volume value")
#else
      XCTAssertNotEqual(deviceVolume.value as? String,"此环境不提供系统音量滑块")
#endif
      XCTAssertGreaterThanOrEqual(deviceVolume.frame.width,44)
      XCTAssertGreaterThanOrEqual(deviceVolume.frame.height,44)
      XCTAssertTrue(app.staticTexts["设备音量"].exists)
      XCTAssertTrue(app.staticTexts["系统输出"].exists)
      XCTAssertTrue(app.staticTexts["只调整音枢播放器的相对音量，不修改系统输出音量。"].exists)
      return (appVolume,deviceVolume)
    }

    openNavidromeSources(app)
    let existing=app.buttons["移除连接：fixture-user"]
    if existing.exists {
      for _ in 0..<24 {if existing.isHittable{break};app.swipeUp()}
      XCTAssertTrue(existing.isHittable);existing.tap();app.alerts.buttons["移除"].tap()
    }
    type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439")
    type(app.textFields["Navidrome用户名"],"fixture-user")
    type(app.secureTextFields["Navidrome密码"],"fixture-password")
    app.buttons["验证并保存连接"].tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch
    XCTAssertTrue(account.waitForExistence(timeout:10));account.tap()
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:15));album.tap()
    let playAll=app.buttons["播放全部"];XCTAssertTrue(playAll.waitForExistence(timeout:10));playAll.tap()
    let openPlayer=app.buttons["打开播放页"];XCTAssertTrue(openPlayer.waitForExistence(timeout:10));openPlayer.tap()
    verifyLiveSpectrumOnPlayer(app,timeout:15,message:"The volume scenario needs a real decoded fixture stream")
    let pause=app.buttons["暂停"].firstMatch;XCTAssertTrue(pause.waitForExistence(timeout:10));pause.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:5))
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    let pausedClock=progress.value as? String
    XCTAssertNotNil(pausedClock)
    app.buttons["更多播放控制"].tap()
    let queueEntry=app.buttons["队列与播放选项"];XCTAssertTrue(queueEntry.waitForExistence(timeout:5))
    XCTAssertEqual(queueEntry.value as? String,"1 首")
    app.buttons["收起播放选项"].tap();app.buttons["收起播放页"].tap()

    var controls=volumeControls()
    let initial=XCTAttachment(screenshot:app.screenshot());initial.name="Separate App and system output volume controls";initial.lifetime = .keepAlways;add(initial)
    controls.0.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.5)).press(forDuration:0.05,thenDragTo:controls.0.coordinate(withNormalizedOffset:CGVector(dx:0.3,dy:0.5)))
    XCTAssertEqual(app.staticTexts["app-volume-value"].label,"30%")
    // Direct manipulation proves the native control is tappable. Physical
    // speaker/headset volume remains a device-only assertion.
    controls.1.coordinate(withNormalizedOffset:CGVector(dx:0.35,dy:0.5)).tap()
    screen("Device volume slider after direct input")
    XCUIDevice.shared.press(.home);app.activate();controls=volumeControls()
    XCTAssertEqual(app.staticTexts["app-volume-value"].label,"30%")
    app.terminate();app.launch();controls=volumeControls()
    XCTAssertEqual(app.staticTexts["app-volume-value"].label,"30%","App-relative volume must persist separately from system volume")
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let reopened=app.buttons["打开播放页"];XCTAssertTrue(reopened.waitForExistence(timeout:10));reopened.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10),"Volume changes must preserve paused intent")
    XCTAssertEqual(progress.value as? String,pausedClock,"Volume changes must preserve the paused timeline")
    app.buttons["更多播放控制"].tap()
    let restoredQueue=app.buttons["队列与播放选项"]
    XCTAssertTrue(restoredQueue.waitForExistence(timeout:5))
    XCTAssertEqual(restoredQueue.value as? String,"1 首","Volume changes must preserve the authoritative queue")
    app.buttons["收起播放选项"].tap();app.buttons["收起播放页"].tap()

    openSettings(app,page:"playback")
    let viewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-playback").firstMatch
    let appVolume=app.descendants(matching:.any).matching(identifier:"app-volume").firstMatch
    reveal(appVolume,in:viewport)
    appVolume.coordinate(withNormalizedOffset:CGVector(dx:0.3,dy:0.5)).press(forDuration:0.05,thenDragTo:appVolume.coordinate(withNormalizedOffset:CGVector(dx:0.995,dy:0.5)))
    XCTAssertEqual(app.staticTexts["app-volume-value"].label,"100%")
    openNavidromeSources(app)
    let cleanup=app.buttons["移除连接：fixture-user"];XCTAssertTrue(cleanup.waitForExistence(timeout:10))
    for _ in 0..<24 {if cleanup.isHittable{break};app.swipeUp()}
    XCTAssertTrue(cleanup.isHittable);cleanup.tap();app.alerts.buttons["移除"].tap()
  }
  func testDownloadSettingsAndOfflinePlayback() throws {
    let app=XCUIApplication();app.launch()
    func reveal(_ element:XCUIElement){
      func visible()->Bool{guard element.exists else{return false};let frame=element.frame;return frame.width>0 && frame.height>0 && app.frame.insetBy(dx:4,dy:44).contains(frame) && element.isHittable}
      for _ in 0..<32 {if visible(){break};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      if !visible(){let capture=XCTAttachment(screenshot:app.screenshot());capture.name="Offline control not fully visible: "+element.identifier;capture.lifetime = .keepAlways;add(capture);let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.lifetime = .keepAlways;add(hierarchy)}
      XCTAssertTrue(visible(),"Offline control must be fully visible and hittable: \(element.identifier)")
    }
    func type(_ field:XCUIElement,_ value:String){reveal(field);field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")}
    func control(_ block:Bool?=nil,pauseWindow:Bool?=nil) throws -> [String:Int] {
      var query:[String]=[]
      if let block {query.append("block=\(block ? 1 : 0)")}
      if let pauseWindow {query.append("pauseWindow=\(pauseWindow ? 1 : 0)")}
      let done=expectation(description:"Read isolated fixture counters"),path="http://127.0.0.1:18439/offline-fixture-control"+(query.isEmpty ? "" : "?"+query.joined(separator:"&"))
      var result:[String:Int]?,failure:Error?
      URLSession.shared.dataTask(with:URL(string:path)!){data,_,error in
        failure=error;if let data {result=(try? JSONSerialization.jsonObject(with:data)) as? [String:Int]};done.fulfill()
      }.resume();wait(for:[done],timeout:10)
      if let failure{throw failure};return try XCTUnwrap(result)
    }
    _=try control(false)
    defer{_=try? control(false)}
    openSettings(app,page:"skins");let classic=app.descendants(matching:.any).matching(identifier:"player-layout-classic").firstMatch;reveal(classic);classic.tap()
    let skinDismissed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.staticTexts["settings-title-skins"]);XCTAssertEqual(XCTWaiter.wait(for:[skinDismissed],timeout:10),.completed,"Skin selection must finish dismissing its page before navigating to downloads")
    // A failed prior run can leave this synthetic fixture saved. Remove only
    // that record through the actual UI so retries cannot reuse its bytes.
    openSettings(app,page:"downloads");let initialTasks=app.buttons["settings-open-downloadTasks"];reveal(initialTasks);initialTasks.tap()
    // iOS may flatten row children into siblings. Match the action's meaningful
    // VoiceOver label instead of assuming an accessibility parent relationship.
    let fixtureRemoval=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label IN %@","offline-remove-",["删除离线文件：Synthetic tone · Fixture artist","移除记录：Synthetic tone · Fixture artist","取消任务：Synthetic tone · Fixture artist"])).firstMatch
    if fixtureRemoval.exists {
      reveal(fixtureRemoval);fixtureRemoval.tap();app.alerts.buttons["删除"].tap()
      let removed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:fixtureRemoval);XCTAssertEqual(XCTWaiter.wait(for:[removed],timeout:10),.completed)
    }
    openNavidromeSources(app)
    type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439");type(app.textFields["Navidrome用户名"],"fixture-user");type(app.secureTextFields["Navidrome密码"],"fixture-password")
    app.buttons["验证并保存连接"].tap();XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch;XCTAssertTrue(account.waitForExistence(timeout:10));reveal(account);account.tap()
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch;XCTAssertTrue(album.waitForExistence(timeout:15));album.tap();app.buttons["播放全部"].tap()
    let mini=app.buttons["打开播放页"];XCTAssertTrue(mini.waitForExistence(timeout:10));mini.tap()
    app.buttons["更多播放控制"].tap();XCTAssertTrue(app.buttons["队列与播放选项"].waitForExistence(timeout:5));app.buttons["队列与播放选项"].tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:15));let save=app.buttons["保存离线"];reveal(save);_=try control(pauseWindow:true);save.tap();finishPlayerDownload(app)
    let closeOpt1=app.buttons["收起播放选项"].firstMatch;XCTAssertTrue(closeOpt1.waitForExistence(timeout:5));closeOpt1.tap();XCTAssertTrue(waitForGone(closeOpt1,timeout:10))
    let pause=app.buttons["暂停"].firstMatch;reveal(pause);pause.tap();let close=app.buttons["收起播放页"];reveal(close);close.tap()
    openSettings(app,page:"downloads")
    let limit=app.descendants(matching:.any).matching(identifier:"offline-limit-1024").firstMatch;reveal(limit);limit.tap()
    let tasks=app.buttons["settings-open-downloadTasks"];reveal(tasks);tasks.tap()
    XCTAssertTrue(app.staticTexts["settings-title-downloadTasks"].waitForExistence(timeout:5));XCTAssertTrue(app.staticTexts["offline-section-pending"].exists)
    let activePause=app.buttons["暂停下载"];XCTAssertTrue(activePause.waitForExistence(timeout:15),"A real native download must be active before process termination")
    let heldAt=Date().addingTimeInterval(20);var heldBeforeTermination=false
    repeat {
      if ((try? control())?["heldFull"] ?? 0) >= 1 {heldBeforeTermination=true;break}
      RunLoop.current.run(until:Date().addingTimeInterval(1))
    } while Date()<heldAt
    XCTAssertTrue(heldBeforeTermination,"The fixture must hold a progressing partial response before process termination")
    let active=XCTAttachment(screenshot:app.screenshot());active.name="Real background URLSession active before process termination";active.lifetime = .keepAlways;add(active)
    // Kill the UI/JS owner while the HTTP response is held. Releasing the
    // response from the test runner then proves that the native background
    // URLSession, rather than the foreground polling loop, completes the file.
    app.terminate();_=try control(pauseWindow:false)
    let finishedAt=Date().addingTimeInterval(90);var finished=false
    repeat {
      if ((try? control())?["fullFinished"] ?? 0) >= 1 {finished=true;break}
      RunLoop.current.run(until:Date().addingTimeInterval(2))
    } while Date()<finishedAt
    XCTAssertTrue(finished,"The real HTTP response must finish while the app process is terminated")
    app.launch();openSettings(app,page:"downloads");reveal(tasks);tasks.tap()
    let backgroundSaved=app.buttons["播放离线文件"];XCTAssertTrue(backgroundSaved.waitForExistence(timeout:90),"The relaunched app must adopt the completed native background file and verify its digest")
    let completed=XCTAttachment(screenshot:app.screenshot());completed.name="Native background download adopted after process termination";completed.lifetime = .keepAlways;add(completed)
    let backgroundRemove=app.buttons["删除离线文件：Synthetic tone · Fixture artist"];reveal(backgroundRemove);backgroundRemove.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(app.staticTexts["暂无已下载音频"].waitForExistence(timeout:15))

    // Repeat through the public UI to prove the independent explicit-pause
    // and conditional-Range paths still work after terminated-process adoption.
    openSettings(app,page:"downloads");app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    XCTAssertTrue(account.waitForExistence(timeout:10));reveal(account);account.tap();XCTAssertTrue(album.waitForExistence(timeout:15));album.tap();app.buttons["播放全部"].tap();XCTAssertTrue(mini.waitForExistence(timeout:10));mini.tap()
    app.buttons["更多播放控制"].tap();XCTAssertTrue(app.buttons["队列与播放选项"].waitForExistence(timeout:5));app.buttons["队列与播放选项"].tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:15))
    reveal(save);_=try control(pauseWindow:true);save.tap();finishPlayerDownload(app)
    let closeOpt2=app.buttons["收起播放选项"].firstMatch;XCTAssertTrue(closeOpt2.waitForExistence(timeout:5));closeOpt2.tap();XCTAssertTrue(waitForGone(closeOpt2,timeout:10))
    reveal(pause);pause.tap();reveal(close);close.tap();openSettings(app,page:"downloads");reveal(tasks);tasks.tap()
    let pauseDownload=app.buttons["暂停下载"];XCTAssertTrue(pauseDownload.waitForExistence(timeout:10));reveal(pauseDownload);pauseDownload.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已暂停 · ")).firstMatch.waitForExistence(timeout:15))
    let held=try control();XCTAssertGreaterThanOrEqual(held["heldFull"] ?? 0,1,"The server must hold a real partial download before pause")
    let paused=XCTAttachment(screenshot:app.screenshot());paused.name="Download task paused with partial file";paused.lifetime = .keepAlways;add(paused)
    app.terminate();app.launch();openSettings(app,page:"downloads")
    let capacity=app.staticTexts["offline-capacity-summary"];XCTAssertTrue(capacity.waitForExistence(timeout:10));XCTAssertTrue(capacity.label.hasSuffix(" / 1024 MB"), "Download capacity must persist after restart")
    reveal(tasks);tasks.tap();XCTAssertTrue(app.buttons["继续下载"].waitForExistence(timeout:10),"Explicit pause must survive process restart")
    _=try control(pauseWindow:false)
    app.buttons["全部继续"].tap()
    let playSaved=app.buttons["播放离线文件"];XCTAssertTrue(playSaved.waitForExistence(timeout:70));reveal(playSaved)
    let counters=try control();XCTAssertGreaterThanOrEqual(counters["full"] ?? 0,1);XCTAssertGreaterThanOrEqual(counters["resumed"] ?? 0,1,"Resume must issue an actual conditional Range request")
    let resumedCompleted=XCTAttachment(screenshot:app.screenshot());resumedCompleted.name="Completed offline file after conditional Range resume";resumedCompleted.lifetime = .keepAlways;add(resumedCompleted)
    _=try control(true);app.terminate();app.launch()
    openSettings(app,page:"storage");let clear=app.buttons["清理临时音频、封面和歌词缓存"];reveal(clear);clear.tap();let clearAlert=app.alerts["清理临时缓存？"];XCTAssertTrue(clearAlert.waitForExistence(timeout:5));clearAlert.buttons["清理"].tap()
    XCTAssertTrue(app.staticTexts["0.0 MB · 0 个完整文件"].waitForExistence(timeout:10),"Temporary cache must be empty before proving offline playback")
    openSettings(app,page:"downloads");reveal(tasks);tasks.tap();XCTAssertTrue(playSaved.waitForExistence(timeout:10));reveal(playSaved)
    let before=try control();playSaved.tap();XCTAssertTrue(mini.waitForExistence(timeout:10));mini.tap();verifyLiveSpectrumOnPlayer(app,timeout:15)
    let after=try control();XCTAssertEqual(before["streams"],after["streams"],"Saved playback must not request the blocked server");XCTAssertEqual(after["blocked"],0)
    let savedPause=app.buttons["暂停"].firstMatch;reveal(savedPause);savedPause.tap();reveal(close);close.tap()
    openSettings(app,page:"downloads");reveal(tasks);tasks.tap();let remove=app.buttons["删除离线文件：Synthetic tone · Fixture artist"];reveal(remove);remove.tap();app.alerts.buttons["保留"].tap();XCTAssertTrue(playSaved.exists,"Cancelling removal must retain the completed file")
    remove.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(app.staticTexts["暂无已下载音频"].waitForExistence(timeout:10))
    let empty=XCTAttachment(screenshot:app.screenshot());empty.name="Download tasks and completed files empty after confirmed removal";empty.lifetime = .keepAlways;add(empty)
    app.buttons["settings-back"].tap();XCTAssertTrue(app.staticTexts["settings-title-downloads"].exists);XCTAssertFalse(app.staticTexts["offline-section-pending"].exists,"Hidden task page must leave accessibility tree")
    openNavidromeSources(app);let removeAccount=app.buttons["移除连接：fixture-user"];reveal(removeAccount);removeAccount.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10))
  }
  func testCrossPlatformLyrics() throws {
    try verifyCrossPlatformLyrics(sequentialTTML:false)
  }
  func testSequentialTTMLLyrics() throws {
    try verifyCrossPlatformLyrics(sequentialTTML:true)
  }
  func testAMLLProfileLyrics() throws {
    try verifyCrossPlatformLyrics(sequentialTTML:true,absoluteTTML:true)
  }
  func testAMLLProfileLyricsAtAccessibilityXXXL() throws {
    try verifyCrossPlatformLyrics(sequentialTTML:true,absoluteTTML:true,largeText:true)
  }
  private func verifyCrossPlatformLyrics(sequentialTTML:Bool,absoluteTTML:Bool=false,largeText:Bool=false) throws {
    let firstSeek=absoluteTTML ? "0:10 / 2:00":"0:00 / 2:00"
    let app=XCUIApplication()
    if largeText {app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]}
    app.launch()
    func reach(_ element:XCUIElement,up:Bool=true,viewportID:String?=nil,fullyVisible:Bool=false){
      for _ in 0..<24 {
        let viewport=viewportID.map{app.descendants(matching:.any).matching(identifier:$0).firstMatch}
          ?? app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","settings-viewport-")).firstMatch
        let surface=viewport.exists && viewport.frame.width>44 && viewport.frame.height>100 ? viewport : app
        if element.exists && element.isHittable && (!fullyVisible || surface.frame.insetBy(dx:0,dy:8).contains(element.frame)){return}
        let above=element.exists && element.frame.midY<surface.frame.midY
        let swipeUp=element.exists ? !above : up
        let start=surface.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:swipeUp ? 0.75 : 0.25))
        let end=surface.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:swipeUp ? 0.25 : 0.75))
        start.press(forDuration:0.05,thenDragTo:end)
      }
      XCTAssertFalse(fullyVisible,"Could not bring the complete control inside its scroll viewport")
      XCTAssertTrue(element.isHittable)
    }
    // The preceding core tests intentionally leave the persisted player skin
    // unchanged. Establish a modern layout here so this test exercises the
    // modern player actions instead of depending on test order or simulator
    // data from an earlier run.
    openSettings(app,page:"skins")
    let waveSkin=app.descendants(matching:.any).matching(identifier:"player-layout-wave").firstMatch
    reach(waveSkin)
    XCTAssertTrue((waveSkin.value as? String)?.contains("实时音频频谱环") == true)
    waveSkin.tap()
    XCTAssertTrue(waitForGone(app.staticTexts["settings-title-skins"],timeout:10),"Wave selection must finish dismissing before source navigation")
    openSettings(app,page:"sources")
    let source=app.textFields["音源订阅地址"];reach(source);source.tap();for character in "http://127.0.0.1:18439/matching-source.js"{source.typeText(String(character))};source.typeText("\n");app.buttons["从地址导入"].tap()
    let enable=app.buttons["启用音源：Nexus Matching Fixture"],enabled=app.buttons["停用音源：Nexus Matching Fixture"]
    for _ in 0..<5{if enable.isHittable||enabled.isHittable{break};app.swipeUp()};if enable.exists{enable.tap()}else{XCTAssertTrue(enabled.isHittable)}
    XCTAssertTrue(app.staticTexts["已启用"].firstMatch.waitForExistence(timeout:20))
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];reach(query,viewportID:"search-viewport");app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap();query.tap()
    for character in "Synthetic match tone"{query.typeText(String(character))}
    expectation(for:NSPredicate(format:"value == %@","Synthetic match tone"),evaluatedWith:query);waitForExpectations(timeout:5)
    query.typeText("\n")
    XCTAssertEqual(query.value as? String,"Synthetic match tone","The submitted query must remain complete")
    if !largeText {
      let searchSongs=app.buttons["run-online-search"];reach(searchSongs);searchSongs.tap()
    } else {
      // The keyboard's Search key already ran the same submit handler. At
      // Accessibility XXXL the duplicate button sits below the keyboard and
      // cannot be treated as an independent reachable step.
      XCTAssertTrue(app.buttons["search-track-wy-0"].waitForExistence(timeout:15),"Search keyboard submission must produce the fixture result")
    }
    let first=app.buttons["search-track-wy-0"];for _ in 0..<8{if first.waitForExistence(timeout:2){break};app.swipeUp()};XCTAssertTrue(first.exists);reach(first,viewportID:"search-viewport");first.tap()
    let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout:10));mini.swipeUp()
    let closeAfterSwipe=app.buttons["收起播放页"];XCTAssertTrue(closeAfterSwipe.waitForExistence(timeout:10),"Swiping up on the mini player must open the player")
    let handle=app.descendants(matching:.any).matching(identifier:"player-drag-handle").firstMatch
    XCTAssertTrue(handle.waitForExistence(timeout:5));handle.swipeDown()
    XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:10),"Swiping down from the player handle must dismiss the player")
    app.buttons["打开播放页"].tap()
    XCTAssertTrue(app.staticTexts["Synthetic match tone"].waitForExistence(timeout:30));XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:15))
    let waveSpectrum=app.descendants(matching:.any).matching(identifier:"wave-spectrum-bars").firstMatch
    XCTAssertTrue(waveSpectrum.waitForExistence(timeout:15),"Playing wave layout must receive real native FFT bands")
    let modernFavorite=app.buttons["收藏歌曲"].firstMatch
    XCTAssertTrue(modernFavorite.waitForExistence(timeout:10))
    // A rerun can retain the library fixture. Normalize that state before
    // checking the original-track favorite transition.
    if (modernFavorite.value as? String) == "已收藏" {
      modernFavorite.tap()
      expectation(for:NSPredicate(format:"value == %@","未收藏"),evaluatedWith:modernFavorite);waitForExpectations(timeout:5)
    }
    XCTAssertEqual(modernFavorite.value as? String,"未收藏")
    modernFavorite.tap(); expectation(for:NSPredicate(format:"value == %@","已收藏"),evaluatedWith:modernFavorite);waitForExpectations(timeout:5)
    app.buttons["更多播放控制"].tap(); XCTAssertTrue(app.buttons["队列与播放选项"].waitForExistence(timeout:5)); app.buttons["收起播放选项"].tap()
    let pause=app.buttons["暂停"].firstMatch;reach(pause);pause.tap()
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:waveSpectrum);waitForExpectations(timeout:5)
    // Full lyric expansion is exposed by the classic detail renderer. Keep
    // the modern skin assertions above, then use the renderer that owns this
    // existing lyrics/settings workflow.
    app.buttons["更多播放控制"].tap(); app.buttons["播放界面样式"].tap()
    app.descendants(matching:.any).matching(identifier:"play-skin-classic").firstMatch.tap()
    let classicFav=app.buttons["收藏歌曲"].firstMatch
    XCTAssertTrue(classicFav.waitForExistence(timeout:5))
    XCTAssertEqual(classicFav.value as? String,"已收藏","Modern favorite must update the original queue track used by classic controls")
    openClassicFullLyrics(app)
    let sourceButton=app.buttons["选择歌词来源"].firstMatch;reach(sourceButton,up:false);sourceButton.tap()
    app.buttons["自动优选跨平台歌词"].tap()
    let lyricSource=app.staticTexts["lyric-source"].firstMatch
    let automatic=NSPredicate(format:"label CONTAINS %@","自动优选 · 网易云")
    expectation(for:automatic,evaluatedWith:lyricSource);waitForExpectations(timeout:30)
    app.buttons["收起全部歌词"].tap()
    XCTAssertTrue(app.buttons["Synthetic rich lyric"].firstMatch.waitForExistence(timeout:5));XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Changing lyrics must preserve paused audio")
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["播放界面样式"].waitForExistence(timeout:5))
    app.buttons["播放界面样式"].tap()
    let stageSkin=app.descendants(matching:.any).matching(identifier:"play-skin-stage").firstMatch
    reach(stageSkin,up:false);stageSkin.tap()
    let stageGroup=app.descendants(matching:.any).matching(identifier:"lyric-stage-group").firstMatch
    XCTAssertTrue(stageGroup.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Entering stage must keep paused intent")
    XCTAssertEqual(stageGroup.value as? String,"逐字歌词","Stage must preserve the loaded word-timing capability")
    XCTAssertTrue(["Synthetic ","rich lyric","Second rich line"].contains(stageGroup.label),"Stage must display a real word group from the selected lyric")
    if sequentialTTML {
      let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch,before=progress.value as? String
      stageGroup.tap();XCTAssertEqual(progress.value as? String,before,"One stage tap must not seek")
      stageGroup.doubleTap()
      expectation(for:NSPredicate(format:"value == %@",firstSeek),evaluatedWith:progress);waitForExpectations(timeout:10)
      XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Stage double tap must keep paused intent")
    }
    let stageImage=XCTAttachment(screenshot:app.screenshot());stageImage.name="Stage real timed group";stageImage.lifetime = .keepAlways;add(stageImage)
    let stageSettings=app.buttons["打开全部歌词与偏移设置"];reach(stageSettings);stageSettings.tap()
    XCTAssertTrue(app.buttons["收起全部歌词"].waitForExistence(timeout:5));app.buttons["+100ms"].tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","本曲 100ms")).firstMatch.waitForExistence(timeout:5))
    app.buttons["重置"].tap();app.buttons["收起全部歌词"].tap()
    app.buttons["更多播放控制"].tap();app.buttons["播放界面样式"].tap()
    let classicSkin=app.descendants(matching:.any).matching(identifier:"play-skin-classic").firstMatch;reach(classicSkin,up:false);classicSkin.tap()
    XCTAssertTrue(app.buttons["Synthetic rich lyric"].firstMatch.waitForExistence(timeout:10))
    let seekProgress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    openClassicFullLyrics(app)
    if absoluteTTML {
      let lyricList=app.descendants(matching:.any).matching(identifier:"full-lyrics-list").firstMatch
      XCTAssertTrue(lyricList.waitForExistence(timeout:10),"Expanded lyrics need an independently scrollable list at every text size")
      if !largeText {
        let header=app.descendants(matching:.any).matching(identifier:"full-lyrics-header").firstMatch
        XCTAssertLessThan(header.frame.height,app.frame.height*0.45,"Normal-size settings must use their content height instead of expanding into empty space")
      }
      let rubyRow=lyricList.buttons.matching(NSPredicate(format:"label CONTAINS %@","注音：kanji，yin，duo，ji，shuang，sou")).firstMatch
      reach(rubyRow,viewportID:"full-lyrics-list")
      XCTAssertTrue(waitForHittable(rubyRow,timeout:10),"AMLL, rtc, rbc and double-sided annotations must be reachable in the full lyric reader")
      func revealFullyInLyricList(_ row:XCUIElement)->Bool{
        for _ in 0..<12 {
          if row.frame.minY>=lyricList.frame.minY && row.frame.maxY<=lyricList.frame.maxY{return true}
          let above=row.frame.midY<lyricList.frame.midY
          let start=lyricList.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75))
          let end=lyricList.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25))
          start.press(forDuration:0.05,thenDragTo:end)
        }
        return row.frame.minY>=lyricList.frame.minY && row.frame.maxY<=lyricList.frame.maxY
      }
      if largeText {
        XCTAssertTrue(revealFullyInLyricList(rubyRow),"The complete original ruby row must enter the large-text reader viewport")
        XCTAssertGreaterThanOrEqual(rubyRow.frame.height,100,"Scaled ruby must reserve a readable annotation row above the large base text")
        XCTAssertLessThanOrEqual(rubyRow.frame.height,lyricList.frame.height,"Both wrapped base lines and their readings must fit in the reader viewport")
        XCTAssertGreaterThanOrEqual(rubyRow.frame.minY,lyricList.frame.minY,"The first base line and upper annotations must remain visible")
        XCTAssertLessThanOrEqual(rubyRow.frame.maxY,lyricList.frame.maxY,"The wrapped base line and lower annotation must be visible in the evidence")
      }
      let alignedRow=lyricList.buttons.matching(NSPredicate(format:"label CONTAINS %@","注音：st，md，ed")).firstMatch
      reach(alignedRow,viewportID:"full-lyrics-list")
      XCTAssertTrue(waitForHittable(alignedRow,timeout:10),"Start, center and end annotation rows must remain independently reachable")
      if largeText {
        XCTAssertTrue(revealFullyInLyricList(alignedRow),"The complete aligned ruby row must enter the large-text reader viewport")
        XCTAssertLessThanOrEqual(alignedRow.frame.height,lyricList.frame.height,"The aligned annotation row must fit without covering the lyric reader viewport")
        XCTAssertGreaterThanOrEqual(alignedRow.frame.minY,lyricList.frame.minY,"Start alignment must remain inside the large-text reader")
        XCTAssertLessThanOrEqual(alignedRow.frame.maxY,lyricList.frame.maxY,"End alignment must remain inside the large-text reader")
      }
      let wrappedRow=lyricList.buttons.matching(NSPredicate(format:"label CONTAINS %@","注音：abcdefghijklmnopqrst")).firstMatch
      reach(wrappedRow,viewportID:"full-lyrics-list")
      XCTAssertTrue(waitForHittable(wrappedRow,timeout:10),"The wrapped with-base ruby row must remain reachable")
      XCTAssertGreaterThan(wrappedRow.frame.height,alignedRow.frame.height,"A 20-grapheme with-base row must occupy more vertical space than the three-word aligned row")
      if largeText {
        let geometry=XCTAttachment(string:"wrapped=\(wrappedRow.frame); viewport=\(lyricList.frame)")
        geometry.name="Wrapped with-base ruby geometry";geometry.lifetime = .keepAlways;add(geometry)
        if wrappedRow.frame.height>lyricList.frame.height {
          XCTAssertLessThanOrEqual(wrappedRow.frame.height,lyricList.frame.height*1.5,"Two overlapping reader captures must cover the complete wrapped row")
          func revealWrappedEdge(bottom:Bool)->Bool{
            for _ in 0..<24 {
              let viewport=lyricList.frame,edge=bottom ? wrappedRow.frame.maxY:wrappedRow.frame.minY
              let lower=bottom ? viewport.maxY-viewport.height*0.25:viewport.minY
              let upper=bottom ? viewport.maxY:viewport.minY+viewport.height*0.25
              if edge>=lower && edge<=upper{return true}
              let up=edge>upper
              let start=lyricList.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:up ? 0.6:0.4))
              let end=lyricList.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:up ? 0.4:0.6))
              start.press(forDuration:0.05,thenDragTo:end)
            }
            return false
          }
          XCTAssertTrue(revealWrappedEdge(bottom:false),"The first base line and its readings must enter the reader")
          let topImage=XCTAttachment(screenshot:app.screenshot());topImage.name="Wrapped with-base ruby first lines at accessibility XXXL";topImage.lifetime = .keepAlways;add(topImage)
          XCTAssertTrue(revealWrappedEdge(bottom:true),"The final base line and its readings must enter the reader")
        } else {
          XCTAssertTrue(revealFullyInLyricList(wrappedRow),"The complete bounded wrapped ruby row must enter the large-text reader")
        }
      } else {
        XCTAssertTrue(revealFullyInLyricList(wrappedRow),"The complete wrapped with-base ruby row must enter the reader viewport")
      }
      let wrappedImage=XCTAttachment(screenshot:app.screenshot());wrappedImage.name=largeText ? "Wrapped with-base ruby at accessibility XXXL":"Wrapped with-base ruby across multiple base lines";wrappedImage.lifetime = .keepAlways;add(wrappedImage)
      let styledRow=lyricList.buttons.matching(NSPredicate(format:"label CONTAINS %@","粗体 斜体 下划 底色")).firstMatch
      reach(styledRow,viewportID:"full-lyrics-list")
      XCTAssertTrue(waitForHittable(styledRow,timeout:10),"Inline and referenced TTML styles must remain reachable")
      XCTAssertTrue(revealFullyInLyricList(styledRow),"The complete styled lyric row must enter the reader viewport")
      let rubyImage=XCTAttachment(screenshot:app.screenshot());rubyImage.name=largeText ? "AMLL, double-sided and aligned ruby at accessibility XXXL":"AMLL, rtc, rbc, double-sided and aligned annotations rendered around base text";rubyImage.lifetime = .keepAlways;add(rubyImage)
      styledRow.doubleTap()
      expectation(for:NSPredicate(format:"value == %@","1:20 / 2:00"),evaluatedWith:seekProgress);waitForExpectations(timeout:10)
      XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Seeking to the styled row must preserve paused intent")
      let styledImage=XCTAttachment(screenshot:app.screenshot());styledImage.name=largeText ? "Active TTML inherited inline style at accessibility XXXL":"Active TTML bold, italic, color, decoration and inline background";styledImage.lifetime = .keepAlways;add(styledImage)
      if largeText {return}
    }
    if sequentialTTML {
      let second=app.buttons["定位歌词：Second rich line"].firstMatch
      XCTAssertTrue(second.waitForExistence(timeout:10));reach(second)
      let beforeSecondTap=seekProgress.value as? String
      second.tap()
      app.buttons["收起全部歌词"].tap();XCTAssertEqual(seekProgress.value as? String,beforeSecondTap,"One expanded-lyric tap must not seek")
      openClassicFullLyrics(app)
      reach(second);second.doubleTap()
      XCTAssertFalse(app.buttons["定位歌词：Sequential TTML fallback must not be selected"].exists,"Valid sequential TTML must win over the readable LRC fallback")
    }
    app.buttons["收起全部歌词"].tap();XCTAssertTrue(app.buttons["Synthetic rich lyric"].firstMatch.exists)
    if sequentialTTML {
      let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
      expectation(for:NSPredicate(format:"value == %@","0:30 / 2:00"),evaluatedWith:progress);waitForExpectations(timeout:10)
      XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Seeking a sequential paragraph must preserve paused intent")
      let sequentialImage=XCTAttachment(screenshot:app.screenshot());sequentialImage.name=absoluteTTML ? "AMLL TTML absolute paragraph seeks to thirty seconds":"Sequential TTML second paragraph seeks to thirty seconds";sequentialImage.lifetime = .keepAlways;add(sequentialImage)
      let firstClassic=app.buttons["Synthetic rich lyric"].firstMatch;reach(firstClassic,up:false)
      firstClassic.tap();XCTAssertEqual(progress.value as? String,"0:30 / 2:00","One classic-lyric tap must not seek")
      firstClassic.doubleTap()
      expectation(for:NSPredicate(format:"value == %@",firstSeek),evaluatedWith:progress);waitForExpectations(timeout:10)
      firstClassic.press(forDuration:0.7);XCTAssertTrue(app.buttons["收起全部歌词"].waitForExistence(timeout:10));app.buttons["收起全部歌词"].tap()
      XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Classic double tap and long press must keep paused intent")
    }
    openClassicFullLyrics(app)
    reach(sourceButton,up:false);sourceButton.tap();let search=app.buttons["搜索歌词候选"];reach(search);search.tap()
    let live=app.buttons["lyric-candidate-tx-fixture-live"];XCTAssertTrue(live.waitForExistence(timeout:20));reach(live);live.tap()
    let save=app.buttons["保存此歌词"];XCTAssertTrue(save.waitForExistence(timeout:15));reach(save);save.tap()
    let manual=NSPredicate(format:"label CONTAINS %@","手动指定 · QQ音乐 · Synthetic match tone (Live)")
    expectation(for:manual,evaluatedWith:lyricSource);waitForExpectations(timeout:20)
    app.buttons["收起全部歌词"].tap()
    XCTAssertTrue(app.buttons["Synthetic original lyric"].firstMatch.waitForExistence(timeout:5));XCTAssertTrue(app.buttons["播放"].firstMatch.exists)
    let image=XCTAttachment(screenshot:app.screenshot());image.name="Manual lyrics with unchanged paused audio";image.lifetime = .keepAlways;add(image)
    // Restored queues are paused with no resolved media. Resolve the recording
    // before checking its saved lyric choice; a stale automatic audio match
    // must not label the original recording as the matched one while paused.
    app.terminate();app.launch();app.buttons["打开播放页"].tap()
    let resume=app.buttons["播放"].firstMatch;reach(resume);resume.tap()
    openClassicFullLyrics(app)
    expectation(for:manual,evaluatedWith:lyricSource);waitForExpectations(timeout:30)
    app.buttons["收起全部歌词"].tap()
    reach(pause);pause.tap()
    openClassicFullLyrics(app)
    reach(sourceButton,up:false);sourceButton.tap();app.buttons["使用原歌词"].tap()
    XCTAssertTrue(app.staticTexts["歌词来源：原歌词"].waitForExistence(timeout:15))
    app.buttons["收起全部歌词"].tap()
    XCTAssertTrue(app.buttons["Synthetic original lyric"].firstMatch.waitForExistence(timeout:5));XCTAssertTrue(app.buttons["播放"].firstMatch.exists)
    let close=app.buttons["收起播放页"];reach(close,up:false);close.tap();openSettings(app,page:"sources")
    let selected=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Matching Fixture").firstMatch;reach(selected);selected.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
  }
  func testSearchHistoryAndStates() throws {
    let app=XCUIApplication();app.launch()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10))
    let clearHistory=app.buttons["search-history-clear"]
    if clearHistory.exists {clearHistory.tap();XCTAssertTrue(clearHistory.waitForNonExistence(timeout:5))}
    app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    query.tap()
    for character in "Fixture song"{query.typeText(String(character))}
    XCTAssertEqual(query.value as? String,"Fixture song")
    app.buttons["run-online-search"].tap()
    XCTAssertTrue(app.buttons["search-track-wy-0"].waitForExistence(timeout:15))
    XCTAssertTrue(app.staticTexts["search-end-wy"].waitForExistence(timeout:10),"A terminal result set must say there is no more content")
    app.buttons["search-track-wy-0"].press(forDuration:1.1)
    let selection=app.descendants(matching:.any).matching(identifier:"batch-selection-bar").firstMatch
    XCTAssertTrue(selection.waitForExistence(timeout:5));XCTAssertEqual(selection.label,"已选 1 / 1 首")
    let selectAll=app.buttons["batch-select-all"];XCTAssertEqual(selectAll.label,"取消全选");selectAll.tap()
    XCTAssertEqual(selection.label,"已选 0 / 1 首");XCTAssertEqual(selectAll.label,"全选")
    for action in ["收藏","加歌单","下一首","下载"]{XCTAssertFalse(app.buttons["batch-action-\(action)"].isEnabled)}
    let selectionImage=XCTAttachment(screenshot:app.screenshot());selectionImage.name="Search selection cleared without playing";selectionImage.lifetime = .keepAlways;add(selectionImage)
    selectAll.tap();XCTAssertEqual(selection.label,"已选 1 / 1 首")
    app.buttons["batch-cancel-selection"].tap();XCTAssertTrue(waitForGone(selection,timeout:5))
    let clear=app.buttons["search-clear"];XCTAssertTrue(clear.isHittable);clear.tap()
    let history=app.buttons["search-history-0"];XCTAssertTrue(history.waitForExistence(timeout:5))
    XCTAssertEqual(history.label,"搜索历史：Fixture song")
    query.tap();query.typeText("Fixt")
    let suggestion=app.buttons["search-suggestion-0"];XCTAssertTrue(suggestion.waitForExistence(timeout:5))
    XCTAssertEqual(suggestion.label,"搜索建议：Fixture song")
    suggestion.tap()
    XCTAssertEqual(query.value as? String,"Fixture song")
    XCTAssertTrue(app.buttons["search-track-wy-0"].waitForExistence(timeout:15))
    app.buttons["search-clear"].tap()
    XCTAssertTrue(app.buttons["search-history-0"].waitForExistence(timeout:5))
    app.buttons["search-history-clear"].tap()
    XCTAssertTrue(app.buttons["search-history-0"].waitForNonExistence(timeout:5))
    XCTAssertTrue(app.staticTexts["输入歌曲、歌手或专辑名开始搜索。"].exists)
  }
  func testUnifiedSongAlbumArtistSearch() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func searchRequestCount() throws -> Int {
      let done=expectation(description:"Read submitted search request count")
      var result:Int?
      URLSession.shared.dataTask(with:URL(string:"http://127.0.0.1:18439/unified-search-request-count")!){data,_,error in
        XCTAssertNil(error)
        if let data,let state=try? JSONSerialization.jsonObject(with:data) as? [String:Any]{result=state["count"] as? Int}
        done.fulfill()
      }.resume()
      XCTAssertEqual(XCTWaiter.wait(for:[done],timeout:5),.completed)
      return try XCTUnwrap(result)
    }
    func returnFromTab(_ name:String){
      if app.keyboards.firstMatch.exists{app.descendants(matching:.any).matching(identifier:"search-viewport").firstMatch.swipeUp()}
      let destination=app.descendants(matching:.any).matching(identifier:"tab-"+name).firstMatch
      XCTAssertTrue(waitForHittable(destination,timeout:5));destination.tap()
      XCTAssertTrue(destination.isSelected,"The intermediate main tab must actually open")
      let search=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch
      XCTAssertTrue(waitForHittable(search,timeout:5));search.tap()
      XCTAssertTrue(search.isSelected)
    }
    func reach(_ element:XCUIElement){
      for _ in 0..<18 {
        if waitForHittable(element,timeout:0.2){return}
        if element.exists && element.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}
      }
      XCTAssertTrue(waitForHittable(element,timeout:5))
    }
    func removeUnifiedSourceIfPresent(){
      let previous=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Unified Search Fixture").firstMatch
      if !previous.exists{return}
      reach(previous);previous.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
      XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
    }
    openSettings(app,page:"sources")
    removeUnifiedSourceIfPresent()
    let source=app.textFields["音源订阅地址"]
    XCTAssertTrue(source.waitForExistence(timeout:10));reach(source);source.tap()
    for character in "http://127.0.0.1:18439/unified-search-source.js"{source.typeText(String(character))}
    source.typeText("\n")
    let importSource=app.buttons["从地址导入"];reach(importSource);importSource.tap()
    let enable=app.buttons["启用音源：Nexus Unified Search Fixture"]
    XCTAssertTrue(enable.waitForExistence(timeout:15));reach(enable);enable.tap()
    XCTAssertTrue(app.buttons["停用音源：Nexus Unified Search Fixture"].waitForExistence(timeout:10))
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let clearHistory=app.buttons["search-history-clear"]
    if clearHistory.exists{clearHistory.tap();XCTAssertTrue(clearHistory.waitForNonExistence(timeout:5))}
    let netease=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch
    XCTAssertTrue(netease.waitForExistence(timeout:10));reach(netease);netease.tap()
    let all=app.descendants(matching:.any).matching(identifier:"search-kind-all").firstMatch
    XCTAssertTrue(all.waitForExistence(timeout:10));reach(all);all.tap()
    let field=app.textFields["搜索歌曲、歌单、专辑、艺术家或MV"]
    XCTAssertTrue(field.waitForExistence(timeout:10));reach(field);field.tap()
    for character in "Unified fixture"{field.typeText(String(character))}
    XCTAssertEqual(field.value as? String,"Unified fixture")
    let run=app.buttons["run-online-search"];reach(run);run.tap()
    let song=app.buttons["unified-song-wy-0"],playlist=app.buttons["unified-playlist-wy-0"],album=app.buttons["unified-album-wy-0"],artist=app.buttons["unified-artist-wy-0"],mv=app.buttons["unified-mv-wy-0"]
    XCTAssertTrue(song.waitForExistence(timeout:20));XCTAssertTrue(playlist.waitForExistence(timeout:20));XCTAssertTrue(album.waitForExistence(timeout:20));XCTAssertTrue(artist.waitForExistence(timeout:20));XCTAssertTrue(mv.waitForExistence(timeout:20))
    XCTAssertTrue(app.staticTexts["跨类型结果"].exists)
    let neteaseSource=app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","来源：网易云")).firstMatch
    XCTAssertTrue(neteaseSource.exists,"Unified search results must identify their source platform")
    image("Unified search previews songs playlists albums artists and MVs from one platform")

    reach(song);song.tap()
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["Unified fixture song"].firstMatch.waitForExistence(timeout:10),"The unified song preview must drive the existing authoritative queue")
    app.buttons["收起播放页"].firstMatch.tap()

    reach(playlist);playlist.tap()
    XCTAssertTrue(app.staticTexts["Unified fixture playlist"].firstMatch.waitForExistence(timeout:10))
    image("Unified playlist preview opens the existing playlist detail")
    app.buttons["返回搜索结果"].tap()

    reach(mv);mv.tap()
    XCTAssertTrue(app.buttons["mv-back"].waitForExistence(timeout:15))
    image("Unified MV preview opens its existing public detail")
    app.buttons["mv-back"].tap()

    let allSongs=app.buttons["unified-view-all-song-wy"];reach(allSongs);allSongs.tap()
    XCTAssertTrue(app.buttons["search-track-wy-0"].waitForExistence(timeout:10))
    let loadMore=app.buttons["search-load-more-wy"];reach(loadMore);loadMore.tap()
    let secondPageSong=app.buttons.matching(NSPredicate(format:"identifier == %@ AND label CONTAINS %@","search-track-wy-2","Unified second page song")).firstMatch
    XCTAssertTrue(secondPageSong.waitForExistence(timeout:15),"Songs must retain their own second page")
    let songRequests=try searchRequestCount()
    XCTAssertGreaterThan(songRequests,0)
    returnFromTab("discover")
    XCTAssertTrue(app.textFields["搜索歌曲或歌手"].waitForExistence(timeout:10))
    XCTAssertEqual(app.textFields["搜索歌曲或歌手"].value as? String,"Unified fixture")
    XCTAssertTrue(netease.isSelected)
    XCTAssertTrue(secondPageSong.waitForExistence(timeout:10),"Main navigation must retain the loaded second page")
    XCTAssertEqual(try searchRequestCount(),songRequests,"Returning must not submit or reset pagination")
    reach(secondPageSong);image("Main navigation preserves song platform query and second page")
    reach(player);player.tap()
    XCTAssertTrue(app.staticTexts["Unified fixture song"].firstMatch.waitForExistence(timeout:10),"Restoring search must preserve the current playback intent")
    app.buttons["收起播放页"].firstMatch.tap()

    let allAgain=app.descendants(matching:.any).matching(identifier:"search-kind-all").firstMatch;reach(allAgain);allAgain.tap()
    XCTAssertTrue(app.buttons["unified-playlist-wy-0"].waitForExistence(timeout:10),"Returning to unified search must preserve playlist results")
    XCTAssertTrue(app.buttons["unified-album-wy-0"].waitForExistence(timeout:10),"Returning to unified search must preserve album results")
    XCTAssertTrue(app.buttons["unified-artist-wy-0"].waitForExistence(timeout:10),"Returning to unified search must preserve artist results")
    XCTAssertTrue(app.buttons["unified-mv-wy-0"].waitForExistence(timeout:10),"Returning to unified search must preserve MV results")
    image("Unified search preserves independent song pagination and all four catalog types")
    reach(artist);image("Unified search catalog previews remain reachable below songs")
    reach(album);album.tap()
    XCTAssertTrue(app.staticTexts["Unified fixture album"].firstMatch.waitForExistence(timeout:10))
    XCTAssertTrue(app.buttons["播放已加载歌曲"].waitForExistence(timeout:15))
    image("Unified album preview opens existing album detail")
    app.buttons["返回搜索结果"].tap()
    reach(artist);artist.tap()
    XCTAssertTrue(app.staticTexts["artist-detail-counts"].waitForExistence(timeout:15))
    XCTAssertTrue(app.buttons["播放已加载歌曲"].waitForExistence(timeout:15))
    image("Unified artist preview opens existing artist detail")
    app.buttons["返回搜索结果"].tap()

    let allAlbums=app.buttons["unified-view-all-album-wy"];reach(allAlbums);allAlbums.tap()
    XCTAssertTrue(app.buttons["search-album-wy-0"].waitForExistence(timeout:10))
    let albumRequests=try searchRequestCount()
    returnFromTab("library")
    let albumField=app.textFields["搜索专辑"]
    XCTAssertTrue(albumField.waitForExistence(timeout:10));XCTAssertEqual(albumField.value as? String,"Unified fixture")
    XCTAssertTrue(netease.isSelected)
    XCTAssertTrue(app.buttons["search-album-wy-0"].waitForExistence(timeout:10))
    XCTAssertEqual(try searchRequestCount(),albumRequests,"A restored album search must reuse its existing results")
    image("Main navigation preserves submitted album search and platform")
    reach(albumField);albumField.tap()
    albumField.typeKey(XCUIKeyboardKey.rightArrow.rawValue,modifierFlags:.command)
    albumField.typeText(" draft")
    XCTAssertEqual(albumField.value as? String,"Unified fixture draft")
    returnFromTab("settings")
    XCTAssertTrue(albumField.waitForExistence(timeout:10));XCTAssertEqual(albumField.value as? String,"Unified fixture draft")
    XCTAssertTrue(netease.isSelected)
    XCTAssertTrue(app.buttons["search-album-wy-0"].exists,"An unsubmitted draft must preserve the submitted result set")
    XCTAssertEqual(try searchRequestCount(),albumRequests,"An unsubmitted draft must not become a search on return")
    image("Unsubmitted album draft survives settings without submitting")
    reach(albumField);albumField.tap()
    albumField.typeKey(XCUIKeyboardKey.rightArrow.rawValue,modifierFlags:.command)
    albumField.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:" draft".count))
    XCTAssertEqual(albumField.value as? String,"Unified fixture")
    returnFromTab("library")
    XCTAssertEqual(albumField.value as? String,"Unified fixture")
    XCTAssertEqual(try searchRequestCount(),albumRequests)
    let allAgainForArtist=app.descendants(matching:.any).matching(identifier:"search-kind-all").firstMatch
    reach(allAgainForArtist);allAgainForArtist.tap()
    let allArtists=app.buttons["unified-view-all-artist-wy"];reach(allArtists);allArtists.tap()
    XCTAssertTrue(app.buttons["search-artist-wy-0"].waitForExistence(timeout:10))

    let allBackForPlaylist=app.descendants(matching:.any).matching(identifier:"search-kind-all").firstMatch
    reach(allBackForPlaylist);allBackForPlaylist.tap()
    let allPlaylists=app.buttons["unified-view-all-playlist-wy"];reach(allPlaylists);allPlaylists.tap()
    XCTAssertTrue(app.buttons["search-playlist-wy-0"].waitForExistence(timeout:10))

    let allBackForMV=app.descendants(matching:.any).matching(identifier:"search-kind-all").firstMatch
    reach(allBackForMV);allBackForMV.tap()
    let allMVs=app.buttons["unified-view-all-mv-wy"];reach(allMVs);allMVs.tap()
    XCTAssertTrue(app.buttons["search-mv-wy-0"].waitForExistence(timeout:10))

    openSettings(app,page:"sources")
    removeUnifiedSourceIfPresent()
  }
  func testUnifiedSearchAggregateFivePlatformMatrix() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){
      for _ in 0..<24 {
        if waitForHittable(element,timeout:0.2){return}
        if element.exists && element.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}
      }
      XCTAssertTrue(waitForHittable(element,timeout:5))
    }
    func removeUnifiedSourceIfPresent(){
      let previous=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Unified Search Fixture").firstMatch
      if !previous.exists{return}
      reach(previous);previous.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
      XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
    }
    openSettings(app,page:"sources")
    removeUnifiedSourceIfPresent()
    let source=app.textFields["音源订阅地址"]
    XCTAssertTrue(source.waitForExistence(timeout:10));reach(source);source.tap()
    for character in "http://127.0.0.1:18439/unified-search-source.js"{source.typeText(String(character))}
    source.typeText("\n")
    let importSource=app.buttons["从地址导入"];reach(importSource);importSource.tap()
    let enable=app.buttons["启用音源：Nexus Unified Search Fixture"]
    XCTAssertTrue(enable.waitForExistence(timeout:15));reach(enable);enable.tap()
    XCTAssertTrue(app.buttons["停用音源：Nexus Unified Search Fixture"].waitForExistence(timeout:10))
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let clearHistory=app.buttons["search-history-clear"]
    if clearHistory.exists{clearHistory.tap();XCTAssertTrue(clearHistory.waitForNonExistence(timeout:5))}
    let allKind=app.descendants(matching:.any).matching(identifier:"search-kind-all").firstMatch
    XCTAssertTrue(allKind.waitForExistence(timeout:10));reach(allKind);allKind.tap()
    let aggregate=app.descendants(matching:.any).matching(identifier:"聚合").firstMatch
    XCTAssertTrue(aggregate.waitForExistence(timeout:10));reach(aggregate);aggregate.tap()
    let field=app.textFields["搜索歌曲、歌单、专辑、艺术家或MV"]
    XCTAssertTrue(field.waitForExistence(timeout:10));reach(field);field.tap()
    for character in "Unified aggregate fixture"{field.typeText(String(character))}
    XCTAssertEqual(field.value as? String,"Unified aggregate fixture")
    let run=app.buttons["run-online-search"];reach(run);run.tap()
    let expected:[(String,String)]=[("wy","网易云"),("tx","QQ音乐"),("kw","酷我"),("kg","酷狗"),("mg","咪咕")]
    for (platform,name) in expected {
      for type in ["song","album","artist"] {
        let row=app.buttons["unified-\(type)-\(platform)-0"]
        XCTAssertTrue(row.waitForExistence(timeout:25),"Missing \(name) \(type) aggregate preview")
      }
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","来源：\(name)")).firstMatch.exists,"Missing source identity for \(name)")
    }
    image("Unified aggregate search renders songs albums and artists for all five platforms")
    let miguArtist=app.buttons["unified-artist-mg-0"]
    reach(miguArtist)
    XCTAssertEqual(miguArtist.label,"打开艺术家：Unified aggregate artist MG，咪咕，7 首歌曲 · 1 张专辑")
    image("Unified aggregate search reaches the final platform with independent entity identities")

    let qqSong=app.buttons["unified-song-tx-0"]
    reach(qqSong);qqSong.tap()
    let player=app.buttons["打开播放页"].firstMatch
    XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["Unified aggregate song TX"].firstMatch.waitForExistence(timeout:10),"A non-NetEase aggregate preview must use the existing authoritative queue")
    app.buttons["收起播放页"].firstMatch.tap()

    openSettings(app,page:"sources")
    removeUnifiedSourceIfPresent()
  }
  func testPublicComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];for _ in 0..<8 {if query.isHittable{break};app.swipeUp()};let diagnostic=XCTAttachment(screenshot:app.screenshot());diagnostic.name="Search menu entry";diagnostic.lifetime = .keepAlways;add(diagnostic)
    XCTAssertTrue(query.isHittable)
    query.tap();query.typeText("fixture");query.typeText("\n");app.buttons["搜索"].firstMatch.tap()
    let song=app.buttons["search-track-wy-0"];XCTAssertTrue(song.waitForExistence(timeout:15))
    let actions=app.buttons["search-more-wy-0"]
    for _ in 0..<6 {if actions.isHittable{break};app.swipeUp()}
    XCTAssertTrue(actions.isHittable);actions.tap()
    XCTAssertTrue(app.buttons["search-action-加入歌单"].waitForExistence(timeout:5))
    let menuImage=XCTAttachment(screenshot:app.screenshot());menuImage.name="Search shared song actions";menuImage.lifetime = .keepAlways;add(menuImage)
    let comments=app.buttons["歌曲评论"].firstMatch;for _ in 0..<6 {if comments.isHittable{break};app.swipeUp()};comments.tap()
    XCTAssertTrue(app.staticTexts["Synthetic hot comment"].waitForExistence(timeout:15));XCTAssertTrue(app.staticTexts["Synthetic comment 1"].exists)
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"comments-avatar-1").firstMatch.exists)
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"comments-region-1").firstMatch.exists)
    let replyList=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    func reachReply(_ element:XCUIElement) {
      for _ in 0..<18 {if element.isHittable{return};if element.exists && element.frame.midY<app.frame.midY{replyList.swipeDown()}else{replyList.swipeUp()}}
      XCTAssertTrue(element.isHittable)
    }
    func replyImage(_ name:String){let image=XCTAttachment(screenshot:app.screenshot());image.name=name;image.lifetime = .keepAlways;add(image)}
    let expand=app.buttons["comment-replies-toggle-9"];reachReply(expand)
    XCTAssertEqual(expand.label,"查看回复","An absent platform count must remain unknown")
    expand.tap()
    XCTAssertTrue(app.staticTexts["Synthetic WY full reply one"].waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["Synthetic WY full reply two"].exists)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label == %@","WY target reader：Synthetic WY quoted target")).firstMatch.exists)
    replyImage("Netease replies unknown count and quoted first page")
    let moreReplies=app.buttons["加载更多回复"];reachReply(moreReplies);moreReplies.tap()
    XCTAssertTrue(app.staticTexts["回复暂时无法载入，请重试。已显示的回复已保留。"].waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["Synthetic WY full reply two"].exists)
    replyImage("Netease reply failure retains loaded rows")
    let retryReply=app.buttons["重试回复"];reachReply(retryReply);retryReply.tap()
    XCTAssertTrue(app.staticTexts["Synthetic WY full reply three"].waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["Synthetic WY full reply four"].exists)
    replyImage("Netease reply retry appends returned time cursor page")
    reachReply(expand);expand.tap()
    let emptyReply=app.buttons["comment-replies-toggle-1"];reachReply(emptyReply);emptyReply.tap()
    XCTAssertTrue(app.staticTexts["本次未取得可展示的回复。"].waitForExistence(timeout:10))
    replyImage("Netease explicit empty reply thread")
    reachReply(emptyReply);emptyReply.tap()
    let more=app.buttons["加载更多评论"];for _ in 0..<6 {if more.isHittable{break};app.swipeUp()};more.tap()
    let retry=app.buttons["重试评论"];XCTAssertTrue(retry.waitForExistence(timeout:10));XCTAssertTrue(app.staticTexts["Synthetic comment 2"].exists);retry.tap()
    XCTAssertTrue(app.staticTexts["Synthetic comment 3"].waitForExistence(timeout:10));XCTAssertFalse(app.buttons["加载更多评论"].exists)
    XCTAssertTrue(app.staticTexts["热门评论"].exists);XCTAssertTrue(app.staticTexts["最新评论"].exists)
    let header=app.descendants(matching:.any).matching(identifier:"comments-header").firstMatch
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    let refresh=app.buttons["刷新评论"]
    XCTAssertTrue(header.waitForExistence(timeout:5));XCTAssertTrue(list.exists)
    func checkFixedHeader() {
      let initial=header.frame
      list.swipeUp()
      XCTAssertEqual(header.frame.minY,initial.minY,accuracy:2)
      XCTAssertGreaterThanOrEqual(list.frame.minY,header.frame.maxY-2)
      XCTAssertTrue(refresh.isHittable);XCTAssertTrue(app.buttons["收起歌曲评论"].isHittable)
      let window=app.windows.firstMatch.frame
      XCTAssertGreaterThanOrEqual(header.frame.minX,window.minX)
      XCTAssertLessThanOrEqual(header.frame.maxX,window.maxX)
    }
    checkFixedHeader()
    XCUIDevice.shared.orientation = .landscapeLeft
    app.activate()
    expectation(for:NSPredicate { _,_ in app.windows.firstMatch.frame.width>app.windows.firstMatch.frame.height },evaluatedWith:app)
    waitForExpectations(timeout:10)
    XCTAssertTrue(refresh.waitForExistence(timeout:5));checkFixedHeader()
    let landscape=XCTAttachment(screenshot:XCUIScreen.main.screenshot());landscape.name="Comments fixed header landscape";landscape.lifetime = .keepAlways;add(landscape)
    XCUIDevice.shared.orientation = .portrait
    app.activate()
    expectation(for:NSPredicate { _,_ in app.windows.firstMatch.frame.height>app.windows.firstMatch.frame.width },evaluatedWith:app)
    waitForExpectations(timeout:10)
    refresh.tap()
    let moreAfterRefresh=app.buttons["加载更多评论"]
    XCTAssertTrue(moreAfterRefresh.waitForExistence(timeout:10))
    for _ in 0..<5 {if moreAfterRefresh.isHittable{break};list.swipeUp()}
    XCTAssertTrue(moreAfterRefresh.isHittable)
    let screenshot=XCTAttachment(screenshot:app.screenshot());screenshot.name="Comments sheet sections after refresh";screenshot.lifetime = .keepAlways;add(screenshot)
    app.buttons["收起歌曲评论"].tap();XCTAssertFalse(app.buttons["暂停"].exists)
    // Reopen and dismiss through the native sheet gesture; no playback intent.
    comments.tap();XCTAssertTrue(app.buttons["刷新评论"].waitForExistence(timeout:10))
    let start=header.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.1))
    start.press(forDuration:0.1,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.98)))
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:app.buttons["收起歌曲评论"])
    waitForExpectations(timeout:10)
    XCTAssertFalse(app.buttons["暂停"].exists)
  }
  func testPublicQQComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    func control(_ query:String) {
      let path="http://127.0.0.1:18439/qq-comments-fixture-control?"+query
      XCTAssertNotNil(try? Data(contentsOf:URL(string:path)!),"QQ comment fixture control must be reachable")
    }
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<16 {
        if element.isHittable {
          // A partially visible control at the page-sheet edge can turn a tap
          // into the native sheet-dismiss gesture.  Bring the whole target
          // above the home-indicator band before interacting with it.
          let safeBottom=min(container?.frame.maxY ?? app.frame.maxY,app.frame.maxY-64)-8
          let safeTop=(container?.frame.minY ?? app.frame.minY)+8
          if element.frame.minY>=safeTop&&element.frame.maxY<=safeBottom{return}
        }
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible QQ comment control: \(element.identifier)")
    }
    control("mode=normal&reset=1")
    defer { control("mode=normal&reset=1") }
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Photograph Ed Sheeran"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-tx-0"];XCTAssertTrue(result.waitForExistence(timeout:15))
    let more=app.buttons["search-more-tx-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:5));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Synthetic match tone"))
    XCTAssertTrue(app.staticTexts["共 41 条评论"].waitForExistence(timeout:10))
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    XCTAssertEqual(loaded(),2)
    XCTAssertTrue(text("Synthetic QQ hot root").waitForExistence(timeout:10))
    XCTAssertTrue(text("热门评论").exists);XCTAssertTrue(text("最新评论").exists)
    let rootID="tx:1!qqroot:1!qqroot"
    let expand=app.buttons["comment-replies-toggle-\(rootID)"]
    reach(expand,in:list)
    XCTAssertEqual(expand.label,"查看 41 条回复")
    expand.tap()
    XCTAssertTrue(text("Synthetic QQ full reply one").waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic QQ full reply two").exists)
    XCTAssertTrue(text("QQ reply reader").exists)
    XCTAssertTrue(text("QQ original reader：Synthetic QQ root").waitForExistence(timeout:5),"QQ replies must retain the selected root attribution")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"identifier BEGINSWITH %@","comment-reply-region-")).firstMatch.exists)
    let firstImage=XCTAttachment(screenshot:app.screenshot());firstImage.name="QQ comments first full reply page with identity and quote";firstImage.lifetime = .keepAlways;add(firstImage)
    let moreReplies=app.buttons["加载更多回复"];reach(moreReplies,in:list);moreReplies.tap()
    let replyError=text("回复暂时无法载入，请重试。已显示的回复已保留。")
    XCTAssertTrue(replyError.waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic QQ full reply two").exists)
    let replyFailureImage=XCTAttachment(screenshot:app.screenshot());replyFailureImage.name="QQ reply failure preserves the first page";replyFailureImage.lifetime = .keepAlways;add(replyFailureImage)
    let retryReply=app.buttons["重试回复"];reach(retryReply,in:list);retryReply.tap()
    XCTAssertTrue(text("Synthetic QQ full reply three").waitForExistence(timeout:10))
    XCTAssertEqual(loaded(),2,"A reply page must not replace the latest-comment count")
    let secondReplyImage=XCTAttachment(screenshot:app.screenshot());secondReplyImage.name="QQ reply retry appends the rank and sequence cursor page";secondReplyImage.lifetime = .keepAlways;add(secondReplyImage)
    reach(expand,in:list);expand.tap()
    XCTAssertTrue(text("Synthetic QQ full reply three").waitForNonExistence(timeout:5))
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let error=text("评论暂时无法载入，请重试。已显示的内容已保留。")
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(text("Synthetic QQ root").exists)
    let retry=app.buttons["重试评论"];reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("Synthetic QQ second page").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 43 条评论").waitForExistence(timeout:10),"A later QQ page total must replace the earlier total")
    XCTAssertEqual(loaded(),3)
    let secondImage=XCTAttachment(screenshot:app.screenshot());secondImage.name="QQ comments retry loads the next real page and refreshed total";secondImage.lifetime = .keepAlways;add(secondImage)
    control("mode=error")
    let refresh=app.buttons["刷新评论"];XCTAssertTrue(refresh.isHittable);refresh.tap()
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(text("Synthetic QQ second page").exists)
    control("mode=normal&replies=empty")
    refresh.tap();XCTAssertTrue(expand.waitForExistence(timeout:10));reach(expand,in:list);expand.tap()
    XCTAssertTrue(text("本次未取得可展示的回复。").waitForExistence(timeout:10))
    let emptyRepliesImage=XCTAttachment(screenshot:app.screenshot());emptyRepliesImage.name="QQ explicit empty reply state";emptyRepliesImage.lifetime = .keepAlways;add(emptyRepliesImage)
    control("mode=empty")
    refresh.tap()
    XCTAssertTrue(text("本次未取得可展示的评论。").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 0 条评论").exists);XCTAssertEqual(loaded(),0)
    let emptyImage=XCTAttachment(screenshot:app.screenshot());emptyImage.name="QQ comments true empty state after retained failure";emptyImage.lifetime = .keepAlways;add(emptyImage)
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading QQ comments must not start playback")
  }
  func testLiveNeteasePublicComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists,"The comments probe must start without active playback")
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<20 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible live Netease comment control: \(element.identifier)")
    }
    func image(_ name:String){let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You Ed Sheeran"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-wy-0"];XCTAssertTrue(result.waitForExistence(timeout:60),"Live Netease search must return the public Shape of You row")
    let more=app.buttons["search-more-wy-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:10));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    let total=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","共 [1-9][0-9]* 条评论")).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout:20),"The live Netease endpoint must expose a positive comment total")
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    let initial=loaded();XCTAssertGreaterThanOrEqual(initial,20)
    let renderedAvatar=app.images.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","comments-avatar-","-image")).firstMatch
    XCTAssertTrue(renderedAvatar.waitForExistence(timeout:20),"A live public author image must load; the fallback container alone is insufficient")
    image("Live anonymous Netease comments first page before section assertion")
    XCTAssertTrue(text("热门评论").waitForExistence(timeout:20))
    let latest=text("最新评论")
    for _ in 0..<30 {if latest.exists{break};list.swipeUp()}
    XCTAssertTrue(latest.waitForExistence(timeout:5),"The live Netease list must keep the distinct latest section after its hot rows")
    image("Live anonymous Netease comments latest section")
    XCTAssertGreaterThan(app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comments-item-")).count,0)
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let retry=app.buttons["重试评论"]
    if retry.waitForExistence(timeout:5){retry.tap()}
    let nextPage=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in loaded()>initial},object:list)
    XCTAssertEqual(XCTWaiter.wait(for:[nextPage],timeout:45),.completed,"Live Netease load more must append a second page")
    XCTAssertGreaterThanOrEqual(loaded(),initial+20)
    image("Live anonymous Netease comments second page appended")
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading live Netease comments must not start playback")
  }
  func testLiveNeteaseCommentReplies() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    func reach(_ element:XCUIElement,in list:XCUIElement?=nil) {
      for _ in 0..<20 {if element.isHittable{return};if element.exists && element.frame.midY<app.frame.midY{if let list{list.swipeDown()}else{app.swipeDown()}}else{if let list{list.swipeUp()}else{app.swipeUp()}}}
      XCTAssertTrue(element.isHittable)
    }
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You Ed Sheeran"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-wy-0"];XCTAssertTrue(result.waitForExistence(timeout:60))
    let more=app.buttons["search-more-wy-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:10));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    let expand=app.buttons["comment-replies-toggle-281570024"];XCTAssertTrue(expand.waitForExistence(timeout:30));reach(expand,in:list)
    XCTAssertEqual(expand.label,"查看回复");image("Live Netease original hot root before floor expansion");expand.tap()
    let reply=app.descendants(matching:.any).matching(identifier:"comment-reply-1334279682").firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout:30),"Anonymous floor must return a real reply under the selected original root")
    let avatar=app.images.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","comment-reply-avatar-","-image")).firstMatch
    XCTAssertTrue(avatar.waitForExistence(timeout:20),"At least one real reply author image must render")
    image("Live Netease anonymous floor replies and author identities")
    reach(expand,in:list);expand.tap();XCTAssertFalse(reply.exists)
    app.buttons["收起歌曲评论"].tap();XCTAssertFalse(app.buttons["暂停"].exists)
  }
  func testLiveQQPublicComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists,"The comments probe must start without active playback")
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<20 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible live QQ comment control: \(element.identifier)")
    }
    func image(_ name:String){let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Photograph Ed Sheeran"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-tx-0"];XCTAssertTrue(result.waitForExistence(timeout:60),"Live QQ search must return the public Photograph row")
    let more=app.buttons["search-more-tx-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:10));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Photograph"))
    let total=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","共 [1-9][0-9]* 条评论")).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout:20),"The live QQ endpoint must expose a positive comment total")
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    let initial=loaded();XCTAssertGreaterThanOrEqual(initial,20)
    let renderedAvatar=app.images.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","comments-avatar-","-image")).firstMatch
    XCTAssertTrue(renderedAvatar.waitForExistence(timeout:20),"A live public author image must load; the fallback container alone is insufficient")
    image("Live anonymous QQ comments first page before section assertion")
    XCTAssertTrue(text("热门评论").waitForExistence(timeout:20))
    let latest=text("最新评论")
    for _ in 0..<30 {if latest.exists{break};list.swipeUp()}
    XCTAssertTrue(latest.waitForExistence(timeout:5),"The live QQ list must keep the distinct latest section after its hot rows")
    image("Live anonymous QQ comments latest section")
    XCTAssertGreaterThan(app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comments-item-")).count,0)
    let expandQuery=app.buttons.matching(NSPredicate(format:"label MATCHES %@","查看 [1-9][0-9]* 条回复"))
    var visibleExpand:XCUIElement?
    for _ in 0..<40 {
      visibleExpand=expandQuery.allElementsBoundByIndex.first{$0.isHittable}
      if visibleExpand != nil{break}
      list.swipeDown()
    }
    if visibleExpand==nil {
      for _ in 0..<40 {
        visibleExpand=expandQuery.allElementsBoundByIndex.first{$0.isHittable}
        if visibleExpand != nil{break}
        list.swipeUp()
      }
    }
    XCTAssertNotNil(visibleExpand,"The live QQ public list must expose a visible positive reply count")
    visibleExpand!.tap()
    let thread=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comment-replies-")).firstMatch
    XCTAssertTrue(thread.waitForExistence(timeout:20),"The live QQ reply endpoint must publish a thread for the selected root")
    let replyRow=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comment-reply-")).firstMatch
    XCTAssertTrue(replyRow.waitForExistence(timeout:20),"A live QQ reply row must load; an empty thread container cannot prove endpoint success")
    image("Live anonymous QQ full replies expanded")
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let retry=app.buttons["重试评论"]
    if retry.waitForExistence(timeout:5){retry.tap()}
    let nextPage=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in loaded()>initial},object:list)
    XCTAssertEqual(XCTWaiter.wait(for:[nextPage],timeout:45),.completed,"Live QQ load more must append a second page")
    XCTAssertGreaterThanOrEqual(loaded(),initial+20)
    image("Live anonymous QQ comments second page appended")
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading live QQ comments must not start playback")
  }
  func testPublicMiguComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    func control(_ query:String) {
      let path="http://127.0.0.1:18439/migu-comments-fixture-control?"+query
      XCTAssertNotNil(try? Data(contentsOf:URL(string:path)!),"Migu comment fixture control must be reachable")
    }
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<16 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible Migu comment control: \(element.identifier)")
    }
    control("mode=normal&reset=1")
    defer { control("mode=normal&reset=1") }
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"咪咕").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-mg-0"];XCTAssertTrue(result.waitForExistence(timeout:15))
    let more=app.buttons["search-more-mg-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:5));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    XCTAssertTrue(app.staticTexts["共 41 条评论"].waitForExistence(timeout:10))
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    XCTAssertEqual(loaded(),2)
    XCTAssertTrue(text("Synthetic Migu hot").waitForExistence(timeout:10))
    let root=text("Synthetic Migu original long text Synthetic Migu original long text Synthetic Migu original long text Synthetic Migu original long text Synthetic Migu original long text Synthetic Migu original long text Synthetic Migu original long text Synthetic Migu original long text")
    XCTAssertTrue(root.waitForExistence(timeout:5))
    let reply=app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","Migu reply reader：Synthetic Migu reply")).firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout:5))
    XCTAssertTrue(text("热门评论").exists);XCTAssertTrue(text("最新评论").exists)
    let firstImage=XCTAttachment(screenshot:app.screenshot());firstImage.name="Migu comments hot latest long text and total";firstImage.lifetime = .keepAlways;add(firstImage)
    let expand=app.buttons["查看 41 条回复"];reach(expand,in:list);expand.tap()
    XCTAssertTrue(text("Synthetic Migu full reply one").waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic Migu full reply two").exists)
    XCTAssertTrue(text("Migu target reader：Synthetic Migu quoted target").exists)
    let fullReplies=XCTAttachment(screenshot:app.screenshot());fullReplies.name="Migu comments full replies and target quotation";fullReplies.lifetime = .keepAlways;add(fullReplies)
    let moreReplies=app.buttons["加载更多回复"];reach(moreReplies,in:list);moreReplies.tap()
    XCTAssertTrue(text("回复暂时无法载入，请重试。已显示的回复已保留。").waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic Migu full reply two").exists)
    let failedReplies=XCTAttachment(screenshot:app.screenshot());failedReplies.name="Migu comments reply error retains existing rows";failedReplies.lifetime = .keepAlways;add(failedReplies)
    let retryReply=app.buttons["重试回复"];reach(retryReply,in:list);retryReply.tap()
    XCTAssertTrue(text("Synthetic Migu full reply three").waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic Migu full reply four").exists)
    control("replies=empty")
    let replyRefresh=app.buttons["刷新评论"];XCTAssertTrue(replyRefresh.isHittable);replyRefresh.tap()
    let reopen=app.buttons["查看 41 条回复"];XCTAssertTrue(reopen.waitForExistence(timeout:10))
    for _ in 0..<12 {if reopen.isHittable{break};list.swipeDown()}
    XCTAssertTrue(reopen.isHittable);reopen.tap()
    XCTAssertTrue(text("本次未取得可展示的回复。").waitForExistence(timeout:10))
    let emptyReplies=XCTAttachment(screenshot:app.screenshot());emptyReplies.name="Migu comments explicit empty reply thread";emptyReplies.lifetime = .keepAlways;add(emptyReplies)
    control("replies=normal");replyRefresh.tap();XCTAssertTrue(reopen.waitForExistence(timeout:10))
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let error=text("评论暂时无法载入，请重试。已显示的内容已保留。")
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(reply.exists)
    let retry=app.buttons["重试评论"];reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("Synthetic Migu second page").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 43 条评论").waitForExistence(timeout:10),"A later Migu page total must replace the earlier total")
    XCTAssertEqual(loaded(),3)
    let secondImage=XCTAttachment(screenshot:app.screenshot());secondImage.name="Migu comments retry appends the cursor page";secondImage.lifetime = .keepAlways;add(secondImage)
    control("mode=error")
    let refresh=app.buttons["刷新评论"];XCTAssertTrue(refresh.isHittable);refresh.tap()
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(text("Synthetic Migu second page").exists)
    control("mode=empty")
    reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("本次未取得可展示的评论。").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 0 条评论").exists);XCTAssertEqual(loaded(),0)
    let emptyImage=XCTAttachment(screenshot:app.screenshot());emptyImage.name="Migu comments true empty state after retained failure";emptyImage.lifetime = .keepAlways;add(emptyImage)
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading Migu comments must not start playback")
  }
  func testLiveMiguPublicComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists,"The comments probe must start without active playback")
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<24 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible live Migu comment control: \(element.identifier)")
    }
    func image(_ name:String){let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"咪咕").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You Ed Sheeran"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-mg-0"];XCTAssertTrue(result.waitForExistence(timeout:60),"Live Migu search must return a public Shape of You row")
    let more=app.buttons["search-more-mg-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:10));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    let total=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","共 [1-9][0-9]* 条评论")).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout:20),"The live Migu endpoint must expose a positive comment total")
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    let initial=loaded();XCTAssertGreaterThanOrEqual(initial,20)
    let renderedAvatar=app.images.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","comments-avatar-","-image")).firstMatch
    XCTAssertTrue(renderedAvatar.waitForExistence(timeout:20),"A live public author image must load; the fallback container alone is insufficient")
    let avatar=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comments-avatar-")).firstMatch
    XCTAssertTrue(avatar.waitForExistence(timeout:20),"The live Migu comments must expose a displayable author avatar")
    image("Live anonymous Migu comments first page")
    XCTAssertTrue(text("热门评论").waitForExistence(timeout:20))
    let latest=text("最新评论")
    for _ in 0..<30 {if latest.isHittable{break};list.swipeUp()}
    XCTAssertTrue(latest.isHittable,"The live Migu latest section must actually be visible after scrolling past hot rows")
    image("Live anonymous Migu comments latest section")
    let expandQuery=app.buttons.matching(NSPredicate(format:"label MATCHES %@","查看 [1-9][0-9]* 条回复"))
    var visibleExpand:XCUIElement?
    for _ in 0..<30 {
      visibleExpand=expandQuery.allElementsBoundByIndex.first{$0.isHittable}
      if visibleExpand != nil{break}
      list.swipeDown()
    }
    XCTAssertNotNil(visibleExpand,"A real Migu comment must expose a visible positive reply count")
    visibleExpand!.tap()
    let replyRow=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comment-reply-")).firstMatch
    XCTAssertTrue(replyRow.waitForExistence(timeout:20),"The live endpoint must publish an actual reply row, not an empty container")
    image("Live anonymous Migu full replies expanded")
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let retry=app.buttons["重试评论"]
    if retry.waitForExistence(timeout:5){retry.tap()}
    let nextPage=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in loaded()>initial},object:list)
    XCTAssertEqual(XCTWaiter.wait(for:[nextPage],timeout:45),.completed,"Live Migu load more must append a second cursor page")
    XCTAssertGreaterThanOrEqual(loaded(),initial+20)
    image("Live anonymous Migu comments second page appended")
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading live Migu comments must not start playback")
  }
  func testPublicKuwoComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    func control(_ query:String) {
      let path="http://127.0.0.1:18439/kuwo-comments-fixture-control?"+query
      XCTAssertNotNil(try? Data(contentsOf:URL(string:path)!),"Kuwo comment fixture control must be reachable")
    }
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<16 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible Kuwo comment control: \(element.identifier)")
    }
    control("mode=normal&reset=1")
    defer { control("mode=normal&reset=1") }
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"酷我").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-kw-0"];XCTAssertTrue(result.waitForExistence(timeout:15))
    let more=app.buttons["search-more-kw-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:5));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    XCTAssertTrue(app.staticTexts["共 41 条评论"].waitForExistence(timeout:10))
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    XCTAssertEqual(loaded(),2)
    XCTAssertTrue(text("Synthetic Kuwo hot").waitForExistence(timeout:10))
    let root=text("Synthetic Kuwo original long text Synthetic Kuwo original long text Synthetic Kuwo original long text Synthetic Kuwo original long text Synthetic Kuwo original long text Synthetic Kuwo original long text Synthetic Kuwo original long text Synthetic Kuwo original long text")
    XCTAssertTrue(root.waitForExistence(timeout:5))
    let reply=app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","Kuwo reply reader：Synthetic Kuwo reply")).firstMatch
    XCTAssertTrue(reply.waitForExistence(timeout:5))
    XCTAssertTrue(text("热门评论").exists);XCTAssertTrue(text("最新评论").exists)
    let firstImage=XCTAttachment(screenshot:app.screenshot());firstImage.name="Kuwo comments hot latest long text and total";firstImage.lifetime = .keepAlways;add(firstImage)
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let error=text("评论暂时无法载入，请重试。已显示的内容已保留。")
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(reply.exists)
    let retry=app.buttons["重试评论"];reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("Synthetic Kuwo second page").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 43 条评论").waitForExistence(timeout:10),"A later Kuwo page total must replace the earlier total")
    XCTAssertEqual(loaded(),3)
    let secondImage=XCTAttachment(screenshot:app.screenshot());secondImage.name="Kuwo comments retry appends the cursor page";secondImage.lifetime = .keepAlways;add(secondImage)
    control("mode=error")
    let refresh=app.buttons["刷新评论"];XCTAssertTrue(refresh.isHittable);refresh.tap()
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(text("Synthetic Kuwo second page").exists)
    control("mode=empty")
    reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("本次未取得可展示的评论。").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 0 条评论").exists);XCTAssertEqual(loaded(),0)
    let emptyImage=XCTAttachment(screenshot:app.screenshot());emptyImage.name="Kuwo comments true empty state after retained failure";emptyImage.lifetime = .keepAlways;add(emptyImage)
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading Kuwo comments must not start playback")
  }
  func testLiveKuwoPublicComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists,"The comments probe must start without active playback")
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<40 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible live Kuwo comment control: \(element.identifier)")
    }
    func image(_ name:String){let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"酷我").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "起风了"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-kw-0"];XCTAssertTrue(result.waitForExistence(timeout:60),"Live Kuwo search must return a public song row")
    let more=app.buttons["search-more-kw-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:10));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("起风了"))
    let total=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","共 [1-9][0-9]* 条评论")).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout:20),"The live Kuwo endpoint must expose a positive comment total")
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    let initial=loaded();XCTAssertGreaterThanOrEqual(initial,20)
    let renderedAvatar=app.images.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","comments-avatar-","-image")).firstMatch
    XCTAssertTrue(renderedAvatar.waitForExistence(timeout:20),"A live public author image must load; the fallback container alone is insufficient")
    image("Live anonymous Kuwo comments first page")
    XCTAssertTrue(text("热门评论").waitForExistence(timeout:20))
    let latest=text("最新评论")
    for _ in 0..<40 {if latest.isHittable{break};list.swipeUp()}
    XCTAssertTrue(latest.isHittable,"The live Kuwo latest section must actually be visible after scrolling past hot rows")
    image("Live anonymous Kuwo comments latest section")
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let retry=app.buttons["重试评论"]
    if retry.waitForExistence(timeout:5){retry.tap()}
    let nextPage=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in loaded()>initial},object:list)
    XCTAssertEqual(XCTWaiter.wait(for:[nextPage],timeout:45),.completed,"Live Kuwo load more must append a second cursor page")
    XCTAssertGreaterThanOrEqual(loaded(),initial+20)
    image("Live anonymous Kuwo comments second page appended")
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading live Kuwo comments must not start playback")
  }
  func testPublicKugouComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    func control(_ query:String) {
      let path="http://127.0.0.1:18439/kugou-comments-fixture-control?"+query
      let reached=expectation(description:"Kugou comment fixture control \(query)")
      URLSession.shared.dataTask(with:URL(string:path)!){data,_,_ in
        XCTAssertNotNil(data,"Kugou comment fixture control must be reachable")
        reached.fulfill()
      }.resume()
      XCTAssertEqual(XCTWaiter.wait(for:[reached],timeout:5),.completed)
    }
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<16 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible Kugou comment control: \(element.identifier)")
    }
    control("mode=normal&reset=1")
    defer { control("mode=normal&reset=1") }
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"酷狗").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-kg-0"];XCTAssertTrue(result.waitForExistence(timeout:15))
    let more=app.buttons["search-more-kg-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:5));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    XCTAssertTrue(app.staticTexts["共 41 条评论"].waitForExistence(timeout:10))
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    XCTAssertEqual(loaded(),2)
    let emojiComment=text("Synthetic Kugou hot 🎵👩‍💻❤️👨‍👩‍👧‍👦")
    XCTAssertTrue(emojiComment.waitForExistence(timeout:10),"The full original comment label must retain every emoji cluster")
    let root=text("Synthetic Kugou original long text Synthetic Kugou original long text Synthetic Kugou original long text Synthetic Kugou original long text Synthetic Kugou original long text Synthetic Kugou original long text Synthetic Kugou original long text Synthetic Kugou original long text")
    XCTAssertTrue(root.waitForExistence(timeout:5))
    let reply=text("Kugou original reader：Synthetic Kugou original quoted text 🚀")
    XCTAssertTrue(reply.waitForExistence(timeout:5),"Quoted reply copy must keep its complete original label")
    XCTAssertTrue(text("热门评论").exists);XCTAssertTrue(text("最新评论").exists)
    let firstImage=XCTAttachment(screenshot:app.screenshot());firstImage.name="Kugou comments standard emoji hot latest long text and total";firstImage.lifetime = .keepAlways;add(firstImage)
    let expand=app.buttons["查看 41 条回复"];reach(expand,in:list)
    let replyCountImage=XCTAttachment(screenshot:app.screenshot());replyCountImage.name="Kugou comments reply count control";replyCountImage.lifetime = .keepAlways;add(replyCountImage)
    expand.tap()
    XCTAssertTrue(text("Synthetic Kugou full reply one").waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic Kugou full reply two").exists)
    let replyImage=XCTAttachment(screenshot:app.screenshot());replyImage.name="Kugou comments full replies expanded";replyImage.lifetime = .keepAlways;add(replyImage)
    let moreReplies=app.buttons["加载更多回复"];reach(moreReplies,in:list);moreReplies.tap()
    let replyError=text("回复暂时无法载入，请重试。已显示的回复已保留。")
    XCTAssertTrue(replyError.waitForExistence(timeout:10));XCTAssertTrue(text("Synthetic Kugou full reply two").exists)
    let replyErrorImage=XCTAttachment(screenshot:app.screenshot());replyErrorImage.name="Kugou comments reply failure preserves existing replies";replyErrorImage.lifetime = .keepAlways;add(replyErrorImage)
    let retryReply=app.buttons["重试回复"];reach(retryReply,in:list);retryReply.tap()
    XCTAssertTrue(text("Synthetic Kugou full reply three").waitForExistence(timeout:10))
    XCTAssertTrue(text("Synthetic Kugou full reply four").exists)
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let error=text("评论暂时无法载入，请重试。已显示的内容已保留。")
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(reply.exists)
    let retry=app.buttons["重试评论"];reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("Synthetic Kugou second page").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 43 条评论").waitForExistence(timeout:10),"A later Kugou page total must replace the earlier total")
    XCTAssertEqual(loaded(),3)
    let secondImage=XCTAttachment(screenshot:app.screenshot());secondImage.name="Kugou comments retry appends the cursor page";secondImage.lifetime = .keepAlways;add(secondImage)
    control("mode=error")
    let refresh=app.buttons["刷新评论"];XCTAssertTrue(refresh.isHittable);refresh.tap()
    XCTAssertTrue(error.waitForExistence(timeout:10));XCTAssertTrue(text("Synthetic Kugou second page").exists)
    control("mode=empty")
    reach(retry,in:list);retry.tap()
    XCTAssertTrue(text("本次未取得可展示的评论。").waitForExistence(timeout:10))
    XCTAssertTrue(text("共 0 条评论").exists);XCTAssertEqual(loaded(),0)
    let emptyImage=XCTAttachment(screenshot:app.screenshot());emptyImage.name="Kugou comments true empty state after retained failure";emptyImage.lifetime = .keepAlways;add(emptyImage)
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading Kugou comments must not start playback")
  }
  func testLiveKugouPublicComments() throws {
    XCUIDevice.shared.orientation = .portrait
    defer { XCUIDevice.shared.orientation = .portrait }
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists,"The comments probe must start without active playback")
    func reach(_ element:XCUIElement,in container:XCUIElement?=nil) {
      for _ in 0..<40 {
        if element.isHittable{return}
        if let container {container.swipeUp()} else if element.exists && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible live Kugou comment control: \(element.identifier)")
    }
    func image(_ name:String){let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));reach(query)
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()}
    let platform=app.descendants(matching:.any).matching(identifier:"酷狗").firstMatch;reach(platform);platform.tap()
    query.tap();for character in "Shape of You Ed Sheeran"{query.typeText(String(character))};query.typeText("\n")
    let result=app.buttons["search-track-kg-0"];XCTAssertTrue(result.waitForExistence(timeout:60),"Live Kugou search must return a public song row")
    let more=app.buttons["search-more-kg-0"];reach(more);more.tap()
    let comments=app.buttons["search-action-歌曲评论"];XCTAssertTrue(comments.waitForExistence(timeout:10));reach(comments);comments.tap()
    let title=app.descendants(matching:.any).matching(identifier:"comments-title").firstMatch
    XCTAssertTrue(title.waitForExistence(timeout:15));XCTAssertTrue(title.label.contains("Shape of You"))
    let total=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","共 [1-9][0-9]* 条评论")).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout:20),"The live Kugou endpoint must expose a positive comment total")
    let list=app.descendants(matching:.any).matching(identifier:"comments-list").firstMatch
    XCTAssertTrue(list.waitForExistence(timeout:5))
    func loaded() -> Int {Int(((list.value as? String) ?? "").filter{$0.isNumber}) ?? -1}
    func text(_ label:String) -> XCUIElement {app.staticTexts.matching(NSPredicate(format:"label == %@",label)).firstMatch}
    let initial=loaded();XCTAssertGreaterThan(initial,0)
    let renderedAvatar=app.images.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier ENDSWITH %@","comments-avatar-","-image")).firstMatch
    XCTAssertTrue(renderedAvatar.waitForExistence(timeout:20),"A live public author image must load; the fallback container alone is insufficient")
    image("Live anonymous Kugou comments first page")
    XCTAssertTrue(text("热门评论").waitForExistence(timeout:20))
    let latest=text("最新评论")
    for _ in 0..<40 {if latest.isHittable{break};list.swipeUp()}
    XCTAssertTrue(latest.isHittable,"The live Kugou latest section must actually be visible after scrolling past hot rows")
    image("Live anonymous Kugou comments latest section")
    let expandQuery=app.buttons.matching(NSPredicate(format:"label MATCHES %@","查看 [1-9][0-9]* 条回复"))
    var visibleExpand:XCUIElement?
    for _ in 0..<40 {
      visibleExpand=expandQuery.allElementsBoundByIndex.first{$0.isHittable}
      if visibleExpand != nil{break}
      list.swipeUp()
    }
    XCTAssertNotNil(visibleExpand,"The live Kugou comment page must expose a real visible public reply count")
    visibleExpand!.tap()
    let thread=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comment-replies-")).firstMatch
    XCTAssertTrue(thread.waitForExistence(timeout:20),"The live Kugou reply endpoint must publish a reply thread")
    let replyRow=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","comment-reply-")).firstMatch
    XCTAssertTrue(replyRow.waitForExistence(timeout:20),"A live reply row must load; an empty thread container cannot prove endpoint success")
    image("Live anonymous Kugou full replies expanded")
    let load=app.buttons["加载更多评论"];reach(load,in:list);load.tap()
    let retry=app.buttons["重试评论"]
    if retry.waitForExistence(timeout:5){retry.tap()}
    let nextPage=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in loaded()>initial},object:list)
    XCTAssertEqual(XCTWaiter.wait(for:[nextPage],timeout:45),.completed,"Live Kugou load more must append a second server page")
    XCTAssertGreaterThan(loaded(),initial)
    image("Live anonymous Kugou comments second page appended")
    app.buttons["收起歌曲评论"].tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Reading live Kugou comments must not start playback")
  }
  func testSourceHealth() throws {
    let app=XCUIApplication();app.launch();XCTAssertFalse(app.buttons["暂停"].exists)
    openSettings(app,page:"sources")
    let address=app.textFields["音源订阅地址"]
    for _ in 0..<8 {if address.isHittable{break};app.swipeUp()};XCTAssertTrue(address.isHittable)
    address.tap();for character in "http://127.0.0.1:18439/health-source.js"{address.typeText(String(character))};address.typeText("\n");app.buttons["从地址导入"].tap()
    let enable=app.buttons["启用音源：Nexus Health Fixture"]
    for _ in 0..<5 {if enable.isHittable{break};app.swipeUp()};if enable.waitForExistence(timeout:3){enable.tap()}else{XCTAssertTrue(app.buttons["停用音源：Nexus Health Fixture"].exists)}
    XCTAssertTrue(app.staticTexts["已启用"].firstMatch.waitForExistence(timeout:20))
    let selection=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Health Fixture").firstMatch
    for _ in 0..<3 {if selection.isHittable{break};app.swipeDown()};selection.tap()
    let health=app.buttons["音源健康批测"];for _ in 0..<5 {if health.isHittable{break};app.swipeDown()};health.tap()
    let query=app.textFields["音源检查关键词"];XCTAssertTrue(query.waitForExistence(timeout:10));query.tap();for character in "slow" {query.typeText(String(character))};expectation(for:NSPredicate(format:"value == %@","slow"),evaluatedWith:query);waitForExpectations(timeout:5);app.buttons["health-start"].tap()
    let cancel=app.buttons["health-cancel"];XCTAssertTrue(cancel.waitForExistence(timeout:5));cancel.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已取消，已完成项保留")).firstMatch.waitForExistence(timeout:10))
    query.tap();for _ in 0..<4 {query.typeText(XCUIKeyboardKey.delete.rawValue)};for character in "fixture" {query.typeText(String(character))};expectation(for:NSPredicate(format:"value == %@","fixture"),evaluatedWith:query);waitForExpectations(timeout:5);app.buttons["health-start"].tap()
    let completed=app.staticTexts["health-progress"];XCTAssertTrue(completed.waitForExistence(timeout:5))
    let finished=NSPredicate(format:"label == %@","检查结束 · 6 / 6")
    expectation(for:finished,evaluatedWith:completed);waitForExpectations(timeout:35)
    let reportImage=XCTAttachment(screenshot:app.screenshot());reportImage.lifetime = .keepAlways;add(reportImage)
    let failed=app.descendants(matching:.any).matching(identifier:"health-row-wy-flac").firstMatch
    for _ in 0..<5 {if failed.isHittable{break};app.swipeUp()};XCTAssertTrue(app.staticTexts["未取得有效地址"].firstMatch.exists)
    let response=app.descendants(matching:.any).matching(identifier:"health-row-tx-flac").firstMatch
    for _ in 0..<5 {if response.isHittable{break};app.swipeUp()};XCTAssertTrue(app.staticTexts["媒体头已识别 · WAV · HTTP 206"].firstMatch.exists)
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    let export=app.buttons["导出检查报告"];for _ in 0..<6 {if export.isHittable{break};app.swipeDown()};export.tap()
    let dismiss=app.buttons.matching(NSPredicate(format:"label IN %@",["Close","Cancel","关闭","取消"])).firstMatch
    if dismiss.waitForExistence(timeout:5){dismiss.tap()}else{
      // iOS 27 presents a popover with an explicit outside-dismiss region.
      // Its remote ActivityListView has an empty hittable frame; swiping that
      // descendant fails even though the report preview is visible.
      let outside=app.descendants(matching:.any).matching(identifier:"PopoverDismissRegion").firstMatch
      let popover=app.popovers.firstMatch
      if outside.waitForExistence(timeout:2),popover.exists {
        let preview=app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","nexus-source-health-")).firstMatch
        XCTAssertTrue(preview.exists,"The exported JSON must reach the system share preview")
        let evidence=XCTAttachment(screenshot:app.screenshot());evidence.name="Source report share preview";evidence.lifetime = .keepAlways;add(evidence)
        let top=popover.frame.minY-app.frame.minY
        XCTAssertGreaterThan(top,20,"Dismiss only in the observed region above the popover")
        app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:app.frame.width/2,dy:top/2)).tap()
      }else{
        // Older SDKs present a regular sheet with a real hittable frame.
        let sheet=app.descendants(matching:.any).matching(identifier:"ActivityListView").firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout:10));XCTAssertTrue(sheet.isHittable)
        sheet.swipeDown()
      }
    }
    let returned=XCTNSPredicateExpectation(predicate:NSPredicate(format:"hittable == true"),object:app.buttons["收起音源检查"])
    XCTAssertEqual(XCTWaiter.wait(for:[returned],timeout:5),.completed,"Dismissal must return to the existing health report")
    app.buttons["收起音源检查"].tap();XCTAssertFalse(app.buttons["暂停"].exists,"Health checks must preserve paused playback intent")
    let selected=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Health Fixture").firstMatch
    for _ in 0..<6 {if selected.isHittable{break};app.swipeUp()};XCTAssertTrue(selected.exists);app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
  }
  func testNeteaseLoginLauncherCancellation() throws {
    let app=XCUIApplication();app.launch()
    openSettings(app,page:"accounts")
    let login=app.buttons["login-music-account-wy"]
    XCTAssertTrue(login.waitForExistence(timeout:10));XCTAssertTrue(login.isHittable);login.tap()
    let navigation=app.navigationBars["网易云登录"]
    XCTAssertTrue(navigation.waitForExistence(timeout:10),"The official NetEase login page must open in the native WebKit sheet")
    let close=navigation.buttons["关闭"]
    XCTAssertTrue(close.waitForExistence(timeout:5));close.tap()
    XCTAssertTrue(app.staticTexts["登录已取消"].waitForExistence(timeout:10))
    XCTAssertFalse(navigation.exists)
  }
  func testLiveAccountPlaylistEntry() throws { try liveAccountPlaylistEntry(provider:"wy") }
  func testLiveAccountAlbumEntry() throws { try liveAccountPlaylistEntry(provider:"wy",albums:true) }
  func testLiveAccountMVEntry() throws { try liveAccountPlaylistEntry(provider:"wy",mvs:true) }
  func testLiveQQPlaylistEntry() throws { try liveAccountPlaylistEntry(provider:"tx") }
  func testLiveKugouPlaylistEntry() throws { try liveAccountPlaylistEntry(provider:"kg") }
  func testLiveKugouQrPhotoDenied() throws { try liveAccountPlaylistEntry(provider:"kg",photoMode:"deny") }
  func testLiveKugouQrPhotoSave() throws { try liveAccountPlaylistEntry(provider:"kg",photoMode:"allow") }
  private func liveAccountPlaylistEntry(provider:String,photoMode:String?=nil,albums:Bool=false,mvs:Bool=false) throws {
    let qq=provider=="tx",kg=provider=="kg"
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){
      let scroll=app.descendants(matching:.any).matching(identifier:"settings-scroll-accounts").firstMatch
      for _ in 0..<16 {
        var rect=scroll.frame.intersection(app.frame)
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        if mini.exists{rect.size.height=max(0,min(rect.maxY,mini.frame.minY-8)-rect.minY)}
        if element.exists&&element.isHittable&&element.frame.minY>=rect.minY+4&&element.frame.maxY<=rect.maxY-4{return}
        XCTAssertGreaterThan(rect.height,100)
        let above=element.exists&&element.frame.minY<rect.minY,origin=app.coordinate(withNormalizedOffset:.zero)
        let x=rect.maxX-12,high=rect.minY+rect.height*0.3,low=rect.minY+rect.height*0.7
        origin.withOffset(CGVector(dx:x-app.frame.minX,dy:(above ? high:low)-app.frame.minY)).press(forDuration:0.05,thenDragTo:origin.withOffset(CGVector(dx:x-app.frame.minX,dy:(above ? low:high)-app.frame.minY)))
      }
      XCTAssertTrue(element.isHittable)
      let rect=scroll.frame.intersection(app.frame),mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
      XCTAssertGreaterThanOrEqual(element.frame.minY,rect.minY+4)
      XCTAssertLessThanOrEqual(element.frame.maxY,mini.exists ? min(rect.maxY,mini.frame.minY-8)-4:rect.maxY-4)
    }
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    openSettings(app,page:"accounts")
    selectAccountTab(app,platform:provider)
    let toggleImport=app.buttons["toggle-manual-import-"+provider]
    if toggleImport.waitForExistence(timeout:5){reach(toggleImport);toggleImport.tap()}
    let suffix=provider=="wy" ? "":"-"+provider,platform=qq ? "QQ":kg ? "Kugou":mvs ? "NetEase MV":albums ? "NetEase album":"NetEase"
    let prefix=mvs ? "account-mvs":albums ? "account-albums":"account-playlists"+suffix
    let login=app.buttons[prefix+"-login"],required=app.staticTexts[prefix+"-login-required"],load=app.buttons[prefix+"-load"]
    reach(login);XCTAssertTrue(required.exists);XCTAssertFalse(load.exists);image("Real \(platform) playlist entry without a saved account")
    login.tap()
    if kg {
      let qr=app.images["kugou-login-qr"]
      XCTAssertTrue(app.staticTexts["kugou-login-waiting"].waitForExistence(timeout:25));XCTAssertTrue(qr.waitForExistence(timeout:10));reach(qr)
      XCTAssertEqual(qr.frame.width,240,accuracy:1);XCTAssertEqual(qr.frame.height,240,accuracy:1)
      image("Real Kugou official QR opened from playlist entry")
      if let photoMode {
        let save=app.buttons["kugou-login-save-photo"];reach(save);save.tap()
        let springboard=XCUIApplication(bundleIdentifier:"com.apple.springboard"),alert=springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout:15) else { XCTFail("Saving must request actual add-only permission on its first use"); return }
        let details=XCTAttachment(string:springboard.debugDescription);details.name="Actual add-only Photos permission controls";details.lifetime = .keepAlways;add(details)
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@ OR label CONTAINS %@","add","添加")).firstMatch.exists,"The system request must describe adding photos")
        image("Real add-only Photos permission request")
        let pattern=photoMode=="deny" ? "^(Don.t Allow|不允许)$":"(?i)^(allow.*(add|added).*|.*add.*only|允许.*添加.*|只添加.*|允许|allow|好|ok)$"
        let response=alert.buttons.matching(NSPredicate(format:"label MATCHES %@",pattern)).firstMatch
        guard response.waitForExistence(timeout:5) else { XCTFail("Actual permission response must be identified"); return };response.tap()
        let status=app.staticTexts[photoMode=="deny" ? "kugou-qr-photo-denied":"kugou-qr-photo-saved"]
        XCTAssertTrue(status.waitForExistence(timeout:25));XCTAssertTrue(qr.exists,"Permission alert inactivity must not cancel the login")
        reach(status);image(photoMode=="deny" ? "Real QR photo permission denied without saving":"Real QR photo saved with add-only permission")
        if photoMode=="allow" {
          XCUIDevice.shared.press(.home);RunLoop.current.run(until:Date().addingTimeInterval(2));app.activate()
          XCTAssertTrue(qr.waitForExistence(timeout:10));XCTAssertFalse(app.staticTexts["kugou-login-cancelled"].exists)
          reach(qr);image("Real saved QR handoff survives background and foreground")
        }
      }
      let cancel=app.buttons["cancel-music-login-kg"];reach(cancel);cancel.tap()
      XCTAssertTrue(app.staticTexts["kugou-login-cancelled"].waitForExistence(timeout:10));XCTAssertTrue(waitForGone(qr,timeout:10))
      reach(login);XCTAssertTrue(required.exists);XCTAssertFalse(load.exists)
      image("Real Kugou playlist entry after QR cancellation")
    } else {
      let bar=app.navigationBars[qq ? "QQ 音乐登录":"网易云登录"];XCTAssertTrue(bar.waitForExistence(timeout:20))
    let loaded=waitForGone(app.activityIndicators[qq ? "music-web-login-loading-tx":"music-web-login-loading-wy"],timeout:45)
    if !loaded {
      let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual \(platform) loading failure hierarchy";tree.lifetime = .keepAlways;add(tree)
      image("Actual \(platform) document while loading indicator remains")
    }
    XCTAssertTrue(loaded)
    let web=app.webViews.firstMatch;XCTAssertTrue(web.waitForExistence(timeout:15))
    XCTAssertTrue(web.descendants(matching:.any).matching(NSPredicate(format:"label MATCHES %@",qq ? ".*(QQ|帐号|账号|授权|登录|Login).*":".*(网易|云音乐|登录|手机号|扫码).*" )).firstMatch.waitForExistence(timeout:35))
    image("Real official \(platform) page opened from account playlist entry")
    bar.buttons["关闭"].tap();XCTAssertTrue(waitForGone(bar,timeout:15));reach(login);XCTAssertTrue(required.exists);XCTAssertFalse(load.exists)
    }
    app.terminate();app.launch();openSettings(app,page:"accounts");selectAccountTab(app,platform:provider);if toggleImport.waitForExistence(timeout:5){reach(toggleImport);toggleImport.tap()};reach(login);XCTAssertTrue(required.exists);XCTAssertFalse(load.exists);XCTAssertFalse(app.buttons[kg ? "remove-music-account-kg":qq ? "verify-music-account-tx":"verify-music-account-wy"].exists);image("Real \(platform) playlist remains unauthenticated after cancellation and restart")
  }
  func testLiveQQWebLogin() throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){
      XCTAssertTrue(element.waitForExistence(timeout:15))
      for _ in 0..<8 {if waitForHittable(element,timeout:0.3){return};app.swipeUp()}
      XCTAssertTrue(waitForHittable(element,timeout:5))
    }
    openSettings(app,page:"accounts")
    selectAccountTab(app,platform:"tx")
    let qq=app.buttons["login-music-account-tx"]
    reach(qq);image("Real QQ official account entry with public audio library")
    qq.tap()
    let navigation=app.navigationBars["QQ 音乐登录"]
    XCTAssertTrue(navigation.waitForExistence(timeout:20))
    XCTAssertTrue(waitForGone(app.activityIndicators["music-web-login-loading-tx"],timeout:40),"Wait for the official document to finish loading before exercising its form")
    let web=app.webViews.firstMatch
    XCTAssertTrue(web.waitForExistence(timeout:15))
    let officialContent=web.descendants(matching:.any).matching(NSPredicate(format:"label MATCHES %@",".*(QQ|帐号|账号|授权|登录|Login).*" )).firstMatch
    XCTAssertTrue(officialContent.waitForExistence(timeout:35),"The actual official login page must render; a native window alone is insufficient")
    let passwordMode=web.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["账号密码登录","帐号密码登录","密码登录"])).firstMatch
    if passwordMode.waitForExistence(timeout:10){XCTAssertTrue(waitForHittable(passwordMode,timeout:5));passwordMode.tap()}
    XCTAssertTrue(web.secureTextFields.firstMatch.waitForExistence(timeout:20),"A usable official password form must be reachable without QQ-app launch")
    XCTAssertTrue(web.textFields.firstMatch.exists,"The official account field must be present")
    image("Real QQ official web page without credentials")
    let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Real QQ official page accessibility";hierarchy.lifetime = .keepAlways;add(hierarchy)
    let oldErrors=web.staticTexts.allElementsBoundByIndex.map(\.label).filter{$0.contains("输入")&&($0.contains("帐号")||$0.contains("账号"))}
    let submit=web.buttons["登录"].firstMatch
    XCTAssertTrue(waitForHittable(submit,timeout:10));submit.tap()
    let emptyPrompt=web.staticTexts.matching(NSPredicate(format:"label MATCHES %@","^你还没有输入[帐账]号[！!]$")).firstMatch
    let emptyAccount=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      emptyPrompt.exists && self.waitForHittable(emptyPrompt,timeout:0.2)
    },object:nil)
    let emptyResult=XCTWaiter.wait(for:[emptyAccount],timeout:15)
    let observedErrors=web.staticTexts.allElementsBoundByIndex.map(\.label).filter{$0.contains("输入")&&($0.contains("帐号")||$0.contains("账号"))}
    let promptState=XCTAttachment(string:"Before submission: \(oldErrors)\nAfter submission: \(observedErrors)");promptState.name="Real QQ empty account prompt observations";promptState.lifetime = .keepAlways;add(promptState)
    if emptyResult != .completed {
      image("Real QQ empty account assertion failure")
      let failed=XCTAttachment(string:app.debugDescription);failed.name="Real QQ empty account failure accessibility";failed.lifetime = .keepAlways;add(failed)
    }
    XCTAssertEqual(emptyResult,.completed,"The real official form must visibly reject an empty account without sending private credentials")
    image("Real QQ official empty account validation")
    navigation.buttons["关闭"].tap()
    XCTAssertTrue(waitForGone(navigation,timeout:10))
    XCTAssertTrue(app.staticTexts["登录已取消"].waitForExistence(timeout:10))
    reach(qq);image("Real QQ login cancelled without account")
    qq.tap();XCTAssertTrue(navigation.waitForExistence(timeout:15));navigation.buttons["关闭"].tap()
    XCTAssertTrue(waitForGone(navigation,timeout:10))
    app.terminate();app.launch();openSettings(app,page:"accounts");selectAccountTab(app,platform:"tx");reach(qq)
    XCTAssertFalse(app.buttons["verify-music-account-tx"].exists,"An anonymous or cancelled login must not create an account")
    image("Real QQ cancelled login remains logged out after restart")
    selectAccountTab(app,platform:"wy")
    let netease=app.buttons["login-music-account-wy"]
    for _ in 0..<8 {if waitForHittable(netease,timeout:0.3){break};app.swipeDown()}
    XCTAssertTrue(waitForHittable(netease,timeout:5));netease.tap()
    let wyNavigation=app.navigationBars["网易云登录"]
    XCTAssertTrue(wyNavigation.waitForExistence(timeout:15));wyNavigation.buttons["关闭"].tap()
    XCTAssertTrue(waitForGone(wyNavigation,timeout:10))
    XCTAssertFalse(app.buttons["暂停"].exists,"Account entry and cancellation must preserve the paused real-audio playback intent")
  }
  func testLiveKugouQrLogin() throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch();app.activate()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){
      XCTAssertTrue(element.waitForExistence(timeout:15))
      for _ in 0..<10 {if waitForHittable(element,timeout:0.3){return};app.swipeUp()}
      XCTAssertTrue(waitForHittable(element,timeout:5))
    }
    openSettings(app,page:"accounts")
    selectAccountTab(app,platform:"kg")
    let login=app.buttons["login-music-account-kg"],qr=app.images["kugou-login-qr"]
    reach(login);image("Real Kugou account entry with public audio library")
    login.tap();XCTAssertTrue(app.staticTexts["kugou-login-waiting"].waitForExistence(timeout:25))
    XCTAssertTrue(qr.waitForExistence(timeout:10),"The official PNG must be rendered, not only a loading placeholder")
    reach(qr)
    let viewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-accounts").firstMatch
    let completeQr=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let frame=qr.frame,bounds=viewport.frame
      return frame.minY>=bounds.minY+4 && frame.maxY<=bounds.maxY-4
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[completeQr],timeout:10),.completed,"The complete real QR must fit inside the content viewport above the player")
    image("Real Kugou official anonymous QR waiting")
    XCTAssertEqual(qr.frame.width,240,accuracy:1);XCTAssertEqual(qr.frame.height,240,accuracy:1)
    let cancel=app.buttons["cancel-music-login-kg"]
    // The stable action row precedes the image; scroll back if needed.
    for _ in 0..<6 {if waitForHittable(cancel,timeout:0.3){break};app.swipeDown()}
    XCTAssertTrue(waitForHittable(cancel,timeout:5));cancel.tap()
    XCTAssertTrue(app.staticTexts["kugou-login-cancelled"].waitForExistence(timeout:10));XCTAssertTrue(waitForGone(qr,timeout:5))
    reach(login);login.tap();XCTAssertTrue(qr.waitForExistence(timeout:25))
    XCTAssertTrue(app.staticTexts["kugou-login-expired"].waitForExistence(timeout:135),"A real anonymous QR must expire without creating an account")
    XCTAssertTrue(waitForGone(qr,timeout:5));reach(login);image("Real Kugou QR expiry clears the image and allows retry")
    login.tap();XCTAssertTrue(qr.waitForExistence(timeout:25))
    let back=app.buttons["settings-back"]
    XCTAssertTrue(waitForHittable(back,timeout:5));back.tap()
    XCTAssertTrue(waitForGone(qr,timeout:10))
    openSettings(app,page:"accounts");reach(login)
    XCTAssertTrue(app.staticTexts["kugou-login-cancelled"].waitForExistence(timeout:10));XCTAssertFalse(qr.exists)
    image("Real Kugou leaving account page cancels the QR")
    login.tap();XCTAssertTrue(qr.waitForExistence(timeout:25))
    XCUIDevice.shared.press(.home);app.activate()
    XCTAssertTrue(app.staticTexts["kugou-login-cancelled"].waitForExistence(timeout:15));XCTAssertTrue(waitForGone(qr,timeout:5))
    image("Real Kugou background cancellation clears the QR")
    app.terminate();app.launch();openSettings(app,page:"accounts");reach(login)
    XCTAssertFalse(app.buttons["remove-music-account-kg"].exists,"No unscanned, expired or cancelled challenge can create a saved account")
    XCTAssertFalse(qr.exists);image("Real Kugou anonymous login remains logged out after restart")
    XCTAssertFalse(app.buttons["暂停"].exists,"The paused real-audio playback intent must remain unchanged")
  }
  func testLiveSearchAssistance() throws { try exerciseSearchAssistance(platform:"wy",name:"网易云") }
  func testLiveMiguSearchAssistance() throws { try exerciseSearchAssistance(platform:"mg",name:"咪咕") }
  private func exerciseSearchAssistance(platform:String,name:String) throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ item:XCUIElement){
      for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};let keyboard=app.keyboards.firstMatch,upper:CGFloat=160,lower=min(app.frame.height-240,keyboard.exists ? keyboard.frame.minY-app.frame.minY-80 : app.frame.height-240),down=item.exists && item.frame.midY-app.frame.minY<(upper+lower)/2,origin=app.coordinate(withNormalizedOffset:.zero);origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? upper:lower)).press(forDuration:0.05,thenDragTo:origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? lower:upper)))}
      XCTAssertTrue(waitForHittable(item,timeout:5))
    }
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"));RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let clearHistory=app.buttons["search-history-clear"]
    if clearHistory.exists{reach(clearHistory);clearHistory.tap()}
    let wy=app.descendants(matching:.any).matching(identifier:name).firstMatch;reach(wy);wy.tap()
    let hot=app.buttons["search-public-hot-\(platform)-0"];XCTAssertTrue(hot.waitForExistence(timeout:30));reach(hot)
    let hotQuery=hot.label.components(separatedBy:"：").dropFirst().joined(separator:"：");XCTAssertFalse(hotQuery.isEmpty)
    image("Real public \(name) hot keywords after empty history");hot.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertEqual(query.value as? String,hotQuery)
    XCTAssertTrue(app.buttons["search-track-\(platform)-0"].waitForExistence(timeout:45));XCTAssertTrue(app.buttons["search-history-0"].waitForExistence(timeout:10)==false,"History is hidden while results are visible")
    let clear=app.buttons["search-clear"];reach(clear);clear.tap();reach(query);query.tap();for character in "love"{query.typeText(String(character))}
    let typed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","love"),object:query);XCTAssertEqual(XCTWaiter.wait(for:[typed],timeout:10),.completed)
    let suggestion=app.buttons["search-public-suggest-\(platform)-0"]
    let fresh=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND label CONTAINS[cd] %@","love"),object:suggestion);XCTAssertEqual(XCTWaiter.wait(for:[fresh],timeout:30),.completed)
    XCTAssertTrue(suggestion.isHittable,"Suggestions must be directly reachable beside the input without dismissing the keyboard");XCTAssertTrue(app.keyboards.firstMatch.exists)
    let suggestedQuery=suggestion.label.components(separatedBy:"：").dropFirst().joined(separator:"：");XCTAssertFalse(suggestedQuery.isEmpty)
    image("Real public \(name) typed suggestions with keyboard");suggestion.tap()
    XCTAssertEqual(query.value as? String,suggestedQuery);XCTAssertTrue(app.buttons["search-track-\(platform)-0"].waitForExistence(timeout:45))
    let heading=app.staticTexts[name+(platform=="mg" ? "匹配建议":"搜索建议")];XCTAssertFalse(heading.exists);reach(query);query.tap();XCTAssertTrue(heading.waitForExistence(timeout:15),"Refocusing the submitted query must also offer public suggestions")
    reach(clear);clear.tap();XCTAssertTrue(clearHistory.waitForExistence(timeout:10));reach(clearHistory);clearHistory.tap()
    app.terminate();app.launch();app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let restoredSource=app.descendants(matching:.any).matching(identifier:name).firstMatch;reach(restoredSource);restoredSource.tap()
    XCTAssertFalse(app.buttons["search-history-0"].exists);XCTAssertTrue(app.buttons["search-public-hot-\(platform)-0"].waitForExistence(timeout:30))
    image("Real public \(name) hot words after restart with cleared history")
    player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);XCTAssertFalse(app.buttons["暂停"].exists)
    let paused=progress.value as? String;RunLoop.current.run(until:Date().addingTimeInterval(3));XCTAssertEqual(progress.value as? String,paused,"Keyword selection must not replace or start the authoritative music queue")
    image("Real public \(name) assistance retains the paused original audio")
  }
  func testLiveCatalogFavorites() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ item:XCUIElement){
      for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};let keyboard=app.keyboards.firstMatch,upper:CGFloat=160,lower=min(app.frame.height-240,keyboard.exists ? keyboard.frame.minY-app.frame.minY-80 : app.frame.height-240),down=item.exists && item.frame.midY-app.frame.minY<(upper+lower)/2,origin=app.coordinate(withNormalizedOffset:.zero);origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? upper:lower)).press(forDuration:0.05,thenDragTo:origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? lower:upper)))}
      if !waitForHittable(item,timeout:5){image("Real catalog navigation failure")};XCTAssertTrue(waitForHittable(item,timeout:5))
    }
    func saved(_ label:String){let expectation=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@",label),object:app.buttons["catalog-favorite"]);XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:15),.completed)}
    func zero(){let expectation=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","0 项本机收藏"),object:app.staticTexts["saved-catalogs-count"]);XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:15),.completed)}
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch;XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"));RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before);app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"search-kind-album").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch.tap()
    let albumField=app.textFields["搜索专辑"];albumField.tap();for c in "Ed Sheeran"{albumField.typeText(String(c))};albumField.typeText("\n")
    let album=app.buttons["search-album-tx-0"];XCTAssertTrue(album.waitForExistence(timeout:45));reach(album);album.tap();let back=app.buttons["返回搜索结果"];XCTAssertTrue(back.waitForExistence(timeout:15));let favorite=app.buttons["catalog-favorite"];reach(favorite);favorite.tap();saved("已收藏专辑（本机）");image("Real public album saved as a local catalog entry")
    favorite.tap();XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:5));app.alerts.buttons["取消"].tap();saved("已收藏专辑（本机）");back.tap()
    let mvType=app.descendants(matching:.any).matching(identifier:"search-kind-mv").firstMatch;reach(mvType);mvType.tap();let migu=app.descendants(matching:.any).matching(identifier:"咪咕").firstMatch;reach(migu);migu.tap();let mv=app.buttons["search-mv-mg-0"];XCTAssertTrue(mv.waitForExistence(timeout:45));reach(mv);mv.tap();XCTAssertTrue(app.buttons["mv-back"].waitForExistence(timeout:15));favorite.tap();saved("已收藏MV（本机）");image("Real public Migu MV metadata saved without inventing a web page");app.buttons["mv-back"].tap()
    let playlistType=app.descendants(matching:.any).matching(identifier:"search-kind-playlist").firstMatch;reach(playlistType);playlistType.tap();let netease=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch;reach(netease);netease.tap();let clear=app.buttons["search-clear"];reach(clear);clear.tap();let playlistField=app.textFields["搜索歌单"];playlistField.tap();for c in "欧美热歌榜"{playlistField.typeText(String(c))};playlistField.typeText("\n")
    let official=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ AND label CONTAINS %@","网易云欧美热歌榜","作者网易云音乐")).firstMatch;XCTAssertTrue(official.waitForExistence(timeout:60));reach(official);official.tap();XCTAssertTrue(back.waitForExistence(timeout:15));reach(favorite);favorite.tap();saved("已收藏歌单（本机）");image("Real official public playlist saved independently of a song copy");back.tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let albumDirectory=app.buttons["saved-catalogs-open-album"];reach(albumDirectory);albumDirectory.tap();let albumRow=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","saved-catalog-album:tx:")).firstMatch;XCTAssertTrue(albumRow.waitForExistence(timeout:10));app.buttons["saved-catalogs-refresh"].tap();XCTAssertTrue(app.staticTexts["已重新读取本机收藏"].waitForExistence(timeout:10));image("Real saved album directory rereads its persisted public identity");app.buttons["saved-catalogs-close"].tap()
    app.terminate();app.launch();app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();reach(albumDirectory);albumDirectory.tap();XCTAssertTrue(albumRow.waitForExistence(timeout:10));image("Real catalog favorite survives application restart");albumRow.tap();let albumBack=app.buttons["返回收藏专辑"];XCTAssertTrue(albumBack.waitForExistence(timeout:15));XCTAssertTrue(app.otherElements["discovery-track-0"].waitForExistence(timeout:45));reach(favorite);saved("已收藏专辑（本机）");favorite.tap();app.alerts.buttons["取消"].tap();saved("已收藏专辑（本机）");favorite.tap();app.alerts.buttons["移除收藏"].tap();saved("收藏专辑（本机）");image("Real album cancellation changes the shared saved catalog membership");albumBack.tap();zero();app.buttons["saved-catalogs-close"].tap()
    for (kind,label) in [("mv","MV"),("playlist","歌单")] {
      let directory=app.buttons["saved-catalogs-open-\(kind)"];reach(directory);directory.tap();let row=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","saved-catalog-\(kind):")).firstMatch;XCTAssertTrue(row.waitForExistence(timeout:10));image("Real persisted saved \(kind) directory uses its original platform")
      if kind=="mv"{row.tap();XCTAssertTrue(app.buttons["mv-back"].waitForExistence(timeout:10));saved("已收藏MV（本机）");app.buttons["mv-back"].tap()}
      let remove=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","saved-catalog-remove-\(kind):")).firstMatch;reach(remove);remove.tap();app.alerts.buttons["取消"].tap();XCTAssertTrue(row.exists);remove.tap();app.alerts.buttons["移除收藏"].tap();zero();XCTAssertFalse(row.exists);image("Real \(label) catalog cleanup retains an honest empty directory");app.buttons["saved-catalogs-close"].tap()
    }
    reach(player);player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(play.waitForExistence(timeout:10));XCTAssertFalse(app.buttons["暂停"].exists);let paused=progress.value as? String;RunLoop.current.run(until:Date().addingTimeInterval(3));XCTAssertEqual(progress.value as? String,paused);app.buttons["收起播放页"].tap()
  }
  func testLiveMVSearch() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ item:XCUIElement){
      for _ in 0..<18{
        if waitForHittable(item,timeout:0.2){return}
        let keyboard=app.keyboards.firstMatch
        let upper:CGFloat=160,lower=min(app.frame.height-240,keyboard.exists ? keyboard.frame.minY-app.frame.minY-80 : app.frame.height-240)
        let down=item.exists && item.frame.midY-app.frame.minY<(upper+lower)/2
        let origin=app.coordinate(withNormalizedOffset:.zero)
        let from=origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? upper:lower)),to=origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? lower:upper))
        from.press(forDuration:0.05,thenDragTo:to)
      }
      if !waitForHittable(item,timeout:5){image("Real MV navigation target not reachable")}
      XCTAssertTrue(waitForHittable(item,timeout:5))
    }
    func loaded(){XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout:30));let status=app.staticTexts["mv-page-status"],ready=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","页面已载入"),object:app.staticTexts["mv-page-status"]);let result=XCTWaiter.wait(for:[ready],timeout:45);if result != .completed{image("Real MV document readiness failure")};XCTAssertEqual(result,.completed,"Actual MV state: \(status.label)");let token=app.staticTexts["mv-title"].label.components(separatedBy:" ").first ?? "";let body=app.webViews.firstMatch.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS[c] %@",token)).firstMatch;XCTAssertTrue(body.waitForExistence(timeout:20),"The official document must contain its own public MV title")}
    func tab(_ name:String){
      let item=app.descendants(matching:.any).matching(identifier:"tab-"+name).firstMatch
      XCTAssertTrue(item.waitForExistence(timeout:15));item.tap()
      func selected()->Bool{let deadline=Date().addingTimeInterval(2);repeat{if item.isSelected{return true};RunLoop.current.run(until:Date().addingTimeInterval(0.1))}while Date()<deadline;return item.isSelected}
      if !selected(){XCTAssertTrue(item.isHittable);item.tap()}
      XCTAssertTrue(selected(),"Library tab must actually become selected")
    }
    tab("library");let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;XCTAssertTrue(local.waitForExistence(timeout:15));reach(local);local.tap()
    var localTrack=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Shape of You")).firstMatch
    if !localTrack.waitForExistence(timeout:3){
      let importer=app.buttons["导入音频文件"];XCTAssertTrue(importer.waitForExistence(timeout:10));importer.tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app)
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))
      localTrack=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Shape of You")).firstMatch
    }
    XCTAssertTrue(localTrack.waitForExistence(timeout:10));localTrack.tap();app.buttons["收起本地音频"].tap()
    let seedPlayer=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(seedPlayer.waitForExistence(timeout:15));seedPlayer.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Shape of You")).firstMatch.waitForExistence(timeout:10));let seedPlay=app.buttons["播放"].firstMatch;if seedPlay.waitForExistence(timeout:3){seedPlay.tap()}
    let seedProgress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let seedBefore=seedProgress.value as? String ?? "";XCTAssertTrue(seedBefore.contains("/ 3:53"));RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(seedProgress.value as? String,seedBefore)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    let recent=app.buttons["最近播放"];reach(recent);recent.tap()
    let realSong=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Shape of You")).firstMatch;reach(realSong);realSong.tap()
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Shape of You")).firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["收起播放页"].firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"search-kind-mv").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch.tap()
    let field=app.textFields["搜索MV"];XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();for character in "Ed Sheeran"{field.typeText(String(character))};XCTAssertEqual(field.value as? String,"Ed Sheeran");field.typeText("\n")
    let first=app.buttons["search-mv-tx-0"];XCTAssertTrue(first.waitForExistence(timeout:45));RunLoop.current.run(until:Date().addingTimeInterval(3));image("Real public MV search keeps source performer duration and widescreen artwork")
    first.tap();let back=app.buttons["mv-back"];XCTAssertTrue(back.waitForExistence(timeout:15));XCTAssertTrue(app.staticTexts["mv-source"].label.contains("QQ音乐"));XCTAssertTrue(app.staticTexts["mv-source"].label.contains("Ed Sheeran"));loaded();image("Real QQ MV official page is separate from the music queue")
    app.buttons["mv-refresh"].tap();loaded();image("Real MV official page refresh preserves its source and title")
    back.tap();XCTAssertTrue(first.waitForExistence(timeout:10));reach(first);first.press(forDuration:1);XCTAssertTrue(back.waitForExistence(timeout:10));loaded();back.tap()
    for (platform,label) in [("wy","网易云"),("kg","酷狗"),("kw","酷我")] {
      let selector=app.descendants(matching:.any).matching(identifier:label).firstMatch;reach(selector);selector.tap()
      let result=app.buttons["search-mv-\(platform)-0"];XCTAssertTrue(result.waitForExistence(timeout:45));reach(result);result.tap();XCTAssertTrue(back.waitForExistence(timeout:10));XCTAssertTrue(app.staticTexts["mv-source"].label.contains(label));loaded();image("Real \(platform) MV opens its own official detail page");back.tap()
    }
    let migu=app.descendants(matching:.any).matching(identifier:"咪咕").firstMatch;reach(migu);migu.tap();let mg=app.buttons["search-mv-mg-0"];XCTAssertTrue(mg.waitForExistence(timeout:45));reach(mg);mg.tap();XCTAssertTrue(back.waitForExistence(timeout:10))
    loaded();image("Real Migu MV opens its verified anonymous official share page");app.buttons["mv-refresh"].tap();loaded();image("Real Migu MV official share page refresh preserves its source and title");back.tap()
    let qq=app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch;reach(qq);qq.tap();XCTAssertTrue(first.waitForExistence(timeout:45));let more=app.buttons["mv-search-more-tx"];reach(more);more.tap();let next=app.buttons["search-mv-tx-30"];XCTAssertTrue(next.waitForExistence(timeout:45));reach(next);image("Real MV search appends a second public result page")
    let clear=app.buttons["search-clear"];reach(clear);clear.tap();reach(field);field.tap();for c in "Taylor Swift"{field.typeText(String(c))}
    let artistType=app.descendants(matching:.any).matching(identifier:"search-kind-artist").firstMatch;reach(artistType);artistType.tap();let artistField=app.textFields["搜索艺术家"];XCTAssertEqual(artistField.value as? String,"Taylor Swift");XCTAssertTrue(app.buttons["search-artist-tx-0"].waitForExistence(timeout:45));image("Real pending search draft survives a result type change")
    reach(clear);clear.tap();artistField.tap();for c in "Ed Sheeran"{artistField.typeText(String(c))};let netease=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch;reach(netease);netease.tap();XCTAssertEqual(artistField.value as? String,"Ed Sheeran");XCTAssertTrue(app.buttons["search-artist-wy-0"].waitForExistence(timeout:45));image("Real pending search draft survives a platform change")
    reach(player);player.tap();XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Shape of You")).firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10));XCTAssertFalse(app.buttons["暂停"].exists);let paused=progress.value as? String;RunLoop.current.run(until:Date().addingTimeInterval(3));XCTAssertEqual(progress.value as? String,paused);app.buttons["收起播放页"].firstMatch.tap()
  }
  func testLiveMVMediaLifecycle() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func text(_ name:String){let value=XCTAttachment(string:name);value.name="MV media lifecycle diagnostic";value.lifetime = .keepAlways;add(value)}
    func reach(_ item:XCUIElement){
      for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};let keyboard=app.keyboards.firstMatch,upper:CGFloat=160,lower=min(app.frame.height-240,keyboard.exists ? keyboard.frame.minY-app.frame.minY-80 : app.frame.height-240),down=item.exists && item.frame.midY-app.frame.minY<(upper+lower)/2,origin=app.coordinate(withNormalizedOffset:.zero);origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? upper:lower)).press(forDuration:0.05,thenDragTo:origin.withOffset(CGVector(dx:app.frame.width/2,dy:down ? lower:upper)))}
      if !waitForHittable(item,timeout:5){image("Real MV media lifecycle navigation failure")};XCTAssertTrue(waitForHittable(item,timeout:5))
    }
    func mediaValue(_ expected:String,timeout:TimeInterval=20,alternate:String?=nil){
      let status=app.staticTexts["mv-media-status"];XCTAssertTrue(status.waitForExistence(timeout:20))
      let predicate=alternate.map{NSPredicate(format:"value CONTAINS %@ OR value CONTAINS %@",expected,$0)} ?? NSPredicate(format:"value CONTAINS %@",expected),expectation=XCTNSPredicateExpectation(predicate:predicate,object:status)
      let result=XCTWaiter.wait(for:[expectation],timeout:timeout);if result != .completed{image("Unexpected real MV media state for \(expected)")};XCTAssertEqual(result,.completed,"Actual MV media state: \(String(describing:status.value))")
    }
    openLocalAudioFromLibrary(app)
    let importer=app.buttons["导入音频文件"];XCTAssertTrue(importer.waitForExistence(timeout:10));importer.tap();selectLocalFixture("Synthetic Tagged Tone",in:app);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))
    let localField=app.textFields["搜索本地歌曲艺术家专辑"];XCTAssertTrue(localField.waitForExistence(timeout:10));localField.tap();for character in "Synthetic Tagged Tone"{localField.typeText(String(character))};localField.typeText("\n");let localTrack=app.buttons["local-track-0"];XCTAssertTrue(localTrack.waitForExistence(timeout:10));localTrack.tap();app.buttons["收起本地音频"].tap()
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap();XCTAssertTrue(app.staticTexts["Synthetic tagged tone"].firstMatch.waitForExistence(timeout:10))
    let playMusic=app.buttons["播放"].firstMatch;if playMusic.waitForExistence(timeout:3){playMusic.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch;XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:15));let playing=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(3));XCTAssertNotEqual(progress.value as? String,playing)
    app.buttons["暂停"].firstMatch.tap();let paused=progress.value as? String ?? "";app.buttons["收起播放页"].firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"search-kind-mv").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"酷狗").firstMatch.tap()
    let field=app.textFields["搜索MV"];XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();for character in "Ed Sheeran"{field.typeText(String(character))};field.typeText("\n")
    let first=app.buttons["search-mv-kg-0"];XCTAssertTrue(first.waitForExistence(timeout:45));reach(first);first.tap();XCTAssertTrue(app.buttons["mv-back"].waitForExistence(timeout:15))
    let ready=NSPredicate(format:"label == %@","页面已载入");XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:ready,object:app.staticTexts["mv-page-status"])],timeout:45),.completed)
    let page=app.webViews.firstMatch;XCTAssertTrue(page.waitForExistence(timeout:20));text("Opened public Kugou MV: \(app.staticTexts["mv-title"].label)\n\(app.debugDescription)")
    let status=app.staticTexts["mv-media-status"];XCTAssertTrue(status.waitForExistence(timeout:20));let initial=NSPredicate(format:"value CONTAINS %@ OR value CONTAINS %@ OR value CONTAINS %@","media:none","media:paused","media:playing");XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:initial,object:status)],timeout:20),.completed,"Actual initial MV state: \(String(describing:status.value))")
    func isPlaying()->Bool{String(describing:status.value).contains("media:playing")}
    let play=page.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["播放","Play"])).firstMatch
    if play.waitForExistence(timeout:5)&&play.isHittable{play.tap();text("Tapped the visible public Kugou native play control")}else if !isPlaying(){page.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.42)).tap();text("The public Kugou video exposed no play control; tapped its visible media region")}
    RunLoop.current.run(until:Date().addingTimeInterval(3));if !isPlaying(){if play.exists&&play.isHittable{play.tap()}else{page.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.42)).tap()}}
    mediaValue("media:playing",timeout:30);image("Real Kugou MV media reaches WebKit playing state");text("Playing state: \(String(describing:status.value))\n\(page.debugDescription)")
    app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap();RunLoop.current.run(until:Date().addingTimeInterval(1))
    let close=app.buttons.matching(identifier:"Close Button").firstMatch
    let nativeFullscreen=close.waitForExistence(timeout:5)
    if !nativeFullscreen && !String(describing:status.value).contains("fullscreen:fullscreen") {
      let fullscreen=page.descendants(matching:.button).matching(NSPredicate(format:"label CONTAINS[c] 'full screen' OR label CONTAINS[c] 'fullscreen' OR label CONTAINS '全屏'")).firstMatch
      XCTAssertTrue(fullscreen.waitForExistence(timeout:5),"Actual MV media state after playback: \(String(describing:status.value))");fullscreen.tap()
    }
    if nativeFullscreen {
      image("Real Kugou MV enters native fullscreen");text("Native video fullscreen observed; WKWebView reported \(String(describing:status.value))")
    }else{mediaValue("fullscreen:fullscreen",timeout:15);image("Real Kugou MV enters WebKit fullscreen")}
    XCUIDevice.shared.press(.home);RunLoop.current.run(until:Date().addingTimeInterval(2));app.activate();mediaValue("media:suspended",timeout:20,alternate:"media:paused");let background=String(describing:app.staticTexts["mv-media-status"].value);RunLoop.current.run(until:Date().addingTimeInterval(2));XCTAssertEqual(String(describing:app.staticTexts["mv-media-status"].value),background,"Backgrounded MV must not auto-resume");image("Real Kugou MV is suspended after backgrounding")
    app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap();RunLoop.current.run(until:Date().addingTimeInterval(1))
    if close.exists{close.tap()}else{let exit=page.descendants(matching:.button).matching(NSPredicate(format:"label CONTAINS[c] 'exit' OR label CONTAINS '退出' OR label CONTAINS '完成'")).firstMatch;XCTAssertTrue(exit.waitForExistence(timeout:5),"The fullscreen player must expose an exit control");exit.tap()}
    mediaValue("fullscreen:inline",timeout:15);text("Fullscreen lifecycle after exit: \(String(describing:status.value))")
    app.buttons["mv-back"].tap();XCTAssertTrue(player.waitForExistence(timeout:15));player.tap();XCTAssertTrue(app.staticTexts["Synthetic tagged tone"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10));XCTAssertFalse(app.buttons["暂停"].exists);XCTAssertEqual(progress.value as? String,paused,"Web MV lifecycle must not move the paused music position");image("Paused music and its queue survive the real MV media lifecycle")
  }
  func testLiveMiguArtistAlbums() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ item:XCUIElement){for _ in 0..<20{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5))}
    func image(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    XCTAssertTrue(app.buttons["打开播放页"].firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let artists=app.descendants(matching:.any).matching(identifier:"search-kind-artist").firstMatch;reach(artists);artists.tap()
    let migu=app.descendants(matching:.any).matching(identifier:"咪咕").firstMatch;reach(migu);migu.tap()
    let field=app.textFields["搜索艺术家"];reach(field);replaceText(field,with:"Ed Sheeran")
    let artist=app.buttons["search-artist-mg-0"];XCTAssertTrue(artist.waitForExistence(timeout:45));artist.tap()
    let first=app.otherElements["discovery-track-0"];XCTAssertTrue(first.waitForExistence(timeout:45))
    let albums=app.descendants(matching:.any).matching(identifier:"artist-tab-albums").firstMatch;reach(albums);albums.tap()
    let digital=app.buttons["discovery-item-0"];XCTAssertTrue(digital.waitForExistence(timeout:45));XCTAssertTrue(digital.label.contains("数字专辑"));image("Real Migu artist albums retain digital and ordinary catalog identities")
    reach(digital);digital.tap();XCTAssertTrue(first.waitForExistence(timeout:45))
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label == %@","咪咕音乐 · 已加载 7 / 7 首")).firstMatch.waitForExistence(timeout:10));XCTAssertEqual(app.staticTexts["album-artist"].label,"Ed Sheeran");image("Real Migu digital album has verified public tracks and metadata")
    func cancelImport(_ count:Int,publicOnly:Bool=false){let button=app.buttons["discovery-import-full"];reach(button);if publicOnly{XCTAssertEqual(button.label,"导入公开曲目到音乐库")};button.tap();let alert=app.alerts[publicOnly ? "导入公开曲目":"导入公开专辑"];XCTAssertTrue(alert.waitForExistence(timeout:45));XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","\(count) 首")).firstMatch.exists);if publicOnly{XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","未返回的曲目不在本次导入范围内")).firstMatch.exists)};image("Real Migu import preview \(count) tracks");alert.buttons["取消"].tap()}
    XCTAssertTrue(app.staticTexts["album-public-scope"].exists);cancelImport(7,publicOnly:true)
    let albumBack=app.buttons["返回艺术家专辑"];reach(albumBack);albumBack.tap()
    let normal=app.buttons["discovery-item-1"];XCTAssertTrue(normal.waitForExistence(timeout:15));reach(normal);normal.tap();XCTAssertTrue(first.waitForExistence(timeout:45))
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label == %@","咪咕音乐 · 已加载 25 / 25 首")).firstMatch.waitForExistence(timeout:10));image("Real Migu ordinary album has an independent verified track count")
    XCTAssertFalse(app.staticTexts["album-public-scope"].exists);cancelImport(25);reach(albumBack);albumBack.tap()
    let more=app.buttons["加载更多"];reach(more);more.tap();XCTAssertTrue(app.buttons["discovery-item-30"].waitForExistence(timeout:45))
    for _ in 0..<12{app.swipeDown()}
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label == %@","咪咕音乐 · 已加载 60 张专辑")).firstMatch.waitForExistence(timeout:10));image("Real Migu artist album pagination loads sixty entries")
    let back=app.buttons["返回搜索结果"];reach(back);back.tap();XCTAssertTrue(artist.waitForExistence(timeout:15))
    let albumKind=app.descendants(matching:.any).matching(identifier:"search-kind-album").firstMatch;reach(albumKind);albumKind.tap()
    let albumQuery=app.textFields["搜索专辑"];reach(albumQuery);replaceText(albumQuery,with:"No.6 Collaborations Project")
    let searched=app.buttons["search-album-mg-0"];XCTAssertTrue(searched.waitForExistence(timeout:45));XCTAssertTrue(searched.label.contains("No.6 Collaborations Project"));reach(searched);searched.tap();XCTAssertTrue(first.waitForExistence(timeout:45));XCTAssertTrue(app.staticTexts["album-public-scope"].exists);image("Real Migu album search preserves digital resource type")
    reach(back);back.tap();XCTAssertTrue(searched.waitForExistence(timeout:15));XCTAssertTrue(app.buttons["打开播放页"].firstMatch.exists);XCTAssertFalse(app.buttons["暂停"].exists)
  }
  func testLiveMiguArtistSongs() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ item:XCUIElement){for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5))}
    func image(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    let mini=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(mini.waitForExistence(timeout:15),"Wait for the saved paused player to finish restoring before browsing")
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let artists=app.descendants(matching:.any).matching(identifier:"search-kind-artist").firstMatch;reach(artists);artists.tap()
    let migu=app.descendants(matching:.any).matching(identifier:"咪咕").firstMatch;reach(migu);migu.tap()
    let field=app.textFields["搜索艺术家"];reach(field);replaceText(field,with:"Ed Sheeran")
    let artist=app.buttons["search-artist-mg-0"];XCTAssertTrue(artist.waitForExistence(timeout:45));XCTAssertTrue(artist.label.contains("Ed Sheeran"));reach(artist);artist.tap()
    let first=app.otherElements["discovery-track-0"];XCTAssertTrue(first.waitForExistence(timeout:45))
    let fifty=app.staticTexts.matching(NSPredicate(format:"label == %@","咪咕音乐 · 已加载 50 首")).firstMatch;XCTAssertTrue(fifty.waitForExistence(timeout:10));image("Real Migu artist ID catalog first fifty songs")
    // Filtering remains local to loaded rows and makes the real pagination
    // footer reachable without pretending that it searches the whole catalog.
    let filter=app.textFields["搜索已加载歌曲歌手专辑"];reach(filter);replaceText(filter,with:"nexus-no-match-artist-catalog")
    let more=app.buttons["加载更多"];reach(more);more.tap()
    let hundred=app.staticTexts.matching(NSPredicate(format:"label == %@","咪咕音乐 · 已加载 100 首")).firstMatch;XCTAssertTrue(hundred.waitForExistence(timeout:45));reach(hundred);image("Real Migu artist second page preserves local filter and loaded count")
    let clear=app.buttons["清空歌曲筛选"];reach(clear);clear.tap();XCTAssertTrue(first.waitForExistence(timeout:10))
    let refresh=app.buttons["刷新艺术家"];reach(refresh);refresh.tap();XCTAssertTrue(fifty.waitForExistence(timeout:45));XCTAssertTrue(first.waitForExistence(timeout:15))
    let back=app.buttons["返回搜索结果"];reach(back);back.tap();XCTAssertTrue(artist.waitForExistence(timeout:15));image("Real Migu artist returns to original search results")
    XCTAssertTrue(mini.exists,"Read-only artist browsing must keep the restored player available")
    XCTAssertFalse(app.buttons["暂停"].exists,"Artist browsing must not start playback")
  }
  func testLiveArtistSearch() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ item:XCUIElement){for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5))}
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    let searchTab=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch;XCTAssertTrue(searchTab.waitForExistence(timeout:10));searchTab.tap()
    app.descendants(matching:.any).matching(identifier:"search-kind-artist").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    let field=app.textFields["搜索艺术家"];XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();for character in "Ed Sheeran"{field.typeText(String(character))};XCTAssertEqual(field.value as? String,"Ed Sheeran");field.typeText("\n")
    let artist=app.buttons["search-artist-wy-0"];XCTAssertTrue(artist.waitForExistence(timeout:60));image("Real public artist search preserves platform and source summary")
    artist.tap();let back=app.buttons["返回搜索结果"];XCTAssertTrue(back.waitForExistence(timeout:15));let first=app.otherElements["discovery-track-0"]
    XCTAssertTrue(first.waitForExistence(timeout:45));XCTAssertTrue(app.staticTexts["artist-search-counts"].exists);XCTAssertTrue(app.staticTexts["artist-detail-counts"].exists);XCTAssertTrue(app.staticTexts["artist-popular-scope"].exists)
    image("Real artist popular collection retains separate search and detail counts")
    let firstSong=app.buttons.matching(NSPredicate(format:"label IN %@",["播放Shape of You","选择Shape of You","取消选择Shape of You"])).firstMatch;reach(firstSong);firstSong.press(forDuration:1)
    let all=app.buttons["discovery-select-all"];reach(all);all.tap();let bar=app.otherElements["discovery-selection-bar"];XCTAssertTrue(bar.label.contains("50 / 50"));image("Real artist selection is scoped to fifty loaded songs")
    app.buttons["discovery-cancel-selection"].tap();reach(firstSong);firstSong.press(forDuration:1)
    let second=app.buttons["选择Galway Girl"].firstMatch;reach(second);second.tap()
    let favorite=app.buttons["discovery-action-收藏"];reach(favorite);favorite.tap();XCTAssertTrue(app.staticTexts["已收藏 2 首"].waitForExistence(timeout:15))
    for index in 0...1 {let more=app.buttons["discovery-more-\(index)"];reach(more);more.tap();let remove=app.buttons["discovery-action-取消本地收藏"];XCTAssertTrue(remove.waitForExistence(timeout:10));remove.tap();XCTAssertTrue(waitForGone(remove,timeout:10))}
    image("Real artist batch favorite and explicit cleanup use the shared library")
    let albums=app.descendants(matching:.any).matching(identifier:"artist-tab-albums").firstMatch;reach(albums);albums.tap();XCTAssertTrue(app.buttons["discovery-item-0"].waitForExistence(timeout:30));RunLoop.current.run(until:Date().addingTimeInterval(3));image("Real artist albums are independent of the popular song collection")
    reach(back);back.tap();XCTAssertTrue(artist.waitForExistence(timeout:10));reach(artist);artist.press(forDuration:1);XCTAssertTrue(back.waitForExistence(timeout:10));XCTAssertTrue(first.waitForExistence(timeout:30));back.tap()
    let qq=app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch;reach(qq);qq.tap();let qqArtist=app.buttons["search-artist-tx-0"];XCTAssertTrue(qqArtist.waitForExistence(timeout:45));qqArtist.tap();XCTAssertTrue(first.waitForExistence(timeout:45))
    reach(albums);albums.tap();let album=app.buttons["discovery-item-0"];XCTAssertTrue(album.waitForExistence(timeout:30));reach(album);album.tap();let albumBack=app.buttons["返回艺术家专辑"];XCTAssertTrue(albumBack.waitForExistence(timeout:15));XCTAssertTrue(first.waitForExistence(timeout:45));image("Real public album opens from its artist without losing the parent context")
    albumBack.tap();XCTAssertTrue(album.waitForExistence(timeout:10));let songs=app.descendants(matching:.any).matching(identifier:"artist-tab-songs").firstMatch;reach(songs);songs.tap();XCTAssertTrue(first.waitForExistence(timeout:30));reach(back);back.tap()
    let kg=app.descendants(matching:.any).matching(identifier:"酷狗").firstMatch;reach(kg);kg.tap();let kgArtist=app.buttons["search-artist-kg-0"];XCTAssertTrue(kgArtist.waitForExistence(timeout:45));kgArtist.tap();XCTAssertTrue(first.waitForExistence(timeout:45))
    let intro=app.buttons["展开艺术家简介"];reach(intro);intro.tap();let collapse=app.buttons["收起艺术家简介"];XCTAssertTrue(collapse.waitForExistence(timeout:10));image("Real artist biography expands using its own public profile");collapse.tap();reach(back);back.tap()
    XCTAssertFalse(app.buttons["暂停"].exists,"Artist browsing and metadata actions must preserve paused real playback")
  }
  func testLiveAlbumSearch() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ item:XCUIElement){for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5))}
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    let searchTab=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch;XCTAssertTrue(searchTab.waitForExistence(timeout:10));searchTab.tap()
    app.descendants(matching:.any).matching(identifier:"search-kind-album").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch.tap()
    let field=app.textFields["搜索专辑"];XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();for character in "Ed Sheeran"{field.typeText(String(character))};XCTAssertEqual(field.value as? String,"Ed Sheeran");field.typeText("\n")
    let album=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ AND label CONTAINS %@","打开专辑：÷ (Deluxe)","作者Ed Sheeran")).firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:60));image("Real album search with public QQ artist metadata")
    album.tap();let back=app.buttons["返回搜索结果"];XCTAssertTrue(back.waitForExistence(timeout:15));let first=app.otherElements["discovery-track-0"];XCTAssertTrue(first.waitForExistence(timeout:45))
    XCTAssertTrue(app.staticTexts["album-artist"].label.contains("Ed Sheeran"));XCTAssertEqual(app.staticTexts["album-released"].label,"2017-03-03")
    let intro=app.buttons["展开专辑简介"];reach(intro);intro.tap();let collapse=app.buttons["收起专辑简介"];XCTAssertTrue(collapse.waitForExistence(timeout:10));image("Real public album introduction expanded with artist and date");collapse.tap()
    let firstSong=app.buttons["播放Eraser"].firstMatch;reach(firstSong);XCTAssertTrue(firstSong.exists);image("Real public album detail with sixteen ordered recordings")
    let importer=app.buttons["导入完整专辑到音乐库"];reach(importer);importer.tap();let confirm=app.alerts["导入公开专辑"];XCTAssertTrue(confirm.waitForExistence(timeout:40));XCTAssertTrue(confirm.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","16 首")).firstMatch.exists);confirm.buttons["取消"].tap()
    importer.tap();XCTAssertTrue(confirm.waitForExistence(timeout:40));confirm.buttons["创建本地歌单"].tap();XCTAssertTrue(app.staticTexts["已保存到我的歌单"].waitForExistence(timeout:15));image("Real complete public album saved through explicit confirmation")
    back.tap();XCTAssertTrue(album.waitForExistence(timeout:10));reach(album);album.press(forDuration:1);XCTAssertTrue(back.waitForExistence(timeout:10));XCTAssertTrue(first.waitForExistence(timeout:30));back.tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let lists=app.buttons["我的歌单"];reach(lists);lists.tap()
    let saved=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","÷ (Deluxe)")).firstMatch;XCTAssertTrue(saved.waitForExistence(timeout:15));reach(saved);saved.tap();let delete=app.buttons["删除歌单"];reach(delete);image("Real public album copy available in the local music library")
    delete.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(saved,timeout:10));XCTAssertFalse(app.buttons["暂停"].exists)
  }
  func testLivePlaylistSearch() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ item:XCUIElement){for _ in 0..<18{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5))}
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    let searchTab=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch;XCTAssertTrue(searchTab.waitForExistence(timeout:10));searchTab.tap();app.descendants(matching:.any).matching(identifier:"search-kind-playlist").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    let field=app.textFields["搜索歌单"];XCTAssertTrue(field.waitForExistence(timeout:10));field.tap();for character in "欧美热歌榜"{field.typeText(String(character))};XCTAssertEqual(field.value as? String,"欧美热歌榜");field.typeText("\n")
    let official=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ AND label CONTAINS %@","网易云欧美热歌榜","作者网易云音乐")).firstMatch
    XCTAssertTrue(official.waitForExistence(timeout:60));image("Real official playlist search results with author and artwork")
    official.tap();XCTAssertTrue(app.buttons["返回搜索结果"].waitForExistence(timeout:15))
    XCTAssertTrue(app.staticTexts["网易云欧美热歌榜"].firstMatch.waitForExistence(timeout:15))
    let detail=app.otherElements["discovery-track-0"];XCTAssertTrue(detail.waitForExistence(timeout:60));image("Real official playlist detail opened through normal search")
    app.buttons["返回搜索结果"].tap();XCTAssertTrue(official.waitForExistence(timeout:10))
    official.press(forDuration:1);XCTAssertTrue(app.buttons["返回搜索结果"].waitForExistence(timeout:10));XCTAssertTrue(detail.waitForExistence(timeout:30))
    app.buttons["返回搜索结果"].tap();XCTAssertTrue(official.waitForExistence(timeout:10));image("Real search results retained after closing playlist detail")
    let more=app.buttons["playlist-search-more-wy"];XCTAssertTrue(more.waitForExistence(timeout:10));reach(more);more.tap()
    XCTAssertTrue(app.buttons["search-playlist-wy-30"].waitForExistence(timeout:45),"Real second-page results must extend the search collection")
    image("Real public playlist search appends its second page")
    let songs=app.descendants(matching:.any).matching(identifier:"search-kind-song").firstMatch;reach(songs);songs.tap();XCTAssertTrue(app.textFields["搜索歌曲或歌手"].waitForExistence(timeout:10))
    XCTAssertFalse(app.buttons["search-playlist-wy-0"].exists)
    image("Real song search remains reachable after switching result type")
    XCTAssertFalse(app.buttons["暂停"].exists,"Browsing must preserve paused real playback intent")
  }
  func testLiveQQComputerPairing() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ button:XCUIElement){for _ in 0..<12 {if waitForHittable(button,timeout:0.3){return};app.swipeUp()};XCTAssertTrue(waitForHittable(button,timeout:5))}
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    openSettings(app,page:"accounts")
    selectAccountTab(app,platform:"tx")
    let open=app.buttons["qq-transfer-open"];reach(open);image("Real QQ computer pairing entry with public audio")
    open.tap();let field=app.secureTextFields["qq-transfer-code"],connect=app.buttons["qq-transfer-connect"]
    XCTAssertTrue(field.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["qq-transfer-scan"].exists);XCTAssertFalse(connect.isEnabled)
    image("Real computer pairing instructions and empty secure input")
    app.buttons["qq-transfer-scan"].tap()
    let springboard=XCUIApplication(bundleIdentifier:"com.apple.springboard"),cameraAlert=springboard.alerts.firstMatch
    if cameraAlert.waitForExistence(timeout:4) {
      XCTAssertTrue(cameraAlert.staticTexts.matching(NSPredicate(format:"label CONTAINS[c] %@ OR label CONTAINS %@","camera","相机")).firstMatch.exists)
      image("Real camera request only after explicit pairing scan")
      let deny=cameraAlert.buttons.matching(NSPredicate(format:"label MATCHES %@","^(Don.t Allow|不允许)$")).firstMatch
      guard deny.waitForExistence(timeout:5) else {XCTFail("Camera consent response must be identified");return};deny.tap()
    }else{
      let back=app.buttons["qq-transfer-scan-cancel"];if back.waitForExistence(timeout:3){back.tap()}
    }
    let returned=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.staticTexts["qq-transfer-failed"].exists || app.staticTexts["qq-transfer-cancelled"].exists},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[returned],timeout:20),.completed)
    XCTAssertTrue(field.exists);XCTAssertFalse(connect.isEnabled);image("Real scanner return preserves manual pairing without an account")
    // Exercise production validation only; no synthetic account/peer or screenshot.
    field.tap();field.typeText("not-a-pairing-code");XCTAssertTrue(connect.isEnabled);connect.tap()
    XCTAssertTrue(app.staticTexts["qq-transfer-failed"].waitForExistence(timeout:15));XCTAssertFalse(app.buttons["qq-transfer-confirm"].exists)
    XCTAssertFalse(connect.isEnabled,"The short-lived code input must clear on submission")
    app.buttons["qq-transfer-close"].tap();XCTAssertTrue(waitForGone(field,timeout:10))
    reach(open);open.tap();XCTAssertTrue(field.waitForExistence(timeout:10));XCTAssertFalse(connect.isEnabled)
    XCUIDevice.shared.press(.home);app.activate();XCTAssertTrue(field.waitForExistence(timeout:10));app.buttons["qq-transfer-close"].tap()
    app.terminate();app.launch();openSettings(app,page:"accounts");selectAccountTab(app,platform:"tx");reach(open)
    XCTAssertFalse(app.buttons["verify-music-account-tx"].exists);open.tap();XCTAssertTrue(field.waitForExistence(timeout:10));XCTAssertFalse(connect.isEnabled)
    XCTAssertFalse(app.staticTexts["qq-transfer-failed"].exists);image("Real computer pairing remains unconfigured after restart")
    app.buttons["qq-transfer-close"].tap()
  }
  func testLiveQQDailyAuthorization() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ button:XCUIElement){for _ in 0..<10 {if waitForHittable(button,timeout:0.3){return};app.swipeUp()};XCTAssertTrue(waitForHittable(button,timeout:5))}
    openSettings(app,page:"accounts")
    selectAccountTab(app,platform:"tx")
    let authorize=app.buttons["qq-daily-authorize"];reach(authorize);image("Real QQ daily official authorization entry")
    authorize.tap()
    let bar=app.navigationBars["QQ 每日推荐授权"]
    XCTAssertTrue(bar.waitForExistence(timeout:20));XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout:15))
    XCTAssertTrue(waitForGone(app.activityIndicators["qq-daily-authorization-loading"],timeout:45))
    image("Real QQ Skills page without credentials")
    bar.buttons["关闭"].tap();XCTAssertTrue(waitForGone(bar,timeout:15))
    let cancelled=app.staticTexts["qq-daily-cancelled"]
    XCTAssertTrue(cancelled.waitForExistence(timeout:10))
    let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
    XCTAssertTrue(mini.exists);XCTAssertLessThanOrEqual(cancelled.frame.maxY,mini.frame.minY,"Cancellation text must be fully above the mini player")
    image("Real QQ daily authorization cancelled")
    reach(authorize);authorize.tap();XCTAssertTrue(bar.waitForExistence(timeout:20))
    XCUIDevice.shared.press(.home);app.activate();XCTAssertTrue(waitForGone(bar,timeout:15))
    XCTAssertTrue(app.staticTexts["qq-daily-cancelled"].waitForExistence(timeout:10))
    app.terminate();app.launch();openSettings(app,page:"accounts")
    selectAccountTab(app,platform:"tx")
    XCTAssertFalse(app.buttons["verify-music-account-tx"].exists)
    reach(app.buttons["qq-daily-authorize"]);image("Real QQ daily authorization remains unconfigured after restart")
  }
  func testLivePlatformRecommendations() throws {
    // Explicit real-audio target; use the same normal navigation assertions.
    try testAccountRecommendationsEntryAndLoginRouting()
    let app=XCUIApplication()
    selectAccountTab(app,platform:"tx")
    XCTAssertTrue(app.buttons["login-music-account-tx"].exists)
    selectAccountTab(app,platform:"kg")
    let kugou=app.buttons["login-music-account-kg"]
    for _ in 0..<6 {if waitForHittable(kugou,timeout:0.3){break};app.swipeUp()}
    XCTAssertTrue(waitForHittable(kugou,timeout:5))
    let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Real platform accounts with public audio library";shot.lifetime = .keepAlways;add(shot)
  }
  func testAccountRecommendationsEntryAndLoginRouting() throws {
    let app=XCUIApplication();app.launch()
    let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
    let tab=rail.exists ? rail : app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15))
    XCTAssertTrue(waitForHittable(tab,timeout:10),"The library tab must be reachable")
    tab.tap()
    let login=app.buttons["account-recommendations-login"]
    for _ in 0..<6 {if waitForHittable(login,timeout:0.5){break};app.swipeUp()}
    XCTAssertTrue(login.exists,"The logged-out account recommendation entry must be on the library page")
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"account-daily-track-0").firstMatch.exists,"No daily row may be fabricated without an account")
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"account-fm-track-0").firstMatch.exists,"No FM row may be fabricated without an account")
    let entry=XCTAttachment(screenshot:app.screenshot());entry.name="Account recommendations logged out";entry.lifetime = .keepAlways;add(entry)
    XCTAssertTrue(waitForHittable(login,timeout:5));login.tap()
    let settingsLogin=app.buttons["login-music-account-wy"]
    XCTAssertTrue(settingsLogin.waitForExistence(timeout:15),"The account card CTA must open the existing NetEase login entry")
    let routed=XCTAttachment(screenshot:app.screenshot());routed.name="Account recommendations login route";routed.lifetime = .keepAlways;add(routed)
  }
  func testPlatformDailyFullList() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_DAILY_FIXTURE"]="1"
    app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control() throws -> [String:Any] {
      let url=URL(string:"http://127.0.0.1:18439/account-daily-fixture-control?t=\(Date().timeIntervalSince1970)")!
      return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
    }
    func reveal(_ element:XCUIElement){
      for _ in 0..<28 {
        if waitForHittable(element,timeout:0.2){return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:5),"Daily list element must be reachable: \(element)")
    }
    let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
    let tab=rail.exists ? rail : app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15));XCTAssertTrue(waitForHittable(tab,timeout:10));tab.tap()
    let open=app.buttons["account-daily-open"]
    reveal(open)
    XCTAssertTrue(open.waitForExistence(timeout:20),"The full-list entry must wait for the platform response")
    let fifthPreview=app.descendants(matching:.any).matching(identifier:"account-daily-track-4").firstMatch
    XCTAssertTrue(fifthPreview.exists,"The collapsed recommendation keeps the five-row preview")
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"account-daily-track-5").firstMatch.exists,"The collapsed recommendation must not render the complete list")
    open.tap()
    let full=app.descendants(matching:.any).matching(identifier:"account-daily-full").firstMatch
    XCTAssertTrue(full.waitForExistence(timeout:10))
    let count=app.staticTexts["account-daily-full-count"]
    XCTAssertTrue(count.waitForExistence(timeout:10))
    XCTAssertTrue(count.label.contains("共 30 首"),"The full list must expose all platform-provided rows")
    XCTAssertTrue(count.label.contains("Synthetic NetEase Daily"),"The full list must stay bound to the selected fixture account")
    XCTAssertTrue(app.buttons["account-daily-full-play-0"].waitForExistence(timeout:10))
    let last=app.buttons["account-daily-full-play-29"]
    for _ in 0..<24 {
      if last.exists&&last.isHittable{break}
      app.swipeUp()
    }
    XCTAssertTrue(last.waitForExistence(timeout:10),"The thirtieth platform row must remain reachable")
    XCTAssertTrue(last.isHittable)
    XCTAssertTrue(last.label.contains("Synthetic Daily 30"),"The thirtieth row must bind the thirtieth platform track")
    image("Platform daily full list reaches the thirtieth returned row")
    let fixtureState=try control()
    XCTAssertEqual(fixtureState["authFailures"] as? Int,0)
    XCTAssertGreaterThanOrEqual(fixtureState["requests"] as? Int ?? 0,1)
    app.buttons["account-daily-full-close"].tap()
    XCTAssertTrue(waitForGone(full,timeout:10))
  }
  func testPlatformRadarBatchActions() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_RADAR_FIXTURE"]="1"
    app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control() throws -> [String:Any] {
      let url=URL(string:"http://127.0.0.1:18439/account-radar-fixture-control?t=\(Date().timeIntervalSince1970)")!
      return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
    }
    func reveal(_ element:XCUIElement){
      for _ in 0..<28 {
        if waitForHittable(element,timeout:0.2){return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:5),"Radar list element must be reachable: \(element)")
    }
    let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
    let tab=rail.exists ? rail : app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15));XCTAssertTrue(waitForHittable(tab,timeout:10));tab.tap()
    let open=app.buttons["account-daily-open"]
    reveal(open)
    XCTAssertTrue(open.waitForExistence(timeout:20),"The radar full-list entry must wait for the platform response")
    open.tap()
    let full=app.descendants(matching:.any).matching(identifier:"account-daily-full").firstMatch
    XCTAssertTrue(full.waitForExistence(timeout:10))
    let count=app.staticTexts["account-daily-full-count"]
    XCTAssertTrue(count.waitForExistence(timeout:10))
    XCTAssertTrue(count.label.contains("共 30 首"),"The radar list must expose all returned rows")
    XCTAssertTrue(count.label.contains("Synthetic QQ Radar"),"The radar list must stay bound to the QQ fixture account")
    let first=app.buttons["account-daily-full-play-0"]
    XCTAssertTrue(first.waitForExistence(timeout:10));XCTAssertTrue(first.isHittable)
    first.press(forDuration:1.2)
    let bar=app.descendants(matching:.any).matching(identifier:"account-daily-selection-bar").firstMatch
    XCTAssertTrue(bar.waitForExistence(timeout:5),"A long press must enter radar batch selection")
    XCTAssertTrue(bar.label.contains("已选 1 / 30 首"),"The first radar row must be selected")
    image("Radar long press enters batch selection")
    app.buttons["account-daily-full-play-1"].tap()
    for _ in 0..<20 {if bar.label.contains("已选 2 / 30 首"){break};usleep(200_000)}
    XCTAssertTrue(bar.label.contains("已选 2 / 30 首"),"The second radar row must join the selection")
    image("Radar selection contains two returned rows")
    app.buttons["account-daily-action-下一首"].tap()
    XCTAssertTrue(app.staticTexts["已添加 2 首到下一首播放"].waitForExistence(timeout:10))
    XCTAssertTrue(waitForGone(bar,timeout:10))
    app.buttons["account-daily-full-close"].tap()
    XCTAssertTrue(waitForGone(full,timeout:10))
    let player=app.buttons["打开播放页"]
    XCTAssertTrue(player.waitForExistence(timeout:15),"A radar batch next must create the visible authoritative queue")
    player.tap()
    let queueEntry=app.buttons["查看播放队列"]
    XCTAssertTrue(queueEntry.waitForExistence(timeout:10));queueEntry.tap()
    let fullQueue=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch
    XCTAssertTrue(fullQueue.waitForExistence(timeout:10));fullQueue.tap()
    for label in ["1. Synthetic Radar 1","2. Synthetic Radar 2"]{
      XCTAssertTrue(app.buttons[label].waitForExistence(timeout:10),"Radar batch next must preserve selected order: \(label)")
    }
    image("Radar batch next preserves authoritative queue order")
    let fixtureState=try control()
    XCTAssertEqual(fixtureState["authFailures"] as? Int,0)
    XCTAssertGreaterThanOrEqual(fixtureState["requests"] as? Int ?? 0,1)
    let clear=app.buttons["清空播放队列"]
    if clear.exists{clear.tap();app.alerts.buttons["清空"].tap()}
    let closeQueue=app.buttons["收起队列"]
    if closeQueue.exists{closeQueue.tap()}
    let optionsClose=app.buttons["收起播放选项"].firstMatch
    if optionsClose.exists{optionsClose.tap()}
    let collapse=app.buttons["收起播放页"].firstMatch
    if collapse.exists{collapse.tap()}
  }
  func testAccountRecommendedPlaylists() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_PLAYLISTS_FIXTURE"]="1"
    app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control(_ query:String="") throws -> [String:Any] {
      let url=URL(string:"http://127.0.0.1:18439/account-playlists-fixture-control"+(query.isEmpty ? "" : "?\(query)&")+"t=\(Date().timeIntervalSince1970)")!
      return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
    }
    func reveal(_ element:XCUIElement){
      for _ in 0..<28 {
        if waitForHittable(element,timeout:0.2){return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:5),"Recommended playlist element must be reachable: \(element)")
    }
    _=try control("reset=1")
    let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
    let tab=rail.exists ? rail : app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15));XCTAssertTrue(waitForHittable(tab,timeout:10));tab.tap()
    let section=app.descendants(matching:.any).matching(identifier:"account-playlists").firstMatch
    let refresh=app.buttons["account-playlists-refresh"]
    reveal(refresh)
    XCTAssertTrue(section.waitForExistence(timeout:20),"The account recommendation section must render")
    let account=app.staticTexts["account-playlists-account"]
    XCTAssertTrue(account.waitForExistence(timeout:10))
    XCTAssertTrue(account.label.contains("当前网易云账号"),"Recommendations must name the account boundary")
    let first=app.buttons["account-playlist-0"]
    XCTAssertTrue(first.waitForExistence(timeout:20),"The authenticated recommendation response must publish cards")
    XCTAssertTrue(first.label.contains("Synthetic Recommended Playlist 1"))
    XCTAssertTrue(first.label.contains("Account fixture creator"))
    reveal(first)
    image("Account-bound recommended playlists")
    first.tap()
    let back=app.buttons["返回平台推荐"]
    XCTAssertTrue(back.waitForExistence(timeout:15),"A recommendation card must open the existing public detail")
    XCTAssertTrue(app.staticTexts["Synthetic Recommended Playlist 1"].waitForExistence(timeout:10))
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"discovery-track-0").firstMatch.waitForExistence(timeout:15))
    image("Recommended playlist opens through public detail")
    var state=try control()
    XCTAssertGreaterThanOrEqual((state["recommendRequests"] as? NSNumber)?.intValue ?? 0,1)
    XCTAssertGreaterThanOrEqual((state["detailRequests"] as? NSNumber)?.intValue ?? 0,1)
    XCTAssertEqual((state["authFailures"] as? NSNumber)?.intValue,0)
    back.tap()
    XCTAssertTrue(waitForGone(back,timeout:10))
    _=try control("mode=empty")
    reveal(refresh);refresh.tap()
    XCTAssertTrue(app.staticTexts["account-playlists-empty"].waitForExistence(timeout:15),"An empty private feed must be explicit")
    XCTAssertFalse(first.exists,"Empty recommendations must clear old cards")
    image("Recommended playlists empty state")
    _=try control("mode=error")
    reveal(refresh);refresh.tap()
    let error=app.staticTexts["account-playlists-error"]
    XCTAssertTrue(error.waitForExistence(timeout:15),"A failed private feed must be retryable")
    XCTAssertEqual(error.label,"推荐歌单暂时不可用，请稍后重试")
    image("Recommended playlists failure offers retry")
    _=try control("mode=normal")
    let retry=app.buttons["account-playlists-retry"]
    reveal(retry);retry.tap()
    XCTAssertTrue(first.waitForExistence(timeout:15),"Retry must restore the current account recommendations")
    state=try control()
    XCTAssertEqual((state["authFailures"] as? NSNumber)?.intValue,0)
    XCTAssertGreaterThanOrEqual((state["recommendRequests"] as? NSNumber)?.intValue ?? 0,4)
    image("Recommended playlists recover after retry")
  }
  func testQQAccountRecommendedPlaylists() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_PLAYLISTS_FIXTURE"]="qq"
    app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control(_ query:String="") throws -> [String:Any] {
      let url=URL(string:"http://127.0.0.1:18439/account-playlists-fixture-control"+(query.isEmpty ? "" : "?\(query)&")+"t=\(Date().timeIntervalSince1970)")!
      return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
    }
    func reveal(_ element:XCUIElement){
      for _ in 0..<28 {
        if waitForHittable(element,timeout:0.2){return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:5),"QQ recommended playlist element must be reachable: \(element)")
    }
    _=try control("reset=1")
    let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
    let tab=rail.exists ? rail : app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout:15));XCTAssertTrue(waitForHittable(tab,timeout:10));tab.tap()
    let refresh=app.buttons["account-playlists-refresh"]
    reveal(refresh)
    let section=app.descendants(matching:.any).matching(identifier:"account-playlists").firstMatch
    XCTAssertTrue(section.waitForExistence(timeout:20))
    let account=app.staticTexts["account-playlists-account"]
    XCTAssertTrue(account.waitForExistence(timeout:10))
    XCTAssertTrue(account.label.contains("当前 QQ 音乐账号"),"QQ recommendations must name the account boundary")
    let first=app.buttons["account-playlist-0"]
    XCTAssertTrue(first.waitForExistence(timeout:20),"The authenticated QQ feed must publish cards")
    XCTAssertTrue(first.label.contains("Synthetic QQ Recommended Playlist 1"))
    XCTAssertTrue(first.label.contains("QQ account fixture creator"))
    reveal(first)
    image("QQ account-bound recommended playlists")
    first.tap()
    let back=app.buttons["返回平台推荐"]
    XCTAssertTrue(back.waitForExistence(timeout:15),"A QQ recommendation card must open the existing public detail")
    XCTAssertTrue(app.staticTexts["Synthetic QQ Recommended Playlist 1"].waitForExistence(timeout:10))
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"discovery-track-0").firstMatch.waitForExistence(timeout:15))
    image("QQ recommended playlist opens through public detail")
    var state=try control()
    XCTAssertGreaterThanOrEqual((state["recommendRequests"] as? NSNumber)?.intValue ?? 0,1)
    XCTAssertGreaterThanOrEqual((state["qqDetailRequests"] as? NSNumber)?.intValue ?? 0,1)
    XCTAssertEqual((state["authFailures"] as? NSNumber)?.intValue,0)
    back.tap()
    XCTAssertTrue(waitForGone(back,timeout:10))
    _=try control("mode=empty")
    reveal(refresh);refresh.tap()
    XCTAssertTrue(app.staticTexts["account-playlists-empty"].waitForExistence(timeout:15),"An empty QQ feed must be explicit")
    XCTAssertFalse(first.exists,"Empty QQ recommendations must clear old cards")
    image("QQ recommended playlists empty state")
    _=try control("mode=error")
    reveal(refresh);refresh.tap()
    let error=app.staticTexts["account-playlists-error"]
    XCTAssertTrue(error.waitForExistence(timeout:15),"A failed QQ feed must be retryable")
    XCTAssertEqual(error.label,"推荐歌单暂时不可用，请稍后重试")
    image("QQ recommended playlists failure offers retry")
    _=try control("mode=normal")
    let retry=app.buttons["account-playlists-retry"]
    reveal(retry);retry.tap()
    XCTAssertTrue(first.waitForExistence(timeout:15),"QQ retry must restore the current account recommendations")
    state=try control()
    XCTAssertEqual((state["authFailures"] as? NSNumber)?.intValue,0)
    XCTAssertGreaterThanOrEqual((state["recommendRequests"] as? NSNumber)?.intValue ?? 0,4)
    XCTAssertGreaterThanOrEqual((state["qqDetailRequests"] as? NSNumber)?.intValue ?? 0,1)
    image("QQ recommended playlists recover after retry")
  }
  func testAccountHeartbeat() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_HEARTBEAT_FIXTURE"]="current"
    app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control(_ query:String="") throws -> [String:Any] {
      let suffix=query.isEmpty ? "" : "?\(query)&"
      let url=URL(string:"http://127.0.0.1:18439/account-heartbeat-fixture-control\(suffix)t=\(Date().timeIntervalSince1970)")!
      return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])
    }
    func reveal(_ element:XCUIElement){
      for _ in 0..<32 {
        if waitForHittable(element,timeout:0.2){return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:5),"Heartbeat element must be reachable: \(element)")
    }
    func tapVisible(_ element:XCUIElement,_ name:String){
      if waitForHittable(element,timeout:5){element.tap();return}
      XCTAssertTrue(hasVisibleFrame(element,in:app),"\(name) must retain a visible frame before its final transition")
      element.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
    }
    func closeIfPresent(_ label:String){
      let control=app.buttons[label].firstMatch
      guard control.waitForExistence(timeout:5) else{return}
      tapVisible(control,label)
      _=waitForGone(control,timeout:5)
    }
    func goLibrary(){
      closeIfPresent("收起队列")
      closeIfPresent("收起播放选项")
      closeIfPresent("收起播放页")
      let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
      let tab=rail.exists ? rail:app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
      XCTAssertTrue(tab.waitForExistence(timeout:15),"All player overlays must dismiss before the library tab returns")
      XCTAssertTrue(waitForHittable(tab,timeout:10));tab.tap()
    }
    func openQueue(_ count:Int){
      let player=app.buttons["打开播放页"];XCTAssertTrue(player.waitForExistence(timeout:15));reveal(player);player.tap()
      let queue=app.buttons["查看播放队列"].firstMatch;XCTAssertTrue(queue.waitForExistence(timeout:10));reveal(queue);queue.tap()
      let full=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch
      XCTAssertTrue(full.waitForExistence(timeout:10));XCTAssertEqual(full.label,"完整队列与拖动排序 · \(count) 首");reveal(full);full.tap()
    }
    _=try control("reset=1")
    goLibrary()
    let start=app.buttons["account-heartbeat-start"]
    reveal(start)
    XCTAssertTrue(start.waitForExistence(timeout:20),"The NetEase heartbeat action must render for an account")
    start.tap()
    let message=app.staticTexts["account-heartbeat-message"]
    XCTAssertTrue(message.waitForExistence(timeout:20),"The current-song success message must publish after the real provider and queue replacement")
    XCTAssertEqual(message.label,"已从当前歌曲开启心动模式")
    let summary=app.staticTexts["account-heartbeat-summary"]
    XCTAssertTrue(summary.waitForExistence(timeout:10))
    XCTAssertTrue(summary.label.contains("已加入 3 首"),"The seed and two successful recommendation details must reach the authoritative queue")
    XCTAssertTrue(summary.label.contains("Synthetic Heartbeat 9902"))
    image("Heartbeat builds from the current liked NetEase song")
    openQueue(3)
    for label in ["1. Synthetic Heartbeat 9902","2. Synthetic Heartbeat 9904","3. Synthetic Heartbeat 9905"]{
      XCTAssertTrue(app.buttons[label].waitForExistence(timeout:10),"Heartbeat must preserve seed-first deduplicated order: \(label)")
    }
    XCTAssertFalse(app.buttons["1. Synthetic Old Queue"].exists,"Heartbeat must replace, not append to, the old queue")
    image("Heartbeat replaces the authoritative queue and keeps seed-first order")
    // Leave the nested queue modal through a real app restart. This also proves
    // the stored NetEase session is reused by the next heartbeat attempt.
    app.terminate();app.launch()
    goLibrary()

    _=try control("mode=liked_single")
    reveal(start);start.tap()
    XCTAssertTrue(message.waitForExistence(timeout:20))
    XCTAssertEqual(message.label,"已使用“我喜欢的音乐”开启心动模式")
    XCTAssertTrue(summary.label.contains("Synthetic Heartbeat 9901"))
    image("Heartbeat selects a liked seed when no current liked song exists")
    openQueue(4)
    XCTAssertTrue(app.buttons["1. Synthetic Heartbeat 9901"].waitForExistence(timeout:10))
    for label in ["2. Synthetic Heartbeat 9902","3. Synthetic Heartbeat 9904","4. Synthetic Heartbeat 9905"]{
      XCTAssertTrue(app.buttons[label].waitForExistence(timeout:10),"A liked seed must remain first while recommendations keep their order: \(label)")
    }
    XCTAssertFalse(app.buttons["1. Synthetic Heartbeat 9903"].exists,"Liked-list membership without a recommendation detail must not enter the heartbeat queue")
    image("Heartbeat liked seed preserves the full ordered recommendation queue")
    // Restart before the failure matrix: clearing/replacing the queue unmounts
    // the nested player stack, so dismissing it through hidden controls is not
    // a reliable observation point for subsequent product states.
    app.terminate();app.launch()
    goLibrary()

    func expectFailure(_ mode:String,_ expected:String){
      _=try? control("mode=\(mode)")
      let retry=app.buttons["account-heartbeat-retry"]
      if retry.exists&&retry.isHittable{retry.tap()}
      else{reveal(start);start.tap()}
      let error=app.staticTexts["account-heartbeat-error"]
      XCTAssertTrue(error.waitForExistence(timeout:20),"Heartbeat failure must be visible for \(mode)")
      XCTAssertEqual(error.label,expected)
    }
    expectFailure("favorite_missing","心动模式开启失败：没有找到“我喜欢的音乐”歌单")
    image("Heartbeat missing favorite playlist is explicit")
    expectFailure("liked_empty","心动模式开启失败：你的“我喜欢的音乐”还是空的")
    expectFailure("recommendations_empty","心动模式开启失败：网易云心动模式返回了空列表，请换一首歌再试")
    expectFailure("error","心动模式开启失败：心动模式暂时不可用，请稍后重试")
    image("Heartbeat service failure offers retry")
    _=try control("mode=login")
    let retry=app.buttons["account-heartbeat-retry"]
    if retry.exists&&retry.isHittable{retry.tap()}else{reveal(start);start.tap()}
    let loginError=app.staticTexts["account-heartbeat-error"]
    XCTAssertTrue(loginError.waitForExistence(timeout:20))
    XCTAssertEqual(loginError.label,"登录已失效，请重新登录")
    XCTAssertTrue(app.buttons["account-heartbeat-login"].waitForExistence(timeout:10),"Expired NetEase login must route to the existing account entry")
    image("Heartbeat expired login routes to account settings")
    let state=try control()
    XCTAssertEqual((state["authFailures"] as? NSNumber)?.intValue,0,"Every fixture request must use the stored NetEase session")
    XCTAssertGreaterThanOrEqual((state["intelligenceRequests"] as? NSNumber)?.intValue ?? 0,3)

    openSettings(app,page:"accounts")
    let remove=app.buttons["remove-music-account-wy"]
    XCTAssertTrue(remove.waitForExistence(timeout:10));remove.tap()
    XCTAssertTrue(app.buttons["login-music-account-wy"].waitForExistence(timeout:10))
    goLibrary()
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"account-heartbeat").firstMatch.exists,"Heartbeat entry must disappear after account removal")
  }
  func testAccountFmStationContinuation() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_FM_FIXTURE"]="1"
    app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reveal(_ element:XCUIElement){
      for _ in 0..<28 {
        if waitForHittable(element,timeout:0.2){return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:5),"FM fixture control must be reachable: \(element)")
    }
    func control(_ query:String="") throws -> [String:Any] {
      let suffix=query.isEmpty ? "" : "?\(query)&"
      let url=URL(string:"http://127.0.0.1:18439/account-fm-fixture-control\(suffix)t=\(Date().timeIntervalSince1970)")!
      let data=try Data(contentsOf:url)
      return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
    }
    func waitControl(_ description:String,_ predicate:@escaping ([String:Any])->Bool) {
      let deadline=Date().addingTimeInterval(20)
      repeat {
        if let state=try? control(),predicate(state){return}
        RunLoop.current.run(until:Date().addingTimeInterval(0.2))
      }while Date()<deadline
      XCTFail("Timed out waiting for FM fixture state: \(description)")
    }
    func requestCount(_ state:[String:Any])->Int{(state["requests"] as? [[String:Any]])?.count ?? 0}
    func goLibrary(){
      let detailsClose=app.buttons["收起播放选项"].firstMatch
      if detailsClose.exists{
        reveal(detailsClose);detailsClose.tap();_ = waitForGone(detailsClose,timeout:5)
      }
      let close=app.buttons["收起播放页"].firstMatch
      if waitForHittable(close,timeout:0.5){close.tap();_ = waitForGone(close,timeout:5)}
      let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-library").firstMatch
      let tab=rail.exists ? rail:app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch
      XCTAssertTrue(tab.waitForExistence(timeout:15));XCTAssertTrue(waitForHittable(tab,timeout:10));tab.tap()
    }
    func removeUnifiedSourceIfPresent(){
      openSettings(app,page:"sources")
      let previous=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Unified Search Fixture").firstMatch
      if !previous.exists{return}
      reveal(previous);previous.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
      XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
    }
    _=try control("reset=1")
    removeUnifiedSourceIfPresent()
    openSettings(app,page:"sources")
    let source=app.textFields["音源订阅地址"]
    XCTAssertTrue(source.waitForExistence(timeout:10))
    source.tap()
    source.typeText("http://127.0.0.1:18439/unified-search-source.js")
    source.typeText("\n")
    XCTAssertEqual(source.value as? String,"http://127.0.0.1:18439/unified-search-source.js")
    let importSource=app.buttons["从地址导入"];reveal(importSource);importSource.tap()
    let enable=app.buttons["启用音源：Nexus Unified Search Fixture"]
    XCTAssertTrue(enable.waitForExistence(timeout:15));reveal(enable);enable.tap()
    XCTAssertTrue(app.buttons["停用音源：Nexus Unified Search Fixture"].waitForExistence(timeout:10))
    openSettings(app,page:"playback")
    let basic=app.descendants(matching:.any).matching(identifier:"128k").firstMatch
    reveal(basic);if !basic.isSelected{basic.tap()}
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:basic)],timeout:10),.completed)
    selectClassicSourcePlayback(in:app)

    goLibrary()
    let start=app.buttons["account-fm-start"]
    reveal(start);start.tap()
    let firstRow=app.descendants(matching:.any).matching(identifier:"account-fm-track-0").firstMatch
    XCTAssertTrue(firstRow.waitForExistence(timeout:20),"Authorized FM rows must be rendered from the fixture response")
    let mini=app.buttons["打开播放页"]
    XCTAssertTrue(mini.waitForExistence(timeout:20));mini.tap()
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout:20))
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:45),"The FM track must reach the real native PCM path")
    let before=progress.value as? String ?? ""
    RunLoop.current.run(until:Date().addingTimeInterval(3))
    XCTAssertNotEqual(progress.value as? String,before,"FM playback progress must advance")
    XCTAssertTrue(app.staticTexts["Synthetic account FM 1"].waitForExistence(timeout:15))
    image("Private FM starts with an authorized synthetic account and actual progress")

    _=try control("holdNext=1")
    let next=app.buttons["下一首"].firstMatch
    reveal(next);next.tap();XCTAssertTrue(app.staticTexts["Synthetic account FM 2"].waitForExistence(timeout:10))
    reveal(next);next.tap();XCTAssertTrue(app.staticTexts["Synthetic account FM 3"].waitForExistence(timeout:10))
    waitControl("one held low-watermark request"){state in requestCount(state)==2&&(state["held"] as? Int)==1}
    let pause=app.buttons["暂停"].firstMatch;reveal(pause);pause.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10))
    let heldState=try control();XCTAssertEqual(heldState["authFailures"] as? Int,0)
    image("Low-watermark FM request is in flight while the current track stays paused")
    _=try control("release=1")
    waitControl("deduplicated batch append"){state in (state["held"] as? Int)==0&&((state["released"] as? Int) ?? 0)>=1}

    let openQueue=app.buttons["查看播放队列"].firstMatch
    reveal(openQueue);openQueue.tap()
    let fullQueue=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch
    XCTAssertTrue(fullQueue.waitForExistence(timeout:10));reveal(fullQueue);fullQueue.tap()
    XCTAssertTrue(app.staticTexts["· 3/6"].waitForExistence(timeout:10),"The current track and six-item authoritative queue must remain unchanged except for the appended two tracks")
    for value in 1...6{
      let row=app.buttons["\(value). Synthetic account FM \(value)"]
      XCTAssertTrue(row.waitForExistence(timeout:5),"FM queue row \(value) must be unique and ordered")
      reveal(row)
      XCTAssertTrue(row.isHittable,"FM queue row \(value) must remain reachable in the authoritative queue")
    }
    XCTAssertFalse(app.buttons["7. Synthetic account FM 7"].exists)
    image("FM continuation appends two unique tracks after the current item")
    app.buttons["收起队列"].tap();XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["Synthetic account FM 3"].exists,"Releasing a prefetch must not change the current track")

    let details=app.descendants(matching:.any).matching(identifier:"player-details-scroll").firstMatch
    let resume=details.buttons["播放"].firstMatch
    XCTAssertTrue(resume.waitForExistence(timeout:10));reveal(resume);resume.tap()
    XCTAssertTrue(details.buttons["暂停"].firstMatch.waitForExistence(timeout:10))
    _=try control("holdNext=1")
    let detailNext=details.buttons["下一首"].firstMatch
    reveal(detailNext);detailNext.tap();XCTAssertTrue(app.staticTexts["Synthetic account FM 4"].waitForExistence(timeout:10))
    reveal(detailNext);detailNext.tap();XCTAssertTrue(app.staticTexts["Synthetic account FM 5"].waitForExistence(timeout:10))
    waitControl("a held response during app termination"){state in requestCount(state)==3&&(state["held"] as? Int)==1}
    app.terminate()
    _=try control("release=1")
    app.launch()

    goLibrary()
    XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:15));app.buttons["打开播放页"].tap()
    let restoredQueue=app.buttons["查看播放队列"].firstMatch;reveal(restoredQueue);restoredQueue.tap()
    let restoredFullQueue=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch
    XCTAssertTrue(restoredFullQueue.waitForExistence(timeout:10));reveal(restoredFullQueue);restoredFullQueue.tap()
    XCTAssertTrue(app.staticTexts["· 5/6"].waitForExistence(timeout:10),"A response released after process termination must not publish")
    let sixth=app.buttons["6. Synthetic account FM 6"]
    XCTAssertTrue(sixth.waitForExistence(timeout:5))
    reveal(sixth);XCTAssertTrue(sixth.isHittable)
    XCTAssertFalse(app.buttons["7. Synthetic account FM 7"].exists,"Late FM response must not append after relaunch")
    image("Restarted FM queue rejects the late response and remains at six items")
    app.buttons["收起队列"].tap()

    _=try control("mode=empty")
    goLibrary()
    let emptyRefresh=app.buttons["account-fm-refresh"]
    if waitForHittable(emptyRefresh,timeout:2){
      emptyRefresh.tap()
    }else{
      // A relaunch creates a fresh session cache, so the normal start action
      // performs the first request. If this view already has a ready batch,
      // the refresh action above forces the empty response instead.
      let emptyStart=app.buttons["account-fm-start"]
      reveal(emptyStart);emptyStart.tap()
    }
    XCTAssertTrue(app.staticTexts["account-fm-empty"].waitForExistence(timeout:15))
    let emptyCurrent=app.buttons["打开播放页"]
    XCTAssertTrue(emptyCurrent.waitForExistence(timeout:10));emptyCurrent.tap()
    XCTAssertTrue(app.staticTexts["Synthetic account FM 5"].waitForExistence(timeout:10),"An empty FM batch must keep the current authoritative track")
    image("Authorized FM preserves the current queue on an empty batch")
    goLibrary()
    _=try control("mode=error")
    let retry=app.buttons["account-fm-retry"];reveal(retry);retry.tap()
    XCTAssertTrue(app.staticTexts["account-fm-error"].waitForExistence(timeout:15))
    let errorCurrent=app.buttons["打开播放页"]
    XCTAssertTrue(errorCurrent.waitForExistence(timeout:10));errorCurrent.tap()
    XCTAssertTrue(app.staticTexts["Synthetic account FM 5"].waitForExistence(timeout:10),"Failed FM retry must keep the current authoritative track")
    image("Authorized FM keeps the current track after a failed retry")
    goLibrary()

    openSettings(app,page:"accounts")
    let removeAccount=app.buttons["remove-music-account-wy"]
    XCTAssertTrue(removeAccount.waitForExistence(timeout:10));removeAccount.tap()
    XCTAssertTrue(app.buttons["login-music-account-wy"].waitForExistence(timeout:10))
    openSettings(app,page:"sources")
    let removeSource=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Unified Search Fixture").firstMatch
    XCTAssertTrue(removeSource.waitForExistence(timeout:10));reveal(removeSource);removeSource.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
    XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
    let finalState=try control();XCTAssertEqual(finalState["authFailures"] as? Int,0)
    XCTAssertGreaterThanOrEqual(requestCount(finalState),5)
    XCTAssertGreaterThanOrEqual(finalState["released"] as? Int ?? 0,2)
  }
  func testAccountAvatarFixture() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_ACCOUNT_FM_FIXTURE"]="1"
    app.launch()
    openSettings(app,page:"accounts")
    let avatar=app.descendants(matching:.any).matching(identifier:"music-account-avatar-wy-image").firstMatch
    XCTAssertTrue(avatar.waitForExistence(timeout:20),"The saved NetEase fixture avatar must render from its public URL")
    let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Music account avatar";shot.lifetime = .keepAlways;add(shot)
  }
  func testQQFavoriteFixture() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_QQ_FAVORITE_FIXTURE"]="1"
    app.launch()
    func reach(_ element:XCUIElement){
      for _ in 0..<16 {
        var bottomLimit=app.frame.maxY-110
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        if mini.exists && mini.frame.minY > app.frame.minY+160 { bottomLimit = min(bottomLimit, mini.frame.minY-12) }
        if element.exists && element.isHittable && element.frame.minY >= app.frame.minY+40 && element.frame.maxY <= bottomLimit {break}
        let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))
      }
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func revealFull(_ element:XCUIElement){
      for _ in 0..<4 {if element.exists && element.frame.maxY<=app.frame.maxY-16{break}
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.85)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.55)))}
      XCTAssertTrue(element.exists && element.frame.maxY<=app.frame.maxY-16,"Expected fully visible text: \(element.identifier)")
    }
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control(_ query:String="") throws -> [String:Any] {
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/qq-favorite-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    _=try control("reset=1")
    let searchTab=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout:15));searchTab.tap()
    let songKind=app.descendants(matching:.any).matching(identifier:"search-kind-song").firstMatch
    XCTAssertTrue(songKind.waitForExistence(timeout:10));reach(songKind);songKind.tap()
    let qqPlatform=app.descendants(matching:.any).matching(identifier:"QQ音乐").firstMatch
    XCTAssertTrue(qqPlatform.waitForExistence(timeout:10));reach(qqPlatform);qqPlatform.tap()
    let field=app.textFields["搜索歌曲或歌手"]
    XCTAssertTrue(field.waitForExistence(timeout:10));reach(field);field.tap()
    for character in "Unified fixture"{field.typeText(String(character))}
    XCTAssertEqual(field.value as? String,"Unified fixture");field.typeText("\n")
    let more=app.buttons["search-more-tx-0"]
    XCTAssertTrue(more.waitForExistence(timeout:20));reach(more);more.tap()
    let favorite=app.buttons["search-action-qq-favorite"]
    XCTAssertTrue(favorite.waitForExistence(timeout:10));reach(favorite)
    image("QQ online track exposes a separate platform favorite action")
    favorite.tap()
    let status=app.staticTexts["search-qq-favorite-status"]
    XCTAssertTrue(status.waitForExistence(timeout:20))
    XCTAssertEqual(status.label,"已收藏到 QQ 音乐")
    revealFull(status)
    let first=try control()
    XCTAssertEqual(integer("writes",in:first),1,"A confirmed favorite must send exactly one write")
    XCTAssertGreaterThanOrEqual(integer("reads",in:first),2,"The action must read before and after writing")
    XCTAssertEqual(integer("invalid",in:first),0,"The write must bind the account, song and signature")
    XCTAssertEqual(integer("favorited",in:first),1)
    image("QQ favorite is confirmed by a read-back, not by code zero alone")
    let readsBefore=integer("reads",in:first)
    let enabled=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:favorite)
    XCTAssertEqual(XCTWaiter.wait(for:[enabled],timeout:5),.completed)
    reach(favorite);favorite.tap()
    let reread=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? integer("reads",in:control())) ?? 0 > readsBefore},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[reread],timeout:20),.completed)
    let second=try control()
    XCTAssertEqual(integer("writes",in:second),1,"Tapping an already favorited song must not write again")
    XCTAssertEqual(status.label,"已收藏到 QQ 音乐")
    revealFull(status)
    image("Repeating the QQ favorite action stays idempotent")
  }
  func testNeteaseFavoriteFixture() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_WY_FAVORITE_FIXTURE"]="1"
    app.launch()
    func reach(_ element:XCUIElement){
      for _ in 0..<16 {
        var bottomLimit=app.frame.maxY-110
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        if mini.exists && mini.frame.minY > app.frame.minY+160 { bottomLimit = min(bottomLimit, mini.frame.minY-12) }
        if element.exists && element.isHittable && element.frame.minY >= app.frame.minY+40 && element.frame.maxY <= bottomLimit {break}
        let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))
      }
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func revealFull(_ element:XCUIElement){
      for _ in 0..<4 {if element.exists && element.frame.maxY<=app.frame.maxY-16{break}
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.85)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.55)))}
      XCTAssertTrue(element.exists && element.frame.maxY<=app.frame.maxY-16,"Expected fully visible text: \(element.identifier)")
    }
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func control(_ query:String="") throws -> [String:Any] {
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/wy-favorite-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    _=try control("reset=1")
    let searchTab=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout:15));searchTab.tap()
    let songKind=app.descendants(matching:.any).matching(identifier:"search-kind-song").firstMatch
    XCTAssertTrue(songKind.waitForExistence(timeout:10));reach(songKind);songKind.tap()
    let wyPlatform=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch
    XCTAssertTrue(wyPlatform.waitForExistence(timeout:10));reach(wyPlatform);wyPlatform.tap()
    let field=app.textFields["搜索歌曲或歌手"]
    XCTAssertTrue(field.waitForExistence(timeout:10));reach(field);field.tap()
    for character in "Unified fixture"{field.typeText(String(character))}
    field.typeText("\n")
    let more=app.buttons["search-more-wy-0"]
    XCTAssertTrue(more.waitForExistence(timeout:20));reach(more);more.tap()
    let favorite=app.buttons["search-action-wy-favorite"]
    XCTAssertTrue(favorite.waitForExistence(timeout:10));reach(favorite)
    image("NetEase online track exposes a separate platform favorite action")
    favorite.tap()
    let status=app.staticTexts["search-wy-favorite-status"]
    XCTAssertTrue(status.waitForExistence(timeout:20))
    XCTAssertEqual(status.label,"已收藏到网易云音乐")
    revealFull(status)
    let first=try control()
    XCTAssertEqual(integer("writes",in:first),1,"A confirmed favorite must send exactly one write")
    XCTAssertGreaterThanOrEqual(integer("reads",in:first),2,"The action must read before and after writing")
    XCTAssertEqual(integer("invalid",in:first),0,"The write must bind the account and session cookie")
    XCTAssertEqual(integer("favorited",in:first),1)
    image("NetEase favorite is confirmed by a read-back, not by code 200 alone")
    let readsBefore=integer("reads",in:first)
    let enabled=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:favorite)
    XCTAssertEqual(XCTWaiter.wait(for:[enabled],timeout:5),.completed)
    reach(favorite)
    favorite.tap()
    let reread=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? integer("reads",in:control())) ?? 0 > readsBefore},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[reread],timeout:20),.completed)
    let second=try control()
    XCTAssertEqual(integer("writes",in:second),1,"Tapping an already favorited song must not write again")
    XCTAssertEqual(status.label,"已收藏到网易云音乐")
    revealFull(status)
    image("Repeating the NetEase favorite action stays idempotent")
  }
  func testNeteasePlaylistCreateFixture() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_WY_PLAYLIST_FIXTURE"]="1"
    app.launch()
    func control(_ query:String="") throws -> [String:Any] {
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/wy-playlist-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    func reveal(_ element:XCUIElement){
      for _ in 0..<20 {if element.exists&&element.isHittable{return}
        if element.exists{let above=element.frame.midY<app.frame.midY
          app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.3 : 0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75 : 0.3)))
        }else{
          app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.3)))
        }
      }
      XCTAssertTrue(element.exists&&element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func revealFull(_ element:XCUIElement){
      for _ in 0..<4 {if element.exists&&element.frame.maxY<=app.frame.maxY-16{return}
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.85)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.55)))}
      XCTAssertTrue(element.exists&&element.frame.maxY<=app.frame.maxY-16,"Expected fully visible text: \(element.identifier)")
    }
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    _=try control("reset=1")
    openSettings(app,page:"accounts")
    let toggleImport=app.buttons["toggle-manual-import-wy"]
    if toggleImport.waitForExistence(timeout:10){reveal(toggleImport);toggleImport.tap()}
    let card=app.descendants(matching:.any).matching(identifier:"account-playlists-card").firstMatch
    XCTAssertTrue(card.waitForExistence(timeout:20),"The NetEase account playlist card must be available")
    let load=app.buttons["account-playlists-load"]
    reveal(load);load.tap()
    XCTAssertTrue(app.staticTexts["account-playlists-empty"].waitForExistence(timeout:15),"Read the original empty catalog before creating")
    let name=app.textFields["account-playlist-create-name"]
    reveal(name);name.tap()
    for character in "合成网易云歌单"{name.typeText(String(character))};name.typeText("\n")
    XCTAssertEqual(name.value as? String,"合成网易云歌单")
    let submit=app.buttons["account-playlist-create-submit"]
    reveal(submit);submit.tap()
    let status=app.staticTexts["account-playlist-create-status"]
    XCTAssertTrue(status.waitForExistence(timeout:20),"The creation result must become visible")
    XCTAssertEqual(status.label,"已创建网易云歌单「合成网易云歌单」并回读确认")
    let result=try control()
    XCTAssertEqual(integer("writes",in:result),1,"Playlist creation must send exactly one write")
    XCTAssertEqual(integer("reads",in:result),2,"Read the initial catalog and confirm creation exactly once")
    XCTAssertEqual(integer("invalid",in:result),0,"Creation must bind the account session cookie")
    XCTAssertEqual(integer("created",in:result),1)
    revealFull(status)
    image("NetEase playlist creation is confirmed by reading the new id back")
    let createdRow=app.buttons["account-playlist-9100000000000000001"]
    XCTAssertFalse(createdRow.exists,"The stale import catalog must be discarded after creating")
    reveal(load);load.tap()
    XCTAssertTrue(createdRow.waitForExistence(timeout:15),"Explicit refresh must register the new entry in the import catalog")
    reveal(createdRow);createdRow.tap()
    let preview=app.descendants(matching:.any).matching(identifier:"account-playlist-preview").firstMatch
    XCTAssertTrue(preview.waitForExistence(timeout:15),"The refreshed entry must open a valid import preview")
    XCTAssertTrue(app.staticTexts["已读取完整歌单，共 0 首"].exists)
    image("Explicit refresh registers the created playlist for import preview")
    app.buttons["account-playlist-preview-close"].tap()

    _=try control("mode=error")
    reveal(load);load.tap()
    let readStatus=app.staticTexts["account-playlists-status"]
    XCTAssertTrue(readStatus.waitForExistence(timeout:15))
    XCTAssertEqual(readStatus.label,"暂时无法读取或保存歌单，请重试")
    XCTAssertFalse(createdRow.exists,"A failed refresh must not leave revoked entries available")
    revealFull(readStatus)
    image("Failed refresh removes invalid catalog entries and offers a retry")

    _=try control("mode=normal")
    reveal(load);load.tap()
    XCTAssertTrue(createdRow.waitForExistence(timeout:15))
    _=try control("mode=hold")
    reveal(load);load.tap()
    let held=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? integer("held",in:control())) == 1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[held],timeout:15),.completed)
    XCTAssertFalse(createdRow.exists,"Refreshing must immediately revoke old rows")
    let cancel=app.buttons["account-playlists-cancel"]
    reveal(cancel);cancel.tap()
    let cancelled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in readStatus.exists&&readStatus.label=="操作已取消"},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[cancelled],timeout:15),.completed)
    _=try control("mode=normal&release=1")
    XCTAssertFalse(createdRow.exists,"Late cancelled results must not repopulate the catalog")
    reveal(load);load.tap()
    XCTAssertTrue(createdRow.waitForExistence(timeout:15))
    reveal(createdRow);createdRow.tap()
    XCTAssertTrue(preview.waitForExistence(timeout:15),"A retry after failure and cancellation must restore a usable preview")
    XCTAssertTrue(app.staticTexts["已读取完整歌单，共 0 首"].exists)
    image("Retry after refresh failure and cancellation restores playlist preview")
    app.buttons["account-playlist-preview-close"].tap()
    let final=try control()
    XCTAssertEqual(integer("writes",in:final),1,"Refreshing and retrying must never create another playlist")
    XCTAssertEqual(integer("reads",in:final),7)
    XCTAssertEqual(integer("invalid",in:final),0)
    XCTAssertEqual(integer("held",in:final),0)
  }
  func testNeteasePlaylistTrackFixture() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_WY_PLAYLIST_TRACKS_FIXTURE"]="1"
    app.launch()
    func reach(_ element:XCUIElement){
      for _ in 0..<18 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func revealFull(_ element:XCUIElement){
      for _ in 0..<5 {if element.exists && element.frame.maxY<=app.frame.maxY-16{break}
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.85)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.55)))}
      XCTAssertTrue(element.exists && element.frame.maxY<=app.frame.maxY-16,"Expected fully visible text: \(element.identifier)")
    }
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;self.add(shot)}
    func control(_ query:String="") throws -> [String:Any] {
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/wy-playlist-tracks-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    _=try control("reset=1")
    let searchTab=app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch
    XCTAssertTrue(searchTab.waitForExistence(timeout:15));searchTab.tap()
    let songKind=app.descendants(matching:.any).matching(identifier:"search-kind-song").firstMatch
    XCTAssertTrue(songKind.waitForExistence(timeout:10));reach(songKind);songKind.tap()
    let wyPlatform=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch
    XCTAssertTrue(wyPlatform.waitForExistence(timeout:10));reach(wyPlatform);wyPlatform.tap()
    let field=app.textFields["搜索歌曲或歌手"]
    XCTAssertTrue(field.waitForExistence(timeout:10));reach(field);field.tap()
    for character in "Unified fixture"{field.typeText(String(character))}
    field.typeText("\n")
    let more=app.buttons["search-more-wy-0"]
    XCTAssertTrue(more.waitForExistence(timeout:20));reach(more);more.tap()
    let add=app.buttons["search-action-wy-playlist"]
    XCTAssertTrue(add.waitForExistence(timeout:10));reach(add)
    image("NetEase online track exposes a separate platform playlist action")
    add.tap()
    let target=app.buttons["platform-playlist-target-0"]
    XCTAssertTrue(target.waitForExistence(timeout:20),"The current account's created playlists must be selectable")
    XCTAssertTrue(target.label.contains("Synthetic Target Playlist"))
    XCTAssertTrue(target.label.contains("2 首"))
    image("NetEase platform playlist targets are loaded from the current account")
    target.tap()
    let status=app.staticTexts["search-wy-playlist-status"]
    XCTAssertTrue(status.waitForExistence(timeout:20),"A confirmed add must publish a local result")
    XCTAssertEqual(status.label,"已添加到「Synthetic Target Playlist」")
    revealFull(status)
    let first=try control()
    XCTAssertEqual(integer("profileReads",in:first),1)
    XCTAssertEqual(integer("listReads",in:first),1)
    XCTAssertEqual(integer("detailReads",in:first),2,"The target must be read before and after one write")
    XCTAssertEqual(integer("writes",in:first),1)
    XCTAssertEqual(integer("invalid",in:first),0)
    XCTAssertEqual(integer("trackPresent",in:first),1)
    image("NetEase playlist add is confirmed by reading the track membership back")
    reach(add);add.tap()
    XCTAssertTrue(target.waitForExistence(timeout:15));reach(target);target.tap()
    let idempotent=NSPredicate(format:"label == %@","这首歌已在「Synthetic Target Playlist」中")
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:idempotent,object:status)],timeout:20),.completed)
    revealFull(status)
    let second=try control()
    XCTAssertEqual(integer("profileReads",in:second),2)
    XCTAssertEqual(integer("listReads",in:second),2)
    XCTAssertEqual(integer("detailReads",in:second),3)
    XCTAssertEqual(integer("writes",in:second),1,"Repeating an add must not write again")
    image("Repeating the NetEase playlist add stays idempotent")
    _=try control("reset=1&mode=write-error")
    reach(add);add.tap()
    XCTAssertTrue(target.waitForExistence(timeout:15));reach(target);target.tap()
    let error=app.staticTexts["platform-playlist-error"]
    XCTAssertTrue(error.waitForExistence(timeout:20))
    XCTAssertEqual(error.label,"网易云音乐拒绝添加到歌单，请检查账号权限")
    revealFull(error)
    image("A rejected NetEase playlist write remains an explicit error")
    _=try control("mode=normal")
    reach(target);target.tap()
    XCTAssertTrue(status.waitForExistence(timeout:20))
    XCTAssertEqual(status.label,"已添加到「Synthetic Target Playlist」")
    revealFull(status)
    let retry=try control()
    XCTAssertEqual(integer("profileReads",in:retry),1)
    XCTAssertEqual(integer("writes",in:retry),2,"Failure and retry must send one rejected and one successful write")
    XCTAssertEqual(integer("detailReads",in:retry),3)
    XCTAssertEqual(integer("invalid",in:retry),0)
    XCTAssertEqual(integer("trackPresent",in:retry),1)
    image("Retry after a rejected NetEase playlist write restores the membership")
    let removeAction=app.buttons["search-action-wy-playlist-remove"]
    XCTAssertTrue(removeAction.waitForExistence(timeout:10));reach(removeAction)
    image("NetEase online track exposes a separate platform playlist remove action")
    _=try control("mode=remove-success")
    removeAction.tap()
    XCTAssertTrue(target.waitForExistence(timeout:15));reach(target);target.tap()
    let removed=NSPredicate(format:"label == %@","已从「Synthetic Target Playlist」移除")
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:removed,object:status)],timeout:20),.completed)
    revealFull(status)
    let removal=try control()
    XCTAssertEqual(integer("profileReads",in:removal),2)
    XCTAssertEqual(integer("listReads",in:removal),2)
    XCTAssertEqual(integer("detailReads",in:removal),5,"The remove target must be read before and after one write")
    XCTAssertEqual(integer("writes",in:removal),3,"The add retry and confirmed remove each account for their own write")
    XCTAssertEqual(integer("invalid",in:removal),0)
    XCTAssertEqual(integer("trackPresent",in:removal),0)
    image("NetEase playlist remove is confirmed by reading the track membership back")
    reach(removeAction);removeAction.tap()
    XCTAssertTrue(target.waitForExistence(timeout:15));reach(target);target.tap()
    let absent=NSPredicate(format:"label == %@","这首歌不在「Synthetic Target Playlist」中")
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:absent,object:status)],timeout:20),.completed)
    revealFull(status)
    let alreadyAbsent=try control()
    XCTAssertEqual(integer("profileReads",in:alreadyAbsent),3)
    XCTAssertEqual(integer("listReads",in:alreadyAbsent),3)
    XCTAssertEqual(integer("detailReads",in:alreadyAbsent),6)
    XCTAssertEqual(integer("writes",in:alreadyAbsent),3,"Repeating a remove must not write again")
    XCTAssertEqual(integer("invalid",in:alreadyAbsent),0)
    XCTAssertEqual(integer("trackPresent",in:alreadyAbsent),0)
    image("Repeating the NetEase playlist remove stays idempotent")
    _=try control("reset=1&present=1&mode=remove-error")
    reach(removeAction);removeAction.tap()
    XCTAssertTrue(target.waitForExistence(timeout:15));reach(target);target.tap()
    XCTAssertTrue(error.waitForExistence(timeout:20))
    XCTAssertEqual(error.label,"网易云音乐拒绝从歌单移除，请检查账号权限")
    revealFull(error)
    image("A rejected NetEase playlist remove remains an explicit error")
    _=try control("mode=remove-success")
    reach(target);target.tap()
    XCTAssertTrue(status.waitForExistence(timeout:20))
    XCTAssertEqual(status.label,"已从「Synthetic Target Playlist」移除")
    revealFull(status)
    let removeRetry=try control()
    XCTAssertEqual(integer("profileReads",in:removeRetry),1)
    XCTAssertEqual(integer("listReads",in:removeRetry),1)
    XCTAssertEqual(integer("detailReads",in:removeRetry),3)
    XCTAssertEqual(integer("writes",in:removeRetry),2,"Failure and retry must send one rejected and one successful remove")
    XCTAssertEqual(integer("invalid",in:removeRetry),0)
    XCTAssertEqual(integer("trackPresent",in:removeRetry),0)
    image("Retry after a rejected NetEase playlist remove restores the intended absence")
  }
  func testNeteasePlaylistDeleteFixture() throws {
    let app=XCUIApplication()
    app.launchEnvironment["NEXUS_UI_WY_PLAYLIST_DELETE_FIXTURE"]="1"
    app.launch()
    func control(_ query:String="") throws -> [String:Any] {
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/wy-playlist-delete-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    func reveal(_ element:XCUIElement){
      for _ in 0..<20 {if element.exists&&element.isHittable{return}
        if element.exists{let above=element.frame.midY<app.frame.midY
          app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.3 : 0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75 : 0.3)))
        }else{
          app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.3)))
        }
      }
      XCTAssertTrue(element.exists&&element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func revealFull(_ element:XCUIElement){
      for _ in 0..<6 {if element.exists&&element.frame.maxY<=app.frame.maxY-16&&element.frame.minY>=app.frame.minY+16{return}
        let above=element.exists&&element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.3 : 0.85)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.85 : 0.45)))
      }
      XCTAssertTrue(element.exists&&element.frame.maxY<=app.frame.maxY-16&&element.frame.minY>=app.frame.minY+16,"Expected fully visible text: \(element.identifier)")
    }
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func confirmDelete(_ alert:XCUIElement){
      XCTAssertTrue(alert.waitForExistence(timeout:10),"The destructive confirmation must appear")
      alert.buttons["删除"].tap()
    }
    _=try control("reset=1")
    openSettings(app,page:"accounts")
    let toggleImport=app.buttons["toggle-manual-import-wy"]
    if toggleImport.waitForExistence(timeout:10){reveal(toggleImport);toggleImport.tap()}
    let card=app.descendants(matching:.any).matching(identifier:"account-playlists-card").firstMatch
    XCTAssertTrue(card.waitForExistence(timeout:20),"The NetEase account playlist card must be available")
    let load=app.buttons["account-playlists-load"]
    reveal(load);load.tap()
    let row=app.buttons["account-playlist-9100000000000000011"]
    let favoriteRow=app.buttons["account-playlist-9100000000000000012"]
    XCTAssertTrue(row.waitForExistence(timeout:15),"Read the created playlist target")
    XCTAssertTrue(favoriteRow.waitForExistence(timeout:15),"Read the favorite playlist without delete controls")
    let delete=app.buttons["account-playlist-delete-9100000000000000011"]
    XCTAssertTrue(delete.exists,"Only a created playlist exposes deletion")
    XCTAssertFalse(app.buttons["account-playlist-delete-9100000000000000012"].exists,"A favorite playlist must not expose deletion")
    reveal(delete)
    image("Created NetEase playlist row exposes delete while the favorite row does not")
    let note=app.staticTexts["account-playlist-management-note"]
    revealFull(note)
    XCTAssertEqual(note.label,"重命名暂未开放：现有协议需要同时写入描述和标签，音枢不会用猜测值覆盖平台资料。")

    reveal(delete);delete.tap()
    let alert=app.alerts.firstMatch
    XCTAssertTrue(alert.waitForExistence(timeout:10))
    XCTAssertTrue(alert.staticTexts["删除这个网易云歌单？"].exists)
    image("Deleting a NetEase playlist requires a destructive confirmation")
    alert.buttons["取消"].tap()
    XCTAssertTrue(row.waitForExistence(timeout:10),"Cancelling confirmation must keep the row")
    let cancelled=try control()
    XCTAssertEqual(integer("writes",in:cancelled),0,"Cancelling confirmation must not write")
    XCTAssertEqual(integer("invalid",in:cancelled),0)

    _=try control("mode=error")
    reveal(delete);delete.tap()
    confirmDelete(app.alerts.firstMatch)
    let status=app.staticTexts["account-playlist-delete-status"]
    XCTAssertTrue(status.waitForExistence(timeout:20),"A rejected deletion must publish an explicit result")
    XCTAssertEqual(status.label,"网易云音乐拒绝删除歌单，请检查账号权限")
    XCTAssertTrue(row.waitForExistence(timeout:10),"A rejected deletion must keep the playlist")
    revealFull(status)
    image("A rejected NetEase playlist deletion keeps the row and offers a retry")
    let rejected=try control()
    XCTAssertEqual(integer("writes",in:rejected),1,"A rejected deletion sends exactly one write")
    XCTAssertEqual(integer("reads",in:rejected),2,"Read before the rejected write and never confirm it")
    XCTAssertEqual(integer("invalid",in:rejected),0)
    XCTAssertEqual(integer("present",in:rejected),1)

    _=try control("mode=normal")
    reveal(delete);delete.tap()
    confirmDelete(app.alerts.firstMatch)
    let removed=NSPredicate(format:"label == %@","已从网易云音乐删除「Synthetic Delete Playlist」并回读确认")
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:removed,object:status)],timeout:20),.completed)
    XCTAssertTrue(waitForGone(row,timeout:10),"A confirmed deletion must remove the row")
    XCTAssertTrue(waitForGone(delete,timeout:10),"The deleted row must not keep a delete button")
    XCTAssertTrue(favoriteRow.exists,"A favorite playlist must survive the created playlist deletion")
    revealFull(status)
    image("NetEase playlist deletion is confirmed only after the catalog reread")
    let confirmed=try control()
    XCTAssertEqual(integer("writes",in:confirmed),2,"The rejection retry sends one further write")
    XCTAssertEqual(integer("reads",in:confirmed),4,"The retry reads before writing and confirms absence after")
    XCTAssertEqual(integer("invalid",in:confirmed),0)
    XCTAssertEqual(integer("present",in:confirmed),0)

    _=try control("reset=1")
    reveal(load);load.tap()
    XCTAssertTrue(row.waitForExistence(timeout:15),"A fresh catalog must restore the synthetic target")
    _=try control("mode=unconfirmed")
    reveal(delete);delete.tap()
    confirmDelete(app.alerts.firstMatch)
    let pending=NSPredicate(format:"label == %@","删除请求可能已提交，但未回读确认；请重新读取账号歌单核对，不要重复删除")
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:pending,object:status)],timeout:20),.completed)
    XCTAssertTrue(row.exists,"An unconfirmed deletion must not remove the row")
    revealFull(status)
    image("An unconfirmed NetEase playlist deletion keeps the row and warns against repeating")
    let unconfirmed=try control()
    XCTAssertEqual(integer("writes",in:unconfirmed),1,"An unconfirmed deletion sends exactly one write")
    XCTAssertEqual(integer("reads",in:unconfirmed),4,"Read once before writing and twice to confirm absence")
    XCTAssertEqual(integer("invalid",in:unconfirmed),0)
    XCTAssertEqual(integer("present",in:unconfirmed),1)
  }
  func testOnlineMatching() throws {
    // scripts/test-ui.mjs selects a separate simulator entry with an HTTP adapter.
    // The real provider parsing, LX host, routing, storage and PCM backend still run.
    let app=XCUIApplication();app.launch()
    // This test verifies both automatic matching and the preference lifecycle.
    // Start from known matching and quality preferences because the persistent
    // simulator can retain an earlier interrupted run.
    openSettings(app,page:"playback")
    let initialAutomatic=app.buttons["automatic-online-matching"]
    for _ in 0..<40 {if initialAutomatic.isHittable{break};app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.72)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.42)))}
    XCTAssertTrue(initialAutomatic.isHittable)
    if initialAutomatic.label=="普通在线歌曲自动匹配：关闭"{
      initialAutomatic.tap()
      expectation(for:NSPredicate(format:"label == %@","普通在线歌曲自动匹配：开启"),evaluatedWith:initialAutomatic);waitForExpectations(timeout:5)
    }
    XCTAssertEqual(initialAutomatic.label,"普通在线歌曲自动匹配：开启")
    let preferredQuality=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","flac")).firstMatch
    for _ in 0..<20 {if preferredQuality.isHittable{break};if preferredQuality.exists{let above=preferredQuality.frame.midY<app.frame.midY;if above{app.swipeDown()}else{app.swipeUp()}}else{app.swipeUp()}}
    XCTAssertTrue(preferredQuality.isHittable)
    if !preferredQuality.isSelected{preferredQuality.tap()}
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:preferredQuality)],timeout:10),.completed)
    func openMatchDetails(){
      for _ in 0..<8 {if app.buttons["更多播放控制"].isHittable{break};app.swipeDown()}
      let more=app.buttons["更多播放控制"];XCTAssertTrue(more.isHittable);more.tap()
      let details=app.buttons["队列与播放选项"];XCTAssertTrue(details.waitForExistence(timeout:5));details.tap()
    }
    func closeMatchDetails(){
      let close=app.buttons["收起播放选项"];XCTAssertTrue(close.waitForExistence(timeout:5));close.tap()
      XCTAssertTrue(waitForGone(close,timeout:5))
    }
    func assertMatchStatus(_ text:String,timeout:TimeInterval=30){
      openMatchDetails()
      XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout:timeout))
      closeMatchDetails()
    }
    openSettings(app,page:"sources")
    let source=app.textFields["音源订阅地址"]
    for _ in 0..<8 {if source.isHittable{break};app.swipeUp()}
    XCTAssertTrue(source.isHittable);source.tap();for character in "http://127.0.0.1:18439/matching-source.js"{source.typeText(String(character))};source.typeText("\n");app.buttons["从地址导入"].tap()
    let enable=app.buttons["启用音源：Nexus Matching Fixture"]
    for _ in 0..<5 {if enable.isHittable{break};app.swipeUp()}
    if enable.waitForExistence(timeout:3){enable.tap()}else{XCTAssertTrue(app.buttons["停用音源：Nexus Matching Fixture"].exists)}
    XCTAssertTrue(app.staticTexts["已启用"].firstMatch.waitForExistence(timeout:20))
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10));app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    query.tap();query.typeText("Synthetic match tone\n")
    let first=app.buttons["search-track-wy-0"];XCTAssertTrue(first.waitForExistence(timeout:20));first.tap();app.buttons["打开播放页"].tap()
    openMatchDetails()
    func openMatchPicker(){
      for _ in 0..<4 {if app.buttons["更多播放控制"].isHittable{break};app.swipeDown()}
      let more=app.buttons["更多播放控制"];XCTAssertTrue(more.isHittable);more.tap()
      let matchRow=app.buttons["匹配歌曲"].firstMatch;XCTAssertTrue(matchRow.waitForExistence(timeout:5));matchRow.tap()
    }
    func closeMenuAfterMatch(){
      let close=app.buttons["收起播放选项"].firstMatch
      if close.waitForExistence(timeout:3){close.tap();XCTAssertTrue(waitForGone(close,timeout:5))}
    }
    let priorLive=app.staticTexts["正在通过 tx · Synthetic match tone (Live) 播放"]
    if priorLive.waitForExistence(timeout:2){
      closeMatchDetails()
      openMatchPicker()
      let clear=app.buttons["取消指定版本，恢复自动"];XCTAssertTrue(clear.waitForExistence(timeout:5));clear.tap();closeMenuAfterMatch()
      app.buttons["播放"].firstMatch.tap()
      openMatchDetails()
      XCTAssertTrue(app.staticTexts["正在通过 tx · Synthetic match tone 播放"].waitForExistence(timeout:30))
      XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:15))
      XCTAssertTrue(app.staticTexts["偏好 flac · 成功请求档位 flac（非实际文件格式证明）"].exists)
      closeMatchDetails()
    }else{
      XCTAssertTrue(app.staticTexts["正在通过 tx · Synthetic match tone 播放"].waitForExistence(timeout:30))
      XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:15))
      XCTAssertTrue(app.staticTexts["偏好 flac · 成功请求档位 flac（非实际文件格式证明）"].exists)
      closeMatchDetails()
    }
    let diagnosticsMore=app.buttons["更多播放控制"];XCTAssertTrue(diagnosticsMore.isHittable);diagnosticsMore.tap()
    let diagnosticsRow=app.buttons["播放链路诊断"];XCTAssertTrue(diagnosticsRow.waitForExistence(timeout:5));diagnosticsRow.tap()
    XCTAssertTrue(app.staticTexts["playback-diagnostics-title"].waitForExistence(timeout:5))
    let diagnosticEvents=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","playback-diagnostic-event-"))
    XCTAssertGreaterThan(diagnosticEvents.count,0,"A real playback must expose structured resolver/source/native stages")
    XCTAssertTrue(app.staticTexts["解码 · 原生媒体已就绪"].waitForExistence(timeout:5))
    XCTAssertGreaterThan(app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","playback-diagnostic-event-native-success-")).count,0)
    XCTAssertTrue(app.buttons["playback-diagnostics-retry"].exists)
    let diagnosticsShare=app.buttons["playback-diagnostics-share"];XCTAssertTrue(diagnosticsShare.exists);diagnosticsShare.tap()
    cancelPlaybackDiagnosticsShare("Real sanitized playback diagnostics native share preview")
    XCTAssertTrue(diagnosticsShare.waitForExistence(timeout:5));XCTAssertTrue(diagnosticsShare.isEnabled)
    let diagnosticImage=XCTAttachment(screenshot:app.screenshot());diagnosticImage.name="Real playback trace with source and native stages";diagnosticImage.lifetime = .keepAlways;add(diagnosticImage)
    app.buttons["返回播放选项"].tap();XCTAssertTrue(app.buttons["队列与播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
    openMatchPicker();app.buttons["取消指定版本，恢复自动"].tap();closeMenuAfterMatch()
    assertMatchStatus("保留原曲，可选择其他录音版本",timeout:10)
    app.buttons["播放"].firstMatch.tap()
    assertMatchStatus("正在通过 tx · Synthetic match tone 播放",timeout:20)
    openMatchPicker()
    let live=app.buttons["match-candidate-tx-fixture-live"]
    XCTAssertTrue(live.waitForExistence(timeout:20));for _ in 0..<4 {if live.isHittable{break};app.swipeUp()};live.tap();app.alerts.buttons["保存匹配"].tap();closeMenuAfterMatch()
    assertMatchStatus("已指定版本，重新播放后使用",timeout:10);XCTAssertTrue(app.buttons["播放"].firstMatch.exists)
    app.buttons["播放"].firstMatch.tap()
    openMatchDetails()
    XCTAssertTrue(app.staticTexts["正在通过 tx · Synthetic match tone (Live) 播放"].waitForExistence(timeout:15))
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:15))
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    closeMatchDetails()
    openMatchPicker();app.buttons["取消指定版本，恢复自动"].tap();closeMenuAfterMatch()
    assertMatchStatus("保留原曲，可选择其他录音版本",timeout:10)
    app.terminate();app.launch();app.buttons["打开播放页"].tap();assertMatchStatus("保留原曲，可选择其他录音版本",timeout:10);XCTAssertTrue(app.staticTexts["Synthetic match tone"].firstMatch.exists)
    app.buttons["收起播放页"].tap();openSettings(app,page:"playback")
    let automatic=app.buttons["automatic-online-matching"]
    // Short content swipes avoid skipping this button between large settings cards.
    for _ in 0..<40 {if automatic.isHittable{break};app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.72)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.42)))}
    XCTAssertTrue(automatic.isHittable);XCTAssertEqual(automatic.label,"普通在线歌曲自动匹配：开启");automatic.tap();app.terminate();app.launch()
    openSettings(app,page:"playback");let disabled=app.buttons["automatic-online-matching"]
    for _ in 0..<40 {if disabled.isHittable{break};app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.72)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.42)))}
    XCTAssertTrue(disabled.isHittable);XCTAssertEqual(disabled.label,"普通在线歌曲自动匹配：关闭");disabled.tap()
    openSettings(app,page:"sources")
    let fixture=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Matching Fixture").firstMatch
    // Source settings restores its scroll offset. The fixture can be below
    // the viewport after returning from playback settings, so use its actual
    // frame instead of repeatedly scrolling toward the top of the page.
    let sourceViewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch
    XCTAssertTrue(sourceViewport.exists);XCTAssertTrue(fixture.waitForExistence(timeout:10))
    for _ in 0..<20 {
      if fixture.isHittable{break}
      let above=fixture.frame.midY < sourceViewport.frame.midY
      sourceViewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:sourceViewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25)))
    }
    if !fixture.isHittable {
      let image=XCTAttachment(screenshot:app.screenshot());image.name="Matching fixture cleanup unreachable";image.lifetime = .keepAlways;add(image)
      let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Matching fixture cleanup hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
    }
    XCTAssertTrue(fixture.isHittable);fixture.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
    XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
  }
  func testWebDAVTextReplacementClearsExistingValue() throws {
    let app=XCUIApplication();app.launch()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    for _ in 0..<8 {app.swipeDown()}
    let webdav=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch
    XCTAssertTrue(webdav.waitForExistence(timeout:5));webdav.tap()
    let address=app.textFields["WebDAV服务器根目录"]
    if !address.waitForExistence(timeout:2) {app.buttons["管理WebDAV连接"].tap()}
    XCTAssertTrue(address.waitForExistence(timeout:5))
    replaceText(address,with:"http://127.0.0.1:18439/backup-dav/")
    // Replace a populated field with a shorter value; a tap can leave the
    // insertion point inside the old URL rather than at its end.
    replaceText(address,with:"http://127.0.0.1:18439/x/")
    XCTAssertEqual(address.value as? String,"http://127.0.0.1:18439/x/")
    app.buttons["收起WebDAV"].tap()
  }
  func testUCloudSyncPreviewConflictRestartAndDeletion() throws {
    let monitor=addUIInterruptionMonitor(withDescription:"System password suggestion"){[unowned self] alert in self.dismissPasswordSuggestion(in:alert)}
    defer{removeUIInterruptionMonitor(monitor)}
    let app=XCUIApplication();app.launch()
    if ProcessInfo.processInfo.environment["NEXUS_UI_DISABLE_ANIMATION_IDLE"]=="1"{app.setValue(false,forKey:"idleAnimationWaitEnabled")}
    func reveal(_ element:XCUIElement){for _ in 0..<18{if element.isHittable{return};let above=element.exists && element.frame.midY < app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25)))};XCTAssertTrue(element.isHittable)}
    func library(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();for _ in 0..<8{app.swipeDown()}}
    func sync(){let entry=app.buttons["cloud-sync-open"];reveal(entry);entry.tap();XCTAssertTrue(app.buttons["收起多设备同步"].waitForExistence(timeout:5))}
    func confirm(){let button=app.buttons["cloud-sync-commit"];reveal(button);XCTAssertTrue(button.isEnabled);button.tap();XCTAssertTrue(app.alerts["确认同步音乐库？"].waitForExistence(timeout:5));app.alerts.buttons["确认同步两端"].tap();XCTAssertTrue(app.staticTexts["同步已完成，音乐库与基线已保存；本机历史、统计和播放队列保留"].waitForExistence(timeout:20))}
    func syncCounts() throws -> [String:Int]{
      let data=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/state")!)
      return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Int])
    }
    library();let webdav=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch;reveal(webdav);webdav.tap()
    let address=app.textFields["WebDAV服务器根目录"];if !address.waitForExistence(timeout:2){app.buttons["管理WebDAV连接"].tap()}
    let prior=app.buttons["移除WebDAV连接：Sync fixture"];if prior.exists{XCTAssertTrue(app.staticTexts["http://127.0.0.1:18439/sync-dav/"].exists);prior.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10))}
    // Each typeText waits for system animation idleness. Submit whole values
    // so a slow keyboard cannot multiply that wait by every fixture character.
    replaceText(address,with:"http://127.0.0.1:18439/sync-dav/")
    let user=app.textFields["WebDAV用户名"];replaceText(user,with:"fixture-user")
    let password=app.secureTextFields["WebDAV密码"];password.tap();password.typeText("fixture-password");password.typeText("\n")
    let label=app.textFields["WebDAV连接名称"];replaceText(label,with:"Sync fixture");app.buttons["验证并保存WebDAV"].tap()
    XCTAssertTrue(app.buttons["刷新WebDAV目录"].waitForExistence(timeout:20));app.buttons["收起WebDAV"].tap();_=dismissPasswordSuggestion(in:app)
    let suffix=String(Int(Date().timeIntervalSince1970)),original="Sync original "+suffix,local="Sync local "+suffix,cloud="Sync cloud "+suffix,folder="nexus-sync-"+suffix+"/"
    let playlists=app.buttons["我的歌单"];reveal(playlists);playlists.tap();let input=app.textFields["创建音枢歌单名称"];reveal(input);input.tap();input.typeText(original);input.typeText("\n");app.buttons["library-create-playlist-submit"].tap();XCTAssertTrue(app.buttons["返回歌单列表"].waitForExistence(timeout:5));app.buttons["返回歌单列表"].tap()
    sync();let connection=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","同步连接：Sync fixture")).firstMatch;reveal(connection);connection.tap()
    let directory=app.textFields["多设备同步相对目录"];reveal(directory);replaceText(directory,with:folder)
    let save=app.buttons["cloud-sync-save"];reveal(save);save.tap();XCTAssertTrue(app.staticTexts["同步目录已保存，请读取合并预览"].waitForExistence(timeout:5));let preview=app.buttons["cloud-sync-preview"];reveal(preview);preview.tap();XCTAssertTrue(app.staticTexts["合并预览已就绪，确认后同步两端音乐库"].waitForExistence(timeout:15));confirm();app.buttons["收起多设备同步"].tap()
    let edit=try String(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/remote-edit")!,encoding:.utf8);XCTAssertEqual(edit,"ok")
    let beforeAutomaticEdit=try syncCounts()
    for _ in 0..<8{app.swipeDown()};let originalRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",original+" ·")).firstMatch;reveal(originalRow);originalRow.tap();let rename=app.textFields["音枢歌单名称"];reveal(rename);rename.tap();rename.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:(rename.value as? String)?.count ?? 0));rename.typeText(local);rename.typeText("\n");XCTAssertEqual(rename.value as? String,local);let saveInfo=app.buttons["保存信息"];reveal(saveInfo);XCTAssertTrue(saveInfo.isEnabled);saveInfo.tap();XCTAssertTrue(app.staticTexts[local].waitForExistence(timeout:10),"The saved title must update before leaving the editor");app.buttons["返回歌单列表"].tap()
    let automaticEdit=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let current=try? syncCounts() else{return false}
      return current["gets",default:0]>beforeAutomaticEdit["gets",default:0] && current["held"]==0
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[automaticEdit],timeout:10),.completed,"A local playlist edit must refresh the merge preview")
    XCTAssertEqual(try syncCounts()["puts"],beforeAutomaticEdit["puts"],"Automatic preview must never PUT")
    sync();XCTAssertTrue(app.staticTexts["发现 1 项冲突，请逐项选择后确认"].waitForExistence(timeout:5),"Automatic preview must expose the remote conflict before user confirmation")
    let automaticPreviewImage=XCTAttachment(screenshot:app.screenshot());automaticPreviewImage.name="Automatic local edit conflict preview without PUT";automaticPreviewImage.lifetime = .keepAlways;add(automaticPreviewImage);reveal(preview)
    let beforeHeldRead=try syncCounts()
    XCTAssertEqual(try String(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/hold-next-read")!,encoding:.utf8),"ok")
    preview.tap()
    let held=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? syncCounts()["held"])==1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[held],timeout:10),.completed)
    XCUIDevice.shared.press(.home);app.activate()
    XCTAssertEqual(try syncCounts()["held"],1)
    XCTAssertEqual(try String(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/release-reads")!,encoding:.utf8),"ok")
    let followup=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let current=try? syncCounts() else{return false}
      return current["gets",default:0]==beforeHeldRead["gets",default:0]+2 && current["held"]==0
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[followup],timeout:10),.completed)
    XCTAssertEqual(try syncCounts()["puts"],beforeHeldRead["puts"],"Foreground read replay must never PUT")
    XCTAssertTrue(app.staticTexts["发现 1 项冲突，请逐项选择后确认"].waitForExistence(timeout:15));let commit=app.buttons["cloud-sync-commit"];reveal(commit);XCTAssertFalse(commit.isEnabled);let remoteChoice=app.buttons["cloud-sync-remote-0"];reveal(remoteChoice);XCTAssertTrue(app.staticTexts["云端："+cloud+" · 0 首"].exists)
    let image=XCTAttachment(screenshot:app.screenshot());image.name="Three-way conflict preview";image.lifetime = .keepAlways;add(image)
    for (button,title) in [("预览本机版本",local),("预览云端版本",cloud)]{let detail=app.buttons[button];reveal(detail);detail.tap();XCTAssertTrue(app.buttons["关闭版本预览"].waitForExistence(timeout:5));XCTAssertTrue(app.staticTexts[title+" · 0 首"].exists);app.buttons["关闭版本预览"].tap();XCTAssertTrue(app.buttons["收起多设备同步"].waitForExistence(timeout:5))}
    reveal(remoteChoice);remoteChoice.tap();reveal(commit);commit.tap()
    XCTAssertTrue(app.alerts["确认同步音乐库？"].waitForExistence(timeout:5))
    let beforeRefresh=try syncCounts()
    XCUIDevice.shared.press(.home);app.activate()
    XCTAssertTrue(app.alerts["确认同步音乐库？"].waitForExistence(timeout:5),"The original confirmation must remain open across foreground refresh")
    let refreshed=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let current=try? syncCounts() else{return false}
      return current["gets",default:0]>beforeRefresh["gets",default:0]
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[refreshed],timeout:10),.completed)
    app.alerts.buttons["确认同步两端"].tap()
    XCTAssertTrue(app.staticTexts["合并预览已改变，请核对当前预览并重新确认"].waitForExistence(timeout:10))
    XCTAssertEqual(try syncCounts()["puts"],beforeRefresh["puts"],"An old confirmation must not PUT a refreshed plan")
    let stale=XCTAttachment(screenshot:app.screenshot());stale.name="Stale sync confirmation rejected after foreground refresh";stale.lifetime = .keepAlways;add(stale)
    app.buttons["收起多设备同步"].tap();for _ in 0..<8{app.swipeDown()};let localRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",local+" ·")).firstMatch;reveal(localRow);XCTAssertTrue(localRow.exists,"Canceling a conflict preview must keep the local edit")
    sync();reveal(preview);preview.tap();XCTAssertTrue(app.staticTexts["发现 1 项冲突，请逐项选择后确认"].waitForExistence(timeout:15));reveal(remoteChoice);remoteChoice.tap();reveal(commit);confirm();app.buttons["收起多设备同步"].tap();app.terminate();app.launch();library();reveal(playlists);playlists.tap();let cloudRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",cloud+" ·")).firstMatch;reveal(cloudRow);XCTAssertTrue(cloudRow.exists);XCTAssertFalse(localRow.exists)
    let beforeAutomaticDelete=try syncCounts();cloudRow.tap();let removePlaylist=app.buttons["删除歌单"];reveal(removePlaylist);removePlaylist.tap();app.alerts.buttons["删除"].tap()
    let automaticDelete=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let current=try? syncCounts() else{return false}
      return current["gets",default:0]>beforeAutomaticDelete["gets",default:0] && current["held"]==0
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[automaticDelete],timeout:10),.completed,"A local playlist deletion must refresh the merge preview")
    XCTAssertEqual(try syncCounts()["puts"],beforeAutomaticDelete["puts"],"Automatic deletion preview must never PUT")
    sync();XCTAssertEqual(directory.value as? String,folder);XCTAssertTrue(app.staticTexts["合并预览已就绪，确认后同步两端音乐库"].waitForExistence(timeout:5));confirm();app.buttons["收起多设备同步"].tap();app.terminate();app.launch();library();reveal(playlists);playlists.tap();XCTAssertFalse(cloudRow.exists)
    library();reveal(webdav);webdav.tap();XCTAssertTrue(app.buttons["收起WebDAV"].waitForExistence(timeout:5));let manage=app.buttons["管理WebDAV连接"];XCTAssertTrue(manage.waitForExistence(timeout:5));reveal(manage);manage.tap();let remove=app.buttons["移除WebDAV连接：Sync fixture"];XCTAssertTrue(remove.waitForExistence(timeout:5),"The saved WebDAV account must be available for cleanup");reveal(remove);remove.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10));app.buttons["收起WebDAV"].tap()
  }
  func testUCloudSyncCommitForegroundRefresh() throws {
    let monitor=addUIInterruptionMonitor(withDescription:"System password suggestion"){[unowned self] alert in self.dismissPasswordSuggestion(in:alert)}
    defer{removeUIInterruptionMonitor(monitor)}
    let app=XCUIApplication();app.launch()
    if ProcessInfo.processInfo.environment["NEXUS_UI_DISABLE_ANIMATION_IDLE"]=="1"{app.setValue(false,forKey:"idleAnimationWaitEnabled")}
    func reveal(_ element:XCUIElement){for _ in 0..<18{if element.isHittable{return};let above=element.exists && element.frame.midY < app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25)))};XCTAssertTrue(element.isHittable)}
    func library(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();for _ in 0..<8{app.swipeDown()}}
    func sync(){let entry=app.buttons["cloud-sync-open"];reveal(entry);entry.tap();XCTAssertTrue(app.buttons["收起多设备同步"].waitForExistence(timeout:5))}
    func syncCounts() throws -> [String:Int]{
      let data=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/state")!)
      return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Int])
    }
    _=try? String(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/release-reads")!,encoding:.utf8)
    library();let webdav=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch;reveal(webdav);webdav.tap()
    let address=app.textFields["WebDAV服务器根目录"];if !address.waitForExistence(timeout:2){app.buttons["管理WebDAV连接"].tap()}
    let prior=app.buttons["移除WebDAV连接：Commit fixture"];if prior.exists{prior.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10))}
    replaceText(address,with:"http://127.0.0.1:18439/sync-dav/")
    let user=app.textFields["WebDAV用户名"];replaceText(user,with:"fixture-user")
    let password=app.secureTextFields["WebDAV密码"];password.tap();password.typeText("fixture-password");password.typeText("\n")
    let label=app.textFields["WebDAV连接名称"];replaceText(label,with:"Commit fixture");app.buttons["验证并保存WebDAV"].tap()
    XCTAssertTrue(app.buttons["刷新WebDAV目录"].waitForExistence(timeout:20));app.buttons["收起WebDAV"].tap();_=dismissPasswordSuggestion(in:app)
    let suffix=String(Int(Date().timeIntervalSince1970)),name="Commit original "+suffix,folder="nexus-sync-commit-"+suffix+"/"
    let playlists=app.buttons["我的歌单"];reveal(playlists);playlists.tap();let input=app.textFields["创建音枢歌单名称"];reveal(input);input.tap();input.typeText(name);input.typeText("\n");app.buttons["library-create-playlist-submit"].tap();XCTAssertTrue(app.buttons["返回歌单列表"].waitForExistence(timeout:5));app.buttons["返回歌单列表"].tap()
    sync();let connection=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","同步连接：Commit fixture")).firstMatch;reveal(connection);connection.tap()
    let directory=app.textFields["多设备同步相对目录"];reveal(directory);replaceText(directory,with:folder)
    let save=app.buttons["cloud-sync-save"];reveal(save);save.tap();XCTAssertTrue(app.staticTexts["同步目录已保存，请读取合并预览"].waitForExistence(timeout:5));let preview=app.buttons["cloud-sync-preview"];reveal(preview);preview.tap();XCTAssertTrue(app.staticTexts["合并预览已就绪，确认后同步两端音乐库"].waitForExistence(timeout:15))
    let before=try syncCounts();XCTAssertEqual(try String(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/hold-next-read")!,encoding:.utf8),"ok")
    let commit=app.buttons["cloud-sync-commit"];reveal(commit);XCTAssertTrue(commit.isEnabled);commit.tap();XCTAssertTrue(app.alerts["确认同步音乐库？"].waitForExistence(timeout:5));app.alerts.buttons["确认同步两端"].tap()
    let held=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let current=try? syncCounts() else{return false}
      return current["held"]==1 && current["gets",default:0]==before["gets",default:0]+1 && current["puts",default:0]==before["puts",default:0]+1
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[held],timeout:20),.completed,"Commit must reach its held readback")
    XCUIDevice.shared.press(.home);app.activate();XCTAssertTrue(app.buttons["收起多设备同步"].waitForExistence(timeout:10))
    Thread.sleep(forTimeInterval:1.5)
    let paused=try syncCounts();XCTAssertEqual(paused["held"],1);XCTAssertEqual(paused["gets"],before["gets",default:0]+1,"A foreground refresh must queue while the commit is busy")
    XCTAssertEqual(try String(contentsOf:URL(string:"http://127.0.0.1:18439/sync-fixture/release-reads")!,encoding:.utf8),"ok")
    let followup=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let current=try? syncCounts() else{return false}
      return current["held"]==0 && current["gets",default:0]==before["gets",default:0]+2
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[followup],timeout:15),.completed,"Exactly one follow-up preview must run after the commit")
    XCTAssertEqual(try syncCounts()["puts"],before["puts",default:0]+1,"A foreground refresh must never PUT")
    XCTAssertTrue(app.staticTexts["合并预览已就绪，确认后同步两端音乐库"].waitForExistence(timeout:15),"The queued foreground refresh must refresh the merge preview")
    let image=XCTAttachment(screenshot:app.screenshot());image.name="Commit foreground refresh preview";image.lifetime = .keepAlways;add(image)
    app.buttons["收起多设备同步"].tap();library();reveal(webdav);webdav.tap();XCTAssertTrue(app.buttons["收起WebDAV"].waitForExistence(timeout:5));app.buttons["管理WebDAV连接"].tap();let remove=app.buttons["移除WebDAV连接：Commit fixture"];XCTAssertTrue(remove.waitForExistence(timeout:5));reveal(remove);remove.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10));app.buttons["收起WebDAV"].tap()
  }
  func testVCloudBackupUploadRestartPreviewRestore() throws {
    let monitor=addUIInterruptionMonitor(withDescription:"System password suggestion"){[unowned self] alert in self.dismissPasswordSuggestion(in:alert)}
    defer{removeUIInterruptionMonitor(monitor)}
    let app=XCUIApplication();app.launch()
    func reveal(_ element:XCUIElement){for _ in 0..<18{if element.isHittable{return};let above=element.exists && element.frame.midY < app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75:0.25)))};XCTAssertTrue(element.isHittable)}
    func library(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();for _ in 0..<8{app.swipeDown()}}
    func cloud(){let entry=app.buttons["cloud-backup-open"];reveal(entry);entry.tap();XCTAssertTrue(app.buttons["收起云备份"].waitForExistence(timeout:5))}
    func makePlaylist(_ name:String){
      let tab=app.buttons["我的歌单"];reveal(tab);tab.tap();let input=app.textFields["创建音枢歌单名称"];reveal(input);input.tap();input.typeText(name);input.typeText("\n");app.buttons["library-create-playlist-submit"].tap();XCTAssertTrue(app.buttons["返回歌单列表"].waitForExistence(timeout:5));app.buttons["返回歌单列表"].tap()
    }
    library();let webdav=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch;reveal(webdav);webdav.tap()
    let address=app.textFields["WebDAV服务器根目录"]
    if !address.waitForExistence(timeout:2){app.buttons["管理WebDAV连接"].tap()}
    let priorConnection=app.buttons["移除WebDAV连接：Backup fixture"]
    if priorConnection.exists {XCTAssertTrue(app.staticTexts["http://127.0.0.1:18439/backup-dav/"].exists);priorConnection.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10))}
    XCTAssertTrue(address.waitForExistence(timeout:5));replaceText(address,with:"http://127.0.0.1:18439/backup-dav/")
    let user=app.textFields["WebDAV用户名"];replaceText(user,with:"fixture-user")
    let password=app.secureTextFields["WebDAV密码"];password.tap();password.typeText("fixture-password");password.typeText("\n")
    let label=app.textFields["WebDAV连接名称"];replaceText(label,with:"Backup fixture");app.buttons["验证并保存WebDAV"].tap()
    XCTAssertTrue(app.buttons["刷新WebDAV目录"].waitForExistence(timeout:20));app.buttons["收起WebDAV"].tap();_=dismissPasswordSuggestion(in:app)
    let suffix=String(Int(Date().timeIntervalSince1970)),kept="Cloud kept "+suffix,later="Cloud later "+suffix,backupPath="nexus-backup-"+suffix+"/"
    makePlaylist(kept);cloud()
    let connection=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","备份连接：Backup fixture")).firstMatch;XCTAssertTrue(connection.waitForExistence(timeout:5));connection.tap()
    let directory=app.textFields["云备份相对目录"];replaceText(directory,with:backupPath)
    app.buttons["cloud-backup-save"].tap();XCTAssertTrue(app.staticTexts["备份目录已保存"].waitForExistence(timeout:5));app.buttons["cloud-backup-upload"].tap()
    XCTAssertTrue(app.staticTexts["备份已上传并通过回读摘要与格式校验"].waitForExistence(timeout:20));app.buttons["收起云备份"].tap();app.terminate();app.launch()
    library();makePlaylist(later);cloud();XCTAssertEqual(app.textFields["云备份相对目录"].value as? String,backupPath)
    app.buttons["cloud-backup-list"].tap();XCTAssertTrue(app.staticTexts["已读取 2 个JSON备份"].waitForExistence(timeout:15))
    let preview=app.buttons["cloud-backup-preview-0"];reveal(preview);preview.tap();XCTAssertTrue(app.staticTexts["内容摘要与格式已验证"].waitForExistence(timeout:15))
    let previewImage=XCTAttachment(screenshot:app.screenshot());previewImage.name="Verified cloud backup preview";previewImage.lifetime = .keepAlways;add(previewImage)
    let restore=app.buttons["cloud-backup-restore"]
    func revealRestore(){
      let settings=app.descendants(matching:.any).matching(identifier:"cloud-backup-settings").firstMatch
      XCTAssertTrue(settings.exists)
      for _ in 0..<18 {
        if restore.isHittable{return}
        let above=restore.exists && restore.frame.midY < settings.frame.midY
        settings.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.2:0.8)).press(forDuration:0.05,thenDragTo:settings.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.8:0.2)))
      }
      XCTAssertTrue(restore.isHittable,"Restore must be reachable inside the preview settings scroll region")
    }
    revealRestore();restore.tap();XCTAssertTrue(app.alerts["恢复云端备份？"].waitForExistence(timeout:5));app.alerts.buttons["取消"].tap();app.buttons["收起云备份"].tap()
    for _ in 0..<8{app.swipeDown()};let laterRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",later+" ·")).firstMatch;reveal(laterRow);XCTAssertTrue(laterRow.exists,"Preview cancellation must preserve the newer local playlist")
    cloud();app.buttons["cloud-backup-list"].tap();XCTAssertTrue(app.staticTexts["已读取 2 个JSON备份"].waitForExistence(timeout:10));reveal(preview);preview.tap();XCTAssertTrue(app.staticTexts["内容摘要与格式已验证"].waitForExistence(timeout:15));revealRestore();restore.tap();app.alerts.buttons["确认恢复云备份"].tap()
    XCTAssertTrue(app.staticTexts["本机音乐库与播放统计已恢复；音频文件和连接需在此设备另行配置"].waitForExistence(timeout:15))
    app.buttons["cloud-backup-list"].tap();XCTAssertTrue(app.staticTexts["已读取 2 个JSON备份"].waitForExistence(timeout:10));let broken=app.buttons["cloud-backup-preview-1"];reveal(broken);broken.tap();XCTAssertTrue(app.staticTexts["备份格式或大小不受支持，本机数据未更改"].waitForExistence(timeout:15));XCTAssertFalse(restore.exists)
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    app.buttons["收起云备份"].tap();app.terminate();app.launch();library();let tab=app.buttons["我的歌单"];reveal(tab);tab.tap();let keptRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",kept+" ·")).firstMatch;reveal(keptRow);XCTAssertTrue(keptRow.exists);XCTAssertFalse(laterRow.exists)
    library();reveal(webdav);webdav.tap();app.buttons["管理WebDAV连接"].tap();let remove=app.buttons["移除WebDAV连接：Backup fixture"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10));app.buttons["收起WebDAV"].tap()
  }
  func testWWebDAVBrowseTagsPlaybackAndRemoval() throws {
    let monitor=addUIInterruptionMonitor(withDescription:"System password suggestion"){[unowned self] alert in self.dismissPasswordSuggestion(in:alert)}
    defer{removeUIInterruptionMonitor(monitor)}
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let entry=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout:15));for _ in 0..<6{if entry.isHittable{break};app.swipeUp()};XCTAssertTrue(entry.isHittable);entry.tap()
    let later=app.buttons.matching(NSPredicate(format:"label IN %@",["以后","Not Now"])).firstMatch
    if later.waitForExistence(timeout:2){later.tap()}
    let address=app.textFields["WebDAV服务器根目录"]
    if !address.waitForExistence(timeout:2){
      app.buttons["管理WebDAV连接"].tap()
      let prior=app.buttons["移除WebDAV连接：fixture-user"]
      if prior.exists{
        XCTAssertTrue(app.staticTexts["http://127.0.0.1:18439/dav/"].exists,"Only remove this test's fixture connection")
        prior.tap();app.alerts.buttons["移除"].tap()
      }
    }
    XCTAssertTrue(address.waitForExistence(timeout:10))
    replaceText(address,with:"http://127.0.0.1:18439/dav/")
    let user=app.textFields["WebDAV用户名"];replaceText(user,with:"fixture-user")
    let password=app.secureTextFields["WebDAV密码"];password.tap();for character in "fixture-password"{password.typeText(String(character))};password.typeText("\n")
    app.buttons["验证并保存WebDAV"].tap()
    if later.waitForExistence(timeout:3){later.tap()}
    let fixtureAccount=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","fixture-user")).firstMatch
    if fixtureAccount.waitForExistence(timeout:5) && !fixtureAccount.label.hasPrefix("● "){fixtureAccount.tap()}
    let folder=app.buttons["文件夹：Fixture album"];XCTAssertTrue(folder.waitForExistence(timeout:20))
    let backDir=app.buttons["返回上级目录"]
    for _ in 0..<3 {
      _=dismissPasswordSuggestion(in:app)
      waitForWebDAVControl(folder,in:app);folder.tap()
      if backDir.waitForExistence(timeout:5){break}
      _=dismissPasswordSuggestion(in:app)
    }
    let tagged=app.buttons.matching(NSPredicate(format:"identifier == %@ AND label CONTAINS %@","webdav-track-album/Remote%20Fixture.mp3","已读取远程音频标签")).firstMatch
    XCTAssertTrue(tagged.waitForExistence(timeout:20));XCTAssertTrue(tagged.label.contains("Synthetic tagged tone"))
    let song=app.buttons["webdav-track-album/Remote%20Fixture.mp3"];XCTAssertTrue(song.isEnabled);waitForWebDAVControl(song,in:app);song.tap()
    app.buttons["收起WebDAV"].tap()
    // The cloud recording shows mini restored while AX still reports the old
    // DAV tree. Give dismissal and the fresh mini query separate wait budgets.
    _=dismissPasswordSuggestion(in:app)
    let player=app.buttons["打开播放页"]
    let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      _=self.dismissPasswordSuggestion(in:app)
      return player.isHittable
    },object:player)
    XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:20),.completed,"Mini must become reachable after system password dismissal")
    player.tap();XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:10))
    verifyLiveSpectrumOnPlayer(app,timeout:10);XCTAssertTrue(app.buttons["Synthetic embedded lyric"].waitForExistence(timeout:10))
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    app.buttons["暂停"].firstMatch.tap();app.terminate();app.launch()
    let libraryAfterRestart=app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch;XCTAssertTrue(libraryAfterRestart.waitForExistence(timeout:15));libraryAfterRestart.tap();XCTAssertTrue(entry.waitForExistence(timeout:15))
    for _ in 0..<6 {
      if entry.exists && entry.isHittable && entry.frame.maxY < app.frame.height - 200 { break }
      app.swipeUp()
    }
    XCTAssertTrue(entry.isHittable);entry.tap();let fixtureAccountAfterRestart=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","fixture-user")).firstMatch;if fixtureAccountAfterRestart.waitForExistence(timeout:5) && !fixtureAccountAfterRestart.label.hasPrefix("● "){fixtureAccountAfterRestart.tap()};XCTAssertTrue(folder.waitForExistence(timeout:10))
    for _ in 0..<3 {
      _=dismissPasswordSuggestion(in:app)
      waitForWebDAVControl(folder,in:app);folder.tap()
      if backDir.waitForExistence(timeout:5){break}
      _=dismissPasswordSuggestion(in:app)
    }
    XCTAssertTrue(tagged.waitForExistence(timeout:20));song.tap();app.buttons["管理WebDAV连接"].tap()
    XCTAssertTrue(app.buttons["移除WebDAV连接：fixture-user"].waitForExistence(timeout:10))
    let remainingAccounts=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","移除WebDAV连接：")).count-1
    XCTAssertGreaterThanOrEqual(remainingAccounts,0)
    app.buttons["移除WebDAV连接：fixture-user"].tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(app.staticTexts["WebDAV连接与凭据已移除"].waitForExistence(timeout:10));app.buttons["收起WebDAV"].tap()
    XCTAssertTrue(app.buttons["WebDAV · \(remainingAccounts)个连接"].waitForExistence(timeout:5),"Removing this account must preserve unrelated connections")
    XCTAssertFalse(app.buttons["打开播放页"].exists,"Removing the active account must clear its playback entry")
  }
  func testSourceManagerAndFilePicker() throws {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    if springboard.alerts.firstMatch.exists {
      let open = springboard.alerts.buttons["打开"]
      if open.exists { open.tap() }
    }
    let app = XCUIApplication()
    app.launch()
    openSettings(app,page:"sources")
    let importButton = app.buttons["导入本地 JS（可多选）"]
    XCTAssertTrue(importButton.waitForExistence(timeout: 15), "Native module/database must load before imports")
    for _ in 0..<5 { if importButton.isHittable { break }; app.swipeUp() }
    importButton.tap()
    // Files may need to initialize its provider on a fresh cloud simulator.
    // Await either localization in one bounded wait; do not skip the picker assertion.
    let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
    XCTAssertTrue(cancel.waitForExistence(timeout: 30), "System Files picker must finish loading")
    cancel.tap()
    XCTAssertTrue(importButton.waitForExistence(timeout: 5))
    let url = app.textFields["音源订阅地址"]
    url.tap()
    let sourceURL = "http://127.0.0.1:18439/source.js"
    for character in sourceURL { url.typeText(String(character)) }
    XCTAssertEqual(url.value as? String, sourceURL)
    url.typeText("\n")
    app.buttons["从地址导入"].tap()
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch.isSelected, "Import must not hit the floating navigation underneath")
    let enable = app.buttons["启用音源：Nexus UI Test Source"]
    for _ in 0..<5 { if enable.isHittable { break }; app.swipeUp() }
    XCTAssertTrue(enable.waitForExistence(timeout: 10))
    enable.tap()
    let disable = app.buttons["停用音源：Nexus UI Test Source"]
    XCTAssertTrue(disable.waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["已启用"].waitForExistence(timeout: 10))
    disable.tap()
    let checkbox = app.descendants(matching: .any).matching(identifier: "选择音源：Nexus UI Test Source").firstMatch
    XCTAssertTrue(checkbox.waitForExistence(timeout: 5)); checkbox.tap()
    app.buttons["删除"].firstMatch.tap()
    app.alerts.buttons["删除"].tap()
    XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout: 5))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }

  func testXDeviceMediaAuthorization() throws {
    let app=XCUIApplication();app.launch()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let entry=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","设备媒体库 ·")).firstMatch
    XCTAssertTrue(entry.waitForExistence(timeout:15));entry.tap()
    let grant=app.buttons["授权访问设备媒体库"]
    if grant.waitForExistence(timeout:3) {
      grant.tap()
      let springboard=XCUIApplication(bundleIdentifier:"com.apple.springboard")
      let decline=springboard.alerts.buttons.matching(NSPredicate(format:"label IN %@",["不允许","Don't Allow","Don’t Allow","不允許"])).firstMatch
      if decline.waitForExistence(timeout:10){decline.tap()}
    }
    let denied=app.staticTexts["device-media-authorization"]
    XCTAssertTrue(denied.waitForExistence(timeout:10))
    let predicate=NSPredicate(format:"label != %@","尚未授权")
    expectation(for:predicate,evaluatedWith:denied);waitForExpectations(timeout:10)
    if denied.label=="已授权" {XCTAssertTrue(app.buttons["搜索或刷新设备音乐"].exists)}
    else {XCTAssertTrue(app.buttons["前往系统设置"].exists);XCTAssertFalse(app.buttons["搜索或刷新设备音乐"].exists)}
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    app.buttons["收起设备媒体库"].tap()
  }
  func testPlaylistSearchSortAndDuplicateRemoval() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    func reach(_ element:XCUIElement){
      for _ in 0..<45 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func library(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()}
    library();let quickCreate=app.buttons["library-create-playlist"];XCTAssertTrue(quickCreate.waitForExistence(timeout:10));quickCreate.tap()
    let quickInput=app.textFields["创建音枢歌单名称"];XCTAssertTrue(quickInput.waitForExistence(timeout:10))
    let initialPlaylists=app.buttons["我的歌单"];reach(initialPlaylists);initialPlaylists.tap()
    let prior=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus list fixture")).firstMatch
    while prior.exists {reach(prior);prior.tap();let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()}
    let importer=app.buttons["导入LX v2歌单 JSON / LXMC"];reach(importer);importer.tap()
    // The picker may restore the previous directory without a Browse button.
    // Use the same real-row navigation as the image/font/local-audio import paths.
    selectLocalFixture("Nexus Playlist Fixture",in:app)
    XCTAssertTrue(app.alerts["导入LX歌单"].waitForExistence(timeout:15),"Import LX playlist alert must appear");app.alerts.buttons["追加导入"].tap()
    XCTAssertTrue(app.staticTexts["已导入 1 个歌单、1000 首歌曲"].waitForExistence(timeout:15),"Imported 1000-track playlist notice must appear")
    let playlists=app.buttons["我的歌单"];reach(playlists);playlists.tap()
    let playlist=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus list fixture")).firstMatch;reach(playlist);playlist.tap()
    let playAll=app.buttons["播放全部"];reach(playAll);playAll.tap()
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15),"Mini player must open after play all");player.tap()
    // This thousand-row fixture checks queue modes and entry identity. A source
    // enabled by an earlier test may fail these synthetic IDs and auto-advance;
    // pause that intent before navigating controls whose geometry can change.
    func pauseFixturePlayback(){let pause=app.buttons["暂停"].firstMatch;if waitForHittable(pause,timeout:5){pause.tap()};XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10),"Player must reach paused state")}
    pauseFixturePlayback()
    var queueEntry=app.buttons["查看播放队列"];reach(queueEntry);queueEntry.tap()
    let single=app.descendants(matching:.any).matching(identifier:"queue-mode-one").firstMatch
    XCTAssertTrue(single.waitForExistence(timeout:10));reach(single);single.tap()
    expectation(for:NSPredicate(format:"selected == true"),evaluatedWith:single);waitForExpectations(timeout:5)
    app.buttons["收起队列"].tap()
    let playerClose=app.buttons["收起播放页"].firstMatch;reach(playerClose);playerClose.tap()
    let random=app.buttons["随机播放"];reach(random);random.tap()
    player.tap();pauseFixturePlayback();queueEntry=app.buttons["查看播放队列"];reach(queueEntry);queueEntry.tap()
    let shuffle=app.descendants(matching:.any).matching(identifier:"queue-mode-shuffle").firstMatch
    XCTAssertTrue(shuffle.waitForExistence(timeout:5))
    expectation(for:NSPredicate(format:"selected == true"),evaluatedWith:shuffle);waitForExpectations(timeout:5)
    XCTAssertFalse(single.isSelected)
    let randomModeImage=XCTAttachment(screenshot:app.screenshot());randomModeImage.name="Library random disables single repeat";randomModeImage.lifetime = .keepAlways;add(randomModeImage)
    let sequence=app.descendants(matching:.any).matching(identifier:"queue-mode-off").firstMatch
    reach(sequence);sequence.tap()
    expectation(for:NSPredicate(format:"selected == true"),evaluatedWith:sequence);waitForExpectations(timeout:5)
    app.buttons["收起队列"].tap()
    reach(playerClose);playerClose.tap()
    let loadMore=app.buttons["加载更多歌曲"];reach(loadMore);XCTAssertTrue(loadMore.isHittable,"Long playlists must expose incremental loading in the library view");loadMore.tap()
    let more=app.buttons["更多操作：Duplicate fixture"].firstMatch;reach(more);more.tap()
    XCTAssertTrue(app.buttons["加入队列"].waitForExistence(timeout:10));XCTAssertTrue(app.buttons["本地收藏"].exists)
    app.buttons["收起音乐库歌曲更多操作"].tap()
    let manage=app.buttons["全部歌曲与批量管理"];reach(manage);manage.tap()
    let search=app.textFields["搜索列表歌曲歌手专辑"];XCTAssertTrue(search.waitForExistence(timeout:10))
    // Cloud recording showed "dplicate" after a single bulk typeText call.
    // Verify actual input before attributing a count failure to filtering.
    func filterDuplicates(){replaceText(search,with:"duplicate")}
    filterDuplicates()
    let count=app.staticTexts["track-list-count"]
    func expectCount(_ label:String){expectation(for:NSPredicate(format:"label == %@",label),evaluatedWith:count);waitForExpectations(timeout:10)}
    func assertFirstDuplicateRemains(_ stage:String){
      // The song's Pressable is one accessible button, so its metadata is part
      // of that button's label rather than a standalone StaticText element.
      let remaining=app.buttons["track-row-0"];XCTAssertTrue(remaining.waitForExistence(timeout:10))
      XCTAssertTrue(remaining.label.contains("First duplicate album"),"The first entry must survive \(stage): \(remaining.label)")
      XCTAssertFalse(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","track-row-","Second duplicate album")).firstMatch.exists,"The selected second entry must be absent \(stage)")
      let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Library exact duplicate identity "+stage;shot.lifetime = .keepAlways;add(shot)
    }
    expectCount("显示 2 / 1000 首 · 已选 0 条")
    let second=app.descendants(matching:.any).matching(identifier:"track-select-1").firstMatch;reach(second);second.tap()
    reach(search);app.buttons["选择歌曲排序"].tap();app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","时长从长到短")).firstMatch.tap()
    expectCount("显示 2 / 1000 首 · 已选 1 条")
    let remove=app.buttons["移除所选"];reach(remove);remove.tap();app.alerts.buttons["移除"].tap()
    expectCount("显示 1 / 999 首 · 已选 0 条")
    assertFirstDuplicateRemains("after sorted removal")
    reach(search);app.buttons["清空歌曲筛选"].tap();expectCount("显示 999 / 999 首 · 已选 0 条")
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    app.buttons["收起歌曲列表"].tap();app.terminate();app.launch();library()
    reach(playlists);playlists.tap();reach(playlist);playlist.tap();reach(manage);manage.tap()
    filterDuplicates();expectCount("显示 1 / 999 首 · 已选 0 条")
    assertFirstDuplicateRemains("after restart")
    let row=app.descendants(matching:.any).matching(identifier:"track-row-0").firstMatch;reach(row);row.swipeLeft()
    let swipe=app.buttons["确认移除：Duplicate fixture"];XCTAssertTrue(swipe.waitForExistence(timeout:5));swipe.tap();app.alerts.buttons["移除"].tap()
    expectCount("显示 0 / 998 首 · 已选 0 条")
    app.buttons["收起歌曲列表"].tap();let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()
    XCTAssertFalse(playlist.exists)
  }
  func testLibrarySongActions() throws {
    let app=XCUIApplication();app.launchEnvironment["NEXUS_UI_LIBRARY_ACTIONS_FIXTURE"]="1";app.launch()
    func reach(_ item:XCUIElement){for _ in 0..<24{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5),"Expected reachable control: \(item.identifier)")}
    func image(_ name:String){let value=XCTAttachment(screenshot:XCUIScreen.main.screenshot());value.name=name;value.lifetime = .keepAlways;add(value)}
    func type(_ field:XCUIElement,_ text:String){reach(field);field.tap();for character in text{field.typeText(String(character))};XCTAssertEqual(field.value as? String,text);field.typeText("\n")}
    let fixture=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:"http://127.0.0.1:18439/library-actions-fixture")!)) as? [String:Any])
    let fixtureTracks=try XCTUnwrap(fixture["list"] as? [[String:Any]])
    let betaMeta=try XCTUnwrap(fixtureTracks[1]["meta"] as? [String:Any]),betaID=try XCTUnwrap(betaMeta["songId"] as? String)
    openSettings(app,page:"background")
    let blush=app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch;reach(blush);if !blush.isSelected{blush.tap()}
    openSettings(app,page:"accent");let rose=app.descendants(matching:.any).matching(identifier:"accent-rose").firstMatch;reach(rose);if !rose.isSelected{rose.tap()}
    openSettings(app,page:"skins");let classic=app.descendants(matching:.any).matching(identifier:"player-layout-classic").firstMatch;reach(classic);if !classic.isSelected{classic.tap()}
    openSettings(app,page:"sources")
    let prior=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Unified Search Fixture").firstMatch
    if prior.exists{reach(prior);prior.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))}
    type(app.textFields["音源订阅地址"],"http://127.0.0.1:18439/unified-search-source.js")
    let importSource=app.buttons["从地址导入"];reach(importSource);importSource.tap()
    let enable=app.buttons["启用音源：Nexus Unified Search Fixture"];XCTAssertTrue(enable.waitForExistence(timeout:15));reach(enable);enable.tap()
    XCTAssertTrue(app.buttons["停用音源：Nexus Unified Search Fixture"].waitForExistence(timeout:15))
    let library=app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch;library.tap()
    let playlists=app.buttons["我的歌单"];reach(playlists);playlists.tap()
    let playlist=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus library actions fixture")).firstMatch
    for _ in 0..<10{if !playlist.exists{break};reach(playlist);playlist.tap();let remove=app.buttons["删除歌单"];reach(remove);remove.tap();app.alerts.buttons["删除"].tap()}
    let importer=app.buttons["导入LX v2歌单 JSON / LXMC"];reach(importer);importer.tap()
    selectLocalFixture("Nexus Library Actions Fixture",in:app)
    XCTAssertTrue(app.alerts["导入LX歌单"].waitForExistence(timeout:15));app.alerts.buttons["追加导入"].tap()
    XCTAssertTrue(app.staticTexts["已导入 1 个歌单、3 首歌曲"].waitForExistence(timeout:15))
    reach(playlist);playlist.tap();let all=app.buttons["播放全部"];reach(all);all.tap()
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["Library current"].firstMatch.waitForExistence(timeout:15))
    verifyLiveSpectrumOnPlayer(app,timeout:60)
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch,before=progress.value as? String
    RunLoop.current.run(until:Date().addingTimeInterval(3));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10))
    RunLoop.current.run(until:Date().addingTimeInterval(0.5));let pausedClock=progress.value as? String;XCTAssertNotNil(pausedClock)
    func assertPaused(){XCTAssertTrue(app.staticTexts["Library current"].firstMatch.exists);XCTAssertTrue(app.buttons["播放"].firstMatch.exists);XCTAssertEqual(progress.value as? String,pausedClock)}
    app.buttons["收起播放页"].firstMatch.tap()

    let betaMore=app.buttons["更多操作：Batch Beta"];reach(betaMore);betaMore.tap()
    let share=app.buttons["library-action-分享歌曲"];reach(share)
    XCTAssertTrue(app.buttons["library-action-下载"].exists);XCTAssertTrue(app.buttons["library-action-相似歌曲"].exists)
    image("Library shared song menu exposes existing actions");share.tap()
    let sharing=XCUIApplication(bundleIdentifier:"com.apple.SharingUIService"),caption=sharing.descendants(matching:.any).matching(identifier:"LP.CaptionBar.BottomCaption").firstMatch
    XCTAssertTrue(caption.waitForExistence(timeout:15));XCTAssertTrue(caption.label.contains("Batch Beta — Synthetic artist"));XCTAssertTrue(caption.label.contains("https://music.163.com/#/song?id="+betaID))
    image("Library shares the selected public song identity")
    dismissNativeShareSheet(sharing,caption:caption,in:app)
    XCTAssertTrue(share.isEnabled)
    let closeMenu=app.buttons["收起音乐库歌曲更多操作"];reach(closeMenu);closeMenu.tap();player.tap();assertPaused();app.buttons["收起播放页"].firstMatch.tap()

    func moveControl(_ query:String="") throws -> [String:Any]{try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:"http://127.0.0.1:18439/library-actions-control"+(query.isEmpty ? "" : "?"+query))!)) as? [String:Any])}
    _=try moveControl("hold=1")
    reach(betaMore);betaMore.tap();let moveUp=app.buttons["library-action-move-up"];reach(moveUp);moveUp.tap()
    let held=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? (moveControl()["held"] as? NSNumber)?.intValue)==1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[held],timeout:10),.completed)
    reach(closeMenu);closeMenu.tap();reach(betaMore);betaMore.tap()
    _=try moveControl("release=1")
    let completed=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? (moveControl()["completed"] as? NSNumber)?.intValue)==1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[completed],timeout:10),.completed)
    let reopened=app.descendants(matching:.any).matching(identifier:"library-actions").firstMatch
    image("Library reopened menu after the prior move completion")
    XCTAssertTrue(reopened.waitForExistence(timeout:10),"An old move completion must not dismiss the reopened menu for the same Track object")
    XCTAssertTrue(app.buttons["library-action-下载"].isEnabled);reach(closeMenu)
    reach(closeMenu);closeMenu.tap()
    let currentMore=app.buttons["更多操作：Library current"];reach(currentMore);currentMore.tap();reach(moveUp);moveUp.tap()
    XCTAssertTrue(waitForGone(closeMenu,timeout:10),"The current menu's own move should still close after saving")

    let manage=app.buttons["全部歌曲与批量管理"];reach(manage);manage.tap()
    func filterBatch(){let query=app.textFields["搜索列表歌曲歌手专辑"];type(query,"Batch");let sort=app.buttons["选择歌曲排序"];reach(sort);sort.tap();app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","歌名排序")).firstMatch.tap()}
    func selectBoth(){for index in [1,2]{let row=app.descendants(matching:.any).matching(identifier:"track-select-\(index)").firstMatch;reach(row);row.tap()}}
    filterBatch();selectBoth()
    let next=app.buttons["所选下一首播放"];reach(next);image("Library sorted selection offers next and download actions");next.tap()
    XCTAssertEqual(app.staticTexts["track-list-count"].label,"显示 2 / 3 首 · 已选 0 条")
    app.buttons["收起歌曲列表"].tap();player.tap();assertPaused()
    let queue=app.buttons["查看播放队列"];reach(queue);queue.tap()
    for label in ["1. Library current","2. Batch Alpha","3. Batch Beta","4. Batch Beta","5. Batch Alpha"]{XCTAssertTrue(app.buttons[label].waitForExistence(timeout:10),"Selected songs must precede the original tail in displayed order")}
    XCTAssertTrue(app.staticTexts["· 1/5"].exists);image("Library batch next preserves current and original tail")
    app.buttons["收起队列"].tap();assertPaused();app.buttons["收起播放页"].firstMatch.tap()

    reach(manage);manage.tap();filterBatch()
    let alphaMore=app.buttons["library-list-more-2"];reach(alphaMore);alphaMore.tap()
    let download=app.buttons["library-list-action-下载"];reach(download);download.tap()
    let quality=app.descendants(matching:.any).matching(identifier:"download-choice-128k").firstMatch;XCTAssertTrue(quality.waitForExistence(timeout:10));reach(quality);quality.tap()
    let confirm=app.buttons["download-choice-confirm"];reach(confirm);confirm.tap()
    let summary=app.staticTexts["download-submission-summary"];XCTAssertTrue(summary.waitForExistence(timeout:20));XCTAssertEqual(summary.label,"已受理 1 项 · 已有 0 项 · 未受理 0 项")
    func savedTask(_ title:String)->String{
      let remove=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND (label BEGINSWITH %@ OR label BEGINSWITH %@)","offline-remove-","删除离线文件："+title+" · ","移除记录："+title+" · ")).firstMatch
      XCTAssertTrue(remove.waitForExistence(timeout:15));let id=String(remove.identifier.dropFirst("offline-remove-".count))
      let status=app.descendants(matching:.any).matching(identifier:"offline-status-"+id).firstMatch
      let complete=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in status.exists && status.label.contains("已保存")},object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[complete],timeout:90),.completed,"This exact task must save synthetic audio")
      return id
    }
    let alphaTask=savedTask("Batch Alpha");reach(summary);image("Library single download reaches its saved task")
    let back=app.buttons["download-submission-back"];reach(back);back.tap();let closeListMenu=app.buttons["收起歌曲更多操作"];reach(closeListMenu);closeListMenu.tap()
    selectBoth();let batch=app.buttons["下载所选歌曲"];reach(batch);batch.tap()
    XCTAssertTrue(summary.waitForExistence(timeout:20));XCTAssertEqual(summary.label,"已受理 1 项 · 已有 1 项 · 未受理 0 项")
    XCTAssertEqual(app.staticTexts["download-submission-item-0"].label,"Batch Alpha · 保留已有任务")
    XCTAssertEqual(app.staticTexts["download-submission-item-1"].label,"Batch Beta · 已受理")
    let betaTask=savedTask("Batch Beta");XCTAssertNotEqual(alphaTask,betaTask);reach(summary);image("Library batch download reports each existing and new task")
    for id in [alphaTask,betaTask]{let remove=app.buttons["offline-remove-"+id];reach(remove);remove.tap();XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:5));app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(remove,timeout:15))}
    reach(back);back.tap();XCTAssertEqual(app.staticTexts["track-list-count"].label,"显示 2 / 3 首 · 已选 0 条")
    app.buttons["收起歌曲列表"].tap();player.tap();assertPaused();image("Library actions retain original paused playback");app.buttons["收起播放页"].firstMatch.tap()
    let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(playlist,timeout:10))
  }
  func testLibraryPlaylistCoverURL() throws {
    let app=XCUIApplication();app.launch()
    let title="Cover fixture \(Int(Date().timeIntervalSince1970))"
    func keyboardGone(){
      let keyboard=app.keyboards.firstMatch
      if keyboard.exists {
        expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:keyboard)
        waitForExpectations(timeout:5)
      }
    }
    func reach(_ element:XCUIElement){
      for _ in 0..<30 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func revealDetailTop(_ element:XCUIElement){
      for _ in 0..<12 {
        if element.exists && element.isHittable{return}
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.35)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.8)))
      }
      XCTAssertTrue(element.exists && element.isHittable,"Playlist detail cover must be hittable at the top of the page before visual capture; frame=\(element.frame)")
    }
    func typeAndDismiss(_ field:XCUIElement,_ value:String){
      field.tap();field.typeText(value);field.typeText("\n");keyboardGone()
    }
    let library=app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch;XCTAssertTrue(library.waitForExistence(timeout:10));library.tap()
    let playlists=app.buttons["我的歌单"];reach(playlists);playlists.tap()
    let coverFixtures=NSPredicate(format:"label BEGINSWITH %@","Cover fixture ")
    for _ in 0..<20 {
      let prior=app.buttons.matching(coverFixtures).firstMatch
      if !prior.exists {break}
      let before=app.buttons.matching(coverFixtures).count
      reach(prior);prior.tap()
      let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()
      let removed=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons.matching(coverFixtures).count<before},object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[removed],timeout:10),.completed,"Each prior cover fixture must leave the playlist list before the next cleanup step")
    }
    XCTAssertEqual(app.buttons.matching(coverFixtures).count,0,"Cover evidence must start without stale fixture playlists")
    let create=app.buttons["library-create-playlist"];reach(create);create.tap()
    let name=app.textFields["创建音枢歌单名称"];XCTAssertTrue(name.waitForExistence(timeout:10));typeAndDismiss(name,title)
    let cover=app.textFields["创建音枢歌单封面地址"];reach(cover);typeAndDismiss(cover,"http://127.0.0.1:18439/playlist-cover.png")
    let submit=app.buttons["library-create-playlist-submit"];reach(submit);XCTAssertTrue(submit.isEnabled);submit.tap()
    let back=app.buttons["返回歌单列表"];reach(back);back.tap()
    app.terminate();app.launch()
    let relaunchedLibrary=app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch;XCTAssertTrue(relaunchedLibrary.waitForExistence(timeout:10));relaunchedLibrary.tap()
    reach(playlists);playlists.tap()
    let row=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",title)).firstMatch;reach(row)
    let image=row.descendants(matching:.image).firstMatch
    XCTAssertTrue(image.waitForExistence(timeout:10),"A saved public playlist cover must render instead of remaining a write-only field")
    let listScreenshot=XCTAttachment(screenshot:app.screenshot());listScreenshot.name="Library playlist renders persisted public cover URL";listScreenshot.lifetime = .keepAlways;add(listScreenshot)
    row.tap()
    let detailImage=app.descendants(matching:.image).matching(identifier:"library-playlist-detail-cover-image").firstMatch
    XCTAssertTrue(detailImage.waitForExistence(timeout:10),"Playlist detail must render the same persisted public cover")
    revealDetailTop(detailImage)
    let detailScreenshot=XCTAttachment(screenshot:app.screenshot());detailScreenshot.name="Playlist detail renders persisted public cover URL";detailScreenshot.lifetime = .keepAlways;add(detailScreenshot)
    let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()
  }
  func testLibraryPlaylistCoverModal() throws {
    let app=XCUIApplication();app.launchEnvironment["NEXUS_UI_PLAYLIST_COVER_MODAL_FIXTURE"]="1";app.launch()
    func reach(_ element:XCUIElement){
      for _ in 0..<30 {if element.exists && element.isHittable{return};let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      XCTAssertTrue(element.exists && element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    let library=app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch;XCTAssertTrue(library.waitForExistence(timeout:10));library.tap()
    let playlists=app.buttons["我的歌单"];reach(playlists);playlists.tap()
    let row=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Playlist cover modal fixture")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout:10),"The seeded playlist must be listed");reach(row);row.tap()
    let detailCover=app.descendants(matching:.any).matching(identifier:"library-playlist-detail-cover-image").firstMatch
    XCTAssertTrue(detailCover.waitForExistence(timeout:10),"The saved playlist cover must render in detail before opening the modal")
    let manage=app.buttons["全部歌曲与批量管理"];reach(manage);manage.tap()
    let modalCover=app.descendants(matching:.any).matching(identifier:"track-list-cover-image").firstMatch
    XCTAssertTrue(modalCover.waitForExistence(timeout:10),"The track-list modal must show the saved playlist cover; the first track's artwork is intentionally unavailable")
    XCTAssertTrue(app.staticTexts["track-list-count"].exists)
    image("Track list modal shows the saved playlist cover instead of the missing first-track artwork")
    app.buttons["收起歌曲列表"].tap()
    let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()
  }
  func testLXMCImportCancelAndRestart() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ element:XCUIElement){
      for _ in 0..<45 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func library(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()}
    func lxmcPlaylist()->XCUIElement{app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus LXMC fixture")).firstMatch}
    library()
    let playlists=app.buttons["我的歌单"];reach(playlists);playlists.tap()
    while lxmcPlaylist().exists {reach(lxmcPlaylist());lxmcPlaylist().tap();let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()}
    func trackRows()->XCUIElementQuery{app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@ OR label BEGINSWITH %@","KG fixture,","TX fixture,"))}
    func expectTracks(_ context:String){
      XCTAssertTrue(trackRows().firstMatch.waitForExistence(timeout:10),context)
      // The playlist detail exposes each track as a button whose label starts
      // with the title; identities/order/duplicates must survive import.
      let order=trackRows().allElementsBoundByIndex.map{$0.label.hasPrefix("KG fixture") ? "KG" : "TX"}
      XCTAssertEqual(order,["KG","TX","KG"],context)
    }
    let importer=app.buttons["导入LX v2歌单 JSON / LXMC"];reach(importer);importer.tap()
    let browse=app.buttons.matching(NSPredicate(format:"label IN %@",["浏览","Browse","瀏覽"])).firstMatch
    XCTAssertTrue(browse.waitForExistence(timeout:30));browse.tap()
    selectLocalFixture("Nexus LXMC Fixture",in:app)
    let alert=app.alerts["导入LX歌单"];XCTAssertTrue(alert.waitForExistence(timeout:15))
    XCTAssertTrue(alert.staticTexts.element(matching:NSPredicate(format:"label CONTAINS %@","3 首支持的歌曲")).exists)
    alert.buttons["取消"].tap()
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:alert);waitForExpectations(timeout:5)
    XCTAssertFalse(app.staticTexts["已导入 1 个歌单、3 首歌曲"].exists)
    reach(importer);importer.tap()
    XCTAssertTrue(browse.waitForExistence(timeout:30));browse.tap()
    selectLocalFixture("Nexus LXMC Fixture",in:app)
    XCTAssertTrue(alert.waitForExistence(timeout:15));alert.buttons["追加导入"].tap()
    XCTAssertTrue(app.staticTexts["已导入 1 个歌单、3 首歌曲"].waitForExistence(timeout:15))
    reach(playlists);playlists.tap()
    XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus LXMC fixture")).count,1)
    let playlist=lxmcPlaylist();reach(playlist);playlist.tap()
    expectTracks("Imported playlist must keep the LX v2 track identity and order")
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    app.terminate();app.launch();library()
    reach(playlists);playlists.tap()
    XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus LXMC fixture")).count,1)
    let restored=lxmcPlaylist();reach(restored);restored.tap()
    expectTracks("Playlist must keep its tracks after relaunch")
    let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()
    XCTAssertFalse(lxmcPlaylist().exists)
  }
  // Batch 4: the device-only playlist system. Runs on a
  // real imported audio file: default 我喜欢的（仅本机）always present and
  // undeletable, creating prompts the device-only declaration, the local
  // picker excludes the default and closes on submit, deletion happens with
  // no confirmation, and the library playlist list never shows local names.
  // Opt-in: unchanged public MP3 resolved by the user's real LX source.
  func testLiveLocalFolderScan() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let value=XCTAttachment(screenshot:app.screenshot());value.name=name;value.lifetime = .keepAlways;add(value)}
    func openLocal(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch.tap();XCTAssertTrue(app.buttons["收起本地音频"].waitForExistence(timeout:10))}
    func count(_ value:String){let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.staticTexts["local-filter-count"].label == value},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:10),.completed)}
    func settings(){app.buttons["local-scan-open"].tap();XCTAssertTrue(app.buttons["local-scan-add"].waitForExistence(timeout:8))}
    func reach(_ element:XCUIElement){let wrapper=app.descendants(matching:.any).matching(identifier:"local-scan-viewport").firstMatch;let viewport=wrapper.descendants(matching:.scrollView).firstMatch;for _ in 0..<8{if element.isHittable{return};let down=element.frame.minY < wrapper.frame.minY;viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.2 : 0.6)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:down ? 0.7 : 0.15)))};if !element.isHittable{image("Real scan controls reach failure")};XCTAssertTrue(element.isHittable)}
    func tap(_ id:String){let value=app.buttons[id];reach(value);value.tap()}
    func scan(){tap("local-scan-rescan");let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons["local-scan-rescan"].isEnabled && app.staticTexts["local-scan-message"].label.hasPrefix("扫描完成")},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:40),.completed)}
    func save(){tap("local-scan-save");XCTAssertTrue(app.staticTexts["规则已保存，重新扫描后生效"].waitForExistence(timeout:8))}
    func minimum(_ value:String){let field=app.textFields["扫描最小时长秒"];reach(field);field.tap();let old=field.value as? String ?? "";field.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count));field.typeText(value);XCTAssertEqual(field.value as? String,value)}
    func closeSettings(){app.buttons["local-scan-close"].tap()}
    func chooseFolder(){
      let root=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.browsingRoot Source: com.apple.FileProvider.LocalStorage, Title: Nexus Real Scan")).firstMatch
      let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus Real Scan")).firstMatch
      let open=app.buttons.matching(NSPredicate(format:"label IN %@",["打开","Open","选择","Choose"])).firstMatch
      var picked=false
      var reopened=false
      var iteration=0
      for _ in 0..<24 {
        iteration+=1
        // The sheet reopens at the last browsed location, and 打开 belongs to
        // the sheet's own navigation bar, which stays queryable even when the
        // remote Files subtree hides the browsingRoot identifiers; confirm
        // the currently viewed directory first.
        if open.exists && open.isEnabled{open.tap();picked=true;break}
        if root.exists || app.navigationBars.staticTexts["Nexus Real Scan"].exists{
          if open.waitForExistence(timeout:3), open.isEnabled{open.tap();picked=true;break}
        }
        let browse=app.buttons.matching(NSPredicate(format:"label IN %@",["浏览","Browse"])).firstMatch
        if folder.exists && folder.isHittable{folder.tap()}
        else if let phone=app.cells.matching(NSPredicate(format:"label IN %@",["我的iPhone","我的 iPhone","在我的 iPhone","On My iPhone"])).allElementsBoundByIndex.first(where:{$0.isHittable}){phone.tap()}
        else if browse.exists && browse.isHittable{browse.tap()}
        else if !reopened, iteration>1, app.buttons["local-scan-add"].isHittable{reopened=true;app.buttons["local-scan-add"].tap()}
        RunLoop.current.run(until:Date().addingTimeInterval(2))
      }
      if !picked{image("Real folder picker unavailable");let tree=XCTAttachment(string:app.debugDescription);tree.name="Folder picker hierarchy";tree.lifetime = .keepAlways;add(tree)}
      XCTAssertTrue(picked,"Select the actual public-audio directory through the system picker")
      let allow=app.alerts.buttons.matching(NSPredicate(format:"label IN %@",["允许","Allow"])).firstMatch;if allow.waitForExistence(timeout:2){allow.tap()}
      XCTAssertTrue(app.staticTexts["扫描完成 · 2 首"].waitForExistence(timeout:45));
    }
    openLocal();settings()
    while app.buttons["local-scan-root-remove-0"].exists{tap("local-scan-root-remove-0")};save();scan()
    app.buttons["local-scan-add"].tap()
    let cancel=app.buttons.matching(NSPredicate(format:"label IN %@",["取消","Cancel"])).firstMatch
    let pickerReady=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.browsingRoot Source:")).firstMatch;XCTAssertTrue(pickerReady.waitForExistence(timeout:15));image("Real system folder picker cancel")
    if cancel.exists && cancel.isHittable{cancel.tap()}else{app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.083)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.9)))}
    XCTAssertTrue(app.staticTexts["已取消，目录和索引保留"].waitForExistence(timeout:10));XCTAssertTrue(app.staticTexts["尚未添加文件夹"].exists)
    app.buttons["local-scan-add"].tap()
    chooseFolder();closeSettings();count("2 / 2 首")
    app.buttons["从列表移除"].firstMatch.tap();app.alerts["从本地列表移除？"].buttons["移除"].tap();count("1 / 1 首");settings();scan();closeSettings();count("2 / 2 首");image("Real scan restores user hidden index")
    app.buttons["文件夹"].tap();XCTAssertTrue(app.buttons["Nexus Real Scan · 1首"].exists);XCTAssertTrue(app.buttons["Nexus Real Scan / Albums · 1首"].exists);image("Real folder physical groups")
    app.buttons["Nexus Real Scan / Albums · 1首"].tap();count("1 / 2 首");XCTAssertEqual(app.buttons["local-track-0"].label,"Perfect - Ed Sheeran");app.buttons["返回文件夹"].tap();app.buttons["歌曲"].tap()
    settings();minimum("240");save();closeSettings();count("2 / 2 首")
    settings();scan();closeSettings();count("1 / 1 首");XCTAssertEqual(app.buttons["local-track-0"].label,"Perfect - Ed Sheeran");image("Real folder minimum duration applied")
    app.terminate();app.launch();openLocal();count("1 / 1 首");settings();XCTAssertEqual(app.textFields["扫描最小时长秒"].value as? String,"240");scan();closeSettings();count("1 / 1 首")
    settings();minimum("0");save();scan();tap("local-scan-block-1");save();closeSettings();count("2 / 2 首")
    settings();scan();closeSettings();count("1 / 1 首");XCTAssertEqual(app.buttons["local-track-0"].label,"Shape of You - Ed Sheeran");image("Real folder child exclusion applied")
    settings();tap("local-scan-block-1");save();scan();tap("local-scan-root-recursive-0");save();scan();closeSettings();count("1 / 1 首")
    settings();tap("local-scan-root-recursive-0");save();scan();closeSettings();count("2 / 2 首")
    app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90));app.buttons["暂停"].firstMatch.tap();app.buttons["player-drag-handle"].tap();openLocal()
    settings();tap("local-scan-root-remove-0");save();closeSettings();count("2 / 2 首")
    settings();scan();closeSettings();count("0 / 0 首");XCTAssertFalse(app.buttons["local-restore-index"].exists);image("Real folder root removed after rescan")
    app.terminate();app.launch();openLocal();count("0 / 0 首");app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].tap();let play=app.buttons["播放"].firstMatch;if play.exists{play.tap()};XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90),"Owned queue audio remains playable after root/index removal");image("Real scanned audio retained PCM after root removal");app.buttons["暂停"].firstMatch.tap()
    app.buttons["player-drag-handle"].tap();openLocal();app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app,folderName:"Nexus Real Scan")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:25));count("1 / 1 首")
    settings();tap("local-scan-add");chooseFolder();closeSettings();count("2 / 2 首")
    settings();tap("local-scan-root-remove-0");save();scan();closeSettings();count("1 / 1 首");XCTAssertEqual(app.buttons["local-track-0"].label,"Shape of You - Ed Sheeran")
    app.terminate();app.launch();openLocal();count("1 / 1 首");app.buttons["文件夹"].tap();XCTAssertTrue(app.buttons["单独导入 · 1首"].exists);image("Real manual import survives root removal and restart")
  }

  func testLiveLocalSorting() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func openLocal(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch.tap();XCTAssertTrue(app.buttons["收起本地音频"].waitForExistence(timeout:10))}
    func first(_ title:String){let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons["local-track-0"].label == title},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:8),.completed,"Actual public songs must change order: \(title)")}
    func choose(_ field:String,_ label:String){app.buttons["local-sort-field"].tap();let option=app.descendants(matching:.any).matching(identifier:"local-sort-\(field)").firstMatch;XCTAssertTrue(option.waitForExistence(timeout:5));option.tap();XCTAssertEqual(app.buttons["local-sort-field"].label,"排序 · \(label)")}
    let handle=app.buttons["player-drag-handle"].firstMatch;if handle.waitForExistence(timeout:2){handle.tap()}
    openLocal();choose("title","名称");if app.buttons["local-sort-direction"].label == "倒序"{app.buttons["local-sort-direction"].tap()}
    for name in ["Shape of You - Ed Sheeran","Perfect - Ed Sheeran"] {
      app.buttons["导入音频文件"].tap();selectLocalFixture(name,in:app)
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:25))
    }
    XCTAssertEqual(app.staticTexts["local-filter-count"].label,"2 / 2 首")
    // These are complete, unchanged public MP3s resolved by the real V261020
    // source. Neither has ID3 artist/album tags; their missing tags remain visible.
    let shape="Shape of You - Ed Sheeran",perfect="Perfect - Ed Sheeran"
    for (field,label,ascending) in [("title","名称",perfect),("duration","时长",shape),("modifiedAt","文件修改时间",shape),("addedAt","添加时间",shape),("artist","艺术家",perfect),("album","专辑",perfect)] {
      choose(field,label);XCTAssertEqual(app.buttons["local-sort-direction"].label,"正序");first(ascending)
      app.buttons["local-sort-direction"].tap();first(ascending == shape ? perfect : shape)
      XCTAssertEqual(app.buttons["local-sort-direction"].label,"倒序")
      if field == "title"{image("Real audio name descending")}
      app.buttons["local-sort-direction"].tap();first(ascending)
    }
    choose("addedAt","添加时间");app.buttons["local-sort-direction"].tap();first(perfect)
    image("Real audio added descending")
    app.terminate();app.launch();openLocal()
    XCTAssertEqual(app.buttons["local-sort-field"].label,"排序 · 添加时间");XCTAssertEqual(app.buttons["local-sort-direction"].label,"倒序");first(perfect)
    app.buttons["local-sort-field"].tap();image("Real audio six field sort after restart");app.descendants(matching:.any).matching(identifier:"local-sort-addedAt").firstMatch.tap()
    let input=app.textFields["搜索本地歌曲艺术家专辑"];input.tap();for c in "Perfect"{input.typeText(String(c))};XCTAssertEqual(input.value as? String,"Perfect");input.typeText("\n");XCTAssertEqual(app.staticTexts["local-filter-count"].label,"1 / 2 首");first(perfect)
    app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();let player=app.buttons["打开播放页"];XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90),"Sorted real MP3 must decode to PCM");XCTAssertTrue(app.buttons["暂停"].firstMatch.isHittable);image("Real sorted audio PCM playback");app.buttons["暂停"].firstMatch.tap()
  }

  // Batch 5D uses two unchanged public songs from the real V261020 source.
  // Entry IDs differ from local-audio IDs; favorite and remove target different domains.
  func testLiveLocalPlaylistBatch() throws {
    let app=XCUIApplication();app.launch()
    let suffix=Int(Date().timeIntervalSince1970),source="Batch \(suffix)",copy="Copy \(suffix)"
    let names=["Shape of You - Ed Sheeran","Perfect - Ed Sheeran"]
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    func openLocal(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let entry=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;XCTAssertTrue(entry.waitForExistence(timeout:15));entry.tap();XCTAssertTrue(app.buttons["收起本地音频"].waitForExistence(timeout:10))}
    func barElement()->XCUIElement{return app.descendants(matching:.any).matching(identifier:"local-playlist-batch-selection-bar").firstMatch}
    func bar(_ n:Int,total:Int=2){let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in barElement().label == "已选 \(n) / \(total) 首"},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:8),.completed)}
    func selectBoth(){app.buttons["local-playlist-track-0"].press(forDuration:1.1);bar(1);app.buttons["local-playlist-batch-select-all"].tap();bar(2)}
    func openPlaylist(_ title:String,_ count:Int){let row=app.buttons["打开本地歌单：\(title) · \(count)首"];for _ in 0..<12{if row.exists && row.isHittable{break};app.swipeUp()};XCTAssertTrue(row.waitForExistence(timeout:10));row.tap()}
    func filter(_ title:String){let f=app.textFields["搜索本地歌曲艺术家专辑"];f.tap();let old=f.value as? String ?? "";f.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count));if !title.isEmpty{f.typeText(title)};f.typeText("\n")}
    func createInPicker(_ title:String){let f=app.textFields["新建本地歌单名称"];XCTAssertTrue(f.waitForExistence(timeout:8));f.tap();f.typeText(title);f.typeText("\n");app.buttons["新建本地歌单并添加"].tap()}
    func skin(_ name:String){
      app.buttons["更多播放控制"].tap();app.buttons["播放界面样式"].tap()
      let option=app.descendants(matching:.any).matching(identifier:"play-skin-\(name)").firstMatch
      XCTAssertTrue(option.waitForExistence(timeout:10));for _ in 0..<5{if option.isHittable{break};app.swipeUp()};option.tap()
    }
    let handle=app.buttons["player-drag-handle"].firstMatch;if handle.waitForExistence(timeout:2){handle.tap()}
    func openQueue(){
      let player=app.buttons["打开播放页"];XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
      let entry=app.buttons["查看播放队列"];XCTAssertTrue(entry.waitForExistence(timeout:10))
      for _ in 0..<4{if entry.isHittable{break};app.swipeUp()};entry.tap()
      let full=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch
      XCTAssertTrue(full.waitForExistence(timeout:10));full.tap();XCTAssertTrue(app.buttons["收起队列"].waitForExistence(timeout:10))
    }
    func closeQueue(){app.buttons["收起队列"].tap();XCTAssertTrue(waitForGone(app.buttons["收起队列"],timeout:10));app.buttons["收起播放选项"].tap();XCTAssertTrue(waitForGone(app.buttons["收起播放选项"],timeout:10));app.buttons["player-drag-handle"].tap()}
    // Clear through normal player navigation, then restart with persisted empty queue.
    if app.buttons["打开播放页"].waitForExistence(timeout:3){app.buttons["打开播放页"].tap();skin("classic");app.buttons["player-drag-handle"].tap();openQueue();app.buttons["清空播放队列"].tap();app.alerts.buttons["清空"].tap();app.terminate();app.launch()}
    openLocal()
    for name in names {
      app.buttons["导入音频文件"].tap();selectLocalFixture(name,in:app)
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:25))
    }
    for (index,name) in names.enumerated() {
      filter(name);if app.buttons["已收藏"].firstMatch.exists{app.buttons["已收藏"].firstMatch.tap()};app.buttons["加入歌单"].firstMatch.tap()
      if index == 0{createInPicker(source)}else{let row=app.buttons["添加到本地歌单：\(source)"];XCTAssertTrue(row.waitForExistence(timeout:8));row.tap()}
      XCTAssertTrue(app.staticTexts["已添加到本地歌单「\(source)」"].waitForExistence(timeout:10))
    }
    filter("");app.buttons["歌单"].tap();openPlaylist(source,2)
    app.buttons["local-playlist-track-0"].press(forDuration:1.1);bar(1)
    image("Real playlist mixed row selection");XCTAssertFalse(app.buttons["移除"].firstMatch.exists,"Single-row controls hide during selection")
    app.buttons["local-playlist-track-1"].tap();bar(2);image("Real playlist two rows selected")
    app.buttons["local-playlist-batch-select-all"].tap();bar(0)
    XCTAssertFalse(app.buttons["local-playlist-batch-action-移出歌单"].isEnabled)
    app.buttons["local-playlist-batch-cancel-selection"].tap();XCTAssertFalse(barElement().exists)
    selectBoth();app.buttons["local-playlist-batch-action-收藏"].tap()
    XCTAssertTrue(app.staticTexts["已收藏 2 首（仅本机）"].waitForExistence(timeout:10));XCTAssertFalse(barElement().exists)
    app.buttons["歌曲"].tap();XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label == %@","已收藏")).count,2,"Favorite must use audio IDs rather than playlist-entry IDs");image("Real playlist favorites update local audio")
    app.buttons["歌单"].tap();openPlaylist(source,2);selectBoth();app.buttons["local-playlist-batch-action-加歌单"].tap();createInPicker(copy)
    XCTAssertTrue(app.staticTexts["已添加到本地歌单「\(copy)」"].waitForExistence(timeout:10));XCTAssertFalse(barElement().exists)
    selectBoth();app.buttons["local-playlist-batch-action-下一首"].tap()
    XCTAssertTrue(app.staticTexts["已添加 2 首到下一首播放"].waitForExistence(timeout:10));XCTAssertFalse(barElement().exists)
    app.buttons["收起本地音频"].tap();openQueue()
    for (index,name) in names.enumerated(){XCTAssertTrue(app.buttons["\(index+1). \(name)"].waitForExistence(timeout:10),"Queue must contain the actual two songs in playlist order")}
    image("Real playlist ordered authoritative queue");closeQueue();openLocal();app.buttons["歌单"].tap();openPlaylist(source,2)
    selectBoth();app.buttons["local-playlist-batch-action-下一首"].tap()
    XCTAssertTrue(app.staticTexts["所选歌曲已在队列中"].waitForExistence(timeout:10));XCTAssertFalse(barElement().exists)
    selectBoth();app.buttons["local-playlist-batch-action-移出歌单"].tap()
    XCTAssertTrue(app.staticTexts["已从歌单移除 2 首"].waitForExistence(timeout:10));XCTAssertTrue(app.staticTexts["此本地歌单暂无歌曲"].waitForExistence(timeout:8));image("Real playlist emptied by batch removal")
    app.terminate();app.launch();openLocal();app.buttons["歌单"].tap();openPlaylist(source,0)
    XCTAssertTrue(app.staticTexts["此本地歌单暂无歌曲"].waitForExistence(timeout:8));app.buttons["返回本地歌单"].tap();openPlaylist(copy,2);image("Real copied playlist persists after restart")
    app.buttons["local-playlist-track-0"].tap();app.buttons["收起本地音频"].tap();let player=app.buttons["打开播放页"];XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90),"Playlist removal must retain actual MP3 playback");XCTAssertTrue(app.buttons["暂停"].firstMatch.isHittable);image("Real playlist retained audio PCM playback");app.buttons["暂停"].firstMatch.tap()
    app.buttons["player-drag-handle"].tap();openLocal();app.buttons["歌曲"].tap();XCTAssertEqual(app.staticTexts["local-filter-count"].label,"2 / 2 首");XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label == %@","已收藏")).count,2)
    // Build eight real playlist entries through normal UI; no queue injection.
    app.buttons["歌单"].tap();openPlaylist(copy,2)
    for total in [2,4] {
      app.buttons["local-playlist-track-0"].press(forDuration:1.1);bar(1,total:total)
      app.buttons["local-playlist-batch-select-all"].tap();bar(total,total:total)
      app.buttons["local-playlist-batch-action-加歌单"].tap()
      let destination=app.buttons["添加到本地歌单：\(copy)"];XCTAssertTrue(destination.waitForExistence(timeout:10));destination.tap()
      XCTAssertTrue(app.staticTexts["已添加到本地歌单「\(copy)」"].waitForExistence(timeout:10))
      app.buttons["返回本地歌单"].tap();openPlaylist(copy,total*2)
    }
    app.buttons["local-playlist-track-0"].tap();app.buttons["收起本地音频"].tap();player.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90));app.buttons["暂停"].firstMatch.tap()
    skin("am");let body=app.descendants(matching:.any).matching(identifier:"am-body").firstMatch
    XCTAssertTrue(body.waitForExistence(timeout:10));app.buttons["am-content-queue"].tap()
    for mode in ["one","shuffle","off"]{let choice=app.descendants(matching:.any).matching(identifier:"queue-mode-\(mode)").firstMatch;choice.tap();XCTAssertTrue(choice.isSelected)}
    XCTAssertTrue(app.staticTexts["· 1/8"].waitForExistence(timeout:10))
    XCTAssertTrue(app.buttons["1. \(names[0])"].isHittable);XCTAssertTrue(app.buttons["2. \(names[1])"].isHittable);image("Real eight entries AM queue first position")
    let last=app.buttons["8. \(names[1])"]
    for _ in 0..<6{if last.exists && last.isHittable{break};body.swipeUp()}
    XCTAssertTrue(last.isHittable,"All eight actual playlist entries must remain reachable");last.tap()
    // Track changes remount the AM body at its cover; reopen the actual queue.
    if !app.staticTexts["播放队列"].exists{app.buttons["am-content-queue"].tap()}
    XCTAssertTrue(app.staticTexts["· 8/8"].waitForExistence(timeout:10));XCTAssertTrue(app.buttons["暂停"].isHittable);image("Real eight entries AM queue last position");app.buttons["暂停"].tap()
    app.buttons["am-content-queue"].tap();skin("classic");XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10))
  }

  // Batch 6 real-source acceptance: two live public songs saved offline, the
  // task page multi-select with batch actions, and the record
  // versus file separation (E-1303). Downloads may finish before navigation,
  // so the settled-state wait tolerates either outcome and cleanup runs
  // through the actual single-row path. Opt-in: real network and LX source.
  private func prepareLiveDownloadSource(_ app:XCUIApplication) throws {
    func reach(_ item:XCUIElement){for _ in 0..<30{if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(item.isHittable)}
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/live-source-index")!);let rows=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [[String:Any]]);XCTAssertEqual(rows.count,1)
      openSettings(app,page:"sources");let oldSource=app.buttons["停用音源：统一音乐源"];if oldSource.exists{reach(oldSource);oldSource.tap()};let address=app.textFields["音源订阅地址"];reach(address);address.tap();for character in "http://127.0.0.1:18439/live-source-0.js"{address.typeText(String(character))};XCTAssertEqual(address.value as? String,"http://127.0.0.1:18439/live-source-0.js");address.typeText("\n");let submit=app.buttons["从地址导入"];reach(submit);submit.tap()
      let imported=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !(address.value as? String ?? "").contains("127.0.0.1") && address.isEnabled},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[imported],timeout:25),.completed)
      let sourceName=try XCTUnwrap(rows.first?["name"] as? String);let importedRow=app.descendants(matching:.any).matching(identifier:"选择音源："+sourceName).firstMatch
      if !importedRow.waitForExistence(timeout:20){let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual source import failure hierarchy";tree.lifetime = .keepAlways;add(tree);XCTFail("Actual source import must produce its production catalog row");return}
      reach(importedRow);importedRow.tap();let enable=app.buttons["启用"].firstMatch;reach(enable);enable.tap();XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","完成 ")).firstMatch.waitForExistence(timeout:180))
  }
  func testLiveSongShare() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ item:XCUIElement){for _ in 0..<40{if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(item.isHittable)}
    func image(_ name:String){let a=XCTAttachment(screenshot:XCUIScreen.main.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    let player=app.buttons["打开播放页"].firstMatch
    func pauseActual(_ title:String){XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:20));let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:2){play.tap()};XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:120));let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch,before=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before);app.buttons["暂停"].firstMatch.tap()}
    func restoreOriginal(){openSettings(app,page:"downloads");let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap();let original=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@","offline-remove-","删除离线文件：Shape of You · ")).firstMatch;reach(original);let id=String(original.identifier.dropFirst("offline-remove-".count)),play=app.buttons["offline-play-"+id];reach(play);play.tap();player.tap();pauseActual("Shape of You");app.buttons["收起播放页"].firstMatch.tap()}
    func cancelNativeShare(_ name:String){let service=XCUIApplication(bundleIdentifier:"com.apple.SharingUIService"),caption=service.descendants(matching:.any).matching(identifier:"LP.CaptionBar.BottomCaption").firstMatch;XCTAssertTrue(caption.waitForExistence(timeout:15));XCTAssertTrue(caption.label.contains("Photograph — Ed Sheeran"));XCTAssertTrue(caption.label.contains("https://music.163.com/#/song?id=28692519"));image(name);let tree=XCTAttachment(string:service.debugDescription+"\nHOST\n"+app.debugDescription);tree.name=name+" hierarchy";tree.lifetime = .keepAlways;add(tree);dismissNativeShareSheet(service,caption:caption,in:app)}
    restoreOriginal();try prepareLiveDownloadSource(app);app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap();let clear=app.buttons["search-clear"];if clear.exists{clear.tap()};let query=app.textFields["搜索歌曲或歌手"];query.tap();for c in "Photograph Ed Sheeran"{query.typeText(String(c))};query.typeText("\n")
    let row=app.buttons["search-track-wy-0"];XCTAssertTrue(row.waitForExistence(timeout:45));reach(row);let title=String(row.label.dropFirst(2)),more=app.buttons["search-more-wy-0"];reach(more);more.tap();let share=app.buttons["search-action-分享歌曲"];reach(share);image("Real shared song menu share entry");share.tap();cancelNativeShare("Real shared song native share preview");XCTAssertTrue(share.isEnabled);app.buttons["收起歌曲更多操作"].tap();player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);image("Real native share cancel preserves original paused song");app.buttons["收起播放页"].tap()
    reach(row);row.tap();player.tap();pauseActual(title);let controls=app.buttons["更多播放控制"];reach(controls);controls.tap();let playerShare=app.buttons["分享歌曲"];reach(playerShare);image("Real player song share entry");playerShare.tap();cancelNativeShare("Real player public song native share preview");image("Real player native share cancel returns to menu");XCTAssertTrue(playerShare.waitForExistence(timeout:10));XCTAssertTrue(playerShare.isEnabled);let close=app.buttons["收起播放选项"].firstMatch;reach(close);close.tap();XCTAssertTrue(app.staticTexts[title].firstMatch.exists);XCTAssertTrue(app.buttons["播放"].firstMatch.exists);image("Real player native share cancel preserves paused song");app.buttons["收起播放页"].tap();restoreOriginal();app.terminate();app.launch();player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);image("Real original paused player restored after native shares");app.buttons["收起播放页"].tap()
  }
  func testLiveSimilarSongs() throws {try exerciseLiveSimilarSongs()}
  func testLiveSimilarControls() throws {try exerciseLiveSimilarSongs(controls:true)}
  func testLiveDiscoveryRandom() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ item:XCUIElement){for _ in 0..<40{if waitForHittable(item,timeout:0.2){return};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(waitForHittable(item,timeout:5))}
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    let player=app.buttons["打开播放页"].firstMatch
    func pauseActual(_ title:String){
      XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:20))
      let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:2){play.tap()}
      XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:120))
      let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch,before=progress.value as? String ?? ""
      RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
      app.buttons["暂停"].firstMatch.tap()
    }
    func queueOpen(){let jar=app.buttons["查看播放队列"];reach(jar);jar.tap();let open=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch;reach(open);open.tap();XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"queue-mode-off").firstMatch.waitForExistence(timeout:10))}
    func queueClosePlayer(){let close=app.buttons["收起队列"];reach(close);close.tap();let options=app.buttons["收起播放选项"].firstMatch;reach(options);options.tap();let collapse=app.buttons["收起播放页"].firstMatch;reach(collapse);collapse.tap()}
    func restoreOriginal(){openSettings(app,page:"downloads");let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap();let original=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@","offline-remove-","删除离线文件：Shape of You · ")).firstMatch;reach(original);let id=String(original.identifier.dropFirst("offline-remove-".count)),play=app.buttons["offline-play-"+id];reach(play);play.tap();player.tap();pauseActual("Shape of You");app.buttons["收起播放页"].firstMatch.tap()}
    restoreOriginal();try prepareLiveDownloadSource(app)
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let type=app.descendants(matching:.any).matching(identifier:"search-kind-playlist").firstMatch;reach(type);type.tap();app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    let clear=app.buttons["search-clear"];if clear.exists{reach(clear);clear.tap()}
    let query=app.textFields["搜索歌单"];reach(query);query.tap();for c in "欧美热歌榜"{query.typeText(String(c))};query.typeText("\n")
    let official=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ AND label CONTAINS %@","网易云欧美热歌榜","作者网易云音乐")).firstMatch
    XCTAssertTrue(official.waitForExistence(timeout:60));reach(official);official.tap()
    let first=app.otherElements["discovery-track-0"];XCTAssertTrue(first.waitForExistence(timeout:45))
    let filter=app.textFields["搜索已加载歌曲歌手专辑"];reach(filter);filter.tap();for c in "The Weeknd"{filter.typeText(String(c))};filter.typeText("\n")
    let scope=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","筛选显示 ")).firstMatch;reach(scope)
    let words=scope.label.components(separatedBy:" "),n=try XCTUnwrap(words.count>1 ? Int(words[1]):nil);XCTAssertGreaterThan(n,1)
    reach(first);image("Real discovery filtered songs and stable row controls");let title=String(app.buttons["discovery-more-0"].label.dropFirst("更多操作：".count));XCTAssertFalse(title.isEmpty)
    func leaveDetail(){let back=app.buttons["返回搜索结果"];reach(back);back.tap();XCTAssertTrue(waitForHittable(player,timeout:10))}
    func reopenFilteredDetail(){reach(official);official.tap();XCTAssertTrue(first.waitForExistence(timeout:45));reach(filter);filter.tap();for c in "The Weeknd"{filter.typeText(String(c))};filter.typeText("\n");reach(scope);XCTAssertTrue(scope.label.hasPrefix("筛选显示 "+String(n)+" 首"))}
    let all=app.buttons["播放已加载歌曲"];reach(all);XCTAssertGreaterThanOrEqual(all.frame.height,44);image("Real discovery filtered public playlist before play all");all.tap();leaveDetail();player.tap();pauseActual(title)
    queueOpen();let off=app.descendants(matching:.any).matching(identifier:"queue-mode-off").firstMatch,one=app.descendants(matching:.any).matching(identifier:"queue-mode-one").firstMatch,random=app.descendants(matching:.any).matching(identifier:"queue-mode-shuffle").firstMatch
    XCTAssertTrue(off.isSelected);XCTAssertTrue(app.staticTexts["· 1/"+String(n)].firstMatch.exists)
    reach(one);one.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in one.isSelected},object:nil)],timeout:10),.completed);image("Real single repeat before discovery random");queueClosePlayer()
    reopenFilteredDetail();let shuffle=app.buttons["随机播放已加载"];reach(shuffle);XCTAssertGreaterThanOrEqual(shuffle.frame.height,44);image("Real discovery random accessible button");shuffle.tap();leaveDetail();player.tap();pauseActual(title);image("Real discovery random starts actual first song")
    queueOpen();XCTAssertTrue(random.isSelected);XCTAssertFalse(one.isSelected);XCTAssertTrue(app.staticTexts["· 1/"+String(n)].firstMatch.exists);image("Real discovery random queue excludes single repeat");queueClosePlayer();player.tap()
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch;reach(progress);progress.coordinate(withNormalizedOffset:CGVector(dx:0.985,dy:0.5)).tap()
    func nearEnd()->Bool{let pieces=(progress.value as? String ?? "").components(separatedBy:" / ");guard pieces.count==2 else{return false};func seconds(_ value:String)->Int{let p=value.components(separatedBy:":").compactMap(Int.init);return p.count==2 ? p[0]*60+p[1]:0};let duration=seconds(pieces[1]);return duration>30 && seconds(pieces[0])>=duration-6}
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in nearEnd()},object:nil)],timeout:10),.completed);image("Real discovery random paused near natural end")
    app.buttons["播放"].firstMatch.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !app.staticTexts[title].firstMatch.exists},object:nil)],timeout:60),.completed)
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:120));let before=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before);app.buttons["暂停"].firstMatch.tap();image("Real discovery natural end advances to actual next song")
    queueOpen();XCTAssertTrue(random.isSelected);XCTAssertFalse(one.isSelected);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","^· (?:[2-9]|[1-9][0-9]+)/"+String(n)+"$")).firstMatch.exists);image("Real discovery advanced random queue")
    reach(off);off.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in off.isSelected},object:nil)],timeout:10),.completed);queueClosePlayer()
    restoreOriginal();app.terminate();app.launch();player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);queueOpen();XCTAssertTrue(off.isSelected);image("Real discovery random original paused state restored after restart");queueClosePlayer()
  }
  private func exerciseLiveSimilarSongs(controls:Bool=false) throws {
    let app=XCUIApplication();app.launch()
    func reach(_ item:XCUIElement){for _ in 0..<40{if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(item.isHittable)}
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    let player=app.buttons["打开播放页"].firstMatch
    func pauseActual(_ title:String){XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:20));let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:2){play.tap()};XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:120));let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch,before=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before);app.buttons["暂停"].firstMatch.tap()}
    func restoreOriginal(){openSettings(app,page:"downloads");let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap();let original=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@","offline-remove-","删除离线文件：Shape of You · ")).firstMatch;reach(original);let id=String(original.identifier.dropFirst("offline-remove-".count)),play=app.buttons["offline-play-"+id];reach(play);play.tap();player.tap();pauseActual("Shape of You");app.buttons["收起播放页"].firstMatch.tap()}
    restoreOriginal();try prepareLiveDownloadSource(app)
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap();let clear=app.buttons["search-clear"];if clear.exists{clear.tap()};let query=app.textFields["搜索歌曲或歌手"];query.tap();for c in "Photograph Ed Sheeran"{query.typeText(String(c))};query.typeText("\n")
    let row=app.buttons["search-track-wy-0"];XCTAssertTrue(row.waitForExistence(timeout:45));reach(row);let anchor=String(row.label.dropFirst(2)),more=app.buttons["search-more-wy-0"];reach(more);more.tap();let action=app.buttons["search-action-相似歌曲"];reach(action);action.tap();let count=app.staticTexts["similar-count"];XCTAssertTrue(count.waitForExistence(timeout:30));XCTAssertTrue(count.label.contains("本次推荐"));image("Real shared song similar recommendations");let filter=app.textFields["similar-query"];reach(filter);filter.tap();filter.typeText("nexus-no-matching-public-song\n");let empty=app.staticTexts["本次推荐中没有匹配歌曲"].firstMatch;reach(empty);image("Real similar list local search empty state");let clearSimilar=app.buttons["similar-clear"];reach(clearSimilar);clearSimilar.tap();let backSimilar=app.buttons["similar-back"];reach(backSimilar);backSimilar.tap();XCTAssertTrue(action.waitForExistence(timeout:10));app.buttons["收起歌曲更多操作"].tap();player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);image("Real similar read preserves original paused player");app.buttons["收起播放页"].tap()
    if controls {
      func showSimilar(){reach(more);more.tap();reach(action);action.tap();XCTAssertTrue(count.waitForExistence(timeout:30));XCTAssertTrue(count.label.contains("本次推荐"))}
      func queueOpen(){let jar=app.buttons["查看播放队列"];reach(jar);jar.tap();let open=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch;reach(open);open.tap();XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"queue-mode-off").firstMatch.waitForExistence(timeout:10))}
      func queueClosePlayer(){let closeQueue=app.buttons["收起队列"];reach(closeQueue);closeQueue.tap();let closeDetails=app.buttons["收起播放选项"].firstMatch;reach(closeDetails);closeDetails.tap();let collapse=app.buttons["收起播放页"].firstMatch;reach(collapse);collapse.tap()}
      showSimilar();let n=try XCTUnwrap(Int(count.label.filter(\.isNumber))),first=app.buttons["similar-play-0"];reach(first);let title=String(first.label.dropFirst("播放相似歌曲：".count));let all=app.buttons["similar-play-all"];reach(all);all.tap();player.tap();pauseActual(title)
      queueOpen();let off=app.descendants(matching:.any).matching(identifier:"queue-mode-off").firstMatch,one=app.descendants(matching:.any).matching(identifier:"queue-mode-one").firstMatch,random=app.descendants(matching:.any).matching(identifier:"queue-mode-shuffle").firstMatch
      XCTAssertTrue(off.isSelected);XCTAssertTrue(app.staticTexts["· 1/"+String(n)].firstMatch.exists);image("Real similar play all uses complete recommendation queue");reach(one);one.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in one.isSelected},object:nil)],timeout:10),.completed);image("Real single repeat before similar random command");queueClosePlayer()
      showSimilar();let locate=app.buttons["similar-locate"];reach(locate);XCTAssertTrue(locate.isEnabled);locate.tap();XCTAssertTrue(waitForHittable(first,timeout:10));image("Real similar locate finds current paused song");let rowMore=app.buttons["similar-more-0"];reach(rowMore);rowMore.tap();let append=app.buttons["similar-action-加入队列"];reach(append);append.tap();let back=app.buttons["similar-back"];reach(back);back.tap();let collapseActions=app.buttons["收起歌曲更多操作"];reach(collapseActions);collapseActions.tap();player.tap();XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists)
      queueOpen();XCTAssertTrue(app.staticTexts["· 1/"+String(n+1)].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(one.isSelected);image("Real similar row append preserves paused current and single mode");queueClosePlayer()
      showSimilar();let shuffle=app.buttons["similar-shuffle"];reach(shuffle);shuffle.tap();player.tap();pauseActual(title);image("Real similar random command starts actual song")
      let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch;reach(progress);progress.coordinate(withNormalizedOffset:CGVector(dx:0.985,dy:0.5)).tap()
      func nearEnd()->Bool{let pieces=(progress.value as? String ?? "").components(separatedBy:" / ");guard pieces.count==2 else{return false};func seconds(_ value:String)->Int{let p=value.components(separatedBy:":").compactMap(Int.init);return p.count==2 ? p[0]*60+p[1]:0};let duration=seconds(pieces[1]),position=seconds(pieces[0]);return duration>30 && position>=duration-6}
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in nearEnd()},object:nil)],timeout:10),.completed);image("Real random playback paused near natural end");app.buttons["播放"].firstMatch.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !app.staticTexts[title].firstMatch.exists},object:nil)],timeout:60),.completed)
      XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:120));let before=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before);app.buttons["暂停"].firstMatch.tap();image("Real random natural end advances to another actual song")
      queueOpen();XCTAssertTrue(random.isSelected);XCTAssertFalse(one.isSelected);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","^· [2-9]/"+String(n)+"$")).firstMatch.exists);image("Real similar random queue advances and exits single repeat");reach(off);off.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in off.isSelected},object:nil)],timeout:10),.completed);queueClosePlayer();restoreOriginal()
      app.terminate();app.launch();player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);queueOpen();XCTAssertTrue(off.isSelected);image("Real normal mode and original paused player restored after restart");queueClosePlayer();return
    }
    reach(row);row.tap();player.tap();pauseActual(anchor)
    func openQueue(){let jar=app.buttons["查看播放队列"];reach(jar);jar.tap();let open=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch;reach(open);open.tap();XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"queue-lock").firstMatch.waitForExistence(timeout:10))}
    openQueue();let lock=app.descendants(matching:.any).matching(identifier:"queue-lock").firstMatch;reach(lock);lock.tap();XCTAssertEqual(lock.label,"解锁队列");image("Real original queue locked before similar selection");app.buttons["收起队列"].tap();let menuBack=app.buttons["返回播放选项"].firstMatch;reach(menuBack);menuBack.tap();let similar=app.buttons["相似歌曲"].firstMatch;reach(similar);similar.tap();XCTAssertTrue(count.waitForExistence(timeout:30));image("Real player similar recommendations");let refresh=app.buttons["similar-refresh"];reach(refresh);refresh.tap();XCTAssertTrue(count.waitForExistence(timeout:30));image("Real similar recommendations refreshed");let n=try XCTUnwrap(Int(count.label.filter(\.isNumber)));XCTAssertGreaterThan(n,0);let first=app.buttons["similar-play-0"];reach(first);let selected=String(first.label.dropFirst("播放相似歌曲：".count));first.tap();pauseActual(selected);image("Real selected similar song native playback paused")
    openQueue();XCTAssertEqual(lock.label,"锁定队列");XCTAssertTrue(app.staticTexts["· 1/"+String(n)].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","下移：")).firstMatch.exists);image("Real similar selection replaces queue and unlocks editing");app.buttons["收起队列"].tap();let close=app.buttons["收起播放选项"].firstMatch;reach(close);close.tap();app.buttons["收起播放页"].tap()
    app.terminate();app.launch();player.tap();XCTAssertTrue(app.staticTexts[selected].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.exists);image("Real selected similar queue survives restart paused");app.buttons["收起播放页"].tap();restoreOriginal()
  }
  func testLivePlayerDownloadQualityChoice() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    func reach(_ item:XCUIElement){for _ in 0..<40{if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(item.isHittable)}
    func pauseActual(_ title:String){
      XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout:15));let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:2){play.tap()}
      XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90));let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch,before=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before);app.buttons["暂停"].firstMatch.tap()
    }
    let player=app.buttons["打开播放页"].firstMatch,tasks=app.buttons["settings-open-downloadTasks"]
    func restoreOriginal(){openSettings(app,page:"downloads");reach(tasks);tasks.tap();let original=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@","offline-remove-","删除离线文件：Shape of You · ")).firstMatch;reach(original);let originalID=String(original.identifier.dropFirst("offline-remove-".count)),originalPlay=app.buttons["offline-play-"+originalID];reach(originalPlay);originalPlay.tap();player.tap();pauseActual("Shape of You");app.buttons["收起播放页"].firstMatch.tap()}
    restoreOriginal()
    try prepareLiveDownloadSource(app)
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()};let query=app.textFields["搜索歌曲或歌手"];query.tap();for c in "Photograph Ed Sheeran"{query.typeText(String(c))};query.typeText("\n")
    let row=app.buttons["search-track-wy-0"];XCTAssertTrue(row.waitForExistence(timeout:45));reach(row);let title=String(row.label.dropFirst(2));row.tap();XCTAssertTrue(player.waitForExistence(timeout:20));player.tap();pauseActual(title)
    let more=app.buttons["更多播放控制"];reach(more);more.tap();let existing=app.buttons.matching(NSPredicate(format:"label == %@ OR label == %@","已下载","下载")).firstMatch;XCTAssertTrue(existing.waitForExistence(timeout:10));reach(existing);image("Real player menu download entry");existing.tap()
    let summary=app.staticTexts["download-submission-summary"],back=app.buttons["download-submission-back"]
    if summary.waitForExistence(timeout:3){
      XCTAssertTrue(summary.label.contains("已有 1 项"));let remove=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label BEGINSWITH %@","offline-remove-","删除离线文件："+title+" · ")).firstMatch;reach(remove);let removedID=remove.identifier;remove.tap();XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:5));app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(app.buttons[removedID],timeout:15));reach(back);back.tap();let again=app.buttons["下载"].firstMatch;reach(again);again.tap()
    }
    let choice=app.descendants(matching:.any).matching(identifier:"download-choice-320k").firstMatch;XCTAssertTrue(choice.waitForExistence(timeout:15));reach(choice);choice.tap();image("Real player one-time quality choices")
    let probe=app.buttons["download-choice-probe"];reach(probe);probe.tap();let result=app.staticTexts["download-choice-probe-result"];XCTAssertTrue(result.waitForExistence(timeout:120));XCTAssertTrue(result.label.contains("请求 320k"));image("Real player quality routing probe")
    let confirm=app.buttons["download-choice-confirm"];reach(confirm);confirm.tap();XCTAssertTrue(summary.waitForExistence(timeout:15));XCTAssertTrue(summary.label.contains("已受理 1 项"));image("Real player download admission in original sheet")
    let removal=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND (label BEGINSWITH %@ OR label BEGINSWITH %@)","offline-remove-","删除离线文件："+title+" · ","移除记录："+title+" · ")).firstMatch;XCTAssertTrue(removal.waitForExistence(timeout:10));let task=String(removal.identifier.dropFirst("offline-remove-".count)),status=app.descendants(matching:.any).matching(identifier:"offline-status-"+task).firstMatch
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in status.exists && status.label.contains("已保存")},object:nil)],timeout:240),.completed)
    let captured=app.descendants(matching:.any).matching(identifier:"offline-choice-"+task).firstMatch;XCTAssertTrue(captured.exists);XCTAssertTrue(captured.label.contains("本次首选 320k"));image("Real player task actually saved with quality")
    reach(back);back.tap();XCTAssertTrue(app.buttons["已下载"].waitForExistence(timeout:10));image("Real download returns to player menu");app.buttons["收起播放选项"].tap();XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.staticTexts[title].firstMatch.exists);image("Real player download preserves paused song")
    let saved=app.buttons["已保存离线"];reach(saved);saved.tap();XCTAssertTrue(summary.waitForExistence(timeout:15));XCTAssertTrue(summary.label.contains("已有 1 项"));image("Real player body save opens same canonical task");reach(back);back.tap();XCTAssertTrue(waitForGone(back,timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10));let queue=app.buttons["查看播放队列"];reach(queue);queue.tap();let queueSave=app.descendants(matching:.any).matching(identifier:"player-details-scroll").firstMatch.buttons["已保存离线"];reach(queueSave);queueSave.tap();XCTAssertTrue(summary.waitForExistence(timeout:15));XCTAssertEqual(back.label,"返回队列与播放选项");image("Real queue panel save reuses canonical task");reach(back);back.tap();XCTAssertTrue(app.staticTexts["队列与播放选项"].waitForExistence(timeout:10));image("Real download returns to queue options");let queueClose=app.buttons["收起播放选项"].firstMatch;reach(queueClose);queueClose.tap();let collapse=app.buttons["收起播放页"];reach(collapse);collapse.tap()
    // Restore the original public sample by an explicit normal play action;
    // those deliberate plays are separate from the download command.
    restoreOriginal()
    app.terminate();app.launch();openSettings(app,page:"downloads");reach(tasks);tasks.tap();let restored=app.descendants(matching:.any).matching(identifier:"offline-choice-"+task).firstMatch;reach(restored);XCTAssertTrue(restored.label.contains("本次首选 320k"));image("Real player requested quality survives restart")
  }
  func testLiveSongDownloadEntries() throws {try exerciseLiveSongDownloads()}
  func testLiveSongDownloadQualityChoice() throws {try exerciseLiveSongDownloads(qualityChoice:true)}
  private func exerciseLiveSongDownloads(qualityChoice:Bool=false) throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    func reach(_ item:XCUIElement){for _ in 0..<40{if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(item.isHittable)}
    func confirmQualityIfNeeded(){
      let confirm=app.buttons["download-choice-confirm"]
      if confirm.waitForExistence(timeout:3){
        let target=qualityChoice ? "320k":"128k",option=app.descendants(matching:.any).matching(identifier:"download-choice-"+target).firstMatch;reach(option);option.tap()
        if qualityChoice{
          image("Real one-time download quality declarations");let probe=app.buttons["download-choice-probe"];reach(probe);probe.tap();let result=app.staticTexts["download-choice-probe-result"];XCTAssertTrue(result.waitForExistence(timeout:120));XCTAssertTrue(result.label.contains("请求 320k"));image("Real selected quality routing probe")
        }
        reach(confirm);confirm.tap()
      }
    }
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));let before=progress.value as? String ?? "";RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before)
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    openSettings(app,page:"background")
    let reset=app.buttons["appearance-reset"];reach(reset);reset.tap()
    let blush=app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch;reach(blush);if !blush.isSelected{blush.tap()}
    openSettings(app,page:"accent");let rose=app.descendants(matching:.any).matching(identifier:"accent-rose").firstMatch;reach(rose);if !rose.isSelected{rose.tap()}
    try prepareLiveDownloadSource(app)
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    let clear=app.buttons["search-clear"];if clear.exists{clear.tap()};let query=app.textFields["搜索歌曲或歌手"];query.tap();for c in "Photograph Ed Sheeran"{query.typeText(String(c))};query.typeText("\n")
    let first=app.buttons["search-track-wy-0"],second=app.buttons["search-track-wy-1"]
    XCTAssertTrue(first.waitForExistence(timeout:45));XCTAssertTrue(second.waitForExistence(timeout:10));let title=String(first.label.dropFirst(2)),secondTitle=String(second.label.dropFirst(2));XCTAssertFalse(title.isEmpty)
    let more=app.buttons["search-more-wy-0"];reach(more);more.tap();let download=app.buttons["下载"].firstMatch;XCTAssertTrue(download.waitForExistence(timeout:8));reach(download);image("Real public song download menu");download.tap();confirmQualityIfNeeded()
    let summary=app.staticTexts["download-submission-summary"];XCTAssertTrue(summary.waitForExistence(timeout:15));XCTAssertTrue(summary.label.contains("未受理 0 项"));image("Real single song download admission")
    // Observe the matching canonical task, never a previously saved other song.
    func matchingStatus()->XCUIElement?{
      let remove=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND (label BEGINSWITH %@ OR label BEGINSWITH %@)","offline-remove-","删除离线文件："+title+" · ","移除记录："+title+" · ")).firstMatch
      guard remove.exists else{return nil};let id=String(remove.identifier.dropFirst("offline-remove-".count));let status=app.descendants(matching:.any).matching(identifier:"offline-status-"+id).firstMatch
      return status.exists ? status:nil
    }
    if matchingStatus()==nil{let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual song task accessibility hierarchy";tree.lifetime = .keepAlways;add(tree)}
    // A diagnostic run can leave this same public file. Remove only the
    // focused task through the real confirmation, then verify a fresh command.
    if summary.label.contains("已有 1 项") {
      let status=try XCTUnwrap(matchingStatus());let id=String(status.identifier.dropFirst("offline-status-".count))
      let remove=app.buttons["offline-remove-"+id];reach(remove);remove.tap();XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:5));app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(remove,timeout:15))
      let back=app.buttons["download-submission-back"];reach(back);back.tap();let again=app.buttons["下载"].firstMatch;reach(again);again.tap();confirmQualityIfNeeded();XCTAssertTrue(summary.waitForExistence(timeout:15))
    }
    XCTAssertTrue(summary.label.contains("已受理 1 项"));image("Real fresh song download admission")
    let completed=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in matchingStatus()?.label.contains("已保存")==true},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[completed],timeout:240),.completed,"The real public source must save this exact song without a manual start")
    image("Real single song automatically saved")
    let firstStatus=try XCTUnwrap(matchingStatus()),firstTask=String(firstStatus.identifier.dropFirst("offline-status-".count))
    if qualityChoice{let choice=app.descendants(matching:.any).matching(identifier:"offline-choice-"+firstTask).firstMatch;XCTAssertTrue(choice.waitForExistence(timeout:10));XCTAssertTrue(choice.label.contains("本次首选 320k"));image("Real task captured one-time quality")}
    // Remove only the second selected public test song left by an earlier run;
    // the first saved task and the original Shape/Perfect files are retained.
    let otherRemoval=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND identifier != %@ AND (label BEGINSWITH %@ OR label BEGINSWITH %@)","offline-remove-","offline-remove-"+firstTask,"删除离线文件："+secondTitle+" · ","移除记录："+secondTitle+" · ")).firstMatch
    for _ in 0..<16{if otherRemoval.exists{break};app.swipeUp()}
    if otherRemoval.exists{reach(otherRemoval);otherRemoval.tap();XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:5));app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(otherRemoval,timeout:15))}
    let back=app.buttons["download-submission-back"];reach(back);back.tap();app.buttons["收起歌曲更多操作"].tap()
    reach(first);first.press(forDuration:1.1);second.tap();let batch=app.buttons["batch-action-下载"];reach(batch);batch.tap()
    XCTAssertTrue(summary.waitForExistence(timeout:15));XCTAssertTrue(summary.label.contains("已有 1 项"));XCTAssertTrue(summary.label.contains("未受理 0 项"));XCTAssertTrue(app.staticTexts["download-submission-item-0"].exists);XCTAssertTrue(app.staticTexts["download-submission-item-1"].exists);image("Real batch song admission preserving saved task")
    let settled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@ AND (label == %@ OR label == %@)","offline-status-","等待下载","正在下载…")).firstMatch.exists},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:240),.completed);image("Real batch download settled canonical states")
    reach(back);back.tap();player.tap();XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10));XCTAssertTrue(app.buttons["播放"].firstMatch.isHittable);image("Real downloads keep original playback paused");app.buttons["收起播放页"].firstMatch.tap()
    if qualityChoice{
      app.terminate();app.launch();openSettings(app,page:"downloads");let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap()
      let persisted=app.descendants(matching:.any).matching(identifier:"offline-choice-"+firstTask).firstMatch;reach(persisted);XCTAssertTrue(persisted.label.contains("本次首选 320k"));image("Real persisted one-time quality after restart")
    }
  }
  func testLiveDownloadBatch() throws {try runLiveDownloadBatch(exportNaming:false)}
  func testLiveDownloadNaming() throws {try runLiveDownloadBatch(exportNaming:true)}
  private func runLiveDownloadBatch(exportNaming:Bool) throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    func reach(_ item:XCUIElement){for _ in 0..<24 {if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}};XCTAssertTrue(item.isHittable)}
    if exportNaming {try prepareLiveDownloadSource(app)}
    let handle=app.buttons["player-drag-handle"].firstMatch
    if handle.waitForExistence(timeout:2) {if handle.isHittable {handle.tap()} else {handle.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()};_ = waitForGone(handle,timeout:8)}
    func saveCurrent(){
      XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:30));app.buttons["打开播放页"].firstMatch.tap()
      let save=app.buttons["保存离线"];XCTAssertTrue(save.waitForExistence(timeout:15));reach(save);save.tap();finishPlayerDownload(app)
      XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:8));app.buttons["收起播放页"].firstMatch.tap()
    }
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10))
    app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    // Cover/remix rows of a popular query often cannot resolve on the real LX
    // source (observed: 待解析 forever → 下载失败), so save the ORIGINAL row
    // of two well-known queries. Scroll momentum can shift rows under the tap
    // point, so settle before tapping and verify the player title; the quality
    // banner must leave 待解析 before saving or the task can never fetch bytes.
    // Resolved banner formats: classic "X 档位 · quality 实际请求" and
    // modern "偏好 q · 成功请求档位 quality（非实际文件格式证明）".
    func resolvedBanner()->Bool{return app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@ AND NOT label CONTAINS %@ AND (label CONTAINS %@ OR label CONTAINS %@)","档位","待解析","实际请求","成功请求档位")).firstMatch.exists}
    // Cover/remix rows of a popular query often never resolve on the real LX
    // source (observed: 待解析 forever → 下载失败), and the 300-row live list
    // drifts between runs, so try the first rows in order and only save a
    // track whose resolve actually settled.
    func searchAndSave(_ term:String)->String{
      let clear=app.buttons["search-clear"]
      if clear.exists {clear.tap()}
      query.tap();for character in term{query.typeText(String(character))};query.typeText("\n")
      var settled=String()
      for pick in 0..<3 {
        let row=app.buttons["search-track-wy-\(pick)"]
        XCTAssertTrue(row.waitForExistence(timeout:45),"Live public search must return real rows for \(term)")
        reach(row);Thread.sleep(forTimeInterval:0.8)
        let rowTitle=String(row.label.dropFirst(2))
        row.tap()
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout:30))
        app.buttons["打开播放页"].firstMatch.tap()
        let resolved=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in resolvedBanner()},object:nil)
        if XCTWaiter.wait(for:[resolved],timeout:120) == .completed {
          settled=rowTitle
          let save=app.buttons["保存离线"];XCTAssertTrue(save.waitForExistence(timeout:15));reach(save);save.tap();finishPlayerDownload(app)
          XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:8));app.buttons["收起播放页"].firstMatch.tap()
          return settled
        }
        XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:8));app.buttons["收起播放页"].firstMatch.tap()
        Thread.sleep(forTimeInterval:1)
      }
      XCTFail("\(term): none of the first three rows resolved on the real source")
      return settled
    }
    _=searchAndSave("Shape of You")
    _=searchAndSave("Perfect")
    openSettings(app,page:"downloads")
    let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap()
    XCTAssertTrue(app.staticTexts["settings-title-downloadTasks"].waitForExistence(timeout:8))
    let statusTexts=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","offline-status-"))
    let saved=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in statusTexts.allElementsBoundByIndex.filter{$0.label.contains("已保存")||$0.label.contains("下载失败")}.count>=2},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[saved],timeout:420),.completed,"Both real downloads must settle")
    let summary=app.staticTexts["offline-task-summary"];XCTAssertTrue(summary.waitForExistence(timeout:8))
    XCTAssertTrue(summary.label.contains("0 个正在下载"),summary.label);XCTAssertTrue(summary.label.contains("2 个已保存"),summary.label)
    XCTAssertEqual(statusTexts.allElementsBoundByIndex.filter{$0.label.contains("已保存")}.count,2,"Two real songs must be saved offline")
    image("Real downloads saved offline")
    if exportNaming {
      openSettings(app,page:"downloads")
      let order=app.descendants(matching:.any).matching(identifier:"download-name-artist-title").firstMatch;reach(order);order.tap()
      let separator=app.textFields["download-name-separator"];reach(separator);separator.tap();let old=separator.value as? String ?? "";separator.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count));for c in "__"{separator.typeText(String(c))};separator.typeText("\n")
      let saveName=app.buttons["download-name-save"];reach(saveName);saveName.tap();XCTAssertTrue(app.staticTexts["命名分隔符已保存"].waitForExistence(timeout:10));image("Real download naming saved")
      app.terminate();app.launch();openSettings(app,page:"downloads");reach(order);XCTAssertTrue(order.isSelected);reach(separator);XCTAssertEqual(separator.value as? String,"__");image("Real download naming restored")
      reach(tasks);tasks.tap()
      let export=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","导出音频文件：")).firstMatch;reach(export);let metadata=String(export.label.dropFirst("导出音频文件：".count)).components(separatedBy:" · ");XCTAssertEqual(metadata.count,2);export.tap()
      let saveActivity=app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Save to Files","存储到文件","儲存到檔案","保存到“文件”"])).firstMatch
      for _ in 0..<5{if saveActivity.exists&&saveActivity.isHittable{break};app.swipeUp()};XCTAssertTrue(saveActivity.waitForExistence(timeout:15));saveActivity.tap()
      let filename=app.textFields.firstMatch;XCTAssertTrue(filename.waitForExistence(timeout:10));let actualName=filename.value as? String ?? "";XCTAssertTrue(actualName.contains("__"));XCTAssertFalse(actualName.hasSuffix(".audio"));if metadata.count==2{XCTAssertTrue(actualName.hasPrefix(metadata[1]+"__"))};image("Real named audio OS save")
      let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save","保存","儲存","存储"])).firstMatch;XCTAssertTrue(save.waitForExistence(timeout:10));save.tap();XCTAssertTrue(app.staticTexts["offline-task-summary"].waitForExistence(timeout:15));image("Real named audio saved source retained")
    }

    // The completed payload must play offline without touching the provider.
    let playSaved=app.buttons["播放离线文件"].firstMatch;XCTAssertTrue(playSaved.waitForExistence(timeout:8));reach(playSaved);playSaved.tap()
    XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:10));app.buttons["打开播放页"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90),"Real saved download must decode to PCM")
    let pause=app.buttons["暂停"].firstMatch;if pause.isHittable{pause.tap()}
    XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:8));app.buttons["收起播放页"].firstMatch.tap()
    openSettings(app,page:"downloads");reach(tasks);tasks.tap()
    if exportNaming {image("Real named audio actual PCM source preserved");return}
    // Completed rows keep their own delete path; the batch selection bar is
    // bound to unfinished tasks, so cleanup runs per row (E-1303).
    for _ in 0..<2 {
      let remove=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","删除离线文件：")).firstMatch
      XCTAssertTrue(remove.waitForExistence(timeout:10));reach(remove);remove.tap();app.alerts.buttons["删除"].tap()
      RunLoop.current.run(until:Date().addingTimeInterval(2))
    }
    XCTAssertTrue(app.staticTexts["暂无已下载音频"].waitForExistence(timeout:10));image("Real offline storage cleaned")
  }

  // Batch 6 App acceptance for the task multi-select itself,
  // E-1301): the 120-second fixture audio keeps each download mid-flight for
  // tens of seconds, so 批量暂停, 批量取消 and 批量重试 run against two
  // genuinely active tasks and settle to completed payloads. The live test
  // covers the real-provider end-to-end path; this one covers the mechanics.
  func testDownloadTaskBatchActions() throws {
    let app=XCUIApplication();app.launch()
    func reveal(_ element:XCUIElement){
      func visible()->Bool{guard element.exists else{return false};let frame=element.frame;return frame.width>0 && frame.height>0 && app.frame.insetBy(dx:4,dy:44).contains(frame) && element.isHittable}
      for _ in 0..<32 {if visible(){break};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))}
      XCTAssertTrue(visible(),"Offline control must be fully visible and hittable: \(element.identifier)")
    }
    func type(_ field:XCUIElement,_ value:String){reveal(field);field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")}
    func control(pauseWindow:Bool?=nil) throws -> [String:Int] {
      let done=expectation(description:"Read isolated fixture counters"),path="http://127.0.0.1:18439/offline-fixture-control"+(pauseWindow == nil ? "" : "?pauseWindow=\(pauseWindow! ? 1 : 0)")
      var result:[String:Int]?,failure:Error?
      URLSession.shared.dataTask(with:URL(string:path)!){data,_,error in
        failure=error;if let data {result=(try? JSONSerialization.jsonObject(with:data)) as? [String:Int]};done.fulfill()
      }.resume();wait(for:[done],timeout:10)
      if let failure{throw failure};return try XCTUnwrap(result)
    }
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    // The scenario requires two in-flight transfers. Select that policy
    // through the production UI rather than relying on a historic default.
    openSettings(app,page:"downloads")
    func policy(_ value:Int){let e=app.descendants(matching:.any).matching(identifier:"download-concurrency-\(value)").firstMatch;reveal(e);e.tap();if value>1{XCTAssertTrue(app.alerts["提高下载并发？"].waitForExistence(timeout:5));app.alerts.buttons["使用 \(value) 并发"].tap()};let saved=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","最多 \(value) 个任务"),object:app.staticTexts["download-concurrency-summary"]);XCTAssertEqual(XCTWaiter.wait(for:[saved],timeout:15),.completed)}
    policy(1);policy(2)
    // A failed prior attempt may leave only these two test-owned records.
    // Recover through the production UI without clearing unrelated app data.
    let tasksEntry=app.buttons["settings-open-downloadTasks"];reveal(tasksEntry);tasksEntry.tap()
    XCTAssertTrue(app.staticTexts["settings-title-downloadTasks"].waitForExistence(timeout:8))
    for title in ["Synthetic tone","Synthetic tone 2"]{
      let suffix="：\(title) · Fixture artist"
      let previous=app.buttons.matching(NSPredicate(format:"label == %@ OR label == %@","删除离线文件"+suffix,"移除记录"+suffix)).firstMatch
      if previous.exists{reveal(previous);previous.tap();app.alerts.buttons["删除"].tap();XCTAssertTrue(waitForGone(previous,timeout:10))}
    }
    openNavidromeSources(app)
    type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439");type(app.textFields["Navidrome用户名"],"fixture-user");type(app.secureTextFields["Navidrome密码"],"fixture-password")
    app.buttons["验证并保存连接"].tap();XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch;XCTAssertTrue(account.waitForExistence(timeout:10));reveal(account);account.tap()
    // Hold both full responses after real partial bytes, independently of
    // navigation duration. The player's own transport button is the hittable
    // 下一首; the album page keeps a covered one behind the modal.
    let longQueueDone=expectation(description:"Enable long-queue fixture")
    URLSession.shared.dataTask(with:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=1")!){_,_,_ in longQueueDone.fulfill()}.resume()
    wait(for:[longQueueDone],timeout:10)
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch;XCTAssertTrue(album.waitForExistence(timeout:15));album.tap();app.buttons["播放全部"].tap()
    XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:15));app.buttons["打开播放页"].firstMatch.tap()
    verifyLiveSpectrumOnPlayer(app,timeout:30,message:"Fixture stream must play before saving")
    func saveCurrent(){
      app.buttons["更多播放控制"].firstMatch.tap()
      let options=app.buttons["队列与播放选项"].firstMatch;XCTAssertTrue(options.waitForExistence(timeout:5));options.tap()
      let save=app.buttons["保存离线"];XCTAssertTrue(save.waitForExistence(timeout:15));reveal(save);save.tap();finishPlayerDownload(app)
      let closeOpt=app.buttons["收起播放选项"].firstMatch;XCTAssertTrue(closeOpt.waitForExistence(timeout:5));closeOpt.tap();XCTAssertTrue(waitForGone(closeOpt,timeout:10))
      RunLoop.current.run(until:Date().addingTimeInterval(1))
    }
    _=try control(pauseWindow:true)
    defer{_=try? control(pauseWindow:false)}
    saveCurrent()
    let next=app.buttons.matching(NSPredicate(format:"label == %@","下一首")).allElementsBoundByIndex.first{$0.isHittable}
    XCTAssertNotNil(next,"The player's own next control must be hittable while the modal is open")
    next!.tap()
    saveCurrent()
    XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:8));app.buttons["收起播放页"].firstMatch.tap()
    openSettings(app,page:"downloads")
    let openTasks=app.buttons["settings-open-downloadTasks"];reveal(openTasks);openTasks.tap()
    XCTAssertTrue(app.staticTexts["settings-title-downloadTasks"].waitForExistence(timeout:8))
    let rows=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","offline-download-"))
    let active=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in rows.allElementsBoundByIndex.count>=2},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[active],timeout:30),.completed,"Two held downloads must appear as tasks")
    let summary=app.staticTexts["offline-task-summary"];XCTAssertTrue(summary.waitForExistence(timeout:8));XCTAssertTrue(summary.label.contains("2 个未完成"),summary.label)
    let bothRunning=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in summary.label.contains("其中 2 个下载中")},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[bothRunning],timeout:20),.completed,"The explicit two-task policy must admit both held transfers")
    XCTAssertGreaterThanOrEqual(try control()["heldFull"] ?? 0,2,"Both full responses must have independently reached the hold point")
    // The row View's center sits over its action buttons; the content
    // Pressable that owns onLongPress lives in the row's upper half.
    func rowContent(_ row:XCUIElement)->XCUICoordinate{return row.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.2))}
    rowContent(rows.allElementsBoundByIndex.first!).press(forDuration:1.1)
    let bar=app.descendants(matching:.any).matching(identifier:"offline-batch-selection-bar").firstMatch
    XCTAssertTrue(bar.waitForExistence(timeout:8));XCTAssertEqual(bar.label,"已选 1 / 2 个任务")
    XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","移除记录：")).firstMatch.exists,"Record removal hides while selecting");image("Batch selection entered on held downloads")
    let secondTask=app.buttons["选择下载任务：Synthetic tone 2"];XCTAssertTrue(secondTask.waitForExistence(timeout:8));reveal(secondTask);secondTask.tap()
    let twoSelected=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in bar.label=="已选 2 / 2 个任务"},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[twoSelected],timeout:8),.completed,"Tapping the second row must extend the selection")
    let selectAll=app.buttons["offline-batch-select-all"]
    XCTAssertEqual(selectAll.label,"取消全选");selectAll.tap()
    let cleared=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in bar.label=="已选 0 / 2 个任务"},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[cleared],timeout:8),.completed,"Cancel select-all must clear selection without exiting task management")
    XCTAssertEqual(selectAll.label,"全选")
    for action in ["暂停","继续","取消","重试","移除记录"]{XCTAssertFalse(app.buttons["offline-batch-action-\(action)"].isEnabled,"An empty selection cannot submit \(action)")}
    image("Download task selection cleared")
    selectAll.tap()
    XCTAssertEqual(bar.label,"已选 2 / 2 个任务");XCTAssertEqual(selectAll.label,"取消全选")
    app.buttons["offline-batch-action-暂停"].tap()
    XCTAssertTrue(app.staticTexts["已暂停 2 / 2 个任务"].waitForExistence(timeout:15))
    let paused=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons.matching(NSPredicate(format:"label == %@","继续下载")).allElementsBoundByIndex.count>=2},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[paused],timeout:20),.completed,"Batch pause must settle both tasks");image("Batch paused two held downloads")
    rowContent(rows.allElementsBoundByIndex.first!).press(forDuration:1.1)
    XCTAssertTrue(bar.waitForExistence(timeout:8));XCTAssertTrue(secondTask.waitForExistence(timeout:8));reveal(secondTask);secondTask.tap()
    let cancelTwo=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in bar.label=="已选 2 / 2 个任务"},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[cancelTwo],timeout:8),.completed,"Cancel selection must cover both paused records")
    app.buttons["offline-batch-action-取消"].tap()
    XCTAssertTrue(app.staticTexts["已取消 2 / 2 个任务"].waitForExistence(timeout:15))
    let cancelled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons.matching(NSPredicate(format:"label == %@","重试下载")).allElementsBoundByIndex.count>=2},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[cancelled],timeout:20),.completed,"Batch cancel must keep retryable records");image("Batch cancelled two held downloads")
    rowContent(rows.allElementsBoundByIndex.first!).press(forDuration:1.1)
    XCTAssertTrue(bar.waitForExistence(timeout:8));XCTAssertTrue(secondTask.waitForExistence(timeout:8));reveal(secondTask);secondTask.tap()
    let retryTwo=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in bar.label=="已选 2 / 2 个任务"},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[retryTwo],timeout:8),.completed,"Retry selection must cover both cancelled records")
    _=try control(pauseWindow:false)
    app.buttons["offline-batch-action-重试"].tap()
    // Each retry resolves only when its download actually completes, so the
    // batch receipt lands after both 120-second fixtures finish (~2 minutes).
    XCTAssertTrue(app.staticTexts["已重试 2 / 2 个任务"].waitForExistence(timeout:240))
    let saved=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","删除离线文件：")).allElementsBoundByIndex.count>=2},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[saved],timeout:150),.completed,"Batch retry must complete both payloads");image("Batch retried downloads completed")
    let completedRow=rows.allElementsBoundByIndex.first!;reveal(completedRow);rowContent(completedRow).press(forDuration:1.1)
    XCTAssertFalse(bar.exists,"Completed audio is excluded from task selection and keeps its explicit file deletion path")
    XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","删除离线文件：")).firstMatch.exists)
    for _ in 0..<2 {
      let remove=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","删除离线文件：")).firstMatch
      XCTAssertTrue(remove.waitForExistence(timeout:10));reveal(remove);remove.tap();app.alerts.buttons["删除"].tap()
      RunLoop.current.run(until:Date().addingTimeInterval(2))
    }
    XCTAssertTrue(app.staticTexts["暂无已下载音频"].waitForExistence(timeout:10))
    openSettings(app,page:"downloads");policy(1)
    openNavidromeSources(app);let removeAccount=app.buttons["移除连接：fixture-user"];reveal(removeAccount);removeAccount.tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10))
  }

  func testLiveLocalIndexActions() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    func openLocal(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let entry=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;XCTAssertTrue(entry.waitForExistence(timeout:15));entry.tap()}
    func filter(){let input=app.textFields["搜索本地歌曲艺术家专辑"];XCTAssertTrue(input.waitForExistence(timeout:10));input.tap();for character in "Shape of You"{input.typeText(String(character))};XCTAssertEqual(input.value as? String,"Shape of You");input.typeText("\n")}
    func row()->XCUIElement{app.buttons["local-track-0"]}
    let handle=app.buttons["player-drag-handle"].firstMatch;if handle.waitForExistence(timeout:2){handle.tap()}
    openLocal();app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20));filter()
    XCTAssertTrue(row().waitForExistence(timeout:10));XCTAssertTrue(row().isHittable);image("Real public audio local list")
    row().press(forDuration:1.2)
    let bar=app.descendants(matching:.any).matching(identifier:"local-batch-selection-bar").firstMatch
    XCTAssertTrue(bar.waitForExistence(timeout:8));XCTAssertTrue(app.staticTexts["已选 1 / 1 首"].exists)
    app.buttons["local-batch-select-all"].tap();XCTAssertTrue(app.staticTexts["已选 0 / 1 首"].exists)
    app.buttons["local-batch-select-all"].tap();XCTAssertTrue(app.staticTexts["已选 1 / 1 首"].exists);image("Real public audio local selection")
    app.buttons["local-batch-action-收藏"].tap();XCTAssertTrue(bar.waitForNonExistence(timeout:10));XCTAssertTrue(app.buttons["已收藏"].exists)
    row().press(forDuration:1.2);app.buttons["local-batch-action-收藏"].tap();XCTAssertTrue(bar.waitForNonExistence(timeout:10));XCTAssertTrue(app.buttons["已收藏"].exists)
    row().press(forDuration:1.2);app.buttons["local-batch-action-下一首"].tap();XCTAssertTrue(bar.waitForNonExistence(timeout:10))
    row().press(forDuration:1.2);app.buttons["local-batch-action-下一首"].tap();XCTAssertTrue(app.staticTexts["所选歌曲已在队列中"].waitForExistence(timeout:8))
    row().press(forDuration:1.2);app.buttons["local-batch-action-加歌单"].tap();XCTAssertTrue(app.buttons["取消添加到本地歌单"].waitForExistence(timeout:8))
    let name="公开歌曲\(Int(Date().timeIntervalSince1970)%100000)";let field=app.textFields["新建本地歌单名称"];field.tap();for character in name{field.typeText(String(character))};XCTAssertEqual(field.value as? String,name);field.typeText("\n");app.buttons["新建本地歌单并添加"].tap()
    XCTAssertTrue(bar.waitForNonExistence(timeout:10));XCTAssertTrue(app.staticTexts["已添加到本地歌单「\(name)」"].exists)
    app.buttons["从列表移除"].tap();XCTAssertTrue(app.alerts["从本地列表移除？"].waitForExistence(timeout:5));app.alerts.buttons["取消"].tap();XCTAssertTrue(row().exists)
    row().press(forDuration:1.2);app.buttons["local-batch-action-删除"].tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(row().waitForNonExistence(timeout:10));XCTAssertTrue(app.buttons["local-restore-index"].exists);image("Real audio index removed file retained")
    app.terminate();app.launch();openLocal();filter();XCTAssertFalse(row().exists)
    app.buttons["local-restore-index"].tap();XCTAssertTrue(row().waitForExistence(timeout:10));XCTAssertTrue(app.buttons["已收藏"].exists);image("Real audio index restored after restart")
    row().tap();app.buttons["收起本地音频"].tap();let player=app.buttons["打开播放页"];XCTAssertTrue(player.waitForExistence(timeout:15));player.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:90),"Restored actual MP3 must decode to PCM");XCTAssertTrue(app.buttons["暂停"].firstMatch.isHittable)
    XCTAssertTrue(app.staticTexts["本地 MP3 · 原始文件"].exists)
    let favorite=app.buttons["收藏歌曲"].firstMatch;XCTAssertEqual(favorite.value as? String,"已收藏");favorite.tap();XCTAssertEqual(favorite.value as? String,"未收藏");favorite.tap();XCTAssertEqual(favorite.value as? String,"已收藏")
    image("Real audio restored PCM playback");app.buttons["暂停"].firstMatch.tap()
    app.buttons["收起播放页"].firstMatch.tap();openSettings(app,page:"storage")
    let clear=app.buttons["清理临时音频、封面和歌词缓存"]
    for _ in 0..<16{if clear.isHittable{break};app.swipeUp()}
    XCTAssertTrue(clear.isHittable);clear.tap()
    let confirmation=app.alerts["清理临时缓存？"]
    XCTAssertTrue(confirmation.waitForExistence(timeout:5));XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","离线下载及本地音频")).firstMatch.exists)
    image("Real audio cache clear confirmation");confirmation.buttons["取消"].tap();XCTAssertTrue(confirmation.waitForNonExistence(timeout:5));XCTAssertTrue(clear.isEnabled)
    clear.tap();confirmation.buttons["清理"].tap()
    XCTAssertTrue(app.staticTexts["已清理临时缓存，离线下载与本地音频已保留"].waitForExistence(timeout:20));image("Real audio cache clear completed")
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let reopen=app.buttons["打开播放页"];XCTAssertTrue(reopen.waitForExistence(timeout:10));reopen.tap();app.buttons["播放"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:30));XCTAssertTrue(app.buttons["暂停"].firstMatch.isHittable);image("Real audio playback retained after cache clear");app.buttons["暂停"].firstMatch.tap()
  }

  func testLiveListeningStatistics() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    let statisticsList=app.descendants(matching:.any).matching(identifier:"statistics-list").firstMatch
    func top(){for _ in 0..<10{if app.buttons["statistics-group-songs"].isHittable{break};statisticsList.swipeDown()}}
    func tapHeader(_ item:XCUIElement){top();XCTAssertTrue(item.isHittable);item.tap()}
    func reach(_ item:XCUIElement){for _ in 0..<16{if item.isHittable{break};statisticsList.swipeUp()};if !item.isHittable{image("Real listening statistics reach failure");let tree=XCTAttachment(string:app.debugDescription);tree.name="Real statistics reach hierarchy";tree.lifetime = .keepAlways;add(tree)};XCTAssertTrue(item.isHittable)}
    func openStats(){openSettings(app,page:"storage");let entry=app.buttons["open-listening-statistics"];for _ in 0..<18{if entry.isHittable{break};app.swipeUp()};XCTAssertTrue(entry.isHittable);entry.tap();XCTAssertTrue(app.buttons["收起听歌统计"].waitForExistence(timeout:10));top()}
    let handle=app.buttons["player-drag-handle"].firstMatch;if handle.waitForExistence(timeout:2){handle.tap()}
    // Establish the baseline through the product confirmation, never by seeding
    // counters. This dedicated simulator contains only public acceptance data.
    openStats();app.buttons["清空本机听歌统计"].tap();app.alerts.buttons["清空"].tap()
    XCTAssertTrue(app.staticTexts["播放统计已清空"].waitForExistence(timeout:10));XCTAssertTrue(app.staticTexts["暂无此范围的听歌统计，实际播放后会出现在这里。"].exists)
    app.buttons["收起听歌统计"].tap();app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;XCTAssertTrue(local.waitForExistence(timeout:15));local.tap()
    app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))
    let input=app.textFields["搜索本地歌曲艺术家专辑"];input.tap();for character in "Shape of You"{input.typeText(String(character))};XCTAssertEqual(input.value as? String,"Shape of You");input.typeText("\n");XCTAssertTrue(app.buttons["local-track-0"].waitForExistence(timeout:8));app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap()
    app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(6));app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    openStats();let rows=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","statistics-row-"));XCTAssertTrue(app.staticTexts["statistics-counts"].label.contains("歌曲 1 · 已知歌手 0 · 已知专辑 0"));image("Real listening statistics overview");reach(rows.firstMatch);XCTAssertEqual(rows.count,1);XCTAssertTrue(rows.firstMatch.label.contains("Shape of You - Ed Sheeran"));image("Real listening statistics songs")
    tapHeader(app.buttons["按播放次数"]);XCTAssertTrue(app.buttons["按播放次数"].isSelected);tapHeader(app.buttons["statistics-group-artists"]);reach(rows.firstMatch);XCTAssertEqual(rows.count,1);XCTAssertTrue(rows.firstMatch.label.contains("未知艺术家"))
    tapHeader(app.buttons["statistics-group-albums"]);reach(rows.firstMatch);XCTAssertTrue(rows.firstMatch.label.contains("未知专辑"));rows.firstMatch.tap();XCTAssertTrue(app.buttons["返回统计分组"].waitForExistence(timeout:5));reach(rows.firstMatch);XCTAssertTrue(rows.firstMatch.label.contains("Shape of You"));app.buttons["返回统计分组"].tap()
    tapHeader(app.buttons["全部日期"]);XCTAssertTrue(app.buttons["取消选择日期"].waitForExistence(timeout:5));let date=app.buttons.matching(NSPredicate(format:"label MATCHES %@","[0-9]{4}-[0-9]{2}-[0-9]{2} · .*" )).firstMatch;XCTAssertTrue(date.waitForExistence(timeout:8));date.tap();image("Real listening statistics day and hours")
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.buttons["收起听歌统计"].waitForExistence(timeout:10));reach(rows.firstMatch);XCTAssertTrue(app.buttons["清空本机听歌统计"].isHittable);image("Real listening statistics landscape reachability")
    XCUIDevice.shared.orientation = .portrait
    tapHeader(app.buttons["statistics-group-songs"]);reach(rows.firstMatch);rows.firstMatch.tap();XCTAssertTrue(app.buttons["收起听歌统计"].waitForNonExistence(timeout:10));app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:30));app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    app.terminate();app.launch();openStats();reach(rows.firstMatch);XCTAssertEqual(rows.count,1);XCTAssertTrue(rows.firstMatch.label.contains("播放 2 次"));image("Real listening statistics restored after restart");app.buttons["收起听歌统计"].tap()
  }

  func testLiveStatisticsSync() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let monitor=addUIInterruptionMonitor(withDescription:"System password suggestion"){[unowned self] alert in self.dismissPasswordSuggestion(in:alert)}
    defer{removeUIInterruptionMonitor(monitor)}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){for _ in 0..<18{if element.isHittable{return};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func openStats(){openSettings(app,page:"storage");let entry=app.buttons["open-listening-statistics"];reach(entry);entry.tap();XCTAssertTrue(app.buttons["收起听歌统计"].waitForExistence(timeout:10))}
    func clear(){app.buttons["清空本机听歌统计"].tap();app.alerts.buttons["清空"].tap();XCTAssertTrue(app.staticTexts["播放统计已清空"].waitForExistence(timeout:10))}
    func cloud(){openSettings(app,page:"storage");let entry=app.buttons["statistics-cloud-open"];reach(entry);entry.tap();XCTAssertTrue(app.buttons["收起统计同步"].waitForExistence(timeout:10))}
    func action(_ id:String){let button=app.buttons[id];reach(button);XCTAssertTrue(button.isEnabled);button.tap()}
    func message(_ value:String){let item=app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@",value)).firstMatch;XCTAssertTrue(item.waitForExistence(timeout:25))}
    func probe() throws -> [String:Any]{let done=expectation(description:"Actual statistics HTTP state");var result:[String:Any]=[:];URLSession.shared.dataTask(with:URL(string:"http://127.0.0.1:18439/statistics-probe-state")!){data,_,error in
      XCTAssertNil(error);if let data=data{result=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] ?? [:]};done.fulfill()
    }.resume();wait(for:[done],timeout:10);return result}
    func pauseAfterPlayback(){app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(6));app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()}
    let handle=app.buttons["player-drag-handle"].firstMatch;if handle.waitForExistence(timeout:2){handle.tap()}
    openStats();clear();app.buttons["收起听歌统计"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;reach(local);local.tap();app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app)
    message("已导入");let search=app.textFields["搜索本地歌曲艺术家专辑"];search.tap();for c in "Shape of You"{search.typeText(String(c))};XCTAssertEqual(search.value as? String,"Shape of You");search.typeText("\n");app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();pauseAfterPlayback()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let webdav=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch;reach(webdav);webdav.tap()
    let address=app.textFields["WebDAV服务器根目录"];if !address.waitForExistence(timeout:2){app.buttons["管理WebDAV连接"].tap()}
    let old=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","移除WebDAV连接：Public statistics"));while old.firstMatch.exists{reach(old.firstMatch);old.firstMatch.tap();app.alerts.buttons["移除"].tap();message("WebDAV连接与凭据已移除")}
    let account="Public statistics "+String(Int(Date().timeIntervalSince1970)),folder="public-statistics/"
    for (field,value) in [(address,"http://127.0.0.1:18439/backup-dav/"),(app.textFields["WebDAV用户名"],"fixture-user")]{reach(field);field.tap();for c in value{field.typeText(String(c))};field.typeText("\n");XCTAssertEqual(field.value as? String,value)}
    let password=app.secureTextFields["WebDAV密码"];reach(password);password.tap();for c in "fixture-password"{password.typeText(String(c))};password.typeText("\n");let label=app.textFields["WebDAV连接名称"];reach(label);label.tap();for c in account{label.typeText(String(c))};label.typeText("\n");XCTAssertEqual(label.value as? String,account);reach(app.buttons["验证并保存WebDAV"]);app.buttons["验证并保存WebDAV"].tap();XCTAssertTrue(app.buttons["刷新WebDAV目录"].waitForExistence(timeout:20));image("Real statistics public WebDAV connection");let closeDAV=app.buttons["收起WebDAV"];XCTAssertTrue(waitForHittable(closeDAV,timeout:10));closeDAV.tap();XCTAssertTrue(closeDAV.waitForNonExistence(timeout:10));_=dismissPasswordSuggestion(in:app)
    cloud();let connection=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","统计连接："+account)).firstMatch;reach(connection);connection.tap();let directory=app.textFields["统计同步相对目录"];reach(directory);replaceText(directory,with:folder);action("statistics-cloud-save");message("统计目录已保存")
    action("statistics-cloud-refresh");message("云端暂无听歌统计")
    action("statistics-cloud-upload");XCTAssertTrue(app.alerts["上传听歌统计？"].waitForExistence(timeout:15));image("Real statistics upload confirmation");app.alerts.buttons["取消"].tap();message("上传预览已取消，云端未写入");XCTAssertEqual(try probe()["puts"] as? Int,0)
    action("statistics-cloud-upload");XCTAssertTrue(app.alerts["上传听歌统计？"].waitForExistence(timeout:15));app.alerts.buttons["继续上传统计"].tap();message("听歌统计已上传并回读验证（修订 #1）");image("Real statistics uploaded revision one");XCTAssertEqual(try probe()["playCount"] as? Int,1);app.buttons["收起统计同步"].tap()
    openStats();clear();app.buttons["收起听歌统计"].tap();cloud()
    for _ in 0..<2{action("statistics-cloud-download");message("已合并云端听歌统计（修订 #1）")};app.buttons["收起统计同步"].tap()
    openStats();let row=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","statistics-row-")).firstMatch;reach(row);XCTAssertTrue(row.label.contains("播放 1 次"));image("Real statistics duplicate merge preserves one play");row.tap();pauseAfterPlayback()
    cloud();action("statistics-cloud-download");message("已合并云端听歌统计（修订 #1）");action("statistics-cloud-upload");XCTAssertTrue(app.alerts["上传听歌统计？"].waitForExistence(timeout:15));app.alerts.buttons["继续上传统计"].tap();message("听歌统计已上传并回读验证（修订 #2）");let final=try probe();XCTAssertEqual(final["puts"] as? Int,2);XCTAssertEqual(final["playCount"] as? Int,2);image("Real statistics merged and uploaded revision two");app.buttons["收起统计同步"].tap()
    app.terminate();app.launch();cloud();XCTAssertEqual(directory.value as? String,folder);action("statistics-cloud-refresh");message("云端修订 #2");image("Real statistics cloud configuration after restart");app.buttons["收起统计同步"].tap();openStats();reach(row);XCTAssertTrue(row.label.contains("播放 2 次"));image("Real statistics two plays after restart");app.buttons["收起听歌统计"].tap()
  }

  func testLiveBackupSettings() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let monitor=addUIInterruptionMonitor(withDescription:"System password suggestion"){[unowned self] alert in self.dismissPasswordSuggestion(in:alert)}
    defer{removeUIInterruptionMonitor(monitor)}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<20{if element.isHittable{return};let above=element.exists && element.frame.midY<app.frame.midY;let settings=app.descendants(matching:.any).matching(identifier:"cloud-backup-settings").firstMatch;if settings.exists && element.identifier != "cloud-backup-preview-0"{if above{settings.swipeDown()}else{settings.swipeUp()}}else{app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))}};XCTAssertTrue(element.isHittable)}
    func message(_ value:String){XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@",value)).firstMatch.waitForExistence(timeout:25))}
    func tap(_ element:XCUIElement){reach(element);XCTAssertTrue(element.isEnabled);element.tap()}
    func radio(_ name:String)->XCUIElement{app.descendants(matching:.any).matching(NSPredicate(format:"label == %@",name)).firstMatch}
    func quality(_ name:String){openSettings(app,page:"playback");let button=radio(name);tap(button);XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:button)],timeout:10),.completed)}
    func offsets(_ value:Int,verify:Bool=false){app.buttons["打开播放页"].firstMatch.tap();let track=radio("调整本曲");reach(track)
      if !verify{track.tap();tap(app.buttons["重置"].firstMatch);if value != 0{tap(app.buttons["+100ms"].firstMatch)};tap(radio("调整全局"));tap(app.buttons["重置"].firstMatch);if value != 0{tap(app.buttons["+100ms"].firstMatch)}}
      message("全局 \(value)ms · 本曲 \(value)ms");if verify{image("Real backup restored lyric offsets")};tap(app.buttons["收起播放页"].firstMatch)
    }
    func cloud(){openSettings(app,page:"storage");tap(app.buttons["cloud-backup-open"]);XCTAssertTrue(app.buttons["收起云备份"].waitForExistence(timeout:10))}
    func localRestore(cancel:Bool){openSettings(app,page:"storage");tap(app.buttons["恢复音枢备份"]);selectLocalFixture("Actual Public Music Backup",in:app);XCTAssertTrue(app.alerts["恢复音枢备份"].waitForExistence(timeout:15));XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","包含播放/歌词/EQ和外观设置")).firstMatch.exists);image(cancel ? "Real backup local restore cancellation" : "Real backup local restore confirmation");app.alerts.buttons[cancel ? "取消":"替换音乐库"].tap();if !cancel{message("音乐库与播放统计已恢复")}}
    selectClassicSourcePlayback(in:app)
    openSettings(app,page:"storage");tap(app.buttons["open-listening-statistics"]);app.buttons["清空本机听歌统计"].tap();app.alerts.buttons["清空"].tap();message("播放统计已清空");app.buttons["收起听歌统计"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;tap(local);app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app);message("已导入")
    let search=app.textFields["搜索本地歌曲艺术家专辑"];search.tap();for c in "Shape of You"{search.typeText(String(c))};XCTAssertEqual(search.value as? String,"Shape of You");search.typeText("\n");app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(6));app.buttons["暂停"].firstMatch.tap();tap(app.buttons["收起播放页"].firstMatch)
    offsets(100);quality("128k");openSettings(app,page:"typography");tap(app.buttons["lyric-align-center"]);XCTAssertEqual(app.buttons["lyric-align-center"].label,"居中 ✓")
    openSettings(app,page:"equalizer");let stale=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","删除预设Public backup "));while stale.firstMatch.exists{let oldLabel=stale.firstMatch.label;tap(stale.firstMatch);XCTAssertTrue(app.buttons[oldLabel].waitForNonExistence(timeout:10))};let enabled=app.switches["启用均衡器"];if enabled.value as? String != "1"{tap(enabled)};tap(app.buttons["eq-builtin-3"]);let presetName="Public backup "+String(Int(Date().timeIntervalSince1970));let field=app.textFields["自定义声音预设名称"];tap(field);for c in presetName{field.typeText(String(c))};field.typeText("\n");tap(app.buttons["eq-save-preset"]);XCTAssertTrue(app.buttons[presetName].waitForExistence(timeout:10))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let webdav=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","WebDAV ·")).firstMatch;tap(webdav)
    let address=app.textFields["WebDAV服务器根目录"];if !address.waitForExistence(timeout:2){app.buttons["管理WebDAV连接"].tap()};let prior=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","移除WebDAV连接：Public backup")).firstMatch;if prior.exists{tap(prior);app.alerts.buttons["移除"].tap();message("WebDAV连接与凭据已移除")}
    for (input,value) in [(address,"http://127.0.0.1:18439/backup-dav/"),(app.textFields["WebDAV用户名"],"fixture-user")]{tap(input);for c in value{input.typeText(String(c))};input.typeText("\n");XCTAssertEqual(input.value as? String,value)}
    let password=app.secureTextFields["WebDAV密码"];tap(password);for c in "fixture-password"{password.typeText(String(c))};password.typeText("\n");let label=app.textFields["WebDAV连接名称"];tap(label);for c in presetName{label.typeText(String(c))};label.typeText("\n");XCTAssertEqual(label.value as? String,presetName);tap(app.buttons["验证并保存WebDAV"]);XCTAssertTrue(app.buttons["刷新WebDAV目录"].waitForExistence(timeout:20));let closeDAV=app.buttons["收起WebDAV"];XCTAssertTrue(waitForHittable(closeDAV,timeout:10));closeDAV.tap();XCTAssertTrue(closeDAV.waitForNonExistence(timeout:10));_=dismissPasswordSuggestion(in:app)
    cloud();let account=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","备份连接："+presetName)).firstMatch;tap(account);let directory=app.textFields["云备份相对目录"];reach(directory);replaceText(directory,with:"public-settings-backup-"+String(Int(Date().timeIntervalSince1970))+"/");tap(app.buttons["cloud-backup-save"]);message("备份目录已保存");tap(app.buttons["cloud-backup-upload"]);message("备份已上传并通过回读摘要与格式校验");image("Real backup settings uploaded");app.buttons["收起云备份"].tap()
    quality("flac");offsets(0);openSettings(app,page:"typography");tap(app.buttons["lyric-align-left"]);openSettings(app,page:"equalizer");tap(app.buttons["删除预设"+presetName]);tap(app.buttons["eq-builtin-0"]);if enabled.value as? String == "1"{tap(enabled)}
    cloud();tap(app.buttons["cloud-backup-list"]);message("已读取 1 个JSON备份");tap(app.buttons["cloud-backup-preview-0"]);message("设置：包含 · EQ预设 1 · 单曲歌词偏移 1");image("Real backup settings verified preview");tap(app.buttons["cloud-backup-restore"]);XCTAssertTrue(app.alerts["恢复云端备份？"].waitForExistence(timeout:5));image("Real backup cloud settings confirmation");app.alerts.buttons["确认恢复云备份"].tap();message("本机音乐库与播放统计已恢复");app.buttons["收起云备份"].tap()
    openSettings(app,page:"playback");let restoredQuality=radio("128k");reach(restoredQuality);XCTAssertTrue(restoredQuality.isSelected);image("Real backup playback preference restored");offsets(100,verify:true)
    openSettings(app,page:"typography");reach(app.buttons["lyric-align-center"]);XCTAssertEqual(app.buttons["lyric-align-center"].label,"居中 ✓");openSettings(app,page:"equalizer");XCTAssertEqual(enabled.value as? String,"1");XCTAssertTrue(app.buttons[presetName].isSelected,"Restored preset must match before any scroll gesture");reach(app.buttons[presetName]);XCTAssertTrue(app.buttons[presetName].isSelected);image("Real backup custom EQ restored")
    quality("flac");localRestore(cancel:true);openSettings(app,page:"playback");reach(radio("flac"));XCTAssertTrue(radio("flac").isSelected);localRestore(cancel:false)
    app.terminate();app.launch();openSettings(app,page:"playback");reach(restoredQuality);XCTAssertTrue(restoredQuality.isSelected);offsets(100,verify:true);openSettings(app,page:"equalizer");XCTAssertEqual(enabled.value as? String,"1");XCTAssertTrue(app.buttons[presetName].isSelected,"Restored preset must match before any scroll gesture");reach(app.buttons[presetName]);XCTAssertTrue(app.buttons[presetName].isSelected);image("Real backup settings after restart")
    openSettings(app,page:"storage");tap(app.buttons["open-listening-statistics"]);let row=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","statistics-row-")).firstMatch;reach(row);XCTAssertTrue(row.label.contains("播放 1 次"));row.tap();app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(6));app.buttons["暂停"].firstMatch.tap();image("Real backup actual playback after restore");tap(app.buttons["收起播放页"].firstMatch)
  }

  func testLiveRestoredTimeline() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<18{if element.isHittable{return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func progress()->XCUIElement{app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch}
    func checkCold(_ name:String){XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:15));let item=progress();reach(item);XCTAssertTrue((item.value as? String ?? "").contains("/ 3:53"));XCTAssertFalse(item.isEnabled,"Metadata must never enable native seeking before prepare");XCTAssertFalse(app.buttons["暂停"].firstMatch.exists);image(name)}
    func layout(_ id:String){let close=app.buttons["收起播放页"].firstMatch;reach(close);close.tap();openSettings(app,page:"skins");let item=app.descendants(matching:.any).matching(identifier:"player-layout-"+id).firstMatch;reach(item);item.tap();XCTAssertTrue(app.staticTexts["settings-title-skins"].waitForNonExistence(timeout:10));app.buttons["打开播放页"].firstMatch.tap()}
    selectClassicSourcePlayback(in:app);openSettings(app,page:"storage");let entry=app.buttons["open-listening-statistics"];reach(entry);entry.tap();app.buttons["清空本机听歌统计"].tap();app.alerts.buttons["清空"].tap();XCTAssertTrue(app.staticTexts["播放统计已清空"].waitForExistence(timeout:10));app.buttons["收起听歌统计"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;reach(local);local.tap();app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))
    let field=app.textFields["搜索本地歌曲艺术家专辑"];field.tap();for c in "Shape of You"{field.typeText(String(c))};XCTAssertEqual(field.value as? String,"Shape of You");field.typeText("\n");app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(6));app.buttons["暂停"].firstMatch.tap();let nativeValue=progress().value as? String ?? "";XCTAssertTrue(nativeValue.contains("/ 3:53"));let savedPosition=nativeValue.components(separatedBy:" / ").first
    app.terminate();app.launch();app.buttons["打开播放页"].firstMatch.tap();checkCold("Real restored timeline classic paused");XCTAssertEqual((progress().value as? String)?.components(separatedBy:" / ").first,savedPosition)
    layout("am");checkCold("Real restored timeline AM paused");layout("wave");checkCold("Real restored timeline wave paused");let ring=app.descendants(matching:.any).matching(identifier:"wave-seek-ring").firstMatch;XCTAssertTrue(ring.waitForExistence(timeout:10));XCTAssertTrue((ring.value as? String ?? "").contains("/ 3:53"));XCTAssertFalse(ring.isEnabled)
    app.buttons["播放"].firstMatch.tap();XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"wave-spectrum-bars").firstMatch.waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertTrue(progress().isEnabled);XCTAssertTrue(ring.isEnabled);app.buttons["暂停"].firstMatch.tap();image("Real restored timeline native duration after explicit playback")
    layout("classic");let expected=(progress().value as? String)?.components(separatedBy:" / ").first;app.terminate();app.launch();app.buttons["打开播放页"].firstMatch.tap();checkCold("Real restored timeline second restart");XCTAssertEqual((progress().value as? String)?.components(separatedBy:" / ").first,expected)
  }

  func testLiveThemeConfig() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<18{if element.isHittable{return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func item(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func tap(_ id:String){let element=item(id);reach(element);element.tap()}
    selectClassicSourcePlayback(in:app);app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let local=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;reach(local);local.tap();app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))
    let field=app.textFields["搜索本地歌曲艺术家专辑"];field.tap();for c in "Shape of You"{field.typeText(String(c))};XCTAssertEqual(field.value as? String,"Shape of You");field.typeText("\n");app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4));app.buttons["暂停"].firstMatch.tap();image("Real theme actual public playback before import");app.buttons["收起播放页"].firstMatch.tap()
    openSettings(app,page:"appearance");let cover=app.switches["appearance-cover-color"];reach(cover);if cover.value as? String == "1"{cover.tap()};XCTAssertEqual(cover.value as? String,"0")
    openSettings(app,page:"background");tap("visual-blush");tap("background-solid");XCTAssertTrue(item("visual-blush").isSelected);image("Real theme original configuration")
    tap("appearance-export-theme");let saveActivity=app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Save to Files","存储到文件","儲存到檔案","保存到“文件”"])).firstMatch;for _ in 0..<5{if saveActivity.exists&&saveActivity.isHittable{break};app.swipeUp()};guard saveActivity.waitForExistence(timeout:15) else{let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual theme export share hierarchy";tree.lifetime = .keepAlways;add(tree);XCTFail("Actual OS Save to Files must be available");return};saveActivity.tap()
    let phone=app.cells.matching(NSPredicate(format:"label IN %@",["On My iPhone","我的iPhone","我的 iPhone","在我的 iPhone"])).firstMatch;if phone.waitForExistence(timeout:3){phone.tap()};let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus UITest Fixtures")).firstMatch;if folder.waitForExistence(timeout:3){folder.tap()}
    let filename=app.textFields.firstMatch;XCTAssertTrue(filename.waitForExistence(timeout:10));let actualName=filename.value as? String ?? "";XCTAssertTrue(actualName.hasPrefix("nexus-theme-"));image("Real theme OS save actual exported file");let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save","保存","儲存","存储"])).firstMatch;XCTAssertTrue(save.waitForExistence(timeout:10));XCTAssertTrue(save.isEnabled);save.tap();XCTAssertTrue(item("appearance-export-theme").waitForExistence(timeout:15))
    tap("settings-back");openSettings(app,page:"appearance");reach(cover);cover.tap();XCTAssertEqual(cover.value as? String,"1");openSettings(app,page:"background");tap("visual-mint");tap("background-gradient");XCTAssertTrue(item("visual-mint").isSelected)
    func chooseActualExport(){tap("appearance-import-theme");selectLocalFixture(actualName.components(separatedBy:".json").first!,in:app);XCTAssertTrue(app.alerts["导入主题配置"].waitForExistence(timeout:15))}
    chooseActualExport();image("Real theme import preview cancel");app.alerts.buttons["取消"].tap();XCTAssertTrue(item("visual-mint").isSelected);XCTAssertTrue(item("background-gradient").isSelected)
    chooseActualExport();app.alerts.buttons["应用主题"].tap();let success=app.alerts["主题已导入"];XCTAssertTrue(success.waitForExistence(timeout:15));XCTAssertEqual(success.buttons.count,1);success.buttons.firstMatch.tap();XCTAssertTrue(item("visual-blush").isSelected);XCTAssertTrue(item("background-solid").isSelected);image("Real theme restored actual configuration")
    tap("settings-back");app.terminate();app.launch();openSettings(app,page:"appearance");reach(cover);XCTAssertEqual(cover.value as? String,"0");openSettings(app,page:"background");XCTAssertTrue(item("visual-blush").waitForExistence(timeout:10));XCTAssertTrue(item("visual-blush").isSelected);XCTAssertTrue(item("background-solid").isSelected);image("Real theme restored after restart")
    XCUIDevice.shared.orientation = .landscapeLeft
    reach(item("appearance-import-theme"));XCTAssertTrue(app.frame.contains(item("appearance-export-theme").frame));image("Real theme landscape action reachability");XCUIDevice.shared.orientation = .portrait
    tap("settings-back");app.buttons["打开播放页"].firstMatch.tap();XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10));app.buttons["播放"].firstMatch.tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4));app.buttons["暂停"].firstMatch.tap();image("Real theme actual playback after restore")
  }

  func testLiveDownloadQuality() throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func item(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:15));for _ in 0..<24{if element.isHittable{return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func tap(_ id:String){let element=item(id);reach(element);element.tap()}
    func summary(_ text:String){let ready=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@",text),object:app.staticTexts["download-platform-quality-summary"]);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:15),.completed)}
    func openQuality(){openSettings(app,page:"downloads");tap("download-quality-open")}
    func choose(_ platform:String,_ quality:String){tap("download-platform-"+platform);tap("download-quality-"+quality);summary(quality=="follow" ? "跟随播放设置":quality)}
    openQuality();choose("wy","128k");image("Real NetEase download preference 128k")
    choose("tx","320k");image("Real QQ independent download preference 320k")
    choose("tx","follow");tap("download-platform-wy");summary("128k");image("Real resetting QQ preserves NetEase preference");choose("tx","320k")
    app.terminate();app.launch();openQuality();summary("128k");tap("download-platform-tx");summary("320k");image("Real platform download preferences restored")
    openSettings(app,page:"playback");let playback320=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","320k")).firstMatch;reach(playback320);playback320.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:playback320)],timeout:15),.completed);image("Real playback preference separately 320k")
    let automatic=app.buttons["automatic-online-matching"];reach(automatic);let wasAutomatic=automatic.label.hasSuffix("开启")
    if wasAutomatic{automatic.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","关闭"),object:automatic)],timeout:15),.completed)}
    openSettings(app,page:"downloads");tap("settings-open-downloadTasks");let count=app.staticTexts["offline-task-summary"];XCTAssertTrue(count.waitForExistence(timeout:15));XCTAssertTrue(count.label.contains("2 个已保存"))
    let remove=app.buttons["删除离线文件：Shape of You · Ed Sheeran"];reach(remove);remove.tap();XCTAssertTrue(app.alerts["删除离线文件？"].waitForExistence(timeout:5));app.alerts.buttons["删除"].tap()
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","1 个已保存"),object:count)],timeout:20),.completed)
    let player=app.buttons["打开播放页"].firstMatch;reach(player);player.tap();let save=app.buttons["保存离线"];reach(save);save.tap();finishPlayerDownload(app);let close=app.buttons["收起播放页"].firstMatch;reach(close);close.tap()
    openSettings(app,page:"downloads");tap("settings-open-downloadTasks");XCTAssertTrue(count.waitForExistence(timeout:15))
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","2 个已保存"),object:count)],timeout:240),.completed);image("Real download with independent preference saved")
    openSettings(app,page:"playback");reach(playback320);XCTAssertTrue(playback320.isSelected);image("Real download preserves playback preference")
    let playback128=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","128k")).firstMatch;reach(playback128);playback128.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:playback128)],timeout:15),.completed);image("Real prior playback preference restored")
    if wasAutomatic{reach(automatic);automatic.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","开启"),object:automatic)],timeout:15),.completed)}
    app.terminate();app.launch();openQuality();summary("128k");tap("download-platform-tx");summary("320k");image("Real download policy persisted after actual transfer")
  }

  func testLiveDownloadDestination() throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func item(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:15));for _ in 0..<24{if element.isHittable || (element.elementType == .staticText && !element.frame.isEmpty && element.frame.minY>=110 && element.frame.maxY<=app.frame.height*0.8){return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func tap(_ id:String){let element=item(id);reach(element);element.tap()}
    func summary(_ value:String){XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@",value),object:app.staticTexts["download-destination-summary"])],timeout:15),.completed)}
    func stop(){tap("download-destination-forget");XCTAssertTrue(app.alerts["停止自动另存？"].waitForExistence(timeout:5));app.alerts.buttons["停止另存"].tap();summary("未选择")}
    openSettings(app,page:"downloads");reach(item("download-destination-choose"));if item("download-destination-forget").exists{summary("Nexus UITest Fixtures");stop()};summary("未选择");image("Real destination no grant")
    tap("download-destination-choose");let browser=app.descendants(matching:.any).matching(identifier:"Browse View (Picker)").firstMatch;XCTAssertTrue(browser.waitForExistence(timeout:20));image("Real destination actual folder picker before cancellation")
    // iOS 26 exposes an inaccessible Cancel proxy over the More item.
    // Its real folder picker is a sheet beginning at y=69 on 430x932.
    app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.085)).press(forDuration:0.1,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.8)))
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"hittable == true AND enabled == true"),object:item("download-destination-choose"))],timeout:15),.completed);summary("未选择");image("Real destination picker cancellation preserves default")
    tap("download-destination-choose")
    let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus UITest Fixtures")).firstMatch,open=app.buttons.matching(NSPredicate(format:"label IN %@",["打开","Open","选择","Choose"])).firstMatch
    let root=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.browsingRoot Source: com.apple.FileProvider.LocalStorage, Title: Nexus UITest Fixtures")).firstMatch
    var picked=false,entered=false
    XCTAssertTrue(browser.waitForExistence(timeout:25),"Cancellation must allow a fresh native folder picker")
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND hittable == true"),object:open)],timeout:15),.completed)
    image("Real destination actual folder picker for grant")
    let nativeHierarchy=XCTAttachment(string:app.debugDescription);nativeHierarchy.name="Actual destination picker accessibility";nativeHierarchy.lifetime = .keepAlways;add(nativeHierarchy)
    for _ in 0..<24 {
      let title=app.navigationBars.descendants(matching:.any).matching(NSPredicate(format:"label == %@","Nexus UITest Fixtures")).firstMatch
      if (entered || root.exists || title.exists)&&open.exists&&open.isEnabled{open.tap();picked=true;break}
      if folder.exists&&folder.isHittable{folder.tap();entered=true}
      else if let phone=app.cells.matching(NSPredicate(format:"label IN %@",["我的iPhone","我的 iPhone","在我的 iPhone","On My iPhone"])).allElementsBoundByIndex.first(where:{$0.isHittable}){phone.tap()}
      else {
        let back=app.navigationBars.buttons["BackButton"].firstMatch
        let browse=app.buttons.matching(NSPredicate(format:"label IN %@",["浏览","Browse"])).firstMatch
        if back.exists&&back.isHittable{back.tap()}else if browse.exists&&browse.isHittable{browse.tap()}
      }
      RunLoop.current.run(until:Date().addingTimeInterval(2))
    }
    if !picked{image("Real destination folder grant failure");let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.lifetime = .keepAlways;add(hierarchy)}
    XCTAssertTrue(picked)
    let allow=app.alerts.buttons.matching(NSPredicate(format:"label IN %@",["允许","Allow"])).firstMatch;if allow.waitForExistence(timeout:2){allow.tap()};summary("Nexus UITest Fixtures");image("Real destination selected actual writable folder")
    app.terminate();app.launch();openSettings(app,page:"downloads");reach(app.staticTexts["download-destination-summary"]);summary("Nexus UITest Fixtures");image("Real destination bookmark retained after restart")
    tap("settings-open-downloadTasks");let count=app.staticTexts["offline-task-summary"];XCTAssertTrue(count.waitForExistence(timeout:15));XCTAssertTrue(count.label.contains("2 个已保存"));let remove=app.buttons["删除离线文件：Shape of You · Ed Sheeran"];reach(remove);remove.tap();XCTAssertTrue(app.alerts["删除离线文件？"].waitForExistence(timeout:5));app.alerts.buttons["删除"].tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","1 个已保存"),object:count)],timeout:20),.completed)
    let player=app.buttons["打开播放页"].firstMatch;reach(player);player.tap();let save=app.buttons["保存离线"];reach(save);save.tap();finishPlayerDownload(app);let close=app.buttons["收起播放页"].firstMatch;reach(close);close.tap()
    openSettings(app,page:"downloads");tap("settings-open-downloadTasks");let saved=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已另存 4 个文件")).firstMatch;XCTAssertTrue(saved.waitForExistence(timeout:240));reach(saved);image("Real destination automatic four file copy after actual download")
    let record=String(saved.identifier.dropFirst("offline-delivery-".count));tap("offline-delivery-save-"+record);let name=app.staticTexts["offline-delivery-name-"+record];XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@"," (2).mp3"),object:name)],timeout:90),.completed);reach(name);image("Real destination collision group uses second suffix")
    app.terminate();app.launch();openSettings(app,page:"downloads");tap("settings-open-downloadTasks");XCTAssertTrue(name.waitForExistence(timeout:15));XCTAssertTrue(name.label.contains(" (2).mp3"));reach(name);image("Real destination completed copy retained without recopy")
    openSettings(app,page:"downloads");stop();image("Real destination forgotten without deleting copies");app.terminate();app.launch();openSettings(app,page:"downloads");reach(app.staticTexts["download-destination-summary"]);summary("未选择");image("Real destination stopped after restart")
  }

  func testLiveManagedDownloadAttachments() throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func item(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:15));for _ in 0..<24{if element.isHittable || (element.elementType == .staticText && !element.frame.isEmpty && element.frame.minY>=110 && element.frame.maxY<=app.frame.height*0.8){return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func tap(_ id:String){let element=item(id);reach(element);element.tap()}
    openSettings(app,page:"downloads")
    for id in ["downloadAttachLyrics","downloadAttachCover","downloadAttachMetadata"]{let control=app.switches["download-attach-"+id];reach(control);if control.value as? String != "1"{control.tap()};XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","1"),object:control)],timeout:10),.completed)}
    tap("download-cover-open");tap("download-cover-platform-wy");tap("download-cover-size-256");image("Real managed download attachment policy before enqueue");tap("download-cover-open");tap("settings-open-downloadTasks")
    let count=app.staticTexts["offline-task-summary"];XCTAssertTrue(count.waitForExistence(timeout:15));XCTAssertTrue(count.label.contains("2 个已保存"))
    let remove=app.buttons["删除离线文件：Shape of You · Ed Sheeran"];reach(remove);remove.tap();XCTAssertTrue(app.alerts["删除离线文件？"].waitForExistence(timeout:5));app.alerts.buttons["删除"].tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","1 个已保存"),object:count)],timeout:20),.completed)
    let player=app.buttons["打开播放页"].firstMatch;reach(player);player.tap();let saveOffline=app.buttons["保存离线"];reach(saveOffline);saveOffline.tap();finishPlayerDownload(app);let close=app.buttons["收起播放页"].firstMatch;reach(close);close.tap()
    openSettings(app,page:"downloads");tap("settings-open-downloadTasks");XCTAssertTrue(count.waitForExistence(timeout:15));XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","2 个已保存"),object:count)],timeout:240),.completed)
    let ready=app.staticTexts.matching(NSPredicate(format:"label == %@","附加文件 · 已保存")).firstMatch;XCTAssertTrue(ready.waitForExistence(timeout:90));reach(ready);image("Real managed companions saved after actual audio download")
    app.terminate();app.launch();openSettings(app,page:"downloads");tap("settings-open-downloadTasks");XCTAssertTrue(ready.waitForExistence(timeout:15));reach(ready);image("Real managed companions retained after restart")
    let export=app.buttons["导出音频文件：Shape of You · Ed Sheeran"];reach(export);export.tap()
    let activity=app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Save to Files","存储到文件","儲存到檔案","保存到“文件”"])).firstMatch;for _ in 0..<5{if activity.waitForExistence(timeout:2)&&activity.isHittable{break};app.swipeUp()};XCTAssertTrue(activity.waitForExistence(timeout:30));image("Real managed companions system share");activity.tap()
    let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save","Export","保存","存储","导出","儲存"])).firstMatch;XCTAssertTrue(save.waitForExistence(timeout:60))
    let phone=app.cells.matching(NSPredicate(format:"label IN %@",["On My iPhone","我的iPhone","我的 iPhone","在我的 iPhone"])).firstMatch;if phone.exists&&phone.isHittable{phone.tap()};let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus UITest Fixtures")).firstMatch;if folder.waitForExistence(timeout:3){folder.tap()};image("Real managed companions actual OS save");XCTAssertTrue(save.isEnabled);save.tap();XCTAssertFalse(app.buttons["好"].waitForExistence(timeout:3));XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:export)],timeout:20),.completed);XCTAssertTrue(count.label.contains("2 个已保存"));reach(ready);image("Real managed companions export keeps original audio")
  }

  func testLiveDownloadCoverLarge() throws { try liveDownloadCoverSize(1000, checkPlatforms: true) }
  func testLiveDownloadCoverSmall() throws { try liveDownloadCoverSize(256, checkPlatforms: false) }
  private func liveDownloadCoverSize(_ maximum:Int, checkPlatforms:Bool) throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func item(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:15));for _ in 0..<24{if element.isHittable{return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func tap(_ id:String){let element=item(id);reach(element);element.tap()}
    func summary(_ text:String){XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@",text),object:app.staticTexts["download-cover-size-summary"])],timeout:15),.completed)}
    func openCover(){openSettings(app,page:"downloads");tap("download-cover-open")}
    openCover();tap("download-cover-platform-wy");tap("download-cover-size-\(maximum)");summary("\(maximum)");image("Real cover NetEase longest edge \(maximum)")
    if checkPlatforms {
      tap("download-cover-platform-tx");tap("download-cover-size-1200");summary("1200");image("Real cover independent QQ 1200")
      tap("download-cover-platform-kw");tap("download-cover-size-500");summary("500");image("Real cover independent Kuwo 500")
      tap("download-cover-platform-tx");tap("download-cover-size-default");summary("默认最长边512");tap("download-cover-platform-wy");summary("\(maximum)");image("Real cover reset QQ preserves NetEase");tap("download-cover-platform-tx");tap("download-cover-size-1200");summary("1200")
    }
    app.terminate();app.launch();openCover();summary("\(maximum)");image("Real cover selected size restored \(maximum)")
    if checkPlatforms{tap("download-cover-platform-tx");summary("1200");tap("download-cover-platform-kw");summary("500");tap("download-cover-platform-wy");summary("\(maximum)")}
    tap("download-cover-open")
    for id in ["downloadAttachLyrics","downloadAttachCover","downloadAttachMetadata"]{let control=app.switches["download-attach-"+id];reach(control);if control.value as? String != "1"{control.tap()};XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","1"),object:control)],timeout:10),.completed)}
    tap("settings-open-downloadTasks");let count=app.staticTexts["offline-task-summary"];XCTAssertTrue(count.waitForExistence(timeout:15));XCTAssertTrue(count.label.contains("2 个已保存"))
    let export=app.buttons["导出音频文件：Shape of You · Ed Sheeran"];reach(export);export.tap()
    let activity=app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Save to Files","存储到文件","儲存到檔案","保存到“文件”"])).firstMatch
    for _ in 0..<5{if activity.waitForExistence(timeout:2)&&activity.isHittable{break};app.swipeUp()};XCTAssertTrue(activity.waitForExistence(timeout:30));image("Real cover prepared actual four files \(maximum)");activity.tap()
    let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save","Export","保存","存储","导出","儲存"])).firstMatch;XCTAssertTrue(save.waitForExistence(timeout:60))
    let phone=app.cells.matching(NSPredicate(format:"label IN %@",["On My iPhone","我的iPhone","我的 iPhone","在我的 iPhone"])).firstMatch;if phone.exists&&phone.isHittable{phone.tap()}
    let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus UITest Fixtures")).firstMatch;if folder.waitForExistence(timeout:3){folder.tap()}
    image("Real cover actual OS four file save \(maximum)");XCTAssertTrue(save.isEnabled);save.tap()
    XCTAssertFalse(app.buttons["好"].waitForExistence(timeout:3));XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:export)],timeout:20),.completed);XCTAssertTrue(count.label.contains("2 个已保存"));image("Real cover saved with two originals retained \(maximum)")
  }

  func testLiveDownloadAttachments() throws {
    XCUIDevice.shared.orientation = .portrait;defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<24{if element.isHittable{return};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    let ids=["downloadAttachLyrics","downloadAttachCover","downloadAttachMetadata"]
    openSettings(app,page:"downloads")
    for id in ids {let control=app.switches["download-attach-"+id];reach(control);if control.value as? String != "1"{control.tap()};let enabled=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","1"),object:control);XCTAssertEqual(XCTWaiter.wait(for:[enabled],timeout:10),.completed)}
    image("Real companion export selected options")
    reach(app.staticTexts["download-name-preview"])
    let metadata=app.switches["download-attach-downloadAttachMetadata"];reach(metadata);metadata.tap()
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","0"),object:metadata)],timeout:10),.completed)
    XCTAssertEqual(app.switches["download-attach-downloadAttachLyrics"].value as? String,"1");XCTAssertEqual(app.switches["download-attach-downloadAttachCover"].value as? String,"1");image("Real companion metadata independently disabled")
    metadata.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","1"),object:metadata)],timeout:10),.completed);image("Real companion lower options and naming")
    app.terminate();app.launch();openSettings(app,page:"downloads")
    for id in ids {let control=app.switches["download-attach-"+id];reach(control);XCTAssertEqual(control.value as? String,"1")};image("Real companion export restored options")
    let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap();let summary=app.staticTexts["offline-task-summary"];XCTAssertTrue(summary.waitForExistence(timeout:10));XCTAssertTrue(summary.label.contains("2 个已保存"))
    let export=app.buttons["导出音频文件：Shape of You · Ed Sheeran"];reach(export);export.tap()
    let activity=app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Save to Files","存储到文件","儲存到檔案","保存到“文件”"])).firstMatch
    func openFiles(){for _ in 0..<5{if activity.waitForExistence(timeout:2)&&activity.isHittable{break};app.swipeUp()};XCTAssertTrue(activity.waitForExistence(timeout:15));activity.tap()}
    image("Real four file system share sheet");openFiles()
    let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save","Export","保存","存储","导出","儲存"])).firstMatch
    if !save.waitForExistence(timeout:60){let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual companion preparation or picker failure";tree.lifetime = .keepAlways;add(tree);XCTFail("Real companions must be available and enter OS export");return}
    let phone=app.cells.matching(NSPredicate(format:"label IN %@",["On My iPhone","我的iPhone","我的 iPhone","在我的 iPhone"])).firstMatch;if phone.exists&&phone.isHittable{phone.tap()}
    let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus UITest Fixtures")).firstMatch;if folder.waitForExistence(timeout:3){folder.tap()}
    image("Real four companion files OS export");XCTAssertTrue(save.isEnabled);save.tap()
    if app.buttons["好"].waitForExistence(timeout:5){let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual four file post-save system dialog";tree.lifetime = .keepAlways;add(tree);image("Real four file post-save system dialog");XCTFail("Review actual system completion dialog");return}
    let released=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:export);XCTAssertEqual(XCTWaiter.wait(for:[released],timeout:20),.completed);XCTAssertTrue(summary.label.contains("2 个已保存"));image("Real companion export two originals retained")
    for attempt in 0..<2 {
      reach(export);export.tap();openFiles();XCTAssertTrue(save.waitForExistence(timeout:45));if attempt==0{image("Real four file export before cancellation")}
      for _ in 0..<6 {
        if export.exists && export.isEnabled && summary.isHittable{break}
        let cancel=app.buttons.matching(NSPredicate(format:"label IN %@",["Cancel","取消"])).firstMatch
        if cancel.waitForExistence(timeout:2) && cancel.isHittable{cancel.tap();continue}
        let back=app.buttons["BackButton"];if back.waitForExistence(timeout:2)&&back.isHittable{back.tap();continue}
        let dismiss=app.descendants(matching:.any).matching(identifier:"PopoverDismissRegion").firstMatch
        if dismiss.exists {
          // Observed actual sharing popover occupies y=546...923 on 430x932.
          // Its dismissal container is not itself reported as hittable.
          XCTAssertTrue(activity.waitForExistence(timeout:5));XCTAssertTrue(activity.isHittable);XCTAssertGreaterThan(activity.frame.minY,app.frame.height*0.4)
          if attempt==0{image("Real share popover outside cancellation region")}
          dismiss.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.3)).tap();break
        }
        break
      }
      let cancellationResult=XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:export)],timeout:20)
      if cancellationResult != .completed {let tree=XCTAttachment(string:app.debugDescription);tree.name="Actual failed OS cancellation hierarchy";tree.lifetime = .keepAlways;add(tree);image("Real failed OS cancellation state")}
      XCTAssertEqual(cancellationResult,.completed);XCTAssertTrue(summary.isHittable);XCTAssertTrue(summary.label.contains("2 个已保存"))
    }
    image("Real companion OS cancellation preserves originals")
  }

  func testLiveDownloadNamingExport() throws {
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<20{if element.isHittable{return};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    openSettings(app,page:"downloads");let order=app.descendants(matching:.any).matching(identifier:"download-name-artist-title").firstMatch;reach(order);XCTAssertTrue(order.isSelected);let separator=app.textFields["download-name-separator"];reach(separator);XCTAssertEqual(separator.value as? String,"__")
    let tasks=app.buttons["settings-open-downloadTasks"];reach(tasks);tasks.tap();let summary=app.staticTexts["offline-task-summary"];XCTAssertTrue(summary.waitForExistence(timeout:10));XCTAssertTrue(summary.label.contains("2 个已保存"))
    let export=app.buttons["导出音频文件：Shape of You · Ed Sheeran"];reach(export);export.tap()
    let activity=app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Save to Files","存储到文件","儲存到檔案","保存到“文件”"])).firstMatch
    for _ in 0..<5{if activity.exists&&activity.isHittable{break};app.swipeUp()};XCTAssertTrue(activity.waitForExistence(timeout:15));activity.tap()
    let filename=app.textFields.firstMatch;XCTAssertTrue(filename.waitForExistence(timeout:10));XCTAssertTrue((filename.value as? String ?? "").hasPrefix("Ed Sheeran__Shape of You"));image("Real named audio retained OS export")
    let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save","保存","儲存","存储"])).firstMatch;XCTAssertTrue(save.waitForExistence(timeout:10));save.tap();XCTAssertTrue(summary.waitForExistence(timeout:15));XCTAssertTrue(summary.label.contains("2 个已保存"));image("Real named audio export retained two originals")
    reach(export);export.tap();XCTAssertTrue(activity.waitForExistence(timeout:15));activity.tap();XCTAssertTrue(filename.waitForExistence(timeout:10))
    // iOS 26 exposes BackButton inside a selected folder, with Cancel at
    // the browser root. Use the actual navigation rather than assuming a
    // Cancel item exists on every Files page.
    var cancelled=false
    for _ in 0..<5 {
      if export.exists && export.isEnabled && summary.isHittable{cancelled=true;break}
      let cancel=app.buttons.matching(NSPredicate(format:"label IN %@",["Cancel","取消"])).firstMatch
      if cancel.exists && cancel.isHittable{cancel.tap();cancelled=true;break}
      let back=app.buttons["BackButton"].firstMatch
      if back.waitForExistence(timeout:2){back.tap()}else{
        // Leaving Files can return to the activity popover (observed at
        // y=546..923 on this 430x932 device). Dismiss its real outside region.
        let dismiss=app.descendants(matching:.any).matching(identifier:"PopoverDismissRegion").firstMatch
        if dismiss.exists && dismiss.isHittable{dismiss.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.3)).tap()}
        let returned=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in export.exists && export.isEnabled && summary.isHittable},object:nil);cancelled = XCTWaiter.wait(for:[returned],timeout:5) == .completed;break}
    }
    XCTAssertTrue(cancelled,"OS export cancellation must return to the usable App");XCTAssertTrue(summary.waitForExistence(timeout:15));let released=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:export);XCTAssertEqual(XCTWaiter.wait(for:[released],timeout:15),.completed);XCTAssertTrue(summary.label.contains("2 个已保存"));image("Real named audio OS cancellation preserves originals")
  }

  func testLiveDownloadPolicy() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<20{if element.isHittable{return};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func choose(_ value:Int){let e=app.descendants(matching:.any).matching(identifier:"download-concurrency-\(value)").firstMatch;reach(e);e.tap()}
    func expect(_ value:Int){let ready=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","最多 \(value) 个任务"),object:app.staticTexts["download-concurrency-summary"]);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:15),.completed)}
    func openLocal(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let e=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;reach(e);e.tap()}
    func play(){let clear=app.buttons["清空歌曲筛选"];if clear.exists{clear.tap()};let f=app.textFields["搜索本地歌曲艺术家专辑"];reach(f);f.tap();for c in "Shape of You"{f.typeText(String(c))};XCTAssertEqual(f.value as? String,"Shape of You");f.typeText("\n");app.buttons["local-track-0"].tap();app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].tap();XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4))}
    selectClassicSourcePlayback(in:app);openLocal();app.buttons["导入音频文件"].tap();selectLocalFixture("Shape of You - Ed Sheeran",in:app);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20));play();image("Real download policy actual PCM before settings");app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].tap()
    openSettings(app,page:"downloads");choose(1);expect(1);image("Real download policy recommended one")
    choose(2);XCTAssertTrue(app.alerts["提高下载并发？"].waitForExistence(timeout:5));image("Real download policy two confirmation");app.alerts.buttons["保持当前"].tap();expect(1)
    choose(2);app.alerts.buttons["使用 2 并发"].tap();expect(2);image("Real download policy two saved")
    choose(3);XCTAssertTrue(app.alerts["提高下载并发？"].waitForExistence(timeout:5));image("Real download policy three confirmation");app.alerts.buttons["使用 3 并发"].tap();expect(3);image("Real download policy three saved")
    app.terminate();app.launch();openSettings(app,page:"downloads");reach(app.staticTexts["download-concurrency-summary"]);expect(3);image("Real download policy three after restart");choose(1);expect(1);image("Real download policy lower to one")
    app.terminate();app.launch();openSettings(app,page:"downloads");reach(app.staticTexts["download-concurrency-summary"]);expect(1);image("Real download policy one after restart");openLocal();play();app.buttons["暂停"].firstMatch.tap();image("Real download policy actual PCM after restart")
  }

  func testLiveRetainedAudio() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication();app.launch()
    func image(_ name:String){let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func reach(_ element:XCUIElement){XCTAssertTrue(element.waitForExistence(timeout:10));for _ in 0..<18{if element.isHittable{return};let above=element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:above ? 0.7:0.3)))};XCTAssertTrue(element.isHittable)}
    func tap(_ label:String){let b=app.buttons[label].firstMatch;reach(b);b.tap()}
    func openLocal(){app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();let b=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch;reach(b);b.tap();XCTAssertTrue(app.buttons["local-retained-open"].waitForExistence(timeout:10))}
    func search(_ value:String){let clear=app.buttons["清空歌曲筛选"];if clear.exists{reach(clear);clear.tap()};let field=app.textFields["搜索本地歌曲艺术家专辑"];reach(field);field.tap();for c in value{field.typeText(String(c))};XCTAssertEqual(field.value as? String,value);field.typeText("\n")}
    func hide(){let b=app.buttons["从列表移除"].firstMatch;reach(b);b.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","已从列表移除 1 首")).firstMatch.waitForExistence(timeout:10))}
    selectClassicSourcePlayback(in:app);openLocal();tap("local-retained-open");let all=app.buttons["retained-restore-all"];if all.exists{all.tap();XCTAssertTrue(app.staticTexts["没有保留副本"].waitForExistence(timeout:10))};tap("retained-close");tap("local-scan-open");while app.buttons["local-scan-root-remove-0"].exists{tap("local-scan-root-remove-0")};tap("local-scan-save");tap("local-scan-rescan");let reset=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons["local-scan-rescan"].isEnabled && app.staticTexts["local-scan-message"].label.hasPrefix("扫描完成")},object:nil);XCTAssertEqual(XCTWaiter.wait(for:[reset],timeout:45),.completed);tap("local-scan-close")
    for name in ["Shape of You - Ed Sheeran","Perfect - Ed Sheeran"]{tap("导入音频文件");selectLocalFixture(name,in:app);XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))}
    search("Shape of You");tap("local-track-0");tap("收起本地音频");tap("打开播放页");XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4));image("Real retained actual playback before index removal");tap("收起播放页")
    openLocal();search("Shape of You");hide();search("Perfect");hide();tap("local-retained-open");XCTAssertTrue(app.staticTexts["retained-summary"].label.contains("共 2 首"));image("Real retained two public owned copies")
    tap("删除副本：Shape of You - Ed Sheeran");XCTAssertTrue(app.alerts["删除此设备保留的音频？"].waitForExistence(timeout:5));image("Real retained deletion confirmation");app.alerts.buttons["保留"].tap();XCTAssertTrue(app.staticTexts["retained-summary"].label.contains("共 2 首"))
    tap("删除副本：Shape of You - Ed Sheeran");app.alerts.buttons["删除副本"].tap();let error=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","操作未完成"),object:app.staticTexts["retained-message"]);XCTAssertEqual(XCTWaiter.wait(for:[error],timeout:15),.completed);XCTAssertTrue(app.staticTexts["retained-summary"].label.contains("共 2 首"));image("Real retained playing lease protected")
    tap("删除副本：Perfect - Ed Sheeran");app.alerts.buttons["删除副本"].tap();let deleted=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","共 1 首"),object:app.staticTexts["retained-summary"]);XCTAssertEqual(XCTWaiter.wait(for:[deleted],timeout:15),.completed);XCTAssertFalse(app.buttons["删除副本：Perfect - Ed Sheeran"].exists);image("Real retained nonplaying copy deleted")
    tap("恢复到列表：Shape of You - Ed Sheeran");XCTAssertTrue(app.staticTexts["没有保留副本"].waitForExistence(timeout:10));image("Real retained restored empty manager");tap("retained-close");tap("收起本地音频");tap("打开播放页");XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10));app.buttons["暂停"].firstMatch.tap();tap("收起播放页")
    app.terminate();app.launch();openLocal();search("Shape of You");XCTAssertTrue(app.buttons["local-track-0"].waitForExistence(timeout:10));tap("local-retained-open");XCTAssertTrue(app.staticTexts["没有保留副本"].waitForExistence(timeout:10));image("Real retained empty after restart");tap("retained-close");tap("local-track-0");tap("收起本地音频");tap("打开播放页");XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4));app.buttons["暂停"].firstMatch.tap();image("Real retained restored actual playback after restart");tap("收起播放页")
    openLocal();let clear=app.buttons["清空歌曲筛选"];if clear.exists{clear.tap()};tap("local-scan-open");tap("local-scan-add")
    let folder=app.cells.matching(NSPredicate(format:"label BEGINSWITH %@","Nexus UITest Fixtures")).firstMatch,open=app.buttons.matching(NSPredicate(format:"label IN %@",["打开","Open","选择","Choose"])).firstMatch
    let root=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","DOC.browsingRoot Source: com.apple.FileProvider.LocalStorage, Title: Nexus UITest Fixtures")).firstMatch
    var picked=false,entered=false
    for _ in 0..<24{if (entered || root.exists || app.navigationBars.staticTexts["Nexus UITest Fixtures"].exists)&&open.exists&&open.isEnabled{open.tap();picked=true;break};if folder.exists&&folder.isHittable{folder.tap();entered=true}else if let phone=app.cells.matching(NSPredicate(format:"label IN %@",["我的iPhone","我的 iPhone","在我的 iPhone","On My iPhone"])).allElementsBoundByIndex.first(where:{$0.isHittable}){phone.tap()}else{let browse=app.buttons.matching(NSPredicate(format:"label IN %@",["浏览","Browse"])).firstMatch;if browse.exists&&browse.isHittable{browse.tap()}};RunLoop.current.run(until:Date().addingTimeInterval(2))};XCTAssertTrue(picked)
    let allow=app.alerts.buttons.matching(NSPredicate(format:"label IN %@",["允许","Allow"])).firstMatch;if allow.waitForExistence(timeout:2){allow.tap()};XCTAssertTrue(app.staticTexts["扫描完成 · 2 首"].waitForExistence(timeout:45))
    reach(app.buttons["local-scan-root-remove-0"]);XCTAssertTrue(app.staticTexts["Nexus UITest Fixtures"].exists);tap("local-scan-root-remove-0");tap("local-scan-save");XCTAssertTrue(app.staticTexts["规则已保存，重新扫描后生效"].waitForExistence(timeout:10));tap("local-scan-rescan");XCTAssertTrue(app.staticTexts["扫描完成 · 1 首"].waitForExistence(timeout:45));tap("local-scan-close");search("Shape of You");hide();tap("local-retained-open")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","已移出扫描范围")).firstMatch.exists);XCTAssertTrue(app.staticTexts["retained-summary"].label.contains("共 2 首"));image("Real retained mixed hidden and scan excluded copies")
    tap("retained-restore-all");XCTAssertTrue(app.staticTexts["没有保留副本"].waitForExistence(timeout:10));tap("retained-close");if clear.exists{clear.tap()};tap("local-scan-open");tap("local-scan-rescan");XCTAssertTrue(app.staticTexts["扫描完成 · 2 首"].waitForExistence(timeout:45));XCTAssertFalse(app.buttons["local-scan-root-remove-0"].exists);image("Real retained independent imports survive empty root scan");tap("local-scan-close")
    app.terminate();app.launch();openLocal();XCTAssertTrue(app.staticTexts["local-filter-count"].label.contains("2 / 2 首"));tap("local-retained-open");XCTAssertTrue(app.staticTexts["没有保留副本"].waitForExistence(timeout:10));image("Real retained all restored after final restart");tap("retained-close");search("Perfect");tap("local-track-0");tap("收起本地音频");tap("打开播放页");XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60));RunLoop.current.run(until:Date().addingTimeInterval(4));app.buttons["暂停"].firstMatch.tap();image("Real retained formerly excluded Perfect plays after restart")
  }

  func testLocalPlaylistDualSystem() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let entry=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","本地音频 ·")).firstMatch
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    XCTAssertTrue(entry.waitForExistence(timeout:15));entry.tap()
    // Simulator storage persists across local retries. Clear old favorite
    // flags through the normal row control so this run starts from a known
    // default-playlist count without deleting imported audio.
    for _ in 0..<20{
      let saved=app.buttons["已收藏"].firstMatch
      if !saved.exists{break}
      let before=app.buttons.matching(NSPredicate(format:"label == %@","已收藏")).count
      saved.tap()
      let removed=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons.matching(NSPredicate(format:"label == %@","已收藏")).count == before-1},object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[removed],timeout:5),.completed)
    }
    app.buttons["导入音频文件"].tap()
    selectLocalFixture("Synthetic Tagged Tone",in:app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:15))
    let search=app.textFields["搜索本地歌曲艺术家专辑"];XCTAssertTrue(search.waitForExistence(timeout:8));search.tap();search.typeText("Synthetic");search.typeText("\n")
    let favorite=app.buttons["收藏"].firstMatch
    XCTAssertTrue(favorite.waitForExistence(timeout:8));favorite.tap()
    XCTAssertTrue(app.buttons["已收藏"].firstMatch.waitForExistence(timeout:8))
    app.buttons["歌单"].tap()
    image("Local playlists default list with derived favorite")
    let liked=app.buttons["打开本地歌单：我喜欢的 · 1首"]
    XCTAssertTrue(liked.waitForExistence(timeout:10),"The default device-only playlist must show its local favorite projection")
    liked.tap()
    XCTAssertTrue(app.buttons["local-playlist-track-0"].waitForExistence(timeout:8),"A favorite local file must appear in the default playlist")
    image("Local liked playlist derived detail")
    app.buttons["local-playlist-track-0"].press(forDuration:1.1)
    XCTAssertTrue(app.buttons["local-playlist-batch-action-取消收藏"].waitForExistence(timeout:8))
    app.buttons["local-playlist-batch-cancel-selection"].tap()
    XCTAssertTrue(app.buttons["取消收藏"].firstMatch.waitForExistence(timeout:8))
    app.buttons["取消收藏"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["此本地歌单暂无歌曲"].waitForExistence(timeout:8))
    image("Local liked playlist empty after unfavorite")
    app.buttons["返回本地歌单"].tap()
    XCTAssertTrue(app.buttons["打开本地歌单：我喜欢的 · 0首"].waitForExistence(timeout:8))
    app.buttons["歌曲"].tap()
    app.buttons["收藏"].firstMatch.tap()
    XCTAssertTrue(app.buttons["已收藏"].firstMatch.waitForExistence(timeout:8))
    XCTAssertTrue(app.staticTexts["已收藏（仅本机）"].waitForExistence(timeout:8))
    app.buttons["歌单"].tap()
    XCTAssertTrue(app.buttons["打开本地歌单：我喜欢的 · 1首"].waitForExistence(timeout:8))
    image("Local favorite projection restored")
    app.buttons["歌单"].tap()
    // The device playlist store persists across runs; a run-unique suffix
    // keeps every query unambiguous despite leftovers from failed runs.
    let suffix=Int(Date().timeIntervalSince1970)%100000
    let name="夜跑\(suffix)"
    let field=app.textFields["新本地歌单名称"]
    for _ in 0..<8 {if field.isHittable{break};app.swipeUp()}
    XCTAssertTrue(field.isHittable);field.tap();field.typeText(name)
    app.buttons["local-playlist-create"].tap()
    XCTAssertTrue(app.buttons["返回本地歌单"].waitForExistence(timeout:8),"Creating a local playlist opens its detail")
    XCTAssertTrue(app.buttons["删除歌单"].firstMatch.exists,"A user-created local playlist offers deletion")
    XCTAssertFalse(app.buttons["移除"].firstMatch.waitForExistence(timeout:3),"A fresh local playlist has no songs yet")
    app.buttons["返回本地歌单"].tap()
    liked.tap()
    XCTAssertFalse(app.buttons["删除歌单"].firstMatch.exists,"The default playlist must not offer deletion")
    XCTAssertTrue(app.buttons["返回本地歌单"].waitForExistence(timeout:8))
    app.buttons["返回本地歌单"].tap()
    // Add the imported file through the device-only picker.
    app.buttons["歌曲"].tap()
    let addTo=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","加入歌单")).firstMatch
    XCTAssertTrue(addTo.waitForExistence(timeout:8));addTo.tap()
    let nightRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","添加到本地歌单：\(name)")).firstMatch
    XCTAssertTrue(nightRow.waitForExistence(timeout:8),"The local picker lists local playlists only")
    XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","我喜欢的")).firstMatch.exists,"The local picker excludes the default playlist")
    nightRow.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","已添加到本地歌单「\(name)」")).firstMatch.waitForExistence(timeout:8),"Submitting must close the picker and confirm")
    image("Local picker submitted and closed")
    XCTAssertFalse(nightRow.exists,"Local picker closes after submitting (unlike the search-page picker)")
    app.buttons["歌单"].tap()
    let openNight=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","打开本地歌单：\(name) · ")).firstMatch
    XCTAssertTrue(openNight.waitForExistence(timeout:8))
    image("Local playlists after add");openNight.tap()
    XCTAssertTrue(app.buttons["移除"].firstMatch.waitForExistence(timeout:8),"The added file lives in the local playlist")
    // Device-only deletion has no confirmation dialog and takes effect now.
    app.buttons["删除歌单"].tap()
    XCTAssertEqual(app.alerts.count,0,"Local playlist deletion must not ask for confirmation")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","已删除本地歌单「\(name)」")).firstMatch.waitForExistence(timeout:8))
    XCTAssertTrue(liked.waitForExistence(timeout:8),"The default playlist survives other deletions")
    // Isolation: the library playlist domain never saw the local name.
    app.buttons["收起本地音频"].tap()
    let mine=app.buttons["我的歌单"];XCTAssertTrue(mine.waitForExistence(timeout:8));mine.tap()
    XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",name)).firstMatch.exists,"Library playlists and device playlists stay mutually invisible")
  }

  func testYLocalAudioFileImport() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    openLocalAudioFromLibrary(app)
    app.buttons["导入音频文件"].tap()
    // The picker may restore the previous directory without a Browse button.
    // Use the same real-row navigation as the image/font import paths.
    selectLocalFixture("Synthetic Tagged Tone",in:app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:15))
    app.buttons["专辑"].tap();let albumGroup=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Fixture album")).firstMatch;XCTAssertTrue(albumGroup.waitForExistence(timeout:5));albumGroup.tap()
    app.buttons["艺术家"].tap();let artistGroup=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Fixture artist")).firstMatch;XCTAssertTrue(artistGroup.waitForExistence(timeout:5));artistGroup.tap()
    let song=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Synthetic tagged tone")).firstMatch;XCTAssertTrue(song.waitForExistence(timeout:5));song.tap()
    app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].tap()
    verifyLiveSpectrumOnPlayer(app,timeout:10)
    let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    if app.buttons["暂停"].firstMatch.exists{app.buttons["暂停"].firstMatch.tap()}
    app.terminate();app.launch()
    openLocalAudioFromLibrary(app);XCTAssertTrue(song.waitForExistence(timeout:10));song.tap();app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].tap()
    verifyLiveSpectrumOnPlayer(app,timeout:10);app.buttons["暂停"].firstMatch.tap()
    let close=app.buttons["收起播放页"];for _ in 0..<8 {if close.isHittable{break};app.swipeDown()};close.tap()
    openLocalAudioFromLibrary(app);app.buttons["删除音频"].firstMatch.tap();app.alerts.buttons["删除"].tap()
    XCTAssertTrue(app.staticTexts["音频正在使用或删除失败，原数据保留"].waitForExistence(timeout:5))
    app.buttons["收起本地音频"].tap();app.buttons["打开播放页"].tap()
    // Classic exposes queue mutations directly through its dedicated queue sheet.
    let queue=app.buttons["查看播放队列"]
    XCTAssertTrue(queue.waitForExistence(timeout:10));queue.tap()
    let remove=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","移除")).firstMatch;XCTAssertTrue(remove.waitForExistence(timeout:10));remove.tap()
    openLocalAudioFromLibrary(app);app.buttons["删除音频"].firstMatch.tap();app.alerts.buttons["删除"].tap()
    XCTAssertTrue(app.staticTexts["音频已删除"].waitForExistence(timeout:5));XCTAssertFalse(song.exists)
    app.buttons["收起本地音频"].tap()
  }
  func testFontImportAndLyricStyle() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ element:XCUIElement,up:Bool=true){for _ in 0..<40 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY;let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.65)),end=app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.65 : 0.35));start.press(forDuration:0.05,thenDragTo:end)};XCTAssertTrue(element.isHittable,"Control must scroll into view: \(element.identifier)")}
    func settings(){openSettings(app,page:"typography")}
    settings();let resetInitial=app.buttons["lyric-style-reset"];reach(resetInitial);resetInitial.tap();reach(app.buttons["font-open-global"]);app.buttons["font-open-global"].tap();let importer=app.buttons["font-import"];reach(importer);importer.tap()
    selectLocalFixture("Nexus Fixture.ttf",in:app)
    let global=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","font-global-nexusfont_")).firstMatch
    XCTAssertTrue(global.waitForExistence(timeout:15));reach(global);global.tap();reach(app.buttons["font-open-lyric"]);app.buttons["font-open-lyric"].tap()
    let inherit=app.buttons["font-lyrics-inherit"];reach(inherit,up:false);inherit.tap()
    let globalStatus=app.staticTexts["font-global-status"],lyricStatus=app.staticTexts["font-lyric-status"]
    XCTAssertTrue(globalStatus.label.contains("Nexus Fixture.ttf"));XCTAssertTrue(lyricStatus.label.contains("跟随全局"));XCTAssertTrue(lyricStatus.label.contains("Nexus Fixture.ttf"))
    let preview=XCTAttachment(screenshot:app.screenshot());preview.name="Imported original triangle font with system glyph fallback";preview.lifetime = .keepAlways;add(preview)
    let system=app.buttons["font-lyrics-system"];system.tap();XCTAssertTrue(lyricStatus.label.contains("系统字体"));XCTAssertTrue(globalStatus.label.contains("Nexus Fixture.ttf"));inherit.tap();reach(app.buttons["font-open-display"]);app.buttons["font-open-display"].tap()
    let height=app.buttons["行高倍数＋"];reach(height);height.tap();let spacing=app.buttons["行间距＋"];reach(spacing);spacing.tap();let blur=app.buttons["其他行模糊＋"];reach(blur);blur.tap();app.buttons["lyric-emphasis"].tap()
    let golden=app.buttons["lyric-activeColor-2"];reach(golden,up:false);golden.tap()
    let alignment=app.buttons["lyric-align-center"];reach(alignment)
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:alignment)],timeout:10),.completed)
    alignment.tap()
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:alignment)],timeout:10),.completed,"Confirm the setting was saved before terminating the App")
    app.terminate();app.launch();settings()
    XCTAssertTrue(globalStatus.label.contains("Nexus Fixture.ttf"));XCTAssertTrue(lyricStatus.label.contains("跟随全局"));XCTAssertTrue(lyricStatus.label.contains("Nexus Fixture.ttf"))
    reach(alignment)
    // RN's restored button can expose its selected checkmark label without
    // XCTest's selected trait; verify the same visible saved choice.
    XCTAssertEqual(alignment.label,"居中 ✓","Explicit lyric alignment must survive restart")
    reach(app.staticTexts["lyric-style-blur"]);XCTAssertEqual(app.staticTexts["lyric-style-blur"].label,"其他行模糊：1");XCTAssertTrue(app.buttons["逐字强调：关"].exists)
    // Exercise imported glyphs and persisted styles in the actual player.
    app.terminate();try testZNavidromePlaybackAndCredentials()
    settings();app.buttons["font-open-lyric"].tap()
    let remove=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","font-delete-nexusfont_")).firstMatch;reach(remove);remove.tap();app.alerts.buttons["删除"].tap();
    expectation(for:NSPredicate(format:"label CONTAINS %@","系统字体"),evaluatedWith:globalStatus);waitForExpectations(timeout:10);XCTAssertTrue(lyricStatus.label.contains("跟随全局"));
    reach(app.buttons["font-open-display"]);app.buttons["font-open-display"].tap()
    let reset=app.buttons["lyric-style-reset"];reach(reset);reset.tap();XCTAssertTrue(app.buttons["逐字强调：开"].exists)
    app.terminate();app.launch();settings();app.buttons["font-open-global"].tap();reach(importer);XCTAssertFalse(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","font-delete-nexusfont_")).firstMatch.exists);XCTAssertTrue(globalStatus.label.contains("系统字体"))
  }
  func testAM2PlayerWithLargeText() throws { try verifyAM2Window(largeText:true) }
  func testAM2PlayerWindowRotation() throws { try verifyAM2Window(largeText:false) }
  func testClassicPlayerWindowSafeArea() throws {try verifyAM2Window(largeText:false,classic:true)}
  func testAMPlayerWithLargeText() throws {try verifyAM2Window(largeText:true,am:true)}
  func testAMPlayerWindowRotation() throws {try verifyAM2Window(largeText:false,am:true)}
  func testStageStylesAndWindow() throws {try verifyAM2Window(largeText:false,stage:true)}
  func testStageStylesWithLargeText() throws {try verifyAM2Window(largeText:true,stage:true)}
  func testPhotoArtworkAspectAndFallback() throws {try verifyAM2Window(largeText:false,photo:true,artwork:true)}
  func testPhotoPlayerWindowRotation() throws {try verifyAM2Window(largeText:false,photo:true)}
  func testPhotoPlayerWithLargeText() throws {try verifyAM2Window(largeText:true,photo:true)}

  private func verifyAM2Window(largeText:Bool,classic:Bool=false,am:Bool=false,photo:Bool=false,artwork:Bool=false,stage:Bool=false) throws {
    let app=XCUIApplication();XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    if largeText{app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]}
    app.launch()
    func element(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    if UIDevice.current.userInterfaceIdiom == .pad && !element("app-layout-expanded").waitForExistence(timeout:3){
      let system=XCUIApplication(bundleIdentifier:"com.apple.springboard"),zoom=XCUIApplication(bundleIdentifier:"com.apple.springboard").buttons["Zoom-button"]
      if !zoom.isHittable{let controls=system.buttons["window-controls:com.nexusmusic.app"];XCTAssertTrue(controls.waitForExistence(timeout:5));controls.tap()}
      XCTAssertTrue(zoom.waitForExistence(timeout:5));zoom.tap()
      XCTAssertTrue(element("app-layout-expanded").waitForExistence(timeout:20))
      XCTAssertGreaterThanOrEqual(element("app-layout-expanded").frame.width,768)
    }
    func reveal(_ item:XCUIElement){
      for _ in 0..<30{
        if item.exists && item.isHittable{break}
        let above=item.exists && item.frame.midY<app.frame.midY
        let viewport=app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH %@","settings-viewport-")).firstMatch
        let surface=viewport.exists ? viewport : app
        surface.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.25 : 0.75)).press(forDuration:0.05,thenDragTo:surface.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.75 : 0.25)))
      }
      XCTAssertTrue(item.isHittable)
    }
    if artwork {
      openSettings(app,page:"background")
      let photoName=app.staticTexts["visual-photo-name"];reveal(photoName)
      XCTAssertTrue(photoName.label.contains("尚未导入"),"This isolated artwork scenario requires an empty fixture photo slot")
      let cover=element("player-background-artwork");reveal(cover);cover.tap();XCTAssertTrue(cover.isSelected)
    }
    let fixtureUser=artwork ? "fixture-photo":"fixture-user"
    openSettings(app,page:"skins");let am2=element(classic ? "player-layout-classic":stage ? "player-layout-stage":photo ? "player-layout-photo":am ? "player-layout-am":"player-layout-am2");reveal(am2);am2.tap()
    XCTAssertTrue(waitForGone(app.staticTexts["settings-title-skins"],timeout:10),"Player layout selection must finish dismissing skins page")
    openNavidromeSources(app)
    for (label,value) in [("Navidrome服务器地址","http://127.0.0.1:18439"),("Navidrome用户名",fixtureUser),("Navidrome密码","fixture-password")]{
      let field=label=="Navidrome密码" ? app.secureTextFields[label] : app.textFields[label]
      reveal(field);field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")
    }
    let save=app.buttons["验证并保存连接"];reveal(save);save.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    let rail=element("rail-tab-library");(rail.exists ? rail : element("tab-library")).tap()
    element("tab-private").tap();let account=element("navidrome-account-"+fixtureUser);reveal(account);account.tap()
    let album=element("navidrome-item-album-fixture-album");XCTAssertTrue(album.waitForExistence(timeout:15));album.tap();app.buttons["播放全部"].tap()
    let open=app.buttons["打开播放页"];XCTAssertTrue(open.waitForExistence(timeout:10));open.tap()
    if artwork {
      func fixtureRequests() throws -> [String:Int] {
        let data=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/photo-artwork-fixture-control")!)
        let result=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        return try XCTUnwrap(result["requests"] as? [String:Int])
      }
      func actions(){if !element("photo-quick-actions").exists{app.buttons["photo-actions-toggle"].tap()};XCTAssertTrue(element("photo-quick-actions").waitForExistence(timeout:5))}
      func cycle(_ target:String){
        for _ in 0..<4 {
          let button=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","播放模式：")).firstMatch
          XCTAssertTrue(button.waitForExistence(timeout:5))
          if button.label==target{break}
          let previous=button.label
          button.tap()
          _=XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in button.exists && button.label != previous},object:nil)],timeout:3)
        }
        XCTAssertTrue(app.buttons[target].waitForExistence(timeout:5))
      }
      app.buttons["更多播放控制"].tap();app.buttons["队列与播放选项"].tap()
      let shuffled=app.buttons["随机：开"].exists
      if shuffled{let button=app.buttons["随机：开"];reveal(button);button.tap()}
      let close=app.buttons["收起播放选项"];reveal(close);close.tap()
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !close.exists && app.buttons["暂停"].isHittable},object:nil)],timeout:8),.completed)
      actions();let repeatBefore=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","播放模式：")).firstMatch.label;cycle("播放模式：列表循环")
      if element("photo-quick-actions").exists{app.buttons["photo-actions-toggle"].tap()}
      for (index,kind) in ["portrait","landscape","missing","corrupt","portrait"].enumerated() {
        XCTAssertTrue(app.staticTexts[kind+" artwork tone"].waitForExistence(timeout:10));XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout:10));app.buttons["暂停"].tap()
        let valid=kind=="portrait" || kind=="landscape"
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in ((try? fixtureRequests()[kind]) ?? 0)>0},object:nil)],timeout:10),.completed,"The real cover endpoint must serve the selected fixture")
        if valid {
          var measured: CGRect?,expected:CGFloat=0
          let rendered=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
            let hero=element("photo-hero-image")
            guard hero.exists,let image=BackgroundPixels.decode(XCUIScreen.main.screenshot().pngRepresentation),let bounds=BackgroundPixels.greenBounds(image) else{return false}
            let source=kind=="portrait" ? CGSize(width:64,height:256):CGSize(width:256,height:64)
            let scale=app.frame.width>0 ? CGFloat(image.width)/app.frame.width : 1
            let containerW=hero.frame.width>10 ? hero.frame.width*scale : CGFloat(image.width)
            let containerH=hero.frame.height>10 ? hero.frame.height*scale : CGFloat(image.height)
            expected=16*max(containerW/source.width,containerH/source.height);measured=bounds
            return abs(bounds.width/bounds.height-1)<0.12 && abs(bounds.width/expected-1)<0.2 && abs(bounds.height/expected-1)<0.2
          },object:nil)
          XCTAssertEqual(XCTWaiter.wait(for:[rendered],timeout:12),.completed,"The actual raster circle must remain circular under cover cropping: \(kind), bounds \(String(describing:measured)), expected diameter \(expected)")
        } else {
          XCTAssertFalse(element("photo-hero-image").exists,"404 and corrupt bytes must not retain the preceding track image")
          XCTAssertTrue(app.buttons["播放"].isHittable);openPhotoLyricSource(app)
        }
        let attachment=XCTAttachment(screenshot:XCUIScreen.main.screenshot());attachment.name="Photo artwork \(index) \(kind)";attachment.lifetime = .keepAlways;add(attachment)
        actions();let progress=element("播放进度");XCTAssertTrue(progress.isHittable);XCTAssertTrue(app.buttons["播放"].exists)
        if index<4{app.buttons["下一首"].tap()}else{cycle(repeatBefore);app.buttons["photo-actions-toggle"].tap()}
      }
      app.buttons["更多播放控制"].tap();app.buttons["队列与播放选项"].tap()
      if shuffled{let button=app.buttons["随机：关"];reveal(button);button.tap()}
      reveal(close);close.tap()
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !close.exists && app.buttons["播放"].isHittable},object:nil)],timeout:8),.completed)
      app.buttons["收起播放页"].tap();openNavidromeSources(app)
      let remove=app.buttons["移除连接：fixture-photo"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10));return
    }
    if stage {
      let progress=element("播放进度")
      XCTAssertTrue(progress.waitForExistence(timeout:10))
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"isEnabled == true"),object:progress)],timeout:15),.completed,"Stage track must reach native ready state before pausing to seek")
      XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout:10));app.buttons["暂停"].tap()
      XCTAssertTrue(progress.isHittable)
      progress.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
      expectation(for:NSPredicate(format:"value == %@","1:00 / 2:00"),evaluatedWith:progress);waitForExpectations(timeout:5)
      let viewport=element("stage-lyric-viewport"),group=element("lyric-stage-group"),selector=app.buttons["stage-style-selector"]
      XCTAssertTrue(group.waitForExistence(timeout:10));XCTAssertEqual(group.label,"two")
      XCTAssertGreaterThan(viewport.frame.height,100);XCTAssertTrue(app.frame.insetBy(dx:-1,dy:-1).contains(viewport.frame));XCTAssertTrue(app.buttons["播放"].isHittable);XCTAssertTrue(selector.isHittable)
      selector.tap();let backdrop=app.switches["舞台背景"];XCTAssertTrue(backdrop.waitForExistence(timeout:5));reveal(backdrop)
      let beforeBackdrop=backdrop.value as? String == "1"
      let beforeStyle=["classic","neon","cyberpunk","aurora"].first{element("stage-style-"+$0).isSelected}!
      // IMG_4872 captures the panel with 经典 selected and 动态背景 still on.
      let classicOption=element("stage-style-classic")
      if !classicOption.isSelected{classicOption.tap()}
      if backdrop.value as? String != "1"{backdrop.tap()}
      let stageStyleShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());stageStyleShot.name="Stage style panel";stageStyleShot.lifetime = .keepAlways;add(stageStyleShot)
      // The ink-difference loop below compares every backdrop with the switch off.
      if backdrop.value as? String == "1"{backdrop.tap()}
      let initialClose=app.buttons["收起舞台样式"];reveal(initialClose);initialClose.tap()
      var rendered:[[UInt8]]=[]
      for (id,label) in [("classic","经典"),("neon","霓虹"),("cyberpunk","赛博"),("aurora","炫彩")] {
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in selector.isHittable},object:nil)],timeout:8),.completed)
        selector.tap();let option=element("stage-style-"+id);XCTAssertTrue(option.waitForExistence(timeout:5));reveal(option);option.tap()
        expectation(for:NSPredicate(format:"selected == true"),evaluatedWith:option);waitForExpectations(timeout:5)
        let closeStage=app.buttons["收起舞台样式"];reveal(closeStage);closeStage.tap()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in selector.isHittable && selector.value as? String == label},object:nil)],timeout:8),.completed)
        XCTAssertFalse(element("stage-backdrop").exists);XCTAssertEqual(progress.value as? String,"1:00 / 2:00");XCTAssertTrue(app.buttons["播放"].isHittable)
        let shot=group.screenshot(),image=try XCTUnwrap(BackgroundPixels.decode(shot.pngRepresentation))
        var samples:[UInt8]=[]
        for y in 0..<32{for x in 0..<96{samples += BackgroundPixels.rgba(image,at:CGPoint(x:(CGFloat(x)+0.5)*CGFloat(image.width)/96,y:(CGFloat(y)+0.5)*CGFloat(image.height)/32))}}
        XCTAssertEqual(samples.count,96*32*4)
        if !largeText {for previous in rendered{XCTAssertNotEqual(samples,previous,"Native ink must visibly change with backdrop disabled: \(id)")};rendered.append(samples)}
        let attachment=XCTAttachment(screenshot:XCUIScreen.main.screenshot());attachment.name="Stage native \(id) large \(largeText)";attachment.lifetime = .keepAlways;add(attachment)
      }
      selector.tap();reveal(backdrop);backdrop.tap();let closeStage=app.buttons["收起舞台样式"];reveal(closeStage);closeStage.tap()
      XCTAssertTrue(element("stage-backdrop").waitForExistence(timeout:8))
      app.terminate();app.launch();let reopen=app.buttons["打开播放页"];XCTAssertTrue(reopen.waitForExistence(timeout:10));reopen.tap()
      XCTAssertTrue(selector.waitForExistence(timeout:10));XCTAssertEqual(selector.value as? String,"炫彩");XCTAssertTrue(element("stage-backdrop").exists);XCTAssertTrue(app.buttons["播放"].isHittable)
      if !largeText {
        XCUIDevice.shared.orientation = .landscapeLeft;app.activate()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.frame.width>app.frame.height && app.buttons["播放"].isHittable && selector.isHittable},object:nil)],timeout:15),.completed)
        XCTAssertTrue(app.buttons["选择歌词来源"].isHittable)
        let landscape=XCTAttachment(screenshot:XCUIScreen.main.screenshot());landscape.name="Stage landscape native controls";landscape.lifetime = .keepAlways;add(landscape)
        XCUIDevice.shared.orientation = .portrait;app.activate()
      }
      selector.tap();if !beforeBackdrop{reveal(backdrop);backdrop.tap()};let original=element("stage-style-"+beforeStyle);reveal(original);original.tap();let cleanupClose=app.buttons["收起舞台样式"];reveal(cleanupClose);cleanupClose.tap()
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.buttons["收起播放页"].isHittable && !app.buttons["收起舞台样式"].exists},object:nil)],timeout:8),.completed)
      app.buttons["收起播放页"].tap();openNavidromeSources(app)
      let remove=app.buttons["移除连接：fixture-user"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap();XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10));return
    }
    if photo {
      let viewport=element("photo-lyric-viewport"),list=element("photo-lyrics-list"),info=element("photo-song-info")
      XCTAssertTrue(element("photo-player").waitForExistence(timeout:10))
      XCTAssertTrue(list.waitForExistence(timeout:10))
      let pause=app.buttons["暂停"].firstMatch
      XCTAssertTrue(pause.waitForExistence(timeout:10));pause.tap()
      XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10))
      XCTAssertTrue(app.buttons["播放"].isHittable)
      XCTAssertGreaterThan(viewport.frame.height,100);XCTAssertTrue(app.frame.insetBy(dx:-1,dy:-1).contains(viewport.frame));XCTAssertTrue(app.frame.insetBy(dx:-1,dy:-1).contains(info.frame))
      openPhotoLyricSource(app)
      let portrait=XCTAttachment(screenshot:XCUIScreen.main.screenshot());portrait.name=largeText ? "Photo accessibility lyrics and song controls":"Photo portrait composition";portrait.lifetime = .keepAlways;add(portrait)
      if !largeText {
        XCUIDevice.shared.orientation = .landscapeLeft;app.activate()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in element("photo-horizontal").exists && viewport.frame.height>100},object:nil)],timeout:15),.completed)
        XCTAssertTrue(app.buttons["播放"].isHittable);XCTAssertTrue(app.buttons["更多播放控制"].isHittable);XCTAssertTrue(app.buttons["选择歌词来源"].isHittable)
        let landscape=XCTAttachment(screenshot:XCUIScreen.main.screenshot());landscape.name="Photo landscape lyric column";landscape.lifetime = .keepAlways;add(landscape)
        XCUIDevice.shared.orientation = .portrait;app.activate()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in element("photo-vertical").exists},object:nil)],timeout:15),.completed)
      }
      app.buttons["photo-actions-toggle"].tap();let progress=element("播放进度");XCTAssertTrue(progress.waitForExistence(timeout:5));XCTAssertTrue(progress.isHittable)
      app.buttons["更多播放控制"].tap();XCTAssertTrue(app.buttons["收起播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
      XCTAssertFalse(element("photo-quick-actions").exists,"Opening another presentation clears photo action state")
      let restored=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !app.buttons["收起播放选项"].exists && element("photo-player").exists && app.buttons["播放"].isHittable},object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[restored],timeout:8),.completed,"The native options sheet must finish dismissing and restore the actual photo transport")
      XCTAssertTrue(app.buttons["播放"].isHittable);app.buttons["收起播放页"].tap()
      openNavidromeSources(app);let remove=app.buttons["移除连接：fixture-user"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap()
      XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10));return
    }
    if classic {
      let viewport=element("classic-player-scroll")
      XCTAssertTrue(viewport.waitForExistence(timeout:10))
      XCTAssertGreaterThanOrEqual(viewport.frame.minY,app.frame.minY+20)
      XCTAssertLessThanOrEqual(viewport.frame.maxY,app.frame.maxY-10)
      let openQueue=app.buttons["查看播放队列"].firstMatch
      reveal(openQueue);openQueue.tap()
      let closeQueue=app.buttons["收起队列"];XCTAssertTrue(closeQueue.waitForExistence(timeout:10));closeQueue.tap()
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:closeQueue)],timeout:10),.completed)
      XCTAssertGreaterThanOrEqual(viewport.frame.minY,app.frame.minY+20)
      let portrait=XCTAttachment(screenshot:XCUIScreen.main.screenshot());portrait.name="Classic scrolled portrait safe viewport after queue";portrait.lifetime = .keepAlways;add(portrait)
      XCUIDevice.shared.orientation = .landscapeLeft;app.activate()
      var frames=""
      let rotated=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
        let window=app.frame,frame=viewport.frame;frames="window: \(window), viewport: \(frame)"
        let side:CGFloat=UIDevice.current.userInterfaceIdiom == .pad ? 0:20
        return window.width>window.height && frame.minX>=window.minX+side && frame.maxX<=window.maxX-side && frame.maxY<=window.maxY-10
      },object:app)
      let result=XCTWaiter.wait(for:[rotated],timeout:15)
      let landscape=XCTAttachment(screenshot:XCUIScreen.main.screenshot());landscape.name="Classic scrolled landscape safe viewport";landscape.lifetime = .keepAlways;add(landscape)
      XCTAssertEqual(result,.completed,frames)
      XCUIDevice.shared.orientation = .portrait;app.activate()
      let restored=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.frame.height>app.frame.width && viewport.frame.minY>=app.frame.minY+20 && viewport.frame.maxY<=app.frame.maxY-10},object:app)
      XCTAssertEqual(XCTWaiter.wait(for:[restored],timeout:15),.completed)
      let close=app.buttons["收起播放页"];reveal(close);close.tap()
      openNavidromeSources(app);let remove=app.buttons["移除连接：fixture-user"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap()
      XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10))
      return
    }
    let progressBeforePause=element("播放进度")
    if progressBeforePause.waitForExistence(timeout:10) {
      _ = XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"isEnabled == true"),object:progressBeforePause)],timeout:15)
    }
    XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout:10));app.buttons["暂停"].tap()
    let lyrics=app.buttons[am ? "am-content-lyrics":"am2-content-lyrics"];XCTAssertTrue(lyrics.isHittable);lyrics.tap()
    XCTAssertTrue(element(am ? "am-lyrics-list":"am2-lyrics-list").waitForExistence(timeout:10))
    let progress=element("播放进度"),beforeScroll=progress.value as? String
    let line=app.buttons["定位歌词：Synthetic lyric two"].firstMatch;XCTAssertTrue(line.waitForExistence(timeout:10))
    let lyricList=element(am ? "am-lyrics-list":"am2-lyrics-list")
    for _ in 0..<5 {if line.isHittable{break};lyricList.swipeUp()}
    XCTAssertEqual(progress.value as? String,beforeScroll,"Scrolling lyrics must keep the paused playback position")
    let beforeTap=XCTAttachment(screenshot:app.screenshot());beforeTap.name=am ? "AM actual lyric before double tap":"AM2 actual lyric before double tap";beforeTap.lifetime = .keepAlways;add(beforeTap)
    XCTAssertTrue(line.isHittable);line.doubleTap()
    expectation(for:NSPredicate(format:"value == %@","0:06 / 2:00"),evaluatedWith:progress);waitForExpectations(timeout:5)
    XCTAssertEqual(progress.value as? String,"0:06 / 2:00")
    if am && largeText {
      let startVisible=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in line.frame.minY>=lyricList.frame.minY-1 && line.frame.minY<lyricList.frame.maxY-30},object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[startVisible],timeout:10),.completed,"An oversized AM lyric must show its beginning, rather than centering a clipped middle fragment")
    }
    let play=app.buttons["播放"];XCTAssertTrue(play.isHittable);XCTAssertLessThanOrEqual(play.frame.maxY,app.frame.maxY)
    let portrait=XCTAttachment(screenshot:app.screenshot());portrait.name=am ? "AM actual lyrics and transport large text \(largeText)" : largeText ? "AM2 accessibility XXXL actual lyrics and transport" : "AM2 portrait actual lyrics and transport";portrait.lifetime = .keepAlways;add(portrait)
    if !largeText{
      line.press(forDuration:0.7)
      let closeLyrics=app.buttons["收起全部歌词"];XCTAssertTrue(closeLyrics.waitForExistence(timeout:5));closeLyrics.tap()
      XCTAssertEqual(progress.value as? String,"0:06 / 2:00","Long press opens settings without seeking")
    }
    if !largeText{
      XCUIDevice.shared.orientation = .landscapeLeft
      let rotated=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.frame.width>app.frame.height && element(am ? "am-horizontal":"am2-horizontal").exists},object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:15),.completed)
      XCTAssertTrue(play.isHittable,"Landscape transport must fit in its column")
      XCTAssertTrue(app.buttons["选择歌词来源"].firstMatch.isHittable,"Landscape lyric source must fit in its column")
      var previousPanel=CGRect.zero,stableFrames=0
      let settled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
        let panel=element(am ? "am-body":"am2-content-panel").frame
        stableFrames=panel==previousPanel ? stableFrames+1:0;previousPanel=panel
        return (am ? panel.width>100 : panel.minX>app.frame.width*0.4) && panel.height>100 && stableFrames>=2
      },object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:10),.completed,"Capture the final native columns after rotation settles")
      let landscape=XCTAttachment(screenshot:app.screenshot());landscape.name=am ? "AM native landscape body and transport":"AM2 native landscape columns and transport";landscape.lifetime = .keepAlways;add(landscape)
      let display=XCTAttachment(screenshot:XCUIScreen.main.screenshot());display.name=am ? "AM landscape full display":"AM2 landscape full display";display.lifetime = .keepAlways;add(display)
      XCUIDevice.shared.orientation = .portrait
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in app.frame.height>app.frame.width},object:nil)],timeout:10),.completed)
    }
    let dismissPlayer=app.buttons["收起播放页"]
    if !dismissPlayer.exists {
      let returnCover=app.buttons[am ? "am-return-cover":"am2-return-cover"]
      if returnCover.waitForExistence(timeout:5){returnCover.tap()}
      XCTAssertTrue(dismissPlayer.waitForExistence(timeout:5))
    }
    dismissPlayer.tap();openNavidromeSources(app)
    app.buttons["移除连接：fixture-user"].tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10))
    openSettings(app,page:"skins");let classic=element("player-layout-classic");reveal(classic);classic.tap()
  }
  func testNavidromeBrowseHistory() throws {
    let app=XCUIApplication();app.launch()
    func reach(_ element:XCUIElement){
      for _ in 0..<65 {
        if element.exists && element.isHittable {return}
        if element.exists && element.frame.midY.isFinite && element.frame.midY<app.frame.midY {app.swipeDown()} else {app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Navigation control must be reachable: \(element)")
    }
    func tap(_ label:String){let e=app.buttons[label].firstMatch;XCTAssertTrue(e.waitForExistence(timeout:10));reach(e);let ready=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:e);XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:15),.completed);e.tap()}
    func item(_ kind:String,_ id:String)->XCUIElement {app.buttons["navidrome-item-\(kind)-\(id)"].firstMatch}
    func image(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    func type(_ e:XCUIElement,_ value:String){reach(e);e.tap();if let old=e.value as? String,!old.isEmpty && !old.contains("服务器") && !old.contains("用户名"){e.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:old.count))};for c in value{e.typeText(String(c))};e.typeText("\n")}
    func connect(_ username:String){
      openNavidromeSources(app)
      let prior=app.buttons["移除连接：\(username)"]
      if prior.exists{reach(prior);prior.tap();app.alerts.buttons["移除"].tap()}
      type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439")
      type(app.textFields["Navidrome用户名"],username);type(app.secureTextFields["Navidrome密码"],"fixture-password")
      tap("验证并保存连接");XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
      app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
      let entry=app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch;reach(entry);entry.tap()
      let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-\(username)").firstMatch;XCTAssertTrue(account.waitForExistence(timeout:10));reach(account);account.tap()
    }
    connect("fixture-browser")
    tap("歌手");XCTAssertTrue(item("artist","browser-artist-0").waitForExistence(timeout:15));tap("下一页歌曲/项目")
    let artist=item("artist","browser-artist-60");XCTAssertTrue(artist.waitForExistence(timeout:10));reach(artist);artist.tap()
    XCTAssertTrue(item("album","browser-album-0").waitForExistence(timeout:15));tap("下一页歌曲/项目")
    let album=item("album","browser-album-60");reach(album);album.tap()
    XCTAssertTrue(app.buttons["播放全部"].waitForExistence(timeout:15));tap("下一页歌曲/项目")
    let star=app.buttons["服务端星标"].firstMatch;reach(star);star.tap()
    XCTAssertTrue(app.buttons["取消服务端星标"].firstMatch.waitForExistence(timeout:15));XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Browser song 0")).firstMatch.exists)
    image("Navidrome acknowledged server star retains the current song page")
    let song=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Browser song 50")).firstMatch;reach(song);song.tap()
    tap("打开播放页");verifyLiveSpectrumOnPlayer(app,timeout:30);tap("暂停");tap("收起播放页")
    tap("返回Browser artist detail");XCTAssertTrue(item("album","browser-album-60").waitForExistence(timeout:10));XCTAssertFalse(item("album","browser-album-0").exists)
    image("Navidrome returned to loaded second album page after PCM playback")
    tap("返回歌手");XCTAssertTrue(item("artist","browser-artist-60").waitForExistence(timeout:10));XCTAssertFalse(item("artist","browser-artist-0").exists)
    tap("加载更多");XCTAssertTrue(item("artist","browser-artist-119").waitForExistence(timeout:15))
    let last=item("artist","browser-artist-119");reach(last);last.tap();XCTAssertTrue(app.buttons["返回歌手"].waitForExistence(timeout:10));tap("返回歌手")
    XCTAssertTrue(item("artist","browser-artist-119").waitForExistence(timeout:10));image("Navidrome returned to third artist page with 120 items retained")
    tap("歌曲");let search=app.textFields["搜索私人曲库"];XCTAssertTrue(search.waitForExistence(timeout:10));type(search,"Browser query");tap("加载更多")
    XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Browser song 50")).firstMatch.waitForExistence(timeout:10))
    tap("服务端歌单");XCTAssertTrue(item("playlist","browser-list-0").waitForExistence(timeout:10));tap("下一页歌曲/项目")
    let playlist=item("playlist","browser-list-60");reach(playlist);playlist.tap();XCTAssertTrue(app.buttons["返回服务端歌单"].waitForExistence(timeout:10));tap("返回服务端歌单")
    XCTAssertTrue(item("playlist","browser-list-60").waitForExistence(timeout:10));tap("歌曲");XCTAssertEqual(search.value as? String,"Browser query")
    XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Browser song 50")).firstMatch.exists);image("Navidrome search and loaded song page restored after playlist browsing")
    connect("fixture-browser-two");XCTAssertTrue(item("album","browser-album-0").waitForExistence(timeout:10));XCTAssertFalse(app.buttons["返回歌手"].exists);XCTAssertFalse(app.buttons["返回Browser artist detail"].exists)
    tap("歌曲");let cleared=search.value as? String;XCTAssertTrue(cleared==""||cleared=="搜索自己的歌曲、歌手","An empty iOS field may expose its placeholder as the AX value; it must never retain the old query");image("Navidrome account switch clears saved navigation and search")
    for username in ["fixture-browser","fixture-browser-two"] {openNavidromeSources(app);let remove=app.buttons["移除连接：\(username)"];reach(remove);remove.tap();app.alerts.buttons["移除"].tap()}
  }
  func testZNavidromePlaybackAndCredentials() throws {
    let app=XCUIApplication();app.launch()
    // Colour scores are only meaningful under the shipping default theme. A
    // previous run can persist classic/blue/solid, so restore blush/rose/gradient
    // through the real settings pages before any screenshot is captured.
    let blush=app.descendants(matching:.any).matching(identifier:"visual-blush")
    openSettings(app,page:"background")
    let blushChoice=blush.firstMatch
    if blushChoice.exists && !blushChoice.isSelected {blushChoice.tap()}
    let gradient=app.descendants(matching:.any).matching(identifier:"background-gradient").firstMatch
    if gradient.exists && !gradient.isSelected {gradient.tap()}
    // Use the shipping theme for colour evidence, including settings captures.
    let backgroundScroll=app.descendants(matching:.any).matching(identifier:"settings-scroll-background").firstMatch
    func reveal(_ element:XCUIElement){let scroller=backgroundScroll.exists ? backgroundScroll : app;for _ in 0..<40 {if element.exists && element.isHittable{break};let above=element.exists && element.frame.midY<scroller.frame.midY;scroller.coordinate(withNormalizedOffset:CGVector(dx:0.03,dy:above ? 0.35 : 0.65)).press(forDuration:0.05,thenDragTo:scroller.coordinate(withNormalizedOffset:CGVector(dx:0.03,dy:above ? 0.65 : 0.35)))};XCTAssertTrue(element.exists && element.isHittable)}
    func reachValue(_ identifier:String,_ target:String,_ up:Bool){
      let label=app.staticTexts["visual-value-"+identifier]
      for _ in 0..<18 {
        if label.exists && label.label==target {return}
        let step=app.buttons["visual-"+identifier+(up ? "-up":"-down")]
        if !step.exists {reveal(label)}
        XCTAssertTrue(step.waitForExistence(timeout:5));if !step.exists {return}
        if !step.isHittable {reveal(step)}
        let before=label.exists ? label.label : ""
        step.tap()
        for _ in 0..<20 {
          if label.exists && label.label != before {break}
          RunLoop.current.run(until:Date().addingTimeInterval(0.05))
        }
      }
    }
    // A preceding failed import test can leave its one-pixel photo selected.
    // Photo skin intentionally prefers the local photo over the cover, so
    // remove only that known public fixture before asserting cover rendering.
    let photoName=app.staticTexts["visual-photo-name"];reveal(photoName)
    if photoName.label.contains("Nexus Visual Fixture.png"){
      let remove=app.buttons["visual-remove-photo"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap()
      expectation(for:NSPredicate(format:"label CONTAINS %@","尚未导入"),evaluatedWith:photoName);waitForExpectations(timeout:10)
    }
    XCTAssertTrue(photoName.label.contains("尚未导入"),"Cover regression requires no unrelated personal photo")
    openSettings(app,page:"background")
    let reset=app.buttons["appearance-reset"]
    XCTAssertTrue(reset.waitForExistence(timeout:5));reset.tap()
    // IMG_4855 records 纯色 / 卡片 30%. Keep the required shipping blush+rose
    // theme, but match the non-colour state through the real settings.
    func selectOption(_ element:XCUIElement){
      for _ in 0..<2 {
        if element.isSelected { return }
        element.tap()
        let selected=XCTNSPredicateExpectation(predicate:NSPredicate(format:"isSelected == true"),object:element)
        if XCTWaiter.wait(for:[selected],timeout:5) == .completed { return }
      }
      XCTAssertTrue(element.isSelected)
    }
    let solid=app.descendants(matching:.any).matching(identifier:"background-solid").firstMatch
    reveal(solid);selectOption(solid)
    reachValue("cardOpacity","30%",false)
    openSettings(app,page:"background")
    let preview=app.descendants(matching:.any).matching(identifier:"theme-preview-card").firstMatch
    XCTAssertTrue(preview.waitForExistence(timeout:10))
    let previewSummary=app.descendants(matching:.any).matching(identifier:"theme-preview-summary").firstMatch
    XCTAssertTrue(previewSummary.waitForExistence(timeout:5));XCTAssertTrue(previewSummary.label.contains("纯色 · 卡片 30%"))
    let appearanceShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());appearanceShot.name="Appearance background page";appearanceShot.lifetime = .keepAlways;add(appearanceShot)
    if backgroundScroll.exists {backgroundScroll.swipeUp()}
    // IMG_4856 records 背景透明度 100% / 卡片透明度 30% / 背景遮罩 0% / 背景模糊 0; move
    // the real sliders to those values so the comparison is not a default mismatch.
    reachValue("backgroundOpacity","100%",true)
    reachValue("cardOpacity","30%",false)
    reachValue("playerBlur","0",false)
    // IMG_4856 shows the background-type capsule at a 136.7pt lower edge and
    // Exact 4855/4856 normalization now lives in the deterministic Visual Lab
    // fixture. This broad playback regression only needs the real lower sheet
    // state, so reach the final slider and capture without legacy gesture math.
    let blurValue=app.staticTexts["visual-value-playerBlur"]
    reveal(blurValue)
    let lowerAppearanceShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());lowerAppearanceShot.name="Appearance background page scrolled";lowerAppearanceShot.lifetime = .keepAlways;add(lowerAppearanceShot)
    // Supplementary same-state capture: IMG_4856 sits on a blue-grey surface while
    // the shipping default is warm paper. Capture the same measured layout under
    // the closest built-in theme (柔和) while keeping the default rose accent, which
    // already matches the reference field value (#E83D56). The blush capture above
    // stays the baseline and the app defaults, fixture contract and photo pixel
    // assertion are untouched.
    openSettings(app,page:"background")
    let softTone=app.descendants(matching:.any).matching(identifier:"visual-soft").firstMatch
    XCTAssertTrue(softTone.waitForExistence(timeout:10));reveal(softTone);softTone.tap()
    openSettings(app,page:"background")
    reveal(blurValue)
    let softShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());softShot.name="Appearance background supplementary soft rose";softShot.lifetime = .keepAlways;add(softShot)
    // 25% and 55 are deliberately not on the slider step lattice. Restore via
    // the real reset action, rather than attempting unreachable stepping loops.
    openSettings(app,page:"background")
    XCTAssertTrue(reset.waitForExistence(timeout:5));reset.tap()
    let restoredBlush=app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch
    if restoredBlush.waitForExistence(timeout:5) && !restoredBlush.isSelected {restoredBlush.tap()}
    openSettings(app,page:"accent")
    let rose=app.descendants(matching:.any).matching(identifier:"accent-rose").firstMatch
    if rose.exists && !rose.isSelected {rose.tap()}
    openSettings(app,page:"skins")
    // Establish the initial layout through the actual setting, including when a
    // previous interrupted test left a different persisted skin selected.
    let classic=app.descendants(matching:.any).matching(identifier:"player-layout-classic").firstMatch
    XCTAssertTrue((app.descendants(matching:.any).matching(identifier:"player-layout-wave").firstMatch.value as? String)?.contains("实时音频频谱环") == true,"Style choices should expose a concise behavior description")
    reveal(classic);classic.tap()
    let skinDismissed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.staticTexts["settings-title-skins"])
    XCTAssertEqual(XCTWaiter.wait(for:[skinDismissed],timeout:10),.completed,"Skin selection must finish dismissing before navigating to sources")
    openNavidromeSources(app)
    let address=app.textFields["Navidrome服务器地址"]
    XCTAssertTrue(address.waitForExistence(timeout:15))
    reveal(address)
    replaceText(address,with:"http://127.0.0.1:18439")
    let username=app.textFields["Navidrome用户名"];replaceText(username,with:"fixture-user")
    let password=app.secureTextFields["Navidrome密码"];password.tap();for character in "fixture-password" {password.typeText(String(character))};password.typeText("\n")
    XCTAssertTrue(app.buttons["验证并保存连接"].isEnabled)
    app.buttons["验证并保存连接"].tap()
    let connected=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch
    if !connected.waitForExistence(timeout:15) {
      let screenshot=XCTAttachment(screenshot:app.screenshot());screenshot.lifetime = .keepAlways;add(screenshot)
      XCTFail("Connection did not finish; inspect the retained screenshot and local fixture counters");return
    }
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"library-local").firstMatch.tap()
    XCTAssertTrue(app.staticTexts["我的音乐库"].waitForExistence(timeout:10))
    // The home card shows only the five most recent statistics. A missing row
    // cannot establish a zero baseline after other scenarios played >5 tracks.
    // Reset only synthetic local statistics through the real confirmation UI.
    let baselineImage=XCTAttachment(screenshot:app.screenshot());baselineImage.name="Listening statistics before explicit baseline reset";baselineImage.lifetime = .keepAlways;add(baselineImage)
    let clearStatistics=app.buttons["清空播放统计"]
    if clearStatistics.exists {
      reveal(clearStatistics);clearStatistics.tap()
      XCTAssertTrue(app.alerts["清空播放统计？"].waitForExistence(timeout:5))
      app.alerts["清空播放统计？"].buttons["清空"].tap()
    }
    let emptyStatistics=app.staticTexts.matching(NSPredicate(format:"label ENDSWITH %@"," · 播放统计 0")).firstMatch
    XCTAssertTrue(emptyStatistics.waitForExistence(timeout:10),"Require an actual empty persisted-statistics baseline, not absence from the five-row card")
    let statistic=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Synthetic tone · 播放 ")).firstMatch
    func count() -> Int {
      XCTAssertTrue(statistic.waitForExistence(timeout:10),"A missing statistic must fail rather than count as zero")
      let value=Int(statistic.label.components(separatedBy:" · 播放 ").last?.components(separatedBy:" 次").first ?? "")
      XCTAssertNotNil(value,"The visible listening count must parse: \(statistic.label)")
      return value ?? -1
    }
    let previousCount=0
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let playbackAccount=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch
    XCTAssertTrue(playbackAccount.waitForExistence(timeout:10));reveal(playbackAccount);playbackAccount.tap()
    // Queue capture fixture: eight tracks expose the real row rhythm and the
    // list beneath the header instead of a single-row screen.
    XCTAssertNotNil(try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=1")!))
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:15));album.tap()
    let play=app.buttons["播放全部"];XCTAssertTrue(play.waitForExistence(timeout:10));play.tap()
    let open=app.buttons["打开播放页"];XCTAssertTrue(open.waitForExistence(timeout:10));open.tap()
    verifyLiveSpectrumOnPlayer(app,timeout:10)
    XCTAssertTrue(app.buttons["Synthetic lyric one"].waitForExistence(timeout:5)||app.buttons["Synthetic lyric two"].exists)
    for _ in 0..<3 {if app.buttons["暂停"].firstMatch.isHittable{break};app.swipeUp()}
    app.buttons["暂停"].firstMatch.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:5))
    // Classic now keeps its style selector in the options sheet like the reference,
    // instead of rendering an inline list above the artwork.
    app.buttons["更多播放控制"].tap();XCTAssertTrue(app.buttons["播放界面样式"].waitForExistence(timeout:5));app.buttons["播放界面样式"].tap()
    let am=app.descendants(matching:.any).matching(identifier:"play-skin-am").firstMatch
    XCTAssertTrue(am.waitForExistence(timeout:5));for _ in 0..<5 {if am.isHittable{break};app.swipeUp()};am.tap()
    XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:5), "Skin change must preserve paused intent")
    let amCover=app.descendants(matching:.any).matching(identifier:"am-artwork-square").firstMatch
    let amBody=app.descendants(matching:.any).matching(identifier:"am-body").firstMatch
    XCTAssertTrue(amCover.waitForExistence(timeout:5))
    XCTAssertEqual(amCover.frame.width,amCover.frame.height,accuracy:1)
    XCTAssertGreaterThan(amCover.frame.width,app.frame.width*0.75,"AM must have a real large cover body")
    XCTAssertTrue(amBody.frame.insetBy(dx:-1,dy:-1).contains(amCover.frame),"Full AM cover must fit inside its measured body")
    XCTAssertFalse(app.buttons["选择歌词来源"].exists,"Hidden lyrics must leave the accessibility tree")
    let amCoverImage=XCTAttachment(screenshot:XCUIScreen.main.screenshot());amCoverImage.name="AM full cover body";amCoverImage.lifetime = .keepAlways;add(amCoverImage)
    app.buttons["am-content-lyrics"].tap()
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"am-lyrics-list").firstMatch.waitForExistence(timeout:10))
    XCTAssertFalse(amCover.exists)
    let pausedAMClock=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch.value as? String
    app.buttons["am-content-queue"].tap()
    XCTAssertTrue(app.staticTexts["播放队列"].waitForExistence(timeout:5))
    XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","1. Synthetic tone")).firstMatch.isHittable)
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"am-lyrics-list").firstMatch.exists)
    let singleMode=app.descendants(matching:.any).matching(identifier:"queue-mode-one").firstMatch
    let shuffleMode=app.descendants(matching:.any).matching(identifier:"queue-mode-shuffle").firstMatch
    let sequenceMode=app.descendants(matching:.any).matching(identifier:"queue-mode-off").firstMatch
    selectOption(singleMode)
    selectOption(shuffleMode);XCTAssertFalse(singleMode.isSelected)
    selectOption(sequenceMode)
    XCTAssertTrue(app.staticTexts["· 1/8"].waitForExistence(timeout:5),"Queue heading must retain the current position and all eight entries")
    XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","2. Synthetic tone 2")).firstMatch.isHittable,"The second queue row must be on screen beneath the header")
    let amQueueImage=XCTAttachment(screenshot:XCUIScreen.main.screenshot());amQueueImage.name="AM exclusive authoritative queue body";amQueueImage.lifetime = .keepAlways;add(amQueueImage)
    _ = try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=0")!)
    app.buttons["am-content-queue"].tap()
    XCTAssertTrue(amCover.waitForExistence(timeout:5),"Repeated body selection returns to the cover")
    XCTAssertFalse(app.staticTexts["播放队列"].exists)
    XCTAssertEqual(app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch.value as? String,pausedAMClock,"Body switching must not seek")
    XCTAssertTrue(app.buttons["播放"].isHittable,"Body switching must preserve paused intent")
    app.buttons["am-content-lyrics"].tap()
    let amLyricImage=XCTAttachment(screenshot:XCUIScreen.main.screenshot());amLyricImage.name="AM full scrolling lyrics body";amLyricImage.lifetime = .keepAlways;add(amLyricImage)
    // IMG_4861 is a mid-song frame whose fill spans 41% of the track. Tap the
    // progress bar at that fraction so the capture matches the reference state.
    let amProgress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    amProgress.coordinate(withNormalizedOffset:CGVector(dx:0.41,dy:0.5)).tap()
    Thread.sleep(forTimeInterval:0.3)
    // IMG_4861 is a playing frame: the play control shows pause bars and the
    // clock keeps running. Capture that exact state, then restore paused intent.
    app.buttons["播放"].firstMatch.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:5),"AM capture must run while playback is active")
    Thread.sleep(forTimeInterval:0.8)
    let amPlayingImage=XCTAttachment(screenshot:XCUIScreen.main.screenshot());amPlayingImage.name="AM full scrolling lyrics body playing";amPlayingImage.lifetime = .keepAlways;add(amPlayingImage)
    app.buttons["暂停"].firstMatch.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:5),"AM capture must restore paused intent")
    // IMG_4861 has no inline diagnostic row: the lyric-source entry now lives in
    // the playback options menu, so assert that path instead of the old inline one.
    let amMore=app.buttons["更多播放控制"].firstMatch
    XCTAssertTrue(amMore.isHittable)
    amMore.tap()
    app.buttons["歌词显示设置"].firstMatch.tap()
    XCTAssertTrue(app.buttons["选择歌词来源"].firstMatch.waitForExistence(timeout:5),"AM lyric selection must remain reachable from the lyrics settings panel")
    app.buttons["收起歌词显示设置"].firstMatch.tap()
    app.buttons["收起播放选项"].firstMatch.tap()
    let amTitle=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","Synthetic tone")).firstMatch
    XCTAssertTrue(amTitle.waitForExistence(timeout:5),"AM skin must keep the original Navidrome title accessible")
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    XCTAssertTrue((progress.value as? String)?.hasSuffix(" / 2:00")==true,"Fixture duration must come from the decoded 120-second stream; actual progress: \(String(describing: progress.value))")
    let beforeSeek=progress.value as? String
    // Seek far from the current position in the 120-second fixture while keeping
    // the second lyric (>= 6s) active and leaving >95s of headroom before EOF so
    // slower cloud runners do not advance to Synthetic tone 2 during Vinyl spin.
    let clock=beforeSeek?.components(separatedBy:" / ").first?.components(separatedBy:":").compactMap(Int.init) ?? []
    let currentSeconds=clock.count==2 ? clock[0]*60+clock[1] : 0
    let origin:CGFloat=currentSeconds>=30 ? 0.45 : 0.15
    let target:CGFloat=currentSeconds>=30 ? 0.15 : 0.45
    progress.coordinate(withNormalizedOffset:CGVector(dx:origin,dy:0.5)).press(forDuration:0.1,thenDragTo:progress.coordinate(withNormalizedOffset:CGVector(dx:target,dy:0.5)))
    XCTAssertTrue(app.buttons["播放"].exists, "Seeking must preserve paused intent")
    expectation(for:NSPredicate(format:"value != %@",beforeSeek ?? ""),evaluatedWith:progress);waitForExpectations(timeout:5)
    let amImage=XCTAttachment(screenshot:app.screenshot());amImage.lifetime = .keepAlways;add(amImage)
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["播放界面样式"].waitForExistence(timeout:5))
    XCTAssertTrue(app.buttons["歌词显示设置"].exists)
    XCTAssertTrue(app.buttons["队列与播放选项"].exists)
    app.buttons["歌词显示设置"].tap()
    XCTAssertTrue(app.staticTexts["歌词显示设置"].waitForExistence(timeout:5))
    XCTAssertTrue(app.staticTexts["歌词样式"].exists);XCTAssertTrue(app.buttons["font-open-lyric"].exists)
    app.buttons["font-open-lyric"].tap()
    XCTAssertTrue(app.buttons["font-import"].waitForExistence(timeout:5));XCTAssertTrue(app.buttons["font-lyrics-inherit"].exists);XCTAssertFalse(app.buttons["font-global-system"].exists)
    app.buttons["返回歌词设置"].tap()
    app.buttons["收起歌词显示设置"].tap()
    app.buttons["播放界面样式"].tap()
    app.descendants(matching:.any).matching(identifier:"play-skin-immersive").firstMatch.tap()
    XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:5))
    let artworkViewport=app.descendants(matching:.any).matching(identifier:"player-artwork-viewport").firstMatch
    let artworkSquare=app.descendants(matching:.any).matching(identifier:"player-artwork-square").firstMatch
    XCTAssertTrue(artworkViewport.waitForExistence(timeout:5));XCTAssertTrue(artworkSquare.exists)
    XCTAssertEqual(artworkViewport.frame.width,artworkViewport.frame.height,accuracy:1,"Immersive artwork must be displayed as a complete square")
    XCTAssertTrue(artworkViewport.frame.insetBy(dx:-1,dy:-1).contains(artworkSquare.frame),"The actual square cover must not be clipped by a shorter parent")
    XCTAssertTrue(app.buttons["播放"].isHittable, "Immersive transport controls must fit on screen")
    app.buttons["调整播放界面"].tap()
    XCTAssertTrue(app.staticTexts["播放界面样式"].waitForExistence(timeout:5), "The dedicated style control must open the style sheet")
    app.buttons["收起播放界面样式"].tap()
    let immersiveImage=XCTAttachment(screenshot:app.screenshot());immersiveImage.lifetime = .keepAlways;add(immersiveImage)
    for layout in ["photo","vinyl","wave","stage","am2"] {
      if layout=="vinyl" {
        let play=app.buttons["播放"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout:5))
        play.tap()
        XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10),"Sleep immediate stop must start from actual playback")
      }
      app.buttons["更多播放控制"].tap()
      if layout=="vinyl" {
        XCTAssertTrue(app.buttons["队列与播放选项"].waitForExistence(timeout:5))
        let menuShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());menuShot.name="Vinyl playback options menu";menuShot.lifetime = .keepAlways;add(menuShot)
        app.buttons["播放倍速"].tap()
        XCTAssertTrue(app.buttons["倍速 1.25x"].waitForExistence(timeout:5))
        let rateShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());rateShot.name="Playback rate sheet";rateShot.lifetime = .keepAlways;add(rateShot)
        app.buttons["倍速 1.25x"].tap();app.buttons["倍速 1x"].tap()
        app.buttons["返回播放选项"].tap()
        XCTAssertTrue(app.buttons["睡眠定时器"].waitForExistence(timeout:5));app.buttons["睡眠定时器"].tap()
        XCTAssertTrue(app.buttons["15 分钟"].waitForExistence(timeout:5))
        let sleepShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());sleepShot.name="Sleep timer sheet";sleepShot.lifetime = .keepAlways;add(sleepShot)
        app.buttons["自定义"].tap()
        XCTAssertTrue(app.buttons["开始定时"].waitForExistence(timeout:5))
        let customShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());customShot.name="Sleep timer custom";customShot.lifetime = .keepAlways;add(customShot)
        app.buttons["15 分钟"].tap()
        let sleepStatus=app.descendants(matching:.any).matching(identifier:"sleep-status").firstMatch
        XCTAssertTrue(sleepStatus.waitForExistence(timeout:5))
        XCTAssertNotNil(sleepStatus.label.range(of:#"剩余 \d{1,2}:\d{2}(?::\d{2})?$"#,options:.regularExpression),"Active sleep timer must expose a bounded countdown: \(sleepStatus.label)")
        let runningShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());runningShot.name="Sleep timer countdown and immediate stop";runningShot.lifetime = .keepAlways;add(runningShot)
        let stopNow=app.buttons["立即停止播放"];XCTAssertTrue(stopNow.waitForExistence(timeout:5));stopNow.tap()
        XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10),"Immediate sleep stop must pause actual playback")
        XCTAssertEqual(sleepStatus.label,"未开启","Immediate sleep stop must clear the native timer")
        let stoppedShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());stoppedShot.name="Sleep timer stopped immediately";stoppedShot.lifetime = .keepAlways;add(stoppedShot)
        app.buttons["返回播放选项"].tap()
        XCTAssertTrue(app.buttons["播放界面样式"].waitForExistence(timeout:5),"The options sheet must return after the timer panel closes")
      }
      app.buttons["播放界面样式"].tap()
      app.descendants(matching:.any).matching(identifier:"play-skin-\(layout)").firstMatch.tap()
      // Wait for the style sheet to actually dismiss. The vinyl composition mounts
      // more layers than the other skins, so checking hittability while the sheet
      // is still animating produced a false "transport does not fit" failure.
      let styleDismissed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.buttons["收起播放界面样式"])
      XCTAssertEqual(XCTWaiter.wait(for:[styleDismissed],timeout:8),.completed,"Style sheet must dismiss before transport checks in \(layout)")
      XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:5))
      // iOS keeps a dismissal snapshot above the player after the sheet's AX
      // elements disappear. Wait for the real hit test instead of asserting on
      // the first frame, which previously reported a false "transport does not fit".
      let tappable=XCTNSPredicateExpectation(predicate:NSPredicate(format:"isHittable == true"),object:app.buttons["播放"])
      if XCTWaiter.wait(for:[tappable],timeout:8) != .completed {
        let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Transport hierarchy \(layout)";hierarchy.lifetime = .keepAlways;add(hierarchy)
        let failureShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());failureShot.name="Transport failure \(layout)";failureShot.lifetime = .keepAlways;add(failureShot)
      }
      XCTAssertTrue(app.buttons["播放"].isHittable, "Transport must fit in \(layout)")
      if layout=="photo" {
        let element: (String)->XCUIElement = { app.descendants(matching:.any).matching(identifier:$0).firstMatch }
        let viewport=element("photo-lyric-viewport"),list=element("photo-lyrics-list"),mask=element("photo-hero-mask")
        XCTAssertTrue(list.waitForExistence(timeout:10));XCTAssertTrue(mask.waitForExistence(timeout:10))
        let hero=element("photo-hero-image")
        XCTAssertTrue(hero.waitForExistence(timeout:10),"The actual fullbleed image must enter the accessibility tree before pixel validation")
        XCTAssertGreaterThan(viewport.frame.height,150);XCTAssertTrue(app.frame.insetBy(dx:-1,dy:-1).contains(viewport.frame))
        let activeLine=app.buttons["定位歌词：Synthetic lyric two"].firstMatch
        XCTAssertTrue(activeLine.isHittable);XCTAssertTrue(viewport.frame.insetBy(dx:-1,dy:-1).contains(activeLine.frame))
        XCTAssertFalse(element("photo-quick-actions").exists,"Hidden photo controls must be absent from AX and touch")
        var observedTop=0,observedBottom=0
        let artworkRendered=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
          guard let image=BackgroundPixels.decode(XCUIScreen.main.screenshot().pngRepresentation) else{return false}
          observedTop=Int(BackgroundPixels.rgba(image,at:CGPoint(x:CGFloat(image.width)*0.5,y:CGFloat(image.height)*0.2)).prefix(3).max() ?? 0)
          observedBottom=Int(BackgroundPixels.rgba(image,at:CGPoint(x:CGFloat(image.width)*0.5,y:CGFloat(image.height)*0.86)).prefix(3).max() ?? 0)
          return observedTop>observedBottom+40
        },object:nil)
        let rendered=XCTWaiter.wait(for:[artworkRendered],timeout:15)
        let shot=XCUIScreen.main.screenshot()
        let attachment=XCTAttachment(screenshot:shot);attachment.name="Photo clear masked hero and virtual lyrics";attachment.lifetime = .keepAlways;add(attachment)
        if let image=BackgroundPixels.decode(shot.pngRepresentation) {
          let top=BackgroundPixels.rgba(image,at:CGPoint(x:CGFloat(image.width)*0.5,y:CGFloat(image.height)*0.2))
          let bottom=BackgroundPixels.rgba(image,at:CGPoint(x:CGFloat(image.width)*0.5,y:CGFloat(image.height)*0.86))
          XCTAssertEqual(rendered,.completed,"Actual fullbleed artwork must finish rendering before capture; observed top \(observedTop), bottom \(observedBottom)")
          XCTAssertGreaterThan(Int(top.prefix(3).max() ?? 0),Int(bottom.prefix(3).max() ?? 0)+40,"Actual fullbleed artwork must fade into the dark lyric foundation")
        } else { XCTFail("Photo screenshot must decode") }
        app.buttons["photo-actions-toggle"].tap();XCTAssertTrue(element("photo-quick-actions").waitForExistence(timeout:5));XCTAssertTrue(progress.isHittable)
        let pausedPosition=progress.value as? String
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in !element("photo-quick-actions").exists},object:nil)],timeout:9),.completed,"Idle photo actions expire")
        app.buttons["photo-actions-toggle"].tap();XCTAssertTrue(progress.waitForExistence(timeout:5));XCTAssertEqual(progress.value as? String,pausedPosition,"Showing and expiring photo actions never seeks the paused controller")
        let controls=XCTAttachment(screenshot:app.screenshot());controls.name="Photo revealed controls and shared paused progress";controls.lifetime = .keepAlways;add(controls)
        app.buttons["photo-actions-toggle"].tap();XCTAssertFalse(element("photo-quick-actions").exists)
      }
      if layout=="wave" {
        let viewport=app.descendants(matching:.any).matching(identifier:"player-artwork-viewport").firstMatch
        let cover=app.descendants(matching:.any).matching(identifier:"player-artwork-square").firstMatch
        XCTAssertTrue(viewport.exists && cover.exists)
        XCTAssertEqual(viewport.frame.width,viewport.frame.height,accuracy:1)
        XCTAssertTrue(viewport.frame.insetBy(dx:-1,dy:-1).contains(cover.frame),"Wave cover must remain complete above its lyric group")
        let image=XCTAttachment(screenshot:app.screenshot());image.name="Wave complete cover";image.lifetime = .keepAlways;add(image)
      }
      if layout=="vinyl" {
        let turntable=app.descendants(matching:.any).matching(identifier:"vinyl-turntable").firstMatch
        let needle=app.descendants(matching:.any).matching(identifier:"vinyl-tonearm").firstMatch
        XCTAssertTrue(turntable.waitForExistence(timeout:10));XCTAssertTrue(needle.exists)
        let canvas=app.descendants(matching:.any).matching(identifier:"vinyl-canvas").firstMatch
        let deck=app.descendants(matching:.any).matching(identifier:"vinyl-deck").firstMatch
        let platter=app.descendants(matching:.any).matching(identifier:"vinyl-platter").firstMatch
        let spindle=app.descendants(matching:.any).matching(identifier:"vinyl-spindle").firstMatch
        let pivot=app.descendants(matching:.any).matching(identifier:"vinyl-pivot").firstMatch
        XCTAssertTrue(canvas.exists && deck.exists && platter.exists && spindle.exists && pivot.exists)
        XCTAssertGreaterThan(canvas.frame.width,app.frame.width*0.75,"The turntable must occupy the main artwork area rather than a small lyric illustration")
        XCTAssertTrue(canvas.frame.contains(deck.frame) && deck.frame.contains(platter.frame),"The complete deck and platter must fit their actual visible canvas")
        XCTAssertEqual(platter.frame.midX,spindle.frame.midX,accuracy:1);XCTAssertEqual(platter.frame.midY,spindle.frame.midY,accuracy:1)
        XCTAssertLessThan(platter.frame.midX,canvas.frame.midX,"Leave space for the independent tonearm pivot")
        XCTAssertGreaterThan(pivot.frame.midX,platter.frame.midX);XCTAssertLessThan(pivot.frame.midY,platter.frame.midY)
        XCTAssertTrue(canvas.frame.contains(pivot.frame),"The fixed pivot must remain visible")
        let cartridge=app.descendants(matching:.any).matching(identifier:"vinyl-cartridge").firstMatch
        let counterweight=app.descendants(matching:.any).matching(identifier:"vinyl-counterweight").firstMatch
        XCTAssertTrue(cartridge.exists && counterweight.exists)
        let parkedVisible=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
          let bounds=canvas.frame.insetBy(dx:-1,dy:-1)
          return !cartridge.frame.isEmpty && !counterweight.frame.isEmpty && bounds.contains(cartridge.frame) && bounds.contains(counterweight.frame)
        },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[parkedVisible],timeout:5),.completed,"Parked head and rear weight must fit within the 1pt geometry budget; canvas \(canvas.frame), head \(cartridge.frame), weight \(counterweight.frame)")
        XCTAssertTrue(app.buttons["睡眠定时"].isHittable,"IMG_4851 keeps a real sleep-timer tool beside the queue tool")
        let parkedHead=cartridge.frame,parkedPivot=pivot.frame
        XCTAssertGreaterThan(counterweight.frame.midX,platter.frame.midX);XCTAssertLessThan(counterweight.frame.midY,pivot.frame.midY,"Rear weight belongs behind the pivot")
        let composition=XCTAttachment(screenshot:XCUIScreen.main.screenshot());composition.name="Vinyl reference composition";composition.lifetime = .keepAlways;add(composition)
        func discPixels()->[UInt8]{
          guard let image=BackgroundPixels.decode(XCUIScreen.main.screenshot().pngRepresentation) else{return []}
          let frame=platter.frame,diameter=frame.width*0.91,scale=UIScreen.main.scale
          return (-4...4).flatMap{y->[UInt8] in (-4...4).flatMap{x in
            BackgroundPixels.rgba(image,at:CGPoint(x:(frame.midX+CGFloat(x)*diameter*0.035)*scale,y:(frame.midY+CGFloat(y)*diameter*0.035)*scale))
          }}
        }
        let pausedDisc=discPixels();XCTAssertEqual(pausedDisc.count,324,"Read actual asymmetric cover pixels, never an empty stability baseline")
        XCTAssertEqual(pausedDisc,discPixels(),"Paused disc must retain its native phase")
        app.buttons["播放"].tap()
        let engaged=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in cartridge.frame.midX<parkedHead.midX-20},object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[engaged],timeout:10),.completed,"Playing must move the actual needle onto the disc")
        XCTAssertLessThan(cartridge.frame.midX,parkedHead.midX-20,"Engagement must carry the actual head left onto the record")
        XCTAssertTrue(platter.frame.contains(cartridge.frame),"The engaged head must remain on the actual platter")
        // IMG_4851 shows the complete rear weight projecting above the deck.
        XCTAssertTrue(app.frame.contains(counterweight.frame),"The engaged rear weight must remain complete on screen")
        XCTAssertLessThan(counterweight.frame.minY,deck.frame.minY-2,"The rear weight must project above the deck rather than being cropped at its upper edge")
        XCTAssertEqual(pivot.frame.midX,parkedPivot.midX,accuracy:0.5);XCTAssertEqual(pivot.frame.midY,parkedPivot.midY,accuracy:0.5)
        let spinning=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
          let next=discPixels();return next.count==324 && zip(pausedDisc,next).reduce(0){$0+abs(Int($1.0)-Int($1.1))}>100
        },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[spinning],timeout:10),.completed,"Native rotation must change actual asymmetric cover pixels")
        let playingShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());playingShot.name="Vinyl engaged needle and rotating asymmetric cover";playingShot.lifetime = .keepAlways;add(playingShot)
        XCUIDevice.shared.press(.home);app.activate()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout:10),"Foreground restoration retains playback intent")
        let beforeResume=discPixels()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in let next=discPixels();return next.count==324 && next != beforeResume},object:nil)],timeout:10),.completed,"Actual disc resumes after foreground restoration")
        app.buttons["暂停"].tap()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in abs(cartridge.frame.midX-parkedHead.midX)<1 && abs(cartridge.frame.midY-parkedHead.midY)<1},object:nil)],timeout:10),.completed,"Pause returns the actual needle to its parked angle")
        XCTAssertEqual(cartridge.frame.midX,parkedHead.midX,accuracy:1);XCTAssertEqual(cartridge.frame.midY,parkedHead.midY,accuracy:1)
        // AX needle geometry and the screenshot compositor settle separately.
        // Require three consecutive byte-identical, nonempty disc samples;
        // preserve exact pixel equality rather than introducing a tolerance.
        var stopped=discPixels(),stableSamples=1
        XCTAssertEqual(stopped.count,324)
        let discStopped=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
          let next=discPixels()
          if next.count==324 && next==stopped {stableSamples += 1}else{stableSamples=1}
          stopped=next
          return next.count==324 && stableSamples>=3
        },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[discStopped],timeout:10),.completed,"Pause freezes the disc independently of returning the needle (three exact samples)")
        let parkedShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());parkedShot.name="Vinyl parked needle and stopped asymmetric cover";parkedShot.lifetime = .keepAlways;add(parkedShot)
      }
      if layout=="am2" {
        // An interrupted previous run can leave AM2's persisted controls set.
        // Establish this scenario through the same settings used by the user.
        app.buttons["am2-settings"].tap()
        if app.buttons["自动展开歌词：关"].exists{app.buttons["am2-auto"].tap()}
        if app.buttons["音量控件：显示"].exists{app.buttons["am2-show-volume"].tap()}
        for _ in 0..<60 {
          let delay=app.staticTexts["am2-delay"].label
          if delay=="等待 5 秒"{break}
          let seconds=Int(delay.filter(\.isNumber)) ?? 5
          app.buttons[seconds>5 ? "am2-delay-minus":"am2-delay-plus"].tap()
        }
        XCTAssertEqual(app.staticTexts["am2-delay"].label,"等待 5 秒")
        app.buttons["am2-settings"].tap()
        let lyrics=app.buttons["am2-content-lyrics"];XCTAssertTrue(lyrics.isHittable);lyrics.tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"am2-lyrics-list").firstMatch.waitForExistence(timeout:10))
        let restore=app.buttons["还原歌词区域"];XCTAssertTrue(restore.waitForExistence(timeout:12),"Only idle visible lyrics should auto expand")
        let lyricsImage=XCTAttachment(screenshot:app.screenshot());lyricsImage.name="AM2 expanded real lyrics before seeking";lyricsImage.lifetime = .keepAlways;add(lyricsImage)
        let line=app.buttons["定位歌词：Synthetic lyric two"].firstMatch;XCTAssertTrue(line.isHittable);line.doubleTap()
        expectation(for:NSPredicate(format:"value == %@","0:06 / 2:00"),evaluatedWith:progress);waitForExpectations(timeout:5)
        XCTAssertTrue(app.buttons["播放"].exists,"Lyric seek must retain paused intent")
        app.buttons["am2-content-queue"].tap();XCTAssertTrue(app.staticTexts["播放队列"].waitForExistence(timeout:5))
        let queuedTrack=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","1. Synthetic tone")).firstMatch
        XCTAssertTrue(queuedTrack.waitForExistence(timeout:5));XCTAssertTrue(queuedTrack.isHittable)
        XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"am2-lyrics-list").firstMatch.exists,"Content panels must be exclusive")
        app.buttons["am2-content-comments"].tap();XCTAssertTrue(app.staticTexts["此来源暂不支持公开评论；当前支持网易云、QQ音乐、酷我、酷狗、咪咕在线歌曲。"].waitForExistence(timeout:5))
        app.buttons["am2-return-cover"].tap();XCTAssertEqual(progress.value as? String,"0:06 / 2:00")
        app.buttons["am2-settings"].tap();XCTAssertTrue(app.buttons["自动展开歌词：开"].waitForExistence(timeout:5))
        app.buttons["am2-delay-minus"].tap();app.buttons["am2-delay-minus"].tap()
        let am2Delay3=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","等待 3 秒"),object:app.staticTexts["am2-delay"])
        XCTAssertEqual(XCTWaiter.wait(for:[am2Delay3],timeout:5),.completed)
        app.buttons["am2-show-volume"].tap();app.buttons["am2-settings"].tap()
        let volume=app.descendants(matching:.any).matching(identifier:"am2-volume").firstMatch;XCTAssertTrue(volume.isHittable)
        volume.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.5)).press(forDuration:0.05,thenDragTo:volume.coordinate(withNormalizedOffset:CGVector(dx:0.3,dy:0.5)))
        XCTAssertEqual(app.staticTexts["am2-volume-value"].label,"30%");XCTAssertEqual(progress.value as? String,"0:06 / 2:00","Volume drag must not seek or toggle content")
        let am2Image=XCTAttachment(screenshot:app.screenshot());am2Image.name="AM2 independent cover and volume with paused shared clock";am2Image.lifetime = .keepAlways;add(am2Image)
        app.buttons["am2-settings"].tap();app.buttons["am2-show-volume"].tap();app.buttons["am2-delay-plus"].tap();app.buttons["am2-delay-plus"].tap()
        let am2Delay5=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","等待 5 秒"),object:app.staticTexts["am2-delay"])
        _=XCTWaiter.wait(for:[am2Delay5],timeout:5)
        app.buttons["am2-settings"].tap();lyrics.tap()
      }
      if layout=="vinyl" {
        XCTAssertTrue(app.buttons["歌词与来源"].isHittable,"Vinyl keeps lyrics in its dedicated tool rather than shrinking the record")
        app.buttons["歌词与来源"].tap()
        XCTAssertTrue(app.buttons["选择歌词来源"].firstMatch.waitForExistence(timeout:5))
      }
      if layout=="photo"{openPhotoLyricSource(app)}else{XCTAssertTrue(app.buttons["选择歌词来源"].firstMatch.isHittable,"Lyric selection must fit in \(layout)")}
      if layout=="vinyl" {
        XCTAssertTrue(app.buttons["Synthetic lyric two"].firstMatch.isHittable,"The original shared lyric content remains available")
        app.buttons["收起黑胶歌词"].tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout:5),"Returning from lyrics must preserve paused playback")
      }
      if layout=="stage" {
        let group=app.descendants(matching:.any).matching(identifier:"lyric-stage-group").firstMatch
        XCTAssertTrue(group.waitForExistence(timeout:10));XCTAssertEqual(group.label,"two","Stage must select the last real timed group at the shared 60-second position")
        let stageImage=XCTAttachment(screenshot:app.screenshot());stageImage.name="Stage real group with paused transport";stageImage.lifetime = .keepAlways;add(stageImage)
      }
      if layout=="wave" {
        let activeLyric=app.buttons["Synthetic lyric two"].firstMatch
        XCTAssertTrue(activeLyric.isHittable,"Wave layout must show its active lyric completely below the selector")
        let lyricViewport=app.descendants(matching:.any).matching(identifier:"player-lyric-viewport").firstMatch
        XCTAssertTrue(lyricViewport.frame.insetBy(dx:-1,dy:-1).contains(activeLyric.frame),"Actual lyric frame must fit its clipping viewport, not only exist in AX")
        XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"wave-spectrum-bars").firstMatch.exists,"Paused wave playback must not fabricate a spectrum ring")
        let ring=app.descendants(matching:.any).matching(identifier:"wave-seek-ring").firstMatch
        XCTAssertTrue(ring.isHittable,"The ring must expose a separate adjustable surface around the play button")
        ring.coordinate(withNormalizedOffset:CGVector(dx:0.93,dy:0.5)).press(forDuration:0.1,thenDragTo:ring.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.93)))
        expectation(for:NSPredicate(format:"value == %@","1:00 / 2:00"),evaluatedWith:ring);waitForExpectations(timeout:5)
        XCTAssertTrue(app.buttons["播放"].exists,"Ring seeking must preserve paused intent")
        XCTAssertEqual(progress.value as? String,"1:00 / 2:00","Linear and ring progress must share the authoritative controller")
        app.buttons["播放"].tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"wave-spectrum-bars").firstMatch.waitForExistence(timeout:10),"Center play control must remain reachable through the ring")
        ring.coordinate(withNormalizedOffset:CGVector(dx:0.07,dy:0.5)).press(forDuration:0.1,thenDragTo:ring.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.93)))
        XCTAssertTrue(app.buttons["暂停"].exists,"Ring seeking during playback must retain playing intent")
        let position=ring.value as? String ?? ""
        XCTAssertTrue(position.hasPrefix("1:0"),"Playing ring seek must return to about 60 seconds: \(position)")
        app.buttons["暂停"].tap()
        XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10),"Wave pause must update transport state")
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"wave-spectrum-bars").firstMatch.waitForNonExistence(timeout:10),"Paused wave playback must stop showing spectrum bars")
      }
      let skinTitle=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","Synthetic tone")).firstMatch
      XCTAssertTrue(skinTitle.waitForExistence(timeout:5),"Skin \(layout) must keep the original Navidrome title accessible")
      let image=XCTAttachment(screenshot:app.screenshot());image.lifetime = .keepAlways;add(image)
    }
    app.buttons["更多播放控制"].tap()
    app.buttons["播放界面样式"].tap()
    app.descendants(matching:.any).matching(identifier:"play-skin-classic").firstMatch.tap()
    // The sheet dismisses after the layout is persisted; capturing immediately
    // caught its dismissal animation and covered the classic page (the score was
    // then compared against IMG_4854 and reported the sheet, not the player).
    // Wait for the sheet content to leave the hierarchy and for the classic
    // anchors to settle before taking the reference capture.
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"play-skin-classic").firstMatch.waitForNonExistence(timeout:10),"Style sheet must finish dismissing before the classic capture")
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"classic-player-scroll").firstMatch.waitForExistence(timeout:10),"Classic page must be on screen after the style sheet closes")
    let classicProgress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    var classicFrame=CGRect.zero,classicStable=0
    let classicSettled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let frame=classicProgress.exists ? classicProgress.frame : .zero
      classicStable=frame==classicFrame ? classicStable+1:0;classicFrame=frame
      return frame.height>0 && classicStable>=2
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[classicSettled],timeout:10),.completed,"Classic layout must stop moving before capture")
    // IMG_4854 is playing at 04:26/04:44 (93.66%). The fixture is 120s, so seek
    // to the same fraction through the real progress responder before capture;
    // otherwise the filled track and knob are compared at a different moment.
    classicProgress.coordinate(withNormalizedOffset:CGVector(dx:0.934,dy:0.5)).tap()
    expectation(for:NSPredicate(format:"value CONTAINS %@","1:52"),evaluatedWith:classicProgress);waitForExpectations(timeout:5)
    // IMG_4854 is playing: capture the pause bars in the same intent, then
    // restore the paused fixture the remaining assertions rely on.
    app.buttons["播放"].firstMatch.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:5),"Classic capture must run while playback is active")
    Thread.sleep(forTimeInterval:0.2)
    let classicShot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());classicShot.name="Classic reference composition";classicShot.lifetime = .keepAlways;add(classicShot)
    app.buttons["暂停"].firstMatch.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:5),"Classic capture must restore paused intent")
    openClassicFullLyrics(app)
    let lyricChoice=app.buttons["选择歌词来源"].firstMatch
    XCTAssertTrue(lyricChoice.waitForExistence(timeout:5));lyricChoice.tap()
    XCTAssertFalse(app.buttons["自动优选跨平台歌词"].exists,"Private library metadata must not enter automatic public searches")
    app.buttons["搜索公开歌词"].tap();XCTAssertTrue(app.alerts["搜索公开歌词"].waitForExistence(timeout:5))
    let privacyImage=XCTAttachment(screenshot:app.screenshot());privacyImage.name="Explicit private lyric search choice";privacyImage.lifetime = .keepAlways;add(privacyImage)
    app.alerts.buttons["取消"].tap();XCTAssertFalse(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","lyric-candidate-")).firstMatch.exists)
    app.buttons["收起歌词选择"].tap();XCTAssertTrue(app.staticTexts["歌词来源：原歌词"].waitForExistence(timeout:5))
    app.buttons["+100ms"].tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","本曲 100ms")).firstMatch.waitForExistence(timeout:5))
    app.buttons["重置"].tap()
    let lyric=app.buttons["定位歌词：Synthetic lyric one"];XCTAssertTrue(lyric.waitForExistence(timeout:5));lyric.doubleTap()
    let lyricImage=XCTAttachment(screenshot:app.screenshot());lyricImage.lifetime = .keepAlways;add(lyricImage)
    app.buttons["收起全部歌词"].tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Lyric seeking must preserve paused intent")
    for _ in 0..<4 {if app.buttons["收起播放页"].isHittable{break};app.swipeDown()}
    app.buttons["收起播放页"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"library-local").firstMatch.tap()
    XCTAssertTrue(app.staticTexts["实际聆听统计"].waitForExistence(timeout:10))
    let recent=app.buttons["最近播放"]
    for _ in 0..<8 {if recent.isHittable{break};let above=recent.exists && recent.frame.midY < app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.35)))}
    XCTAssertTrue(recent.isHittable,"Playback history tab must remain reachable after returning from the player")
    recent.tap()
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"history-item-0").firstMatch.waitForExistence(timeout:10),"Real playback must appear in the timeline history")
    let day=app.staticTexts["history-day-0"].firstMatch;XCTAssertTrue(day.waitForExistence(timeout:5));XCTAssertNotNil(day.label.range(of:"^[0-9]{4}-[0-9]{2}-[0-9]{2}$",options:.regularExpression));let playedDay=day.label
    for _ in 0..<12{if day.isHittable{break};let above=day.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.7:0.3)))}
    XCTAssertTrue(day.isHittable,"Calendar header must remain reachable with the actual history row")
    XCTAssertEqual(count(),previousCount+1,"Paused seeking and skin changes must count one native media session")
    let statsImage=XCTAttachment(screenshot:app.screenshot());statsImage.name="Persisted listening statistics";statsImage.lifetime = .keepAlways;add(statsImage)
    app.terminate();app.launch();app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    XCTAssertTrue(statistic.waitForExistence(timeout:10));XCTAssertEqual(count(),previousCount+1,"Actual listening statistics must survive restart")
    for _ in 0..<12 {if recent.isHittable{break};let above=recent.exists && recent.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.7:0.3)))}
    XCTAssertTrue(recent.isHittable);recent.tap();XCTAssertEqual(day.label,playedDay,"Actual playback date must survive restart")
    openSettings(app,page:"mini")
    func miniReach(_ element:XCUIElement){for _ in 0..<45 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))};XCTAssertTrue(element.isHittable)}
    func miniChoose(_ id:String){let control=app.descendants(matching:.any).matching(identifier:id).firstMatch;miniReach(control);control.tap()}
    miniChoose("mini-reset")
    miniChoose("mini-choice-previous");miniChoose("mini-choice-favorite");miniChoose("mini-choice-queue")
    XCTAssertTrue(app.staticTexts["mini-settings-error"].waitForExistence(timeout:10),"Fifth mini button must be rejected")
    XCTAssertEqual(app.staticTexts["mini-actions-count"].label,"已选 4/4")
    miniChoose("mini-choice-previous");miniChoose("mini-choice-queue");miniChoose("mini-order-favorite--1")
    let miniLyrics=app.switches["mini-lyrics-enabled"];miniReach(miniLyrics);if miniLyrics.value as? String != "1" {
      miniLyrics.tap()
      let miniLyricsSaved=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","1"),object:miniLyrics)
      XCTAssertEqual(XCTWaiter.wait(for:[miniLyricsSaved],timeout:5),.completed,"Mini lyrics switch must persist before restart")
    }
    app.terminate();app.launch()
    let miniToggle=app.buttons["mini-action-toggle"],miniFavorite=app.buttons["mini-action-favorite"],miniNext=app.buttons["mini-action-next"],miniQueue=app.buttons["mini-action-queue"]
    XCTAssertTrue(miniQueue.waitForExistence(timeout:15));XCTAssertTrue(miniToggle.isHittable&&miniFavorite.isHittable&&miniNext.isHittable&&miniQueue.isHittable,"Four mini controls must fit")
    XCTAssertEqual(miniToggle.label,"播放","Configuring and restoring mini must preserve paused intent")
    XCTAssertLessThan(miniFavorite.frame.minX,miniNext.frame.minX,"Saved button order must survive restart")
    let miniLine=app.staticTexts["mini-lyric"];expectation(for:NSPredicate(format:"label CONTAINS %@","Synthetic lyric"),evaluatedWith:miniLine);waitForExpectations(timeout:20)
    let favoriteBefore=miniFavorite.value as? String;XCTAssertNotNil(favoriteBefore);miniFavorite.tap();expectation(for:NSPredicate(format:"value != %@",favoriteBefore ?? ""),evaluatedWith:miniFavorite);waitForExpectations(timeout:10)
    miniFavorite.tap();expectation(for:NSPredicate(format:"value == %@",favoriteBefore ?? ""),evaluatedWith:miniFavorite);waitForExpectations(timeout:10)
    miniQueue.tap();XCTAssertTrue(app.buttons["收起队列"].waitForExistence(timeout:10));app.buttons["收起队列"].tap();XCTAssertEqual(miniToggle.label,"播放")
    let miniImage=XCTAttachment(screenshot:app.screenshot());miniImage.name="Four persisted mini controls and actual recording lyric";miniImage.lifetime = .keepAlways;add(miniImage)
    openSettings(app,page:"mini");miniChoose("mini-reset");app.buttons["settings-back"].tap();expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:miniQueue);waitForExpectations(timeout:10)
    openNavidromeSources(app)
    for _ in 0..<45 {if app.buttons["移除连接：fixture-user"].isHittable{break};app.swipeDown()}
    app.buttons["移除连接：fixture-user"].tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10))
    let screenshot=XCTAttachment(screenshot:app.screenshot());screenshot.lifetime = .keepAlways;add(screenshot)
  }
  func testGlobalCoverThemeChangesAcrossPages() throws {
    XCUIDevice.shared.orientation = .portrait
    defer{XCUIDevice.shared.orientation = .portrait}
    let app=XCUIApplication()
    var observationBoot=""
    func launch(){
      observationBoot=UUID().uuidString
      app.launchEnvironment["NEXUS_UI_THEME_OBSERVATION"]="1"
      app.launchEnvironment["NEXUS_UI_THEME_BOOT_ID"]=observationBoot
      app.launch()
    }
    launch();app.activate()
    func themeState(_ query:String="") throws -> [String:Any] {
      let done=expectation(description:"Theme fixture control \(query)")
      var result:Result<Data,Error>?
      var request=URLRequest(url:URL(string:"http://127.0.0.1:18439/theme-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      request.timeoutInterval=90
      let task=URLSession.shared.dataTask(with:request){data,response,error in
        defer{done.fulfill()}
        if let error {result = .failure(error);return}
        guard let response=response as? HTTPURLResponse,response.statusCode==200,let data else {
          result = .failure(NSError(domain:"ThemeFixtureControl",code:(response as? HTTPURLResponse)?.statusCode ?? -1));return
        }
        result = .success(data)
      }
      task.resume()
      let completed=XCTWaiter.wait(for:[done],timeout:95)
      if completed != .completed {task.cancel();throw NSError(domain:"ThemeFixtureControlTimeout",code:-1)}
      guard let result else {throw NSError(domain:"ThemeFixtureControlEmpty",code:-1)}
      return try JSONSerialization.jsonObject(with:result.get()) as? [String:Any] ?? [:]
    }
    func observePalette(_ name:String,dark:Bool=true) throws -> [String:Any] {
      let deadline=Date().addingTimeInterval(20)
      var last=[String:Any]()
      repeat {
        let nonce=UUID().uuidString
        last=[:]
        _=try themeState("observationBoot="+observationBoot+"&checkpoint="+nonce)
        let responseDeadline=Date().addingTimeInterval(3)
        repeat {
          let response=try themeState("observationBoot="+observationBoot+"&observationNonce="+nonce)
          if let value=response["observation"] as? [String:Any] {last=value;break}
          Thread.sleep(forTimeInterval:0.2)
        } while Date()<responseDeadline
        if let store=last["store"] as? [String:Any],store["pending"] as? Bool == false,
           let colors=store["palette"] as? [String],colors.count==3,
           let views=last["native"] as? [[String:Any]] {
          let visible=views.filter{$0["visible"] as? Bool == true && $0["installedScene"] as? Bool == true}
          let hueCounts=visible.first?["renderedPrimaryHueCounts"] as? [Int] ?? []
          let cycleHueCounts=visible.first?["sceneCyclePrimaryHueCounts"] as? [Int] ?? []
          let huesVerified = hueCounts.count == 3 && (
            hueCounts.allSatisfy({$0 >= 200}) ||
            (hueCounts.filter({$0 >= 200}).count >= 2 && cycleHueCounts.count == 3 && cycleHueCounts.allSatisfy({$0 >= 200}))
          )
          if visible.count==1,let view=visible.first,
             view["pending"] as? Bool == false,view["moving"] as? Bool == false,
             view["dark"] as? Bool == dark,view["sceneColorCount"] as? Int == 3,view["pngSha256"] as? String != nil,
             colors == ["#FE0000","#0000FE","#00FF01"],
             view["palette"] as? [String] == colors,
             view["renderedHueSamples"] as? Int == 86*186,
             huesVerified,
             view["identityDigest"] as? String == store["identityDigest"] as? String {
            let attachment=XCTAttachment(string:String(describing:last));attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)
            return last
          }
        }
        Thread.sleep(forTimeInterval:0.2)
      } while Date()<deadline
      let attachment=XCTAttachment(string:String(describing:last));attachment.name=name+" incomplete";attachment.lifetime = .keepAlways;add(attachment)
      XCTFail("Expected one visible, installed native scene with the actual store palette and identity: \(last)")
      throw NSError(domain:"ThemeObservationIncomplete",code:-1)
    }
    func themeControl(_ query:String="") throws -> Int {
      (try themeState(query))["held"] as? Int ?? -1
    }
    func waitForHeldCover(_ color:String) -> XCTWaiter.Result {
      let expectation=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
        let colors=(try? themeState())?["heldColors"] as? [String] ?? []
        return colors.contains(color)
      },object:nil)
      return XCTWaiter.wait(for:[expectation],timeout:30)
    }
    _=try themeControl("transition=1")
    defer{_=try? themeControl("release=red&stop=1");_=try? themeControl("release=blue");_=try? themeControl("release=missing")}
    func reveal(_ element:XCUIElement){
      let backgroundScroll=app.descendants(matching:.any).matching(identifier:"settings-scroll-background").firstMatch
      for _ in 0..<24 {
        let surface=backgroundScroll.exists ? backgroundScroll : app
        var bottomLimit=surface.frame.maxY-12
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        if mini.exists && mini.frame.minY > surface.frame.minY+140 { bottomLimit = min(bottomLimit, mini.frame.minY-12) }
        let tabBar=app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch
        if tabBar.exists && tabBar.frame.minY > surface.frame.minY+140 { bottomLimit = min(bottomLimit, tabBar.frame.minY-12) }
        if element.exists && element.isHittable && element.frame.minY >= surface.frame.minY+40 && element.frame.maxY <= bottomLimit {break}
        let above=element.exists && element.frame.midY<surface.frame.midY
        // Use the left padding margin (dx: 0.03) so scrolling never drags slider controls.
        let dx:CGFloat = backgroundScroll.exists ? 0.03 : 0.5
        surface.coordinate(withNormalizedOffset:CGVector(dx:dx,dy:above ? 0.35:0.65)).press(forDuration:0.05,thenDragTo:surface.coordinate(withNormalizedOffset:CGVector(dx:dx,dy:above ? 0.65:0.35)))
      }
      XCTAssertTrue(element.isHittable)
    }
    func setSwitch(_ element:XCUIElement,_ enabled:Bool){
      reveal(element)
      let expected=enabled ? "1":"0"
      _=XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"isEnabled == true"),object:element)],timeout:5)
      for attempt in 0..<2 {
        if element.value as? String == expected { break }
        if attempt == 0 {
          element.tap()
        } else {
          reveal(element)
          element.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
        }
        if XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",expected),object:element)],timeout:4) == .completed { break }
      }
      let saved=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",expected),object:element)
      let result=XCTWaiter.wait(for:[saved],timeout:6)
      if result != .completed {
        let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Background switch failed: "+element.identifier;shot.lifetime = .keepAlways;add(shot)
        let tree=XCTAttachment(string:app.debugDescription);tree.name="Background switch hierarchy";tree.lifetime = .keepAlways;add(tree)
      }
      XCTAssertEqual(result,.completed,"Background preference must reach the requested state: \(element.identifier)")
    }
    openSettings(app,page:"background");let classicTheme=app.descendants(matching:.any).matching(identifier:"visual-classic").firstMatch;reveal(classicTheme);classicTheme.tap()
    // Other appearance tests import an image and persist its selection. Choose
    // an explicit neutral base before asserting restoration after flow stops.
    openSettings(app,page:"background")
    let solid=app.descendants(matching:.any).matching(identifier:"background-solid").firstMatch;reveal(solid);solid.tap()
    openSettings(app,page:"background")
    for id in ["visual-global-motion","visual-motion"] {setSwitch(app.switches[id],false)}
    openSettings(app,page:"theme");app.descendants(matching:.any).matching(identifier:"theme-light").firstMatch.tap()
    openSettings(app,page:"appearance");let follow=app.switches["appearance-cover-color"];reveal(follow);if follow.value as? String != "1"{follow.tap()}
    openNavidromeSources(app)
    for (label,value) in [("Navidrome服务器地址","http://127.0.0.1:18439"),("Navidrome用户名","fixture-theme"),("Navidrome密码","fixture-password")] {
      let field=label=="Navidrome密码" ? app.secureTextFields[label] : app.textFields[label];reveal(field);field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")
    }
    app.buttons["验证并保存连接"].tap();XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:20))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap();app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let themeAccount=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-theme").firstMatch;XCTAssertTrue(themeAccount.waitForExistence(timeout:10));if (themeAccount.value as? String) != "1" {themeAccount.tap()}
    let album=app.buttons["navidrome-item-album-fixture-album"];XCTAssertTrue(album.waitForExistence(timeout:15));album.tap();let redSong=app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","red cover tone")).firstMatch;XCTAssertTrue(redSong.waitForExistence(timeout:10));reveal(redSong);redSong.tap()
    func screenImage()->CGImage? {
      // XCTScreenshot can encode a valid PNG while UIImage.cgImage is nil.
      // Read that immutable PNG directly and use physical screen pixels.
      let image=BackgroundPixels.decode(XCUIScreen.main.screenshot().pngRepresentation)
      XCTAssertNotNil(image,"The actual screen PNG must decode before checking colors")
      return image
    }
    func redMinusBlue()->Int {
      guard let image=screenImage() else{return 0}
      let scale=UIScreen.main.scale,rgba=BackgroundPixels.rgba(image,at:CGPoint(x:6*scale,y:180*scale))
      return rgba.count==4 ? Int(rgba[0])-Int(rgba[2]) : 0
    }
    func expectTint(_ red:Bool,_ title:String){
      let expectation=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in let delta=redMinusBlue();return red ? delta>12 : delta < -12},object:app)
      XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:20),.completed,"Visible global tint must follow the decoded \(red ? "red" : "blue") cover on \(title)")
      let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=title;shot.lifetime = .keepAlways;add(shot)
    }
    expectTint(true,"Red cover private library")
    app.descendants(matching:.any).matching(identifier:"tab-discover").firstMatch.tap();expectTint(true,"Red cover discovery")
    openSettings(app,page:"appearance");expectTint(true,"Red cover appearance settings")
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    // The private-library page remounts on tab changes and selects its first
    // account. Select the color fixture explicitly before opening its album.
    XCTAssertTrue(themeAccount.waitForExistence(timeout:10));reveal(themeAccount);themeAccount.tap()
    XCTAssertTrue(album.waitForExistence(timeout:15));reveal(album);album.tap()
    let blue=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","blue cover tone")).firstMatch;XCTAssertTrue(blue.waitForExistence(timeout:15));for _ in 0..<20{if blue.isHittable{break};app.swipeUp()};XCTAssertTrue(blue.isHittable,"Blue cover song must be reachable in the album list");blue.tap();expectTint(false,"Blue cover private library")
    openSettings(app,page:"appearance");expectTint(false,"Blue cover appearance settings")
    let restoredFollow=app.switches["appearance-cover-color"];reveal(restoredFollow);restoredFollow.tap()
    let fallback=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in abs(redMinusBlue())<12},object:app);XCTAssertEqual(XCTWaiter.wait(for:[fallback],timeout:10),.completed)
    restoredFollow.tap();expectTint(false,"Blue cover enabled again")
    app.terminate();launch();openSettings(app,page:"appearance");expectTint(false,"Blue cover restored paused after restart")
    // Global flow has its own persisted switch and works with tint disabled.
    // Assert actual pixels, not merely the presence of the background view.
    openSettings(app,page:"background")
    let tint=app.switches["visual-cover-color"];reveal(tint);if tint.value as? String != "0"{tint.tap()}
    app.buttons["settings-back"].tap()
    let noCover=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in abs(redMinusBlue())<12},object:app);XCTAssertEqual(XCTWaiter.wait(for:[noCover],timeout:10),.completed)
    openSettings(app,page:"background")
    let global=app.switches["visual-global-motion"];reveal(global);global.tap();XCTAssertEqual(global.value as? String,"1")
    let playerMotion=app.switches["visual-motion"];reveal(playerMotion);XCTAssertEqual(playerMotion.value as? String,"0")
    app.buttons["settings-back"].tap();expectTint(false,"Global flow without cover tint")
    app.descendants(matching:.any).matching(identifier:"tab-discover").firstMatch.tap();expectTint(false,"Global flow discovery independent of player motion")
    app.terminate();launch();openSettings(app,page:"background")
    let persistedGlobal=app.switches["visual-global-motion"];reveal(persistedGlobal);XCTAssertEqual(persistedGlobal.value as? String,"1")
    let persistedTint=app.switches["visual-cover-color"];reveal(persistedTint);XCTAssertEqual(persistedTint.value as? String,"0")
    let persistedPlayer=app.switches["visual-motion"];reveal(persistedPlayer);XCTAssertEqual(persistedPlayer.value as? String,"0")
    app.buttons["settings-back"].tap();expectTint(false,"Global flow restored paused")
    // Exercise the real native scene gate through playback, presentation,
    // foreground restoration and pause; pixel checks above remain independent.
    func motion(_ active:Bool){
      let id="ambient-motion-"+(active ? "active":"still")
      XCTAssertTrue(app.descendants(matching:.any).matching(identifier:id).firstMatch.waitForExistence(timeout:10))
      XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"ambient-soft-lights").firstMatch.waitForExistence(timeout:10),"Three-color flow must mount the registered native soft-light view")
    }
    func backgroundPixels()->[UInt8]{
      guard let image=screenImage() else{return []}
      let margin=6*UIScreen.main.scale
      return [0.22,0.36,0.5,0.64,0.78].flatMap{fraction->[UInt8] in
        [margin,CGFloat(image.width)-margin].flatMap{x in Array(BackgroundPixels.rgba(image,at:CGPoint(x:x,y:CGFloat(image.height)*fraction)).prefix(3))}
      }
    }
    motion(false)
    let stoppedPixels=backgroundPixels();XCTAssertEqual(stoppedPixels.count,30);XCTAssertEqual(stoppedPixels,backgroundPixels(),"Paused native scene must retain stable actual background pixels")
    openSettings(app,page:"skins")
    let classic=app.descendants(matching:.any).matching(identifier:"player-layout-classic").firstMatch;reveal(classic);classic.tap()
    app.buttons["mini-action-toggle"].tap();motion(true)
    let firstMotionPixels=backgroundPixels()
    let actualMotion=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let next=backgroundPixels()
      return next.count==30 && zip(firstMotionPixels,next).reduce(0){$0+abs(Int($1.0)-Int($1.1))}>=5
    },object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[actualMotion],timeout:20),.completed,"Native soft lights must change actual margin pixels while audio plays")
    app.buttons["打开播放页"].tap();motion(true)
    verifyLiveSpectrumOnPlayer(app,timeout:20,message:"Background presentation must preserve native PCM playback")
    let classicViewport=app.descendants(matching:.any).matching(identifier:"classic-player-scroll").firstMatch
    XCTAssertTrue(classicViewport.waitForExistence(timeout:10))
    XCTAssertGreaterThanOrEqual(classicViewport.frame.minY,app.frame.minY+20,"The scroll viewport itself must exclude the portrait status bar, including after content is scrolled")
    XCTAssertLessThanOrEqual(classicViewport.frame.maxY,app.frame.maxY-10,"Classic controls must stay above the home indicator")
    let activeBackground=XCTAttachment(screenshot:XCUIScreen.main.screenshot());activeBackground.name="Classic foreground background with native PCM";activeBackground.lifetime = .keepAlways;add(activeBackground)
    // A full-screen child covers the classic background; closing it must
    // restore that exact parent, and closing the player must restore the root.
    let queueEntry=app.buttons["查看播放队列"];reveal(queueEntry);queueEntry.tap()
    let closeQueue=app.buttons["收起队列"];XCTAssertTrue(closeQueue.waitForExistence(timeout:10));closeQueue.tap()
    let queueDismissed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:closeQueue)
    XCTAssertEqual(XCTWaiter.wait(for:[queueDismissed],timeout:10),.completed)
    motion(true)
    let resumedPixels=backgroundPixels()
    let resumedMotion=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let next=backgroundPixels()
      return next.count==30 && zip(resumedPixels,next).reduce(0){$0+abs(Int($1.0)-Int($1.1))}>=5
    },object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[resumedMotion],timeout:20),.completed,"Dismissing the full-screen queue must resume actual parent background motion without changing playback")
    let restoredBackground=XCTAttachment(screenshot:XCUIScreen.main.screenshot());restoredBackground.name="Classic parent restored after full-screen queue";restoredBackground.lifetime = .keepAlways;add(restoredBackground)
    XCTAssertGreaterThanOrEqual(classicViewport.frame.minY,app.frame.minY+20,"Returning from the full-screen queue must preserve the clipped scroll viewport")
    XCUIDevice.shared.press(.home);app.activate();motion(true)
    let closePlayer=app.buttons["收起播放页"];reveal(closePlayer);closePlayer.tap();motion(true)
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    // The standalone discovery entry that once opened a non-player full screen
    // from the search page was removed with batch 2 (search is its own page);
    // queue-modal layering above still guards presentation ownership. Root
    // motion must still run after the player closes and a plain tab shows.
    motion(true)
    let rootPixels=backgroundPixels()
    let rootMotion=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let next=backgroundPixels()
      return next.count==30 && zip(rootPixels,next).reduce(0){$0+abs(Int($1.0)-Int($1.1))}>=5
    },object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[rootMotion],timeout:20),.completed,"Root background motion must resume on a plain tab after the player closes")
    app.buttons["mini-action-toggle"].tap();motion(false)
    expectTint(false,"Visible global background restored after player and pause")
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    XCTAssertTrue(themeAccount.waitForExistence(timeout:10));reveal(themeAccount);themeAccount.tap()
    XCTAssertTrue(album.waitForExistence(timeout:15));reveal(album);album.tap()
    // Fresh synthetic artwork identities bypass only fixture cache reuse.
    // The real production loader is held at HTTP, then the display is recorded
    // independently so a final screenshot cannot masquerade as a crossfade.
    let transitionRed=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","transition red tone")).firstMatch
    XCTAssertTrue(transitionRed.waitForExistence(timeout:15));reveal(transitionRed)
    // Recorder startup can exceed the real cover loader's 10s timeout on CI.
    // Establish video readiness before creating the deliberately held request.
    _=try themeControl("record=1")
    transitionRed.tap()
    // Cover extraction is bounded by the native cache queue and can follow
    // the preceding blue request; give that queue its documented headroom.
    let heldRedResult=waitForHeldCover("red")
    if heldRedResult != .completed {
      let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Red cover request observation failure";shot.lifetime = .keepAlways;add(shot)
      let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Red cover request failure hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
    }
    XCTAssertEqual(heldRedResult,.completed,"The new red cover must reach the held HTTP fixture")
    expectTint(false,"Previous blue scene retained while red cover HTTP is held")
    // Theme changes are verified below with multi-point scene samples; keep
    // this held-request checkpoint focused on the async owner identity.
    let heldThemeImage=XCTAttachment(screenshot:XCUIScreen.main.screenshot());heldThemeImage.name="Pending red identity while blue scene remains visible after theme rebuild";heldThemeImage.lifetime = .keepAlways;add(heldThemeImage)
    _=try themeControl("release=red")
    expectTint(true,"Current red scene after bounded crossfade")
    _=try themeControl("stop=1")
    let transitionBlue=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","transition blue tone")).firstMatch
    let missing=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","transition missing tone")).firstMatch
    // Resolve both rows before starting the native request's ten-second clock.
    // Slow AX snapshots/scrolling must not turn this late-response probe into
    // a legitimate timeout and fallback of the current blue identity.
    reveal(missing);reveal(transitionBlue)
    XCTAssertTrue(missing.isHittable)
    let missingFrame=missing.frame,appFrame=app.frame
    let missingPoint=app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:missingFrame.midX-appFrame.minX,dy:missingFrame.midY-appFrame.minY))
    transitionBlue.tap()
    XCTAssertEqual(waitForHeldCover("blue"),.completed,"The blue identity itself must reach the held HTTP fixture")
    expectTint(true,"Previous red scene retained while blue cover HTTP is held")
    missingPoint.tap()
    XCTAssertEqual(waitForHeldCover("missing"),.completed,"The missing identity itself must supersede the held blue request before tint validation")
    let barrierState=try themeState()
    let blueAge=(barrierState["heldAgesMs"] as? [String:NSNumber])?["blue"]?.doubleValue
    XCTAssertNotNil(blueAge,"The old blue response must still be pending when the new owner starts")
    XCTAssertLessThan(blueAge ?? .infinity,10_000,"The owner switch must precede the production HTTP timeout")
    let timing=XCTAttachment(string:String(describing:barrierState));timing.name="Cover owner barrier ages before late blue release";timing.lifetime = .keepAlways;add(timing)
    _=try themeControl("release=blue")
    expectTint(true,"Late blue artwork cannot replace the retained red scene for a newer identity")
    _=try themeControl("release=missing")
    let failedFallback=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in abs(redMinusBlue())<12},object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[failedFallback],timeout:15),.completed,"Current cover failure must clear the retained scene")
    // Restore the original full-flow assertions after the asynchronous probe.
    let multi=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","multi cover tone")).firstMatch
    XCTAssertTrue(multi.waitForExistence(timeout:15));reveal(multi);multi.tap()
    func flowSamples()->[[UInt8]] {
      guard let image=screenImage() else{return []}
      let margin=6*UIScreen.main.scale
      return (2...8).flatMap{step in [margin,CGFloat(image.width)-margin].map{x in
        BackgroundPixels.rgba(image,at:CGPoint(x:x,y:CGFloat(image.height)*CGFloat(step)/10))
      }}
    }
    func waitForFlowSamples(timeout:TimeInterval,_ matches:@escaping([[UInt8]])->Bool)->(completed:Bool,samples:[[UInt8]]){
      // XCTest predicate expectations may evaluate screenshots on a private
      // queue. After an app relaunch, those captures can decode while every
      // one-pixel crop fails, even though the retained attachment PNG is
      // complete. Sample on the UI-test thread so the geometry check remains
      // exact without treating transient empty crops as a scene mismatch.
      let deadline=Date().addingTimeInterval(timeout)
      var best=[[UInt8]]()
      repeat {
        let samples=flowSamples()
        if samples.filter({$0.count==4}).count>best.filter({$0.count==4}).count{best=samples}
        if matches(samples){return(true,samples)}
        Thread.sleep(forTimeInterval:0.2)
      } while Date()<deadline
      return(false,best)
    }
    func expectThreeColors(_ name:String){
      XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"ambient-three-color").firstMatch.waitForExistence(timeout:10))
      // The two-stop base and four moving softened fields do not map to three
      // fixed stops. Sample only bare margins, requiring all three actual hues.
      let observed=waitForFlowSamples(timeout:20){BackgroundPixels.hasPrimaryHues($0)}
      let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)
      if !observed.completed {print("Background RGB samples for \(name): \(observed.samples)")}
      XCTAssertTrue(observed.completed,"Three-color flow must render distinct red, green and blue actual margins: \(name); last RGBA samples \(observed.samples)")
    }
    func pausedScene(_ name:String)->[[UInt8]] {
      motion(false)
      let pixels=flowSamples()
      XCTAssertEqual(pixels.count,14)
      XCTAssertTrue(pixels.allSatisfy{$0.count==4 && $0[3]==255},"Paused baseline must contain fourteen opaque actual pixels")
      XCTAssertEqual(pixels,flowSamples(),"Paused scene must settle before using it as a restart baseline")
      let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)
      return pixels
    }
    expectThreeColors("Three-color flow actual private library pixels")
    app.descendants(matching:.any).matching(identifier:"tab-discover").firstMatch.tap()
    expectThreeColors("Three-color flow actual discovery pixels")
    app.buttons["mini-action-toggle"].tap()
    _=pausedScene("Light paused scene before theme and restart")
    func marginBrightness()->Double {let bytes=backgroundPixels();return Double(bytes.reduce(0){$0+Int($1)})/Double(bytes.count)}
    let lightBrightness=marginBrightness()
    app.buttons["mini-action-toggle"].tap();motion(true)
    openSettings(app,page:"theme");app.descendants(matching:.any).matching(identifier:"theme-dark").firstMatch.tap()
    app.buttons["settings-back"].tap()
    expectThreeColors("Softened dark flow actual appearance pixels")
    XCTAssertLessThan(marginBrightness(),lightBrightness-60,"The same raw cover must rebuild a substantially darker native scene")
    app.buttons["mini-action-toggle"].tap()
    let darkBaseline=pausedScene("Dark paused scene before restart")
    let paletteBeforeRestart=try observePalette("Actual applied dark palette before restart")
    print("Dark stopped margin baseline: \(darkBaseline)")
    app.terminate();launch();motion(false)
    let restoredPlayer=app.buttons["打开播放页"]
    XCTAssertTrue(restoredPlayer.waitForExistence(timeout:10),"The paused player must restore after restart")
    restoredPlayer.tap()
    XCTAssertTrue(app.staticTexts["multi cover tone"].waitForExistence(timeout:10),"The same cover identity must restore after restart")
    app.buttons["收起播放页"].tap()
    motion(false)
    let restoredDark=pausedScene("Softened dark flow restored paused")
    let paletteAfterRestart=try observePalette("Actual applied dark palette after restart")
    XCTAssertNotEqual(paletteBeforeRestart["boot"] as? String,paletteAfterRestart["boot"] as? String,"Observation must come from a new process launch")
    let beforeStore=paletteBeforeRestart["store"] as? NSDictionary,afterStore=paletteAfterRestart["store"] as? NSDictionary
    XCTAssertEqual(beforeStore,afterStore,"Same cover must rebuild the identical ordered palette and actual scene identity")
    print("Restored dark stopped margins: \(restoredDark)")
    XCTAssertLessThan(marginBrightness(),lightBrightness-60,"Dark scene must survive restart")
    let darkStopped=backgroundPixels();XCTAssertEqual(darkStopped,backgroundPixels(),"Paused dark scene must remain stable")
    openSettings(app,page:"theme");app.descendants(matching:.any).matching(identifier:"theme-light").firstMatch.tap()
    app.buttons["settings-back"].tap()
    let restoredLight=pausedScene("Softened light flow restored paused")
    let paletteAfterLight=try observePalette("Actual applied light palette after rebuild",dark:false)
    XCTAssertEqual(beforeStore,paletteAfterLight["store"] as? NSDictionary,"Theme changes must preserve the actual ordered cover palette and identity")
    print("Restored light stopped margins: \(restoredLight)")
    XCTAssertGreaterThan(marginBrightness(),lightBrightness-30,"Light theme must rebuild even with unchanged identity and palette")
    openSettings(app,page:"background");setSwitch(persistedPlayer,true)
    setSwitch(persistedGlobal,false)
    app.buttons["settings-back"].tap()
    let restoredBase=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in abs(redMinusBlue())<12},object:app);XCTAssertEqual(XCTWaiter.wait(for:[restoredBase],timeout:10),.completed)
    openSettings(app,page:"background");reveal(persistedPlayer);XCTAssertEqual(persistedPlayer.value as? String,"1","Global switch must preserve playback animation choice")
    setSwitch(persistedPlayer,false)
    openNavidromeSources(app);let remove=app.buttons["移除连接：fixture-theme"];reveal(remove);remove.tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:15),"Wait for Keychain and repository removal to finish")
    let cleared=XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.buttons["打开播放页"])
    XCTAssertEqual(XCTWaiter.wait(for:[cleared],timeout:10),.completed,"Removing the active account must clear its mini entry")
    XCTAssertFalse(app.buttons["打开播放页"].exists)
  }
  func testBackgroundMotionSwitchRoundTrip() throws {
    let app=XCUIApplication();app.launch();openSettings(app,page:"background")
    let control=app.switches["visual-motion"],scroll=app.descendants(matching:.any).matching(identifier:"settings-scroll-background").firstMatch
    for _ in 0..<16 {if control.isHittable{break};scroll.swipeUp()}
    XCTAssertTrue(control.isHittable)
    let initial=control.value as? String
    let ready=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in control.isHittable && control.isEnabled},object:control)
    XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:10),.completed)
    control.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.5)).tap()
    let changed=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value != %@",initial ?? ""),object:control)
    XCTAssertEqual(XCTWaiter.wait(for:[changed],timeout:10),.completed)
    app.terminate();app.launch();openSettings(app,page:"background")
    for _ in 0..<16 {if control.isHittable{break};scroll.swipeUp()}
    XCTAssertNotEqual(control.value as? String,initial)
    control.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.5)).tap()
    let restored=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",initial ?? ""),object:control)
    XCTAssertEqual(XCTWaiter.wait(for:[restored],timeout:10),.completed)
  }
  func testStyleRecommendation() throws {
    let app=XCUIApplication();app.launch()
    func element(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func tab(_ name:String){
      let item=element("tab-"+name);XCTAssertTrue(item.waitForExistence(timeout:15));item.tap()
    }
    func reach(_ target:XCUIElement){
      for _ in 0..<24 {
        if target.exists&&target.isHittable{return}
        let above=target.exists && !target.frame.isEmpty && target.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.28:0.78))
          .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.78:0.28)))
      }
      XCTAssertTrue(target.exists&&target.isHittable,"Expected visible style control: \(target.identifier)")
    }
    func evidence(_ name:String){
      let attachment=XCTAttachment(screenshot:XCUIScreen.main.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)
    }
    func controlState(_ query:String="") throws -> [String:Any]{
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/discovery-fixture-control"+(query.isEmpty ? "":"?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    func control(_ query:String="") throws -> Int{integer("heldStylePlaylists",in:try controlState(query))}
    func dimension(_ id:String)->XCUIElement{element("style-dimension-"+id)}
    func choose(_ value:String,dimension name:String){
      let item=element("style-tag-\(name)-\(value)");reach(item);XCTAssertTrue(item.isEnabled);item.tap()
    }
    let count=element("style-selected-count")

    tab("discover")
    let entry=app.buttons["discovery-style-recommendation"]
    XCTAssertTrue(entry.waitForExistence(timeout:20));reach(entry)
    evidence("Discover exposes the bounded public-category style recommendation entry")
    _=try controlState("holdStyleCategories=1")
    for _ in 0..<3 {
      if element("style-recommendation-sheet").exists { break }
      reach(entry);entry.tap()
      if element("style-recommendation-sheet").waitForExistence(timeout:8){break}
    }
    XCTAssertTrue(element("style-recommendation-sheet").waitForExistence(timeout:10))
    XCTAssertEqual(count.label,"已选 0/5")
    XCTAssertTrue(app.staticTexts["正在读取公开分类…"].waitForExistence(timeout:10))
    let cancelCategories=element("style-category-cancel")
    XCTAssertTrue(cancelCategories.waitForExistence(timeout:10));reach(cancelCategories);cancelCategories.tap()
    XCTAssertTrue(app.staticTexts["分类读取已取消，可重试。"].waitForExistence(timeout:10))
    evidence("Category loading exposes cancellation and a retryable state")
    _=try controlState("styleCategories=normal&releaseStyle=1")
    let retryCategories=element("style-category-retry")
    XCTAssertTrue(retryCategories.waitForExistence(timeout:5));reach(retryCategories);retryCategories.tap()
    for (id,value) in [("genre","曲风"),("language","语种"),("mood","情感"),("theme","主题"),("scene","场景")] {
      let control=dimension(id)
      XCTAssertTrue(control.waitForExistence(timeout:15),"The five public dimensions must load")
      XCTAssertTrue(control.label.hasPrefix(value))
      XCTAssertTrue(control.isEnabled)
    }
    XCTAssertTrue(dimension("genre").isSelected)
    XCTAssertEqual(count.label,"已选 0/5")
    evidence("Five public style dimensions and the zero-selection limit")

    choose("说唱",dimension:"genre")
    XCTAssertEqual(count.label,"已选 1/5")
    reach(dimension("mood"));dimension("mood").tap();choose("治愈",dimension:"mood")
    reach(dimension("scene"));dimension("scene").tap();choose("夜晚",dimension:"scene")
    XCTAssertEqual(count.label,"已选 3/5")
    evidence("Genre, mood and scene selections share one explainable five-tag budget")
    let remove=element("style-selected-scene-夜晚");reach(remove);remove.tap();XCTAssertEqual(count.label,"已选 2/5")
    let clear=element("style-clear");reach(clear);clear.tap();XCTAssertEqual(count.label,"已选 0/5")
    XCTAssertFalse(element("style-generate-button").isEnabled,"Generation requires at least one tag")

    reach(dimension("genre"));dimension("genre").tap();choose("流行",dimension:"genre")
    reach(dimension("language"));dimension("language").tap();choose("华语",dimension:"language")
    reach(dimension("mood"));dimension("mood").tap();choose("伤感",dimension:"mood")
    reach(dimension("theme"));dimension("theme").tap();choose("校园",dimension:"theme")
    reach(dimension("scene"));dimension("scene").tap();choose("夜晚",dimension:"scene")
    XCTAssertEqual(count.label,"已选 5/5")
    reach(dimension("genre"));dimension("genre").tap()
    let sixth=element("style-tag-genre-电子");reach(sixth);XCTAssertFalse(sixth.isEnabled)
    evidence("The sixth unique tag is disabled without hiding the current dimension")
    reach(clear);clear.tap();XCTAssertEqual(count.label,"已选 0/5")

    reach(dimension("genre"));dimension("genre").tap();choose("说唱",dimension:"genre")
    _=try controlState("stylePlaylists=error")
    let generate=element("style-generate-button");reach(generate);generate.tap()
    XCTAssertTrue(app.staticTexts["1 个标签读取失败，请重试生成。"].waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["未完成：说唱"].waitForExistence(timeout:10))
    _=try controlState("stylePlaylists=empty")
    reach(generate);generate.tap()
    XCTAssertTrue(app.staticTexts["没有找到匹配的公开歌单，请调整标签后重试。"].waitForExistence(timeout:10))
    evidence("Generation separates transport failure from an empty public result")

    _=try controlState("stylePlaylists=normal&holdStylePlaylists=1")
    reach(generate);generate.tap()
    let cancelGeneration=element("style-generate-cancel")
    XCTAssertTrue(cancelGeneration.waitForExistence(timeout:10))
    let held=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in ((try? control()) ?? 0) >= 1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[held],timeout:10),.completed)
    evidence("A held public-category request is visibly cancellable")
    cancelGeneration.tap()
    XCTAssertTrue(app.staticTexts["已取消生成，可调整标签后重试。"].waitForExistence(timeout:10))
    _=try controlState("holdStylePlaylists=0&releaseStyle=1")
    XCTAssertFalse(element("style-result-0").waitForExistence(timeout:1),"A cancelled category response must not publish results")

    reach(clear);clear.tap()
    reach(dimension("genre"));dimension("genre").tap();choose("说唱",dimension:"genre");choose("电子",dimension:"genre")
    reach(dimension("mood"));dimension("mood").tap();choose("治愈",dimension:"mood")
    reach(dimension("scene"));dimension("scene").tap();choose("夜晚",dimension:"scene")
    XCTAssertEqual(count.label,"已选 4/5")
    _=try controlState("stylePlaylists=normal&failStyleTags=电子")
    reach(generate);generate.tap()
    XCTAssertTrue(app.staticTexts["1 个标签读取失败，其余结果已保留。"].waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["未完成：电子"].waitForExistence(timeout:10))
    let first=element("style-result-0")
    XCTAssertTrue(first.waitForExistence(timeout:10))
    XCTAssertTrue(first.label.contains("Synthetic shared playlist"))
    XCTAssertTrue(first.label.contains("命中说唱、治愈、夜晚"))
    XCTAssertEqual(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","style-result-")).count,4)
    evidence("Partial failure keeps deduplicated ranked results and all matched reasons")

    reach(first);first.tap()
    XCTAssertTrue(app.staticTexts["Synthetic shared playlist"].waitForExistence(timeout:20))
    XCTAssertTrue(app.staticTexts["网易云 · 已加载 2 / 2 首"].waitForExistence(timeout:10))
    evidence("A recommendation opens the existing public playlist detail")
    let back=app.buttons.matching(NSPredicate(format:"label IN %@",["返回精选","返回歌单广场"])).firstMatch;reach(back);back.tap()
    XCTAssertTrue(entry.waitForExistence(timeout:10))

    reach(entry);entry.tap()
    XCTAssertTrue(element("style-recommendation-sheet").waitForExistence(timeout:10))
    XCTAssertTrue(count.waitForExistence(timeout:10));XCTAssertEqual(count.label,"已选 0/5")
    let close=app.buttons["关闭风格化推荐"];XCTAssertTrue(close.waitForExistence(timeout:10));close.tap()
    XCTAssertTrue(waitForGone(element("style-recommendation-sheet"),timeout:10))
  }
  func testDiscoverySongActions() throws {
    let app=XCUIApplication();app.launch()
    func tab(_ name:String){let item=app.descendants(matching:.any).matching(identifier:"tab-"+name).firstMatch;XCTAssertTrue(item.waitForExistence(timeout:15));item.tap()}
    func reach(_ element:XCUIElement){
      for _ in 0..<16 {
        var bottomLimit=app.frame.maxY-110
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        if mini.exists && mini.frame.minY > app.frame.minY+160 { bottomLimit = min(bottomLimit, mini.frame.minY-12) }
        if element.exists && element.isHittable && element.frame.minY >= app.frame.minY+40 && element.frame.maxY <= bottomLimit {break}
        let above=element.exists && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))
      }
      XCTAssertTrue(element.isHittable,"Expected visible control: \(element.identifier)")
    }
    func evidence(_ name:String){let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
    func ensurePlaylistsTab(){let playlists=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","歌单")).firstMatch;if playlists.waitForExistence(timeout:3) && !playlists.isSelected{reach(playlists);playlists.tap()}}
    func switchDiscoverPlatform(_ id:String){let trigger=app.buttons["discovery-platform-trigger"];XCTAssertTrue(trigger.waitForExistence(timeout:10));reach(trigger);trigger.tap();let option=app.descendants(matching:.any).matching(identifier:"platform-"+id).firstMatch;XCTAssertTrue(option.waitForExistence(timeout:10));option.tap()}
    func detail(){if app.buttons["刷新歌单"].exists{return};ensurePlaylistsTab();let first=app.buttons["discovery-item-0"];XCTAssertTrue(first.waitForExistence(timeout:15));reach(first);first.tap();XCTAssertTrue(app.buttons["刷新歌单"].waitForExistence(timeout:10))}
    let more=app.buttons["更多操作：Synthetic discovery one"]
    let panel=app.descendants(matching:.any).matching(identifier:"discovery-actions").firstMatch
    func action(_ name:String)->XCUIElement{app.buttons["discovery-action-"+name]}
    func actions(){reach(more);more.tap();XCTAssertTrue(panel.waitForExistence(timeout:10));for name in ["下一首","加入队列","加入歌单"]{XCTAssertTrue(action(name).waitForExistence(timeout:10));XCTAssertTrue(action(name).isHittable)}}
    let name="Nexus discovery actions "+String(UUID().uuidString.prefix(8))
    func controlState(_ query:String="") throws -> [String:Any] {
      let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/discovery-fixture-control"+(query.isEmpty ? "" : "?"+query))!)
      return (try JSONSerialization.jsonObject(with:bytes) as? [String:Any]) ?? [:]
    }
    func integer(_ key:String,in value:[String:Any])->Int{(value[key] as? NSNumber)?.intValue ?? -1}
    func control(_ query:String="") throws -> Int {
      integer("held",in:try controlState(query))
    }
    tab("discover")
    let toolsButton=app.buttons["展开歌单导入"]
    XCTAssertTrue(toolsButton.waitForExistence(timeout:15),"Discovery shortcut row must expose playlist import")
    for _ in 0..<12 {
      if toolsButton.isHittable && toolsButton.frame.minX >= app.frame.minX+8 && toolsButton.frame.maxX <= app.frame.maxX-8 { break }
      if toolsButton.frame.midY < app.frame.minY+40 || toolsButton.frame.midY > app.frame.maxY-110 {
        let above=toolsButton.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7 : 0.35)))
        continue
      }
      let rowY=min(max(toolsButton.frame.midY/app.frame.height,0.18),0.75)
      let rightOff=toolsButton.frame.midX > app.frame.midX
      app.coordinate(withNormalizedOffset:CGVector(dx:rightOff ? 0.85 : 0.15,dy:rowY)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:rightOff ? 0.15 : 0.85,dy:rowY)))
    }
    reach(toolsButton);toolsButton.tap()
    let linkInput=app.descendants(matching:.any).matching(identifier:"discovery-link-input").firstMatch
    XCTAssertTrue(linkInput.waitForExistence(timeout:10))
    let linkPreview=app.buttons["discovery-link-preview"]
    func replaceLink(_ value:String){
      reach(linkInput)
      replaceText(linkInput,with:value)
    }
    replaceLink("https://music.163.com.attacker.invalid/playlist?id=101")
    reach(linkPreview);linkPreview.tap()
    XCTAssertTrue(app.staticTexts["尚未识别此分享链接，请展开链接或输入公开歌单ID"].waitForExistence(timeout:10))
    evidence("Invalid public playlist host stays on the discovery page with safe copy")
    let requestsBeforePorts=integer("playlistLinkRequests",in:try controlState())
    for ported in ["https://music.163.com:443/playlist?id=101","https://163cn.tv:443/AbCd","http://163cn.tv:80/AbCd"] {
      replaceLink(ported);reach(linkPreview);linkPreview.tap()
      XCTAssertTrue(app.staticTexts["分享链接无效"].waitForExistence(timeout:10))
      XCTAssertFalse(app.buttons["刷新歌单"].exists)
      XCTAssertEqual(integer("playlistLinkRequests",in:try controlState()),requestsBeforePorts,"Explicit ports must not start short-link transport")
    }
    evidence("Explicit default ports are rejected without short-link transport")
    _=try controlState("holdShortNext=1")
    replaceLink("分享 https://163cn.tv/AbCd，")
    reach(linkPreview);linkPreview.tap()
    let linkCancel=app.buttons["discovery-link-cancel"]
    XCTAssertTrue(linkCancel.waitForExistence(timeout:10))
    let shortHeld=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? integer("heldShort",in:controlState()))==1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[shortHeld],timeout:10),.completed)
    evidence("Official short link is resolving and can be cancelled")
    linkCancel.tap();XCTAssertTrue(app.staticTexts["已取消解析。"].waitForExistence(timeout:5))
    XCTAssertEqual(integer("heldShort",in:try controlState("releaseShort=1")),0)
    XCTAssertFalse(app.buttons["刷新歌单"].waitForExistence(timeout:1),"A released late short link must not replace the current page after cancellation")
    _=try controlState("shortLink=connection")
    reach(linkPreview);linkPreview.tap()
    XCTAssertTrue(app.staticTexts["短链接网络连接失败，请展开完整链接或重试。"].waitForExistence(timeout:10))
    evidence("Short-link connection failure is explicit, redacted and retryable")
    _=try controlState("shortLink=normal")
    reach(linkPreview);linkPreview.tap()
    XCTAssertTrue(app.buttons["刷新歌单"].waitForExistence(timeout:10))
    XCTAssertTrue(app.staticTexts["网易云 · 已加载 2 / 2 首"].waitForExistence(timeout:10))
    let importButton=app.buttons["导入完整歌单到音乐库"]
    let refresh=app.buttons["刷新歌单"]
    _=try controlState("detail=empty")
    reach(refresh);refresh.tap()
    XCTAssertTrue(app.staticTexts["此歌单为空，无法导入。"].waitForExistence(timeout:10))
    let emptyImport=app.buttons["discovery-import-full"]
    XCTAssertTrue(emptyImport.waitForExistence(timeout:5));XCTAssertFalse(emptyImport.isEnabled)
    evidence("Empty public playlist is explicit and full import is disabled")
    _=try controlState("detail=normal")
    reach(refresh);refresh.tap()
    XCTAssertTrue(app.buttons["更多操作：Synthetic discovery one"].waitForExistence(timeout:10))
    XCTAssertFalse(app.staticTexts["此歌单为空，无法导入。"].exists)
    let selectable=app.buttons.containing(NSPredicate(format:"label CONTAINS %@","Synthetic discovery one")).matching(NSPredicate(format:"label BEGINSWITH %@","播放")).firstMatch
    reach(selectable);selectable.press(forDuration:1.1)
    let selection=app.descendants(matching:.any).matching(identifier:"discovery-selection-bar").firstMatch
    XCTAssertTrue(selection.waitForExistence(timeout:5));XCTAssertEqual(selection.label,"已选 1 / 2 首")
    let selectAll=app.buttons["discovery-select-all"];reach(selectAll);selectAll.tap()
    XCTAssertEqual(selection.label,"已选 2 / 2 首");XCTAssertEqual(selectAll.label,"取消全选")
    selectAll.tap();XCTAssertEqual(selection.label,"已选 0 / 2 首");XCTAssertEqual(selectAll.label,"全选")
    for action in ["收藏","加歌单","下一首","下载"]{XCTAssertFalse(app.buttons["discovery-action-\(action)"].isEnabled)}
    evidence("Discovery selection cleared without submitting songs")
    selectAll.tap();XCTAssertEqual(selection.label,"已选 2 / 2 首")
    app.buttons["discovery-cancel-selection"].tap();XCTAssertTrue(waitForGone(selection,timeout:5))
    let back=app.buttons.matching(NSPredicate(format:"label IN %@",["返回精选","返回歌单广场"])).firstMatch;reach(back);back.tap();detail()
    _=try control("holdNext=1");defer{_=try? control("release=1")}
    reach(importButton);importButton.tap();XCTAssertTrue(app.buttons["取消读取"].waitForExistence(timeout:10))
    let held=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in (try? control())==1},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[held],timeout:10),.completed,"The original full-read request must be held before navigating")
    reach(back);back.tap();detail()
    XCTAssertTrue(importButton.waitForExistence(timeout:5),"Returning to detail must restore the full-read action after cancelling its previous request")
    guard importButton.exists else{throw NSError(domain:"Discovery cancelled read state",code:1)}
    XCTAssertTrue(importButton.isEnabled);XCTAssertFalse(app.buttons["取消读取"].exists)
    XCTAssertEqual(try control("release=1"),0);XCTAssertFalse(app.alerts["导入公开歌单"].exists,"A cancelled request must never present a late import confirmation")
    importButton.tap();XCTAssertTrue(app.alerts["导入公开歌单"].waitForExistence(timeout:10));app.alerts.buttons["取消"].tap();evidence("Discovery navigation cancels full read and allows a fresh import preview")
    reach(back);back.tap();switchDiscoverPlatform("kw");detail()
    reach(importButton);importButton.tap()
    let incomplete=app.staticTexts["歌曲数量与平台声明不符，未导入不完整歌单 原音乐库保留。"]
    XCTAssertTrue(incomplete.waitForExistence(timeout:10));XCTAssertFalse(app.alerts["导入公开歌单"].exists);XCTAssertTrue(importButton.isEnabled);XCTAssertTrue(more.exists == false)
    evidence("Truncated provider playlist stays visible and cannot present an import confirmation")
    _=try control("completePlaylist=1");importButton.tap();XCTAssertTrue(app.alerts["导入公开歌单"].waitForExistence(timeout:10));XCTAssertTrue(app.alerts.staticTexts.containing(NSPredicate(format:"label CONTAINS %@","2 首")).firstMatch.exists);app.alerts.buttons["取消"].tap()
    // Original fixture uses the provider's real 100-item page boundary. Filter
    // the loaded rows so both pagination controls remain reachable on phones.
    _=try control("pager=1");reach(refresh);refresh.tap()
    func count(_ value:String){XCTAssertTrue(app.staticTexts["酷我音乐 · 已加载 "+value+" 首"].waitForExistence(timeout:10))}
    count("100 / 101")
    let filter=app.textFields["搜索已加载歌曲歌手专辑"];reach(filter);filter.tap();filter.typeText("Recovery marker\n")
    let markerOne=app.buttons.containing(NSPredicate(format:"label CONTAINS %@","Recovery marker one")).firstMatch
    let markerTwo=app.buttons.containing(NSPredicate(format:"label CONTAINS %@","Recovery marker two")).firstMatch
    let failure=app.staticTexts["此平台暂时无法读取，请重试或选择其他平台。已加载内容保留。"]
    let next=app.buttons["加载更多"],retry=app.buttons["重试"]
    _=try control("failNext=1");reach(next);next.tap();XCTAssertTrue(failure.waitForExistence(timeout:10));count("100 / 101");XCTAssertTrue(markerOne.exists);XCTAssertFalse(markerTwo.exists)
    evidence("Append failure preserves loaded count and filtered songs")
    reach(retry);retry.tap();count("101 / 101");XCTAssertTrue(markerTwo.waitForExistence(timeout:10));XCTAssertFalse(next.exists)
    XCTAssertEqual(filter.value as? String,"Recovery marker");evidence("Append retries the same page without duplicate rows")
    _=try control("failNext=1");reach(refresh);refresh.tap();XCTAssertTrue(failure.waitForExistence(timeout:10));count("101 / 101");XCTAssertTrue(markerOne.exists);XCTAssertTrue(markerTwo.exists);XCTAssertEqual(filter.value as? String,"Recovery marker")
    evidence("Refresh failure retains both loaded pages and the active filter")
    _=try control("replace=1");reach(retry);retry.tap();count("100 / 101");XCTAssertFalse(markerOne.exists);XCTAssertFalse(markerTwo.exists)
    let replacement=app.buttons.containing(NSPredicate(format:"label CONTAINS %@","Recovery marker replacement one")).firstMatch
    XCTAssertTrue(replacement.waitForExistence(timeout:10));XCTAssertEqual(filter.value as? String,"Recovery marker")
    reach(next);next.tap();count("101 / 101");XCTAssertTrue(app.buttons.containing(NSPredicate(format:"label CONTAINS %@","Recovery marker replacement two")).firstMatch.waitForExistence(timeout:10))
    evidence("Successful refresh replaces rows and resets the next page")
    reach(back);back.tap();switchDiscoverPlatform("wy");detail()
    reach(more);evidence("Discovery compact song rows");actions()
    XCTAssertTrue(action("本地收藏").exists);evidence("Embedded discovery song actions")
    action("本地收藏").tap();actions();XCTAssertTrue(action("取消本地收藏").waitForExistence(timeout:5));action("取消本地收藏").tap()
    actions();action("加入歌单").tap()
    let input=app.textFields["新建音枢歌单名称"];XCTAssertTrue(input.waitForExistence(timeout:10));XCTAssertTrue(input.isHittable)
    input.tap();for character in name{input.typeText(String(character))};input.typeText("\n");XCTAssertEqual(input.value as? String,name)
    evidence("Discovery action sheet creates a local playlist");app.buttons["新建并添加"].tap()
    XCTAssertTrue(more.waitForExistence(timeout:10));XCTAssertTrue(more.isHittable)
    func library(){tab("library");let local=app.descendants(matching:.any).matching(identifier:"library-local").firstMatch;reach(local);local.tap();let lists=app.buttons["我的歌单"];reach(lists);lists.tap()}
    library();let single=app.buttons[name+" · 1首"];XCTAssertTrue(single.waitForExistence(timeout:10));reach(single)
    // The standalone discovery modal was removed with batch 2 (the discover
    // tab is the only presentation); re-enter the same detail there to prove
    // the second add still preserves the duplicate entry.
    tab("discover");detail();actions();evidence("Embedded discovery owns its song action sheet after tab return")
    action("加入歌单").tap();XCTAssertTrue(app.buttons["取消添加"].waitForExistence(timeout:10));app.buttons["取消添加"].tap()
    XCTAssertTrue(more.waitForExistence(timeout:10));actions();action("加入歌单").tap()
    let existing=app.buttons[name+" · 1 首"];XCTAssertTrue(existing.waitForExistence(timeout:10));reach(existing);existing.tap()
    XCTAssertTrue(more.waitForExistence(timeout:10))
    library();let duplicate=app.buttons[name+" · 2首"];XCTAssertTrue(duplicate.waitForExistence(timeout:10));reach(duplicate);evidence("Both discovery presentations preserve duplicate playlist entries");duplicate.tap()
    let delete=app.buttons["删除歌单"];reach(delete);delete.tap();app.alerts.buttons["删除"].tap()
    XCTAssertFalse(app.buttons[name+" · 2首"].exists)
  }
  func testDiscoveryAndAppearance() throws {
    let app=XCUIApplication();app.launch()
    openSettings(app,page:"theme")
    let dark=app.descendants(matching:.any).matching(identifier:"theme-dark").firstMatch
    for _ in 0..<14 {if dark.isHittable{break};app.swipeUp()}
    XCTAssertTrue(dark.exists);dark.tap()
    let darkImage=XCTAttachment(screenshot:app.screenshot());darkImage.lifetime = .keepAlways;add(darkImage)
    app.descendants(matching:.any).matching(identifier:"theme-light").firstMatch.tap()
    let lightImage=XCTAttachment(screenshot:app.screenshot());lightImage.lifetime = .keepAlways;add(lightImage)
    app.buttons["settings-back"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let discover=app.buttons["发现 · 分类 · 排行榜 · 歌单导入"]
    XCTAssertTrue(discover.waitForExistence(timeout:10));discover.tap()
    let first=app.descendants(matching:.any).matching(identifier:"discovery-item-0").firstMatch
    XCTAssertTrue(first.waitForExistence(timeout:20));first.tap()
    let refresh=app.buttons["刷新歌单"]
    XCTAssertTrue(refresh.waitForExistence(timeout:10));XCTAssertTrue(refresh.isHittable);refresh.tap()
    let importButton=app.buttons["导入完整歌单到音乐库"]
    XCTAssertTrue(importButton.waitForExistence(timeout:15));importButton.tap()
    XCTAssertTrue(app.alerts["导入公开歌单"].waitForExistence(timeout:40));app.alerts.buttons["取消"].tap()
    app.buttons["收起发现"].tap()
  }
  func testWayfarerImportPickerCancellation() throws {
    let app=XCUIApplication();app.launch()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    let button=app.buttons["导入漫途版本1备份"]
    XCTAssertTrue(button.waitForExistence(timeout:15))
    for _ in 0..<10 {if button.isHittable{break};app.swipeUp()}
    button.tap()
    let cancel=app.buttons["取消"]
    if cancel.waitForExistence(timeout:5){cancel.tap()}else{
      let english=app.buttons["Cancel"];XCTAssertTrue(english.waitForExistence(timeout:5));english.tap()
    }
    XCTAssertTrue(button.waitForExistence(timeout:5))
  }
  func testWayfarerAppImport() throws {
    let app=XCUIApplication();app.launch()
    let firstTitle="Nexus Wayfarer Fixture A",secondTitle="Nexus Wayfarer Fixture B",favoriteTitle="Wayfarer Favorite"
    func image(_ name:String){let value=XCTAttachment(screenshot:XCUIScreen.main.screenshot());value.name=name;value.lifetime = .keepAlways;add(value)}
    func reveal(_ element:XCUIElement){
      for _ in 0..<40 {
        if waitForHittable(element,timeout:0.3){return}
        let above=element.exists && !element.frame.isEmpty && element.frame.midY<app.frame.midY
        app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.3:0.72)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.72:0.3)))
      }
      XCTAssertTrue(waitForHittable(element,timeout:3),"Expected visible Wayfarer control: \(element.identifier)")
    }
    func tab(_ name:String){
      let rail=app.descendants(matching:.any).matching(identifier:"rail-tab-"+name).firstMatch
      let item=rail.exists ? rail:app.descendants(matching:.any).matching(identifier:"tab-"+name).firstMatch
      XCTAssertTrue(item.waitForExistence(timeout:15));XCTAssertTrue(waitForHittable(item,timeout:10));item.tap()
      let selected=XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:item)
      XCTAssertEqual(XCTWaiter.wait(for:[selected],timeout:5),.completed,"\(name) tab must actually become selected")
    }
    func playlist(_ title:String)->XCUIElement{app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",title)).firstMatch}
    func openPlaylistList(){tab("library");let lists=app.buttons["我的歌单"];XCTAssertTrue(lists.waitForExistence(timeout:10));reveal(lists);lists.tap()}
    func removeFixturePlaylists(){
      openPlaylistList()
      for _ in 0..<6 {
        let existing=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",firstTitle)).firstMatch
        let other=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",secondTitle)).firstMatch
        let target=existing.exists ? existing:other
        if !target.waitForExistence(timeout:2){break}
        reveal(target);target.tap();let remove=app.buttons["删除歌单"];reveal(remove);remove.tap();app.alerts.buttons["删除"].tap()
        XCTAssertTrue(waitForGone(target,timeout:10))
      }
    }
    func ensureMatchingSource(){
      openSettings(app,page:"sources")
      let disable=app.buttons["停用音源：Nexus Matching Fixture"]
      if disable.waitForExistence(timeout:3){XCTAssertTrue(disable.isEnabled);return}
      let enable=app.buttons["启用音源：Nexus Matching Fixture"]
      if enable.waitForExistence(timeout:3){reveal(enable);enable.tap();XCTAssertTrue(app.buttons["停用音源：Nexus Matching Fixture"].waitForExistence(timeout:20));return}
      let address=app.textFields["音源订阅地址"];reveal(address);address.tap()
      for character in "http://127.0.0.1:18439/matching-source.js"{address.typeText(String(character))}
      address.typeText("\n");app.buttons["从地址导入"].tap()
      XCTAssertTrue(enable.waitForExistence(timeout:20));reveal(enable);enable.tap()
      XCTAssertTrue(disable.waitForExistence(timeout:20));XCTAssertTrue(app.staticTexts["已启用"].firstMatch.waitForExistence(timeout:10))
    }
    func selectBackup(){
      let importer=app.buttons["导入漫途版本1备份"];XCTAssertTrue(importer.waitForExistence(timeout:15));reveal(importer);importer.tap()
      selectLocalFixture("Nexus Wayfarer Fixture",in:app)
    }
    func verifyPlaylist(_ title:String,_ expected:[String]){
      let row=playlist(title);XCTAssertTrue(row.waitForExistence(timeout:10));reveal(row);row.tap()
      XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout:10))
      let rows=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@",expected[0],expected[1],expected.count>2 ? expected[2]:expected[1]))
      XCTAssertTrue(rows.firstMatch.waitForExistence(timeout:10))
      let values=rows.allElementsBoundByIndex.map(\.label)
      let actual=values.prefix(expected.count).map{value in expected.first(where:value.hasPrefix) ?? value}
      XCTAssertEqual(Array(actual),expected)
      for index in 1..<min(values.count,expected.count){XCTAssertLessThan(rows.element(boundBy:index-1).frame.minY,rows.element(boundBy:index).frame.minY)}
    }

    removeFixturePlaylists()
    tab("library")
    selectBackup()
    let alert=app.alerts["导入漫途备份"]
    XCTAssertTrue(alert.waitForExistence(timeout:15))
    XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","2 个歌单、4 条歌单歌曲、1 首收藏")).firstMatch.exists)
    XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","1 条未支持来源将跳过")).firstMatch.exists)
    XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","忽略 2 个连接/音源配置及全部设置")).firstMatch.exists)
    XCTAssertFalse(alert.staticTexts.matching(NSPredicate(format:"label CONTAINS %@","fixture-secret")).firstMatch.exists)
    image("Wayfarer preview before import")
    alert.buttons["取消"].tap();XCTAssertTrue(waitForGone(alert,timeout:5))
    openPlaylistList();XCTAssertFalse(playlist(firstTitle).exists);XCTAssertFalse(playlist(secondTitle).exists)

    tab("library")
    selectBackup()
    XCTAssertTrue(alert.waitForExistence(timeout:15));alert.buttons["追加导入"].tap()
    let message=app.staticTexts["library-data-message"]
    XCTAssertTrue(message.waitForExistence(timeout:15));XCTAssertEqual(message.label,"漫途导入完成：2 个歌单、4 条歌曲")
    image("Wayfarer import appended without private source configuration")

    ensureMatchingSource()
    openPlaylistList()
    XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",firstTitle)).count,1)
    XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",secondTitle)).count,1)
    verifyPlaylist(firstTitle,["Wayfarer first","Wayfarer second","Wayfarer first"])
    let back=app.buttons["返回歌单列表"];reveal(back);back.tap()
    let qishui=playlist(secondTitle);reveal(qishui);qishui.tap()
    let qishuiRow=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Wayfarer Qishui")).firstMatch
    XCTAssertTrue(qishuiRow.waitForExistence(timeout:10));XCTAssertTrue(qishuiRow.label.contains("汽水 · 待匹配"))
    XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Wayfarer unsupported")).firstMatch.exists)
    image("Wayfarer playlists preserve order duplicates and unsupported count")

    app.terminate();app.launch();openPlaylistList()
    XCTAssertTrue(playlist(firstTitle).waitForExistence(timeout:10));XCTAssertTrue(playlist(secondTitle).exists)
    verifyPlaylist(firstTitle,["Wayfarer first","Wayfarer second","Wayfarer first"])
    let favorite=app.buttons["更多操作："+favoriteTitle];tab("library");let favorites=app.buttons["我的收藏"];reveal(favorites);favorites.tap()
    reveal(favorite);XCTAssertTrue(favorite.exists,"Imported favorite must persist after relaunch")
    image("Wayfarer favorite persists after relaunch")

    openPlaylistList();let persisted=playlist(firstTitle);reveal(persisted);persisted.tap()
    let tx=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Wayfarer second")).firstMatch
    XCTAssertTrue(tx.waitForExistence(timeout:10));reveal(tx);tx.tap()
    XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:15));app.buttons["打开播放页"].tap()
    verifyLiveSpectrumOnPlayer(app,timeout:60,message:"An imported QQ MID must enrich and play through the enabled LX source")
    let stateData=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/wayfarer-fixture-state")!)
    let state=try XCTUnwrap(JSONSerialization.jsonObject(with:stateData) as? [String:Any])
    let media=try XCTUnwrap(state["matchAudio"] as? [String:Int])
    let expectedAudio=try XCTUnwrap(state["expectedMatchingAudio"] as? String)
    XCTAssertGreaterThan(media[expectedAudio] ?? 0,0,"Playback must request this run's exact imported MID, not cached audio or a fuzzy replacement")
    image("Wayfarer imported track resolved to PCM")
    app.buttons["收起播放页"].tap()

    removeFixturePlaylists()
    tab("library");let favoritesTab=app.buttons["我的收藏"];reveal(favoritesTab);favoritesTab.tap()
    let removable=app.buttons["更多操作："+favoriteTitle]
    if removable.waitForExistence(timeout:3){reveal(removable);removable.tap();let unfavorite=app.buttons["取消本地收藏"];XCTAssertTrue(unfavorite.waitForExistence(timeout:5));unfavorite.tap();XCTAssertTrue(waitForGone(removable,timeout:10))}
  }
  func testQishuiPublicPlaylistImport() throws {
    let app=XCUIApplication();app.launch()
    let fixtureID="90071992547409931234",fixtureTitle="Nexus Qishui Fixture 20261101"
    func control(_ query:String){
      let path="http://127.0.0.1:18439/qishui-fixture-control?"+query
      XCTAssertNotNil(try? Data(contentsOf:URL(string:path)!),"Qishui fixture control must be reachable")
    }
    func tab(_ name:String){
      let item=app.descendants(matching:.any).matching(identifier:"tab-"+name).firstMatch
      XCTAssertTrue(item.waitForExistence(timeout:15));item.tap()
      func selected()->Bool{
        let deadline=Date().addingTimeInterval(2)
        repeat{
          if item.isSelected{return true}
          RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        }while Date()<deadline
        return item.isSelected
      }
      if !selected(){XCTAssertTrue(item.isHittable);item.tap()}
      XCTAssertTrue(selected(),"Library tab must actually become selected")
    }
    func reveal(_ element:XCUIElement,up:Bool=true){
      for _ in 0..<32 {
        if element.isHittable{return}
        if element.exists && !element.frame.isEmpty{
          let above=element.frame.midY<app.frame.midY
          app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.3:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.7:0.3)))
        }else{app.swipeUp()}
      }
      XCTAssertTrue(element.isHittable,"Expected visible Qishui control: \(element.identifier)")
    }
    func image(_ name:String){
      let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)
    }
    func openPlaylistList(){
      tab("library")
      let lists=app.buttons["我的歌单"]
      XCTAssertTrue(lists.waitForExistence(timeout:10));reveal(lists);lists.tap()
    }
    func removeFixturePlaylistIfPresent(){
      let existing=app.buttons[fixtureTitle+" · 3首"]
      if existing.waitForExistence(timeout:3){
        reveal(existing);existing.tap()
        let remove=app.buttons["删除歌单"];reveal(remove);remove.tap();app.alerts.buttons["删除"].tap()
        XCTAssertTrue(waitForGone(existing,timeout:10),"Only the previous synthetic Qishui playlist must be removed")
      }
    }
    control("reset=1")
    defer{control("reset=1")}
    openPlaylistList()
    removeFixturePlaylistIfPresent()

    let importButton=app.buttons["导入汽水公开歌单"]
    XCTAssertTrue(importButton.waitForExistence(timeout:15));reveal(importButton)
    XCTAssertGreaterThanOrEqual(importButton.frame.height,44,"Qishui import entry must expose a 44pt target")
    control("hold=1");importButton.tap()
    let input=app.textFields["汽水公开歌单链接或ID"]
    XCTAssertTrue(input.waitForExistence(timeout:10));input.tap()
    for character in fixtureID{input.typeText(String(character))};input.typeText("\n")
    let close=app.buttons["收起汽水导入"],read=app.buttons["读取并预览汽水歌单"]
    XCTAssertTrue(read.waitForExistence(timeout:5));XCTAssertTrue(read.isEnabled)
    XCTAssertGreaterThanOrEqual(close.frame.height,44);XCTAssertGreaterThanOrEqual(read.frame.height,44)
    image("Qishui import entered long numeric playlist ID")
    read.tap()
    let cancel=app.buttons["取消汽水读取"]
    XCTAssertTrue(cancel.waitForExistence(timeout:10),"A held first page must expose cancellation")
    XCTAssertGreaterThanOrEqual(cancel.frame.height,44)
    cancel.tap();control("release=1")
    let enabled=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:read)
    XCTAssertEqual(XCTWaiter.wait(for:[enabled],timeout:10),.completed,"Cancel must restore the read action")
    read.tap()
    let summary=app.descendants(matching:.any).matching(identifier:"qishui-import-summary").firstMatch
    XCTAssertTrue(summary.waitForExistence(timeout:15),"Both synthetic service pages must complete before preview")
    XCTAssertEqual(summary.label,"完整读取 3 条 · 保留重复项 · 作为新歌单追加")
    XCTAssertTrue(app.staticTexts["Synthetic Qishui one"].exists)
    XCTAssertTrue(app.staticTexts["Synthetic Qishui two"].exists)
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"qishui-preview-2").firstMatch.exists)
    let title=app.textFields["汽水导入歌单名称"]
    XCTAssertTrue(title.waitForExistence(timeout:5));replaceText(title,with:fixtureTitle)
    let confirm=app.buttons["确认追加汽水歌单"]
    XCTAssertGreaterThanOrEqual(confirm.frame.height,44)
    image("Qishui complete two-page preview with duplicate retained")
    confirm.tap()
    let saved=app.descendants(matching:.any).matching(identifier:"qishui-import-message").firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout:10))
    XCTAssertEqual(saved.label,"已追加导入 3 条，原始歌曲保留；播放时匹配其他平台。")
    image("Qishui playlist appended and saved")
    close.tap();XCTAssertTrue(importButton.waitForExistence(timeout:10))

    openPlaylistList()
    let playlist=app.buttons[fixtureTitle+" · 3首"]
    XCTAssertTrue(playlist.waitForExistence(timeout:10));reveal(playlist);playlist.tap()
    XCTAssertTrue(app.staticTexts[fixtureTitle].waitForExistence(timeout:10))
    func playlistRows()->XCUIElementQuery{app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Synthetic Qishui"))}
    func verifyPlaylistRows(_ context:String){
      XCTAssertTrue(playlistRows().firstMatch.waitForExistence(timeout:10),context)
      let rows=playlistRows().allElementsBoundByIndex
      XCTAssertEqual(rows.count,3,context)
      XCTAssertTrue(rows[0].label.hasPrefix("Synthetic Qishui one"),context)
      XCTAssertTrue(rows[1].label.hasPrefix("Synthetic Qishui two"),context)
      XCTAssertTrue(rows[2].label.hasPrefix("Synthetic Qishui one"),context)
      XCTAssertLessThan(rows[0].frame.minY,rows[1].frame.minY,context+" one before two")
      XCTAssertLessThan(rows[1].frame.minY,rows[2].frame.minY,context+" repeated row remains last")
      for row in rows{XCTAssertTrue(row.label.contains("Fixture artist · 汽水 · 待匹配"),context)}
    }
    verifyPlaylistRows("Imported playlist must preserve order, duplicate rows and pending matching")
    image("Imported Qishui playlist preserves order duplicate and pending matching")

    app.terminate();app.launch()
    openPlaylistList()
    let persisted=app.buttons[fixtureTitle+" · 3首"]
    XCTAssertTrue(persisted.waitForExistence(timeout:10));reveal(persisted);persisted.tap()
    verifyPlaylistRows("Imported playlist must persist order, duplicate rows and pending matching")
    image("Qishui imported playlist persists across relaunch")
    let remove=app.buttons["删除歌单"];reveal(remove);remove.tap();app.alerts.buttons["删除"].tap()
    XCTAssertTrue(waitForGone(persisted,timeout:10),"The test must remove only its synthetic Qishui playlist")
  }
  func testGraphicalEQPresetPersistence() throws {
    let app=XCUIApplication();app.launch()
    openSettings(app,page:"equalizer")
    var viewportID="settings-viewport-equalizer"
    func reveal(_ element:XCUIElement) {
      for _ in 0..<36 {
        let surface=app.descendants(matching:.any).matching(identifier:viewportID).firstMatch,viewport=surface.frame
        var bottomLimit=viewport.maxY-8
        let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
        if mini.exists && mini.frame.minY > viewport.minY+120 { bottomLimit = min(bottomLimit, mini.frame.minY-8) }
        let tabBar=app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch
        if tabBar.exists && tabBar.frame.minY > viewport.minY+120 { bottomLimit = min(bottomLimit, tabBar.frame.minY-12) }
        if element.exists && element.isHittable && element.frame.minY >= viewport.minY+8 && element.frame.maxY <= bottomLimit { return }
        let above=element.exists && element.frame.minY < viewport.minY+8
        // Left content padding avoids both curve/slider responders and the
        // native scroll indicator at the right edge (x396 on the cloud phone).
        surface.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.25 : 0.65)).press(forDuration:0.05,thenDragTo:surface.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.65 : 0.25)))
      }
      let failure=XCTAttachment(screenshot:app.screenshot());failure.name="EQ scroll reachability failure";failure.lifetime = .keepAlways;add(failure)
      XCTFail("Control not fully visible: \(element)\n\(app.debugDescription)")
    }
    func waitSelected(_ element:XCUIElement,_ expected:Bool=true,_ message:String="",file:StaticString=#filePath,line:UInt=#line) {
      let pred=NSPredicate{_,_ in element.exists && element.isSelected == expected}
      let result=XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:pred,object:nil)],timeout:5)
      if result != .completed {
        let snap=XCTAttachment(screenshot:app.screenshot());snap.name="EQ waitSelected timeout";snap.lifetime = .keepAlways;add(snap)
        let lines=app.debugDescription.split(separator:"\n").filter{$0.contains("Nexus EQ Test")||$0.contains("eq-builtin")||$0.contains("eq-preamp")||$0.contains("eq-curve")||$0.contains("Selected")}.prefix(15).joined(separator:" | ")
        XCTFail("\(message) expected isSelected=\(expected) exists=\(element.exists) actual=\(element.exists ? element.isSelected : false) frame=\(element.exists ? NSCoder.string(for:element.frame) : "none") label=\(element.exists ? element.label : "none") TREE=\(lines)",file:file,line:line)
      }
    }
    func waitValue(_ element:XCUIElement,_ expected:String,_ message:String="",file:StaticString=#filePath,line:UInt=#line) {
      let pred=NSPredicate{_,_ in element.exists && (element.value as? String) == expected}
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:pred,object:nil)],timeout:5),.completed,message,file:file,line:line)
    }
    func waitLabel(_ element:XCUIElement,_ expected:String,_ message:String="",file:StaticString=#filePath,line:UInt=#line) {
      let pred=NSPredicate{_,_ in element.exists && element.label == expected}
      XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:pred,object:nil)],timeout:5),.completed,message,file:file,line:line)
    }
    let stalePreset=app.buttons["删除预设Nexus EQ Test"]
    if stalePreset.exists { reveal(stalePreset); stalePreset.tap(); _ = waitForGone(stalePreset, timeout: 5) }
    let flat=app.buttons["eq-builtin-0"],bass=app.buttons["eq-builtin-1"];reveal(flat);flat.tap()
    waitSelected(flat,true)
    XCTAssertEqual(flat.frame.minY,bass.frame.minY,accuracy:1,"Normal phone type size shows two preset cards per row")
    XCTAssertGreaterThanOrEqual(flat.frame.height,44)
    bass.tap();waitSelected(bass,true);waitSelected(flat,false)
    let cardsImage=XCTAttachment(screenshot:app.screenshot());cardsImage.name="EQ preset cards and selected bass";cardsImage.lifetime = .keepAlways;add(cardsImage)
    flat.tap();waitSelected(flat,true);waitSelected(bass,false)
    let empty=app.staticTexts["eq-custom-empty"];reveal(empty);XCTAssertTrue(empty.exists)
    let slider=app.descendants(matching:.any).matching(identifier:"eq-preamp-slider").firstMatch;reveal(slider)
    slider.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.1,thenDragTo:slider.coordinate(withNormalizedOffset:CGVector(dx:0.75,dy:0.5)))
    let value=app.staticTexts["eq-preamp-slider-value"];XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in value.exists && value.label.contains("+")},object:nil)],timeout:5),.completed);let savedValue=value.label
    reveal(flat);waitSelected(flat,false,"Changing only preamp also clears preset selection")
    let curve=app.descendants(matching:.any).matching(identifier:"eq-curve").firstMatch;reveal(curve)
    curve.coordinate(withNormalizedOffset:CGVector(dx:0.45,dy:0.5)).press(forDuration:0.1,thenDragTo:curve.coordinate(withNormalizedOffset:CGVector(dx:0.45,dy:0.25)))
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"tab-settings").firstMatch.isSelected)
    let band=app.staticTexts["eq-band-slider-value"];XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in band.exists && band.label != "0.0 dB"},object:nil)],timeout:5),.completed);let savedCurve=curve.value as? String;XCTAssertTrue(savedCurve?.contains("500 Hz "+band.label) == true)
    let name=app.textFields["eq-preset-name"];reveal(name)
    name.tap();for character in "Nexus EQ Test" {name.typeText(String(character))};name.typeText("\n")
    let save=app.buttons["eq-save-preset"];reveal(save);save.tap()
    XCTAssertTrue(app.buttons["Nexus EQ Test"].waitForExistence(timeout:5))
    waitSelected(app.buttons["Nexus EQ Test"],true);XCTAssertFalse(empty.exists)
    let screenshot=XCTAttachment(screenshot:app.screenshot());screenshot.lifetime = .keepAlways;add(screenshot)
    app.terminate();app.launch();openSettings(app,page:"equalizer")
    let preset=app.buttons["Nexus EQ Test"];reveal(preset);preset.tap()
    waitSelected(preset,true)
    let enabled=app.switches["启用均衡器"];reveal(enabled);if enabled.value as? String != "1"{enabled.tap()};waitValue(enabled,"1")
    let zero=app.buttons["前级归零"];reveal(zero);zero.tap();waitLabel(value,"0.0 dB")
    reveal(curve);XCTAssertEqual(curve.value as? String,savedCurve,"Zeroing preamp must preserve every band")
    reveal(preset);waitSelected(preset,false,"Actual preamp participates in selected state");preset.tap();waitSelected(preset,true)
    reveal(enabled);enabled.tap();waitValue(enabled,"0")
    reveal(value);waitLabel(value,savedValue);reveal(curve);XCTAssertEqual(curve.value as? String,savedCurve,"Disabling preserves the configured curve")
    app.terminate();app.launch();openSettings(app,page:"equalizer")
    reveal(enabled);XCTAssertEqual(enabled.value as? String,"0","Bypass choice persists across restart")
    reveal(value);XCTAssertEqual(value.label,savedValue);reveal(curve);XCTAssertEqual(curve.value as? String,savedCurve)
    reveal(preset);waitSelected(preset,true,"Disabled EQ still identifies its actual configured preset")
    reveal(enabled);enabled.tap();waitValue(enabled,"1")
    let reset=app.buttons["重置均衡器曲线"];reveal(reset);reset.tap();reveal(value);waitLabel(value,"0.0 dB")
    reveal(curve);let flatCurve=[31,62,125,250,500,1000,2000,4000,8000,16000].map{"\($0) Hz 0.0 dB"}.joined(separator:"，");waitValue(curve,flatCurve)
    reveal(flat);waitSelected(flat,true);XCTAssertEqual(enabled.value as? String,"1","Reset preserves enabled choice")
    let resetImage=XCTAttachment(screenshot:app.screenshot());resetImage.name="EQ actual flat selection after independent zero and reset";resetImage.lifetime = .keepAlways;add(resetImage)
    reveal(preset);preset.tap();waitSelected(preset,true)
    app.buttons["删除预设Nexus EQ Test"].tap();XCTAssertTrue(waitForGone(preset,timeout:5))
    XCTAssertTrue(empty.waitForExistence(timeout:5))
    reveal(slider);waitLabel(value,savedValue)
    reveal(curve);XCTAssertEqual(curve.value as? String,savedCurve,"Every persisted EQ band must match after restart and preset restore")
    reveal(flat);flat.tap();waitSelected(flat,true);reveal(value);waitLabel(value,"0.0 dB");reveal(enabled);enabled.tap();waitValue(enabled,"0")
    openSettings(app,page:"playback")
    viewportID="settings-viewport-playback"
    let timer=app.buttons["15分钟"];reveal(timer);timer.tap()
    let sleepStatus=app.staticTexts["sleep-status"]
    XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in sleepStatus.exists && sleepStatus.label.contains("剩余")},object:nil)],timeout:5),.completed)
    let cancel=app.buttons["取消睡眠定时"];reveal(cancel);cancel.tap();waitLabel(sleepStatus,"未开启")
  }
  func testSleepCustomWheelsPreserveActiveTimer() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    openLocalAudioFromLibrary(app)
    app.buttons["导入音频文件"].tap()
    selectLocalFixture("Synthetic Tagged Tone",in:app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","已导入")).firstMatch.waitForExistence(timeout:20))
    let search=app.textFields["搜索本地歌曲艺术家专辑"];XCTAssertTrue(search.waitForExistence(timeout:10));replaceText(search,with:"Synthetic Tagged Tone")
    let track=app.buttons["local-track-0"];XCTAssertTrue(track.waitForExistence(timeout:10));track.tap();if app.buttons["收起本地音频"].waitForExistence(timeout:3){app.buttons["收起本地音频"].tap()}
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.buttons["收起播放页"].waitForExistence(timeout:10))
    let pause=app.buttons["暂停"].firstMatch;XCTAssertTrue(pause.waitForExistence(timeout:15));pause.tap()
    let more=app.buttons["更多播放控制"].firstMatch;XCTAssertTrue(more.waitForExistence(timeout:10))
    let moreReady=XCTNSPredicateExpectation(predicate:NSPredicate(format:"isHittable == true"),object:more)
    XCTAssertEqual(XCTWaiter.wait(for:[moreReady],timeout:10),.completed)
    more.tap();XCTAssertTrue(app.buttons["睡眠定时器"].waitForExistence(timeout:5));app.buttons["睡眠定时器"].tap()
    XCTAssertTrue(app.buttons["15 分钟"].waitForExistence(timeout:5));app.buttons["15 分钟"].tap()
    let status=app.descendants(matching:.any).matching(identifier:"sleep-status").firstMatch
    func reveal(_ element:XCUIElement){
      let surface=app.descendants(matching:.any).matching(identifier:"playback-control-panel-scroll").firstMatch
      XCTAssertTrue(surface.waitForExistence(timeout:5))
      for _ in 0..<18{
        if element.isHittable && element.frame.minY>=surface.frame.minY+6 && element.frame.maxY<=surface.frame.maxY-6{return}
        let above=element.exists && element.frame.midY<surface.frame.midY
        surface.coordinate(withNormalizedOffset:CGVector(dx:0.97,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:surface.coordinate(withNormalizedOffset:CGVector(dx:0.97,dy:above ? 0.75:0.25)))
      }
      XCTAssertTrue(element.isHittable)
    }
    func seconds()->Int?{
      guard status.label.hasPrefix("剩余 ") else{return nil}
      let parts=status.label.dropFirst(3).split(separator:":").compactMap{Int($0)}
      if parts.count==2{return parts[0]*60+parts[1]}
      if parts.count==3{return parts[0]*3600+parts[1]*60+parts[2]}
      return nil
    }
    XCTAssertTrue(status.waitForExistence(timeout:5))
    let presetStarted=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in guard let remaining=seconds() else{return false};return remaining>840 && remaining<=900},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[presetStarted],timeout:5),.completed)
    app.buttons["自定义"].tap()
    let hours=app.descendants(matching:.any).matching(identifier:"sleep-wheel-小时").firstMatch
    let minutes=app.descendants(matching:.any).matching(identifier:"sleep-wheel-分钟").firstMatch
    XCTAssertTrue(hours.waitForExistence(timeout:5));XCTAssertTrue(minutes.exists)
    func value(_ wheel:XCUIElement)->String{wheel.value as? String ?? ""}
    func expectValue(_ wheel:XCUIElement,_ expected:String){
      let match=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",expected),object:wheel)
      XCTAssertEqual(XCTWaiter.wait(for:[match],timeout:5),.completed,"Wheel value must reflect its selected row")
    }
    reveal(minutes)
    for _ in 0..<15{if value(minutes)=="0"{break};minutes.swipeDown(velocity:.fast)}
    expectValue(hours,"0");expectValue(minutes,"0")
    let before=try XCTUnwrap(seconds())
    let start=app.buttons["开始定时"];XCTAssertTrue(start.waitForExistence(timeout:5));reveal(start);start.tap()
    XCTAssertTrue(app.staticTexts["请选择至少1分钟"].waitForExistence(timeout:5))
    let after=try XCTUnwrap(seconds());XCTAssertLessThanOrEqual(after,before);XCTAssertGreaterThan(after,before-20)
    XCTAssertTrue(app.buttons["取消睡眠定时"].exists)
    func image(_ name:String){let shot=XCTAttachment(screenshot:app.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
    image("Sleep zero wheel input preserves active deadline")
    func step(_ wheel:XCUIElement,_ increase:Bool){
      reveal(wheel)
      let start=wheel.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:increase ? 0.75:0.25))
      let end=start.withOffset(CGVector(dx:0,dy:increase ? -36:36))
      start.press(forDuration:0.1,thenDragTo:end,withVelocity:XCUIGestureVelocity(rawValue:80),thenHoldForDuration:0.3)
    }
    step(hours,true);expectValue(hours,"1");reveal(start);start.tap()
    let hourStarted=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in guard let remaining=seconds() else{return false};return remaining>3540 && remaining<=3600},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[hourStarted],timeout:5),.completed,"The hour wheel must reach the native timer")
    image("Sleep custom hour wheel starts native deadline")
    step(hours,false);expectValue(hours,"0");step(minutes,true);expectValue(minutes,"1");reveal(start);start.tap()
    let minuteStarted=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in guard let remaining=seconds() else{return false};return remaining>40 && remaining<=60},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[minuteStarted],timeout:5),.completed,"The minute wheel must reach the native timer")
    XCTAssertFalse(app.staticTexts["请选择至少1分钟"].exists)
    image("Sleep custom minute wheel starts native deadline")
    let cancel=app.buttons["取消睡眠定时"];reveal(cancel);cancel.tap();XCTAssertEqual(status.label,"未开启")
    let finish=app.switches["播完当前歌曲再停止"];XCTAssertTrue(finish.exists);reveal(finish);finish.tap()
    XCTAssertEqual(status.label,"本曲播放结束后停止")
    step(minutes,false);expectValue(minutes,"0");reveal(start);start.tap()
    XCTAssertTrue(app.staticTexts["请选择至少1分钟"].waitForExistence(timeout:5));XCTAssertEqual(status.label,"本曲播放结束后停止")
    image("Sleep zero wheel input preserves track binding")
    reveal(cancel);cancel.tap();XCTAssertEqual(status.label,"未开启")
    let back=app.buttons["返回播放选项"];reveal(back);back.tap();XCTAssertTrue(app.buttons["收起播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:5));app.buttons["收起播放页"].tap()
  }
  func testSleepCustomDurationAndRestart() throws {
    let app=XCUIApplication();app.launch()
    openSettings(app,page:"playback")
    func reveal(_ element:XCUIElement){
      let surface=app.descendants(matching:.any).matching(identifier:"settings-viewport-playback").firstMatch
      XCTAssertTrue(surface.waitForExistence(timeout:10))
      for _ in 0..<24 {
        if waitForHittable(element,timeout:0.1) && element.frame.minY>=surface.frame.minY+8 && element.frame.maxY<=surface.frame.maxY-8{return}
        let above=element.exists && element.frame.minY<surface.frame.minY+8
        surface.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:surface.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.75:0.25)))
      }
      XCTFail("Sleep control must be fully visible: \(element)")
    }
    let status=app.staticTexts["sleep-status"],field=app.textFields["睡眠定时分钟"],start=app.buttons["开始自定义定时"]
    let cancel=app.buttons["取消睡眠定时"]
    if cancel.exists {reveal(cancel);cancel.tap()}
    reveal(field);replaceText(field,with:"2")
    reveal(start);start.tap()
    func seconds()->Int?{
      let label=status.label
      guard label.hasPrefix("剩余 ") else{return nil}
      let parts=label.dropFirst(3).split(separator:":").compactMap{Int($0)}
      guard parts.count==2 else{return nil}
      return parts[0]*60+parts[1]
    }
    let started=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard let remaining=seconds() else{return false}
      return remaining>90 && remaining<=120
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[started],timeout:5),.completed,"Custom duration must reach the native timer")
    reveal(status)
    let active=XCTAttachment(screenshot:app.screenshot());active.name="Sleep custom two minute timer active";active.lifetime = .keepAlways;add(active)
    for invalid in ["0","1441"] {
      reveal(field);replaceText(field,with:invalid)
      reveal(start);start.tap()
      XCTAssertTrue(app.staticTexts["请输入1到1440分钟"].waitForExistence(timeout:5))
      XCTAssertNotNil(seconds(),"Rejected input must preserve the existing native timer")
    }
    let beforeBackground=try XCTUnwrap(seconds())
    XCUIDevice.shared.press(.home)
    RunLoop.current.run(until:Date().addingTimeInterval(3))
    app.activate()
    reveal(status)
    let afterBackground=try XCTUnwrap(seconds())
    XCTAssertLessThan(afterBackground,beforeBackground,"The native deadline must continue while the App is in the background")
    XCTAssertGreaterThan(afterBackground,0)
    app.terminate();app.launch();openSettings(app,page:"playback")
    reveal(status);XCTAssertEqual(status.label,"未开启","Process restart must cancel sleep timing")
    XCTAssertFalse(cancel.exists)
    let restarted=XCTAttachment(screenshot:app.screenshot());restarted.name="Sleep timer cancelled after process restart";restarted.lifetime = .keepAlways;add(restarted)
  }
  func testSleepDurationExpiryPausesAudio() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    func reveal(_ element:XCUIElement,in viewport:XCUIElement){
      XCTAssertTrue(viewport.waitForExistence(timeout:10))
      for _ in 0..<24 {
        if element.exists && element.isHittable && viewport.frame.insetBy(dx:0,dy:8).contains(element.frame){return}
        let above=element.exists && element.frame.midY<viewport.frame.midY
        viewport.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.75:0.25)))
      }
      XCTFail("Control must be fully visible: \(element)")
    }
    func type(_ field:XCUIElement,_ value:String){
      reveal(field,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
      field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")
    }
    openNavidromeSources(app)
    let remove=app.buttons["移除连接：fixture-user"]
    if remove.exists {
      reveal(remove,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
      remove.tap();app.alerts.buttons["移除"].tap()
      XCTAssertTrue(remove.waitForNonExistence(timeout:10),"A prior synthetic connection must leave before reconnecting")
    }
    type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439")
    type(app.textFields["Navidrome用户名"],"fixture-user")
    type(app.secureTextFields["Navidrome密码"],"fixture-password")
    let save=app.buttons["验证并保存连接"]
    reveal(save,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch);save.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch
    XCTAssertTrue(account.waitForExistence(timeout:10));account.tap()
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:15));album.tap()
    let playAll=app.buttons["播放全部"];XCTAssertTrue(playAll.waitForExistence(timeout:10));playAll.tap()
    let openPlayer=app.buttons["打开播放页"];XCTAssertTrue(openPlayer.waitForExistence(timeout:10));openPlayer.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:15),"Natural expiry must start from actual audio playback")
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout:5))
    XCTAssertTrue((progress.value as? String)?.hasSuffix(" / 2:00")==true,"The 120-second fixture must remain longer than the timer: \(String(describing:progress.value))")
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["睡眠定时器"].waitForExistence(timeout:5));app.buttons["睡眠定时器"].tap()
    XCTAssertTrue(app.buttons["自定义"].waitForExistence(timeout:5));app.buttons["自定义"].tap()
    let minutes=app.descendants(matching:.any).matching(identifier:"sleep-wheel-分钟").firstMatch
    XCTAssertTrue(minutes.waitForExistence(timeout:5))
    let panel=app.descendants(matching:.any).matching(identifier:"playback-control-panel-scroll").firstMatch
    reveal(minutes,in:panel)
    for _ in 0..<20 {
      if minutes.value as? String=="0"{break}
      minutes.swipeDown(velocity:.fast)
    }
    XCTAssertEqual(minutes.value as? String,"0","The minute wheel must expose a real zero row before stepping to one")
    let start=minutes.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.75))
    start.press(forDuration:0.1,thenDragTo:start.withOffset(CGVector(dx:0,dy:-36)),withVelocity:XCUIGestureVelocity(rawValue:80),thenHoldForDuration:0.3)
    let minuteSelected=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","1"),object:minutes)
    XCTAssertEqual(XCTWaiter.wait(for:[minuteSelected],timeout:5),.completed)
    let startTimer=app.buttons["开始定时"];reveal(startTimer,in:panel);startTimer.tap()
    let status=app.descendants(matching:.any).matching(identifier:"sleep-status").firstMatch
    XCTAssertTrue(status.waitForExistence(timeout:5))
    let running=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      guard status.label.hasPrefix("剩余 ") else{return false}
      let parts=status.label.dropFirst(3).split(separator:":").compactMap{Int($0)}
      return parts.count==2 && parts[0]==0 && parts[1]>40 && parts[1]<=60
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[running],timeout:5),.completed,"The one-minute wheel must reach the native timer: \(status.label)")
    let activeShot=XCTAttachment(screenshot:app.screenshot());activeShot.name="Sleep one minute timer with 120 second audio active";activeShot.lifetime = .keepAlways;add(activeShot)
    let expired=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in status.label=="未开启" && app.buttons["播放"].firstMatch.exists && !app.buttons["暂停"].firstMatch.exists},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[expired],timeout:75),.completed,"The native deadline must pause actual audio and clear itself")
    let stoppedClock=progress.value as? String
    XCTAssertNotNil(stoppedClock)
    XCTAssertTrue(stoppedClock?.hasSuffix(" / 2:00")==true,"Timer expiry must occur before the 120-second recording ends: \(String(describing:stoppedClock))")
    RunLoop.current.run(until:Date().addingTimeInterval(2))
    XCTAssertEqual(progress.value as? String,stoppedClock,"Natural expiry must freeze the real playback timeline")
    let expiredShot=XCTAttachment(screenshot:app.screenshot());expiredShot.name="Sleep one minute timer expired before audio ended";expiredShot.lifetime = .keepAlways;add(expiredShot)
    let back=app.buttons["返回播放选项"];reveal(back,in:panel);back.tap()
    XCTAssertTrue(app.buttons["收起播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
    let resume=app.buttons["播放"].firstMatch;XCTAssertTrue(resume.waitForExistence(timeout:5));resume.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10),"Audio must remain usable after natural timer expiry")
    RunLoop.current.run(until:Date().addingTimeInterval(2))
    let resumedClock=progress.value as? String
    XCTAssertNotEqual(resumedClock,stoppedClock,"Resuming after expiry must advance the same recording")
    app.buttons["收起播放页"].tap()
    openNavidromeSources(app)
    let cleanup=app.buttons["移除连接：fixture-user"];reveal(cleanup,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
    cleanup.tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(cleanup.waitForNonExistence(timeout:10))
  }
  func testSleepTrackBindingClearsOnManualTrackChange() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    func reveal(_ element:XCUIElement,in viewport:XCUIElement){
      XCTAssertTrue(viewport.waitForExistence(timeout:10))
      for _ in 0..<24 {
        if element.exists && element.isHittable && viewport.frame.insetBy(dx:0,dy:8).contains(element.frame){return}
        let above=element.exists && element.frame.midY<viewport.frame.midY
        viewport.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.75:0.25)))
      }
      XCTFail("Control must be fully visible: \(element)")
    }
    func type(_ field:XCUIElement,_ value:String){
      reveal(field,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
      field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")
    }
    openNavidromeSources(app)
    let remove=app.buttons["移除连接：fixture-user"]
    if remove.exists {
      reveal(remove,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
      remove.tap();app.alerts.buttons["移除"].tap()
      XCTAssertTrue(remove.waitForNonExistence(timeout:10))
    }
    type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439")
    type(app.textFields["Navidrome用户名"],"fixture-user")
    type(app.secureTextFields["Navidrome密码"],"fixture-password")
    let save=app.buttons["验证并保存连接"]
    reveal(save,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch);save.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch
    XCTAssertTrue(account.waitForExistence(timeout:10));account.tap()
    XCTAssertNotNil(try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=1")!))
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:15));album.tap()
    let playAll=app.buttons["播放全部"];XCTAssertTrue(playAll.waitForExistence(timeout:10));playAll.tap()
    let openPlayer=app.buttons["打开播放页"];XCTAssertTrue(openPlayer.waitForExistence(timeout:10));openPlayer.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:15),"Manual switch must start with actual audio")
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["睡眠定时器"].waitForExistence(timeout:5));app.buttons["睡眠定时器"].tap()
    let binding=app.switches["播完当前歌曲再停止"]
    XCTAssertTrue(binding.waitForExistence(timeout:5));binding.tap()
    let status=app.descendants(matching:.any).matching(identifier:"sleep-status").firstMatch
    XCTAssertEqual(status.label,"本曲播放结束后停止")
    let boundShot=XCTAttachment(screenshot:app.screenshot());boundShot.name="Sleep track binding before manual track change";boundShot.lifetime = .keepAlways;add(boundShot)
    let back=app.buttons["返回播放选项"];back.tap()
    XCTAssertTrue(app.buttons["收起播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
    let next=app.buttons["下一首"].firstMatch
    XCTAssertTrue(next.waitForExistence(timeout:5));XCTAssertTrue(next.isHittable);next.tap()
    XCTAssertTrue(app.staticTexts["Synthetic tone 2"].waitForExistence(timeout:15),"The next fixture track must actually become current")
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10),"Manual switch must continue playing the new track")
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["睡眠定时器"].waitForExistence(timeout:5));app.buttons["睡眠定时器"].tap()
    XCTAssertTrue(status.waitForExistence(timeout:5))
    XCTAssertEqual(status.label,"未开启","A manual track change must cancel the old track-end binding")
    XCTAssertEqual(binding.value as? String,"0")
    let clearedShot=XCTAttachment(screenshot:app.screenshot());clearedShot.name="Sleep binding cleared after manual track change";clearedShot.lifetime = .keepAlways;add(clearedShot)
    _ = try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=0")!)
    let close=app.buttons["返回播放选项"];close.tap();XCTAssertTrue(app.buttons["收起播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
    app.buttons["收起播放页"].tap()
    openNavidromeSources(app)
    let cleanup=app.buttons["移除连接：fixture-user"];reveal(cleanup,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
    cleanup.tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(cleanup.waitForNonExistence(timeout:10))
  }
  func testSleepTrackBindingPausesAtTrackEndInBackground() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    func reveal(_ element:XCUIElement,in viewport:XCUIElement){
      XCTAssertTrue(viewport.waitForExistence(timeout:10))
      for _ in 0..<24 {
        if element.exists && element.isHittable && viewport.frame.insetBy(dx:0,dy:8).contains(element.frame){return}
        let above=element.exists && element.frame.midY<viewport.frame.midY
        viewport.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:viewport.coordinate(withNormalizedOffset:CGVector(dx:0.04,dy:above ? 0.75:0.25)))
      }
      XCTFail("Control must be fully visible: \(element)")
    }
    func type(_ field:XCUIElement,_ value:String){
      reveal(field,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
      field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")
    }
    openNavidromeSources(app)
    let remove=app.buttons["移除连接：fixture-user"]
    if remove.exists {
      reveal(remove,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
      remove.tap();app.alerts.buttons["移除"].tap()
      XCTAssertTrue(remove.waitForNonExistence(timeout:10))
    }
    type(app.textFields["Navidrome服务器地址"],"http://127.0.0.1:18439")
    type(app.textFields["Navidrome用户名"],"fixture-user")
    type(app.secureTextFields["Navidrome密码"],"fixture-password")
    let save=app.buttons["验证并保存连接"]
    reveal(save,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch);save.tap()
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch
    XCTAssertTrue(account.waitForExistence(timeout:10));account.tap()
    XCTAssertNotNil(try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=1")!))
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:15));album.tap()
    let playAll=app.buttons["播放全部"];XCTAssertTrue(playAll.waitForExistence(timeout:10));playAll.tap()
    let openPlayer=app.buttons["打开播放页"];XCTAssertTrue(openPlayer.waitForExistence(timeout:10));openPlayer.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:15),"Background track-end binding must start with actual audio")
    app.buttons["更多播放控制"].tap()
    XCTAssertTrue(app.buttons["播放倍速"].waitForExistence(timeout:5));app.buttons["播放倍速"].tap()
    let triple=app.buttons["倍速 3x"];XCTAssertTrue(triple.waitForExistence(timeout:5));triple.tap()
    let rateSelected=XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:triple)
    XCTAssertEqual(XCTWaiter.wait(for:[rateSelected],timeout:10),.completed,"The background check needs a real 3x rate")
    app.buttons["返回播放选项"].tap()
    XCTAssertTrue(app.buttons["睡眠定时器"].waitForExistence(timeout:5));app.buttons["睡眠定时器"].tap()
    let binding=app.switches["播完当前歌曲再停止"],status=app.descendants(matching:.any).matching(identifier:"sleep-status").firstMatch
    XCTAssertTrue(binding.waitForExistence(timeout:5));binding.tap()
    XCTAssertEqual(status.label,"本曲播放结束后停止")
    let boundShot=XCTAttachment(screenshot:app.screenshot());boundShot.name="Sleep track binding before background track end";boundShot.lifetime = .keepAlways;add(boundShot)
    XCUIDevice.shared.press(.home)
    RunLoop.current.run(until:Date().addingTimeInterval(50))
    app.activate()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:20),"Crossing the actual track end in background must pause audio")
    XCTAssertFalse(app.buttons["暂停"].firstMatch.exists)
    XCTAssertTrue(status.waitForExistence(timeout:10))
    XCTAssertEqual(status.label,"未开启","Track-end sleep mode must clear after pausing")
    let clearedShot=XCTAttachment(screenshot:app.screenshot());clearedShot.name="Sleep binding cleared after background track end";clearedShot.lifetime = .keepAlways;add(clearedShot)
    app.buttons["返回播放选项"].tap();XCTAssertTrue(app.buttons["收起播放选项"].waitForExistence(timeout:5));app.buttons["收起播放选项"].tap()
    XCTAssertTrue(app.staticTexts["Synthetic tone"].waitForExistence(timeout:10),"The bound first track must remain current")
    XCTAssertFalse(app.staticTexts["Synthetic tone 2"].exists,"Track-end sleep must not advance to the next queue item")
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout:5))
    XCTAssertTrue((progress.value as? String)?.hasSuffix(" / 2:00")==true)
    let stoppedShot=XCTAttachment(screenshot:app.screenshot());stoppedShot.name="Sleep-bound first track paused at natural end after background";stoppedShot.lifetime = .keepAlways;add(stoppedShot)
    app.buttons["更多播放控制"].tap();XCTAssertTrue(app.buttons["播放倍速"].waitForExistence(timeout:5));app.buttons["播放倍速"].tap()
    let normal=app.buttons["倍速 1x"];XCTAssertTrue(normal.waitForExistence(timeout:5));normal.tap()
    let rateRestored=XCTNSPredicateExpectation(predicate:NSPredicate(format:"selected == true"),object:normal)
    XCTAssertEqual(XCTWaiter.wait(for:[rateRestored],timeout:10),.completed)
    _ = try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/am-fixture-control?longQueue=0")!)
    app.buttons["返回播放选项"].tap();app.buttons["收起播放选项"].tap()
    app.buttons["收起播放页"].tap()
    openNavidromeSources(app)
    let cleanup=app.buttons["移除连接：fixture-user"];reveal(cleanup,in:app.descendants(matching:.any).matching(identifier:"settings-viewport-sources").firstMatch)
    cleanup.tap();app.alerts.buttons["移除"].tap()
    XCTAssertTrue(cleanup.waitForNonExistence(timeout:10))
  }
  func testPlayerStyleSheetWithLargeTextAndPersistence() throws {
    let app=XCUIApplication()
    app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch()
    func item(_ style:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:"player-layout-"+style).firstMatch}
    func reveal(_ element:XCUIElement){
      for _ in 0..<24 {if element.isHittable{break};if element.exists && element.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}}
      XCTAssertTrue(element.isHittable)
    }
    openSettings(app,page:"skins");let initialClassic=item("classic");reveal(initialClassic);initialClassic.tap()
    openSettings(app,page:"appearance")
    let entry=app.buttons["settings-open-skins"]
    for _ in 0..<20 {if entry.isHittable{break};app.descendants(matching:.any).matching(identifier:"settings-viewport-appearance").firstMatch.swipeUp()}
    XCTAssertTrue(entry.isHittable);let entryY=entry.frame.midY;entry.tap()
    let close=app.buttons["skins-sheet-close"]
    XCTAssertTrue(waitForHittable(close,timeout:5));XCTAssertFalse(app.buttons["settings-open-background"].exists)
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"player-style-sheet").firstMatch.exists)
    let wave=item("wave");reveal(wave);XCTAssertTrue((wave.value as? String)?.contains("实时音频频谱环") == true);wave.tap()
    XCTAssertTrue(waitForGone(close,timeout:10),"Saving a style must dismiss the sheet before touching its previous controls")
    XCTAssertTrue(app.staticTexts["settings-title-appearance"].exists)
    XCTAssertEqual(entry.frame.midY,entryY,accuracy:2,"Saving a style must retain the underlying category scroll")
    entry.tap();XCTAssertTrue(waitForHittable(close,timeout:10));reveal(wave);XCTAssertTrue(wave.isSelected)
    let image=XCTAttachment(screenshot:app.screenshot());image.name="Player style sheet at accessibility XXXL with persisted choice";image.lifetime = .keepAlways;add(image)
    let title=app.staticTexts["settings-title-skins"]
    title.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.95)))
    XCTAssertTrue(waitForGone(close,timeout:10),"Swipe dismissal must remove the sheet before checking persisted state")
    XCTAssertEqual(entry.frame.midY,entryY,accuracy:2);entry.tap();XCTAssertTrue(waitForHittable(close,timeout:10));reveal(wave);XCTAssertTrue(wave.isSelected)
    close.tap();XCTAssertTrue(waitForGone(close,timeout:10))
    entry.tap();XCTAssertTrue(waitForHittable(close,timeout:10));reveal(wave);XCTAssertTrue(wave.isSelected,"Closing without a choice must preserve the style")
    close.tap();XCTAssertTrue(waitForGone(close,timeout:10))
    app.terminate();app.launch();openSettings(app,page:"skins");reveal(wave);XCTAssertTrue(wave.isSelected,"Restart must restore the saved layout")
    let stage=item("stage");reveal(stage);stage.tap()
    XCTAssertTrue(waitForGone(close,timeout:10))
    app.terminate();app.launch();openSettings(app,page:"skins");reveal(stage);XCTAssertTrue(stage.isSelected,"Restart must restore the new stage layout too")
    let am2=item("am2");reveal(am2);am2.tap()
    XCTAssertTrue(waitForGone(close,timeout:10))
    app.terminate();app.launch();openSettings(app,page:"skins");reveal(am2);XCTAssertTrue(am2.isSelected,"Restart must restore AM2 independently from AM")
    let classic=item("classic");reveal(classic);classic.tap()
    XCTAssertTrue(waitForGone(close,timeout:10))
  }
  func testBackgroundSheetWithLargeTextAndPersistence() throws {
    let app=XCUIApplication();app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"];app.launch()
    func element(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reveal(_ item:XCUIElement){
      let scroll=element("background-sheet-scroll")
      for _ in 0..<35 {
        // AX can report content extending beyond the sheet's visible window.
        // Keep both drag endpoints inside the visible scroll area, away from
        // the rounded sheet edge, as in the mini settings regression fixture.
        let viewport=scroll.frame.intersection(app.frame)
        if item.exists && item.isHittable && viewport.contains(item.frame){break}
        guard !viewport.isNull && viewport.width>44 && viewport.height>100 else{break}
        let above=item.exists && item.frame.midY<viewport.midY
        let base=app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0))
        let start=base.withOffset(CGVector(dx:viewport.midX-app.frame.minX,dy:viewport.minY+viewport.height*(above ? 0.25:0.75)-app.frame.minY))
        let end=base.withOffset(CGVector(dx:viewport.midX-app.frame.minX,dy:viewport.minY+viewport.height*(above ? 0.75:0.25)-app.frame.minY))
        start.press(forDuration:0.05,thenDragTo:end)
      }
      if !item.isHittable {
        let image=XCTAttachment(screenshot:app.screenshot());image.name="Background sheet unreachable control";image.lifetime = .keepAlways;add(image)
        let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Background sheet unreachable hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
      }
      XCTAssertTrue(item.isHittable,"Background control must remain reachable: \(item.identifier), frame: \(item.frame), scroll: \(scroll.frame), window: \(app.frame)")
    }
    openSettings(app,page:"background")
    XCTAssertTrue(element("theme-background-sheet").exists);XCTAssertFalse(app.buttons["settings-open-globalFont"].exists)
    let soft=element("visual-soft");reveal(soft);soft.tap();XCTAssertTrue(soft.isSelected)
    let preview=element("visual-background-preview"),previewTitle=app.staticTexts["主题背景预览"].firstMatch,previewName=app.staticTexts["visual-background-name"].firstMatch
    reveal(previewTitle);XCTAssertGreaterThanOrEqual(previewTitle.frame.minY,preview.frame.minY);XCTAssertLessThanOrEqual(previewName.frame.maxY,preview.frame.maxY)
    let previewShot=XCTAttachment(screenshot:app.screenshot());previewShot.name="Theme background growing preview at accessibility XXXL";previewShot.lifetime = .keepAlways;add(previewShot)
    let image=app.buttons["visual-import-background"];reveal(image)
    let decrease=app.buttons["visual-backgroundOpacity-down"],increase=app.buttons["visual-backgroundOpacity-up"]
    reveal(decrease);let before=app.staticTexts["visual-value-backgroundOpacity"].label;decrease.tap()
    reveal(increase);XCTAssertLessThanOrEqual(increase.frame.maxX,element("background-sheet-scroll").frame.maxX);XCTAssertEqual(increase.frame.minX,decrease.frame.minX,accuracy:1);XCTAssertGreaterThan(increase.frame.minY,decrease.frame.minY)
    increase.tap();XCTAssertEqual(app.staticTexts["visual-value-backgroundOpacity"].label,before,"Both large-text controls remain reachable and persist actual edits")
    let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Theme background sheet image controls at accessibility XXXL";shot.lifetime = .keepAlways;add(shot)
    let motion=app.switches["visual-motion"];reveal(motion)
    let bottom=XCTAttachment(screenshot:app.screenshot());bottom.name="Theme background independent motion controls at accessibility XXXL";bottom.lifetime = .keepAlways;add(bottom)
    app.buttons["background-sheet-close"].tap()
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:app.buttons["background-sheet-close"]);waitForExpectations(timeout:10)
    expectation(for:NSPredicate(format:"hittable == true"),evaluatedWith:app.buttons["settings-open-background"]);waitForExpectations(timeout:10)
    let entry=app.buttons["settings-open-background"],entryY=app.buttons["settings-open-background"].frame.midY
    XCTAssertTrue(entry.isHittable);entry.tap();reveal(soft);XCTAssertTrue(soft.isSelected)
    let handle=app.buttons["background-sheet-close"]
    XCTAssertTrue(handle.waitForExistence(timeout:5))
    handle.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.95)))
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:handle);waitForExpectations(timeout:10)
    XCTAssertTrue(app.staticTexts["settings-title-appearance"].exists);XCTAssertEqual(entry.frame.midY,entryY,accuracy:2)
    app.terminate();app.launch();openSettings(app,page:"background");reveal(soft);XCTAssertTrue(soft.isSelected)
    let classic=element("visual-classic");reveal(classic);classic.tap();app.buttons["background-sheet-close"].tap()
  }
  func testFontAndDisplaySheetsWithLargeText() throws {
    let app=XCUIApplication();app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"];app.launch()
    func element(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reveal(_ item:XCUIElement,_ section:String){
      let scroll=element(section+"-sheet-scroll")
      for _ in 0..<30 {
        if item.exists && item.isHittable && item.frame.minY>=scroll.frame.minY && item.frame.maxY<=scroll.frame.maxY{break}
        let above=item.exists && item.frame.midY<scroll.frame.midY
        scroll.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.25:0.75)).press(forDuration:0.05,thenDragTo:scroll.coordinate(withNormalizedOffset:CGVector(dx:0.98,dy:above ? 0.75:0.25)))
      };XCTAssertTrue(item.isHittable)
    }
    func evidence(_ name:String){let image=XCTAttachment(screenshot:app.screenshot());image.name=name;image.lifetime = .keepAlways;add(image)}
    openSettings(app,page:"globalFont")
    XCTAssertTrue(element("global-font-sheet").exists);XCTAssertFalse(app.buttons["settings-open-background"].exists)
    reveal(app.buttons["font-global-system"],"globalFont");XCTAssertFalse(app.buttons["font-lyrics-inherit"].exists);XCTAssertFalse(app.buttons["lyric-style-reset"].exists)
    evidence("Global font sheet at accessibility XXXL")
    app.buttons["globalFont-sheet-close"].tap()
    let entry=app.buttons["settings-open-globalFont"],entryY=app.buttons["settings-open-globalFont"].frame.midY
    XCTAssertTrue(entry.isHittable);entry.tap()
    let lyric=app.buttons["font-open-lyric"];reveal(lyric,"globalFont");lyric.tap()
    XCTAssertTrue(element("lyric-font-sheet").exists);XCTAssertFalse(app.buttons["font-global-system"].exists)
    reveal(app.buttons["font-lyrics-inherit"],"lyricFont");evidence("Lyric font role at accessibility XXXL")
    let display=app.buttons["font-open-display"];reveal(display,"lyricFont");display.tap()
    XCTAssertTrue(element("lyric-display-sheet").exists);XCTAssertFalse(app.buttons["font-import"].exists)
    let reset=app.buttons["lyric-style-reset"];reveal(reset,"typography");reset.tap();evidence("Scrollable lyric display settings at accessibility XXXL")
    let title=app.staticTexts["settings-title-typography"]
    title.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.95)))
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:app.buttons["typography-sheet-close"]);waitForExpectations(timeout:10)
    XCTAssertTrue(app.staticTexts["settings-title-appearance"].exists);XCTAssertEqual(entry.frame.midY,entryY,accuracy:2)
    openSettings(app,page:"typography");XCTAssertTrue(element("lyric-display-sheet").exists)
    app.buttons["typography-sheet-close"].tap();XCTAssertTrue(app.staticTexts["settings-title-playback"].exists)
  }
  func testMiniAndNavigationSheetsWithLargeText() throws {
    let app=XCUIApplication()
    app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch();openSettings(app,page:"mini")
    func element(_ id:String)->XCUIElement{app.descendants(matching:.any).matching(identifier:id).firstMatch}
    func reveal(_ item:XCUIElement){
      let scroll=element("mini-sheet-scroll")
      for _ in 0..<30 {
        let viewport=scroll.frame.intersection(app.frame)
        if item.exists && item.isHittable && viewport.contains(item.frame){break}
        guard !viewport.isNull && viewport.width>44 && viewport.height>100 else {break}
        let above=item.exists && item.frame.midY<viewport.midY
        let base=app.coordinate(withNormalizedOffset:CGVector(dx:0,dy:0))
        let start=base.withOffset(CGVector(dx:viewport.midX-app.frame.minX,dy:viewport.minY+viewport.height*(above ? 0.25:0.75)-app.frame.minY))
        let end=base.withOffset(CGVector(dx:viewport.midX-app.frame.minX,dy:viewport.minY+viewport.height*(above ? 0.75:0.25)-app.frame.minY))
        start.press(forDuration:0.05,thenDragTo:end)
      }
      if !item.isHittable {
        let image=XCTAttachment(screenshot:app.screenshot());image.name="Mini sheet unreachable control";image.lifetime = .keepAlways;add(image)
        let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Mini sheet unreachable hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
      }
      XCTAssertTrue(item.isHittable,"Mini control must remain reachable: \(item.identifier), frame: \(item.frame), scroll: \(scroll.frame), window: \(app.frame)")
    }
    let close=app.buttons["mini-sheet-close"]
    XCTAssertTrue(element("mini-settings-sheet").exists);XCTAssertFalse(app.buttons["settings-open-background"].exists)
    let reset=app.buttons["mini-reset"];reveal(reset);reset.tap()
    let previous=element("mini-choice-previous");reveal(previous);previous.tap()
    XCTAssertEqual(app.staticTexts["mini-actions-count"].label,"已选 3/4")
    let image=XCTAttachment(screenshot:app.screenshot());image.name="Mini controls sheet at accessibility XXXL";image.lifetime = .keepAlways;add(image)
    close.tap();XCTAssertTrue(app.staticTexts["settings-title-appearance"].exists)
    let entry=app.buttons["settings-open-mini"];XCTAssertTrue(entry.isHittable);let entryY=entry.frame.midY;entry.tap()
    XCTAssertEqual(app.staticTexts["mini-actions-count"].label,"已选 3/4","Reopening must restore the saved controls")
    let title=app.staticTexts["settings-title-mini"]
    title.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.95)))
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:close);waitForExpectations(timeout:10)
    XCTAssertEqual(entry.frame.midY,entryY,accuracy:2,"Swipe dismissal must retain appearance scroll")
    app.terminate();app.launch();openSettings(app,page:"mini")
    XCTAssertEqual(app.staticTexts["mini-actions-count"].label,"已选 3/4","Mini controls must survive restart")
    reveal(reset);reset.tap();close.tap()
    openSettings(app,page:"navigation")
    XCTAssertTrue(element("navigation-style-sheet").exists);XCTAssertFalse(app.buttons["settings-open-background"].exists)
    let glass=app.switches["玻璃底栏"];XCTAssertTrue(glass.isHittable);let initial=glass.value as? String;glass.tap()
    let changed=initial=="1" ? "0":"1"
    expectation(for:NSPredicate(format:"value == %@",changed),evaluatedWith:glass);waitForExpectations(timeout:5)
    let navigationImage=XCTAttachment(screenshot:app.screenshot());navigationImage.name="Navigation style sheet at accessibility XXXL";navigationImage.lifetime = .keepAlways;add(navigationImage)
    app.buttons["navigation-sheet-close"].tap();openSettings(app,page:"navigation");XCTAssertEqual(glass.value as? String,changed)
    app.terminate();app.launch();openSettings(app,page:"navigation");XCTAssertEqual(glass.value as? String,changed,"Navigation preference must survive restart")
    glass.tap();app.buttons["navigation-sheet-close"].tap()
  }
  func testThemeSheetWithLargeTextAndSwipeDismissal() throws {
    let app=XCUIApplication()
    app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch();openSettings(app,page:"theme")
    let dark=app.descendants(matching:.any).matching(identifier:"theme-dark").firstMatch
    for _ in 0..<12 {if dark.isHittable{break};app.swipeUp()}
    XCTAssertTrue(dark.isHittable);dark.tap();XCTAssertTrue(dark.isSelected)
    let image=XCTAttachment(screenshot:app.screenshot());image.name="Theme sheet at accessibility XXXL";image.lifetime = .keepAlways;add(image)
    let title=app.staticTexts["settings-title-theme"]
    title.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
      .press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.95)))
    let close=app.buttons["theme-sheet-close"]
    expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:close);waitForExpectations(timeout:10)
    XCTAssertTrue(app.staticTexts["settings-title-appearance"].exists)
    openSettings(app,page:"theme");XCTAssertTrue(dark.isSelected,"Swipe dismissal must retain the selected mode")
    close.tap()
    openSettings(app,page:"theme");XCTAssertTrue(dark.isSelected,"Closing without another choice must preserve mode")
    let light=app.descendants(matching:.any).matching(identifier:"theme-light").firstMatch
    for _ in 0..<12 {if light.isHittable{break};app.swipeDown()};light.tap();close.tap()
  }
  func testEQPresetCardsWithLargeText() throws {
    let app=XCUIApplication()
    app.launchArguments=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch();openSettings(app,page:"equalizer")
    let flat=app.buttons["eq-builtin-0"],bass=app.buttons["eq-builtin-1"]
    let viewportElement=app.descendants(matching:.any).matching(identifier:"settings-viewport-equalizer").firstMatch
    XCTAssertTrue(viewportElement.waitForExistence(timeout:10),"EQ viewport must replace any restored full-screen player")
    for _ in 0..<60 {
      let viewport=viewportElement.frame
      if flat.exists && flat.isHittable && flat.frame.minY>=viewport.minY+8 && flat.frame.maxY<=viewport.maxY-8 {break}
      let above=flat.exists && flat.frame.minY<viewport.minY+8
      app.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:above ? 0.35 : 0.65)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:above ? 0.60 : 0.40)))
    }
    XCTAssertTrue(flat.isHittable)
    XCTAssertEqual(flat.frame.minX,bass.frame.minX,accuracy:1,"Accessibility type sizes must stack preset cards")
    XCTAssertGreaterThan(bass.frame.minY,flat.frame.maxY)
    flat.tap();XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in flat.isSelected},object:nil)],timeout:5),.completed)
    let image=XCTAttachment(screenshot:app.screenshot());image.name="EQ single column at accessibility XXXL";image.lifetime = .keepAlways;add(image)
  }
  func testTapeCoverPersistenceAndMainCoverScope() throws {
    let app=XCUIApplication();app.launch()
    selectClassicSourcePlayback(in:app)
    openNavidromeSources(app)
    let existingFixtureAccount=app.buttons["移除连接：fixture-user"]
    let createdFixtureAccount = !existingFixtureAccount.exists
    if createdFixtureAccount {
      let address=app.textFields["Navidrome服务器地址"],username=app.textFields["Navidrome用户名"],password=app.secureTextFields["Navidrome密码"]
      func enter(_ field:XCUIElement,_ value:String){
        for _ in 0..<8 {if field.isHittable{break};app.swipeUp()}
        XCTAssertTrue(field.isHittable,"Navidrome fixture field must remain reachable")
        field.tap();for character in value{field.typeText(String(character))};field.typeText("\n")
      }
      enter(address,"http://127.0.0.1:18439")
      enter(username,"fixture-user")
      enter(password,"fixture-password")
      let connect=app.buttons["验证并保存连接"]
      for _ in 0..<8 {if connect.isHittable{break};app.swipeUp()}
      XCTAssertTrue(connect.isHittable);connect.tap()
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","连接成功")).firstMatch.waitForExistence(timeout:15))
    }
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    let account=app.descendants(matching:.any).matching(identifier:"navidrome-account-fixture-user").firstMatch
    XCTAssertTrue(account.waitForExistence(timeout:10));account.tap()
    let album=app.descendants(matching:.any).matching(identifier:"navidrome-item-album-fixture-album").firstMatch
    XCTAssertTrue(album.waitForExistence(timeout:15));album.tap()
    let playAll=app.buttons["播放全部"];XCTAssertTrue(playAll.waitForExistence(timeout:10));playAll.tap()
    let ordinaryPlayer=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(ordinaryPlayer.waitForExistence(timeout:10));ordinaryPlayer.tap()
    let classicArtwork=app.descendants(matching:.any).matching(identifier:"classic-artwork").firstMatch
    XCTAssertTrue(classicArtwork.waitForExistence(timeout:10))
    XCTAssertTrue(classicArtwork.descendants(matching:.any).matching(identifier:"cover-image-image").firstMatch.waitForExistence(timeout:20),"The Navidrome fixture must render a clean loaded raster cover")
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"player-tape-cover").firstMatch.exists,"Standard player layouts must not render a cassette tape overlay")
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    // Items 3 & 8 removed the legacy cassette tape cover option; Appearance settings must not expose it.
    openSettings(app,page:"appearance")
    let viewport=app.descendants(matching:.any).matching(identifier:"settings-viewport-appearance").firstMatch
    XCTAssertTrue(viewport.waitForExistence(timeout:10))
    XCTAssertFalse(app.switches["appearance-tape-style"].exists,"Legacy tape style toggle must remain removed from Appearance settings")
    app.buttons["settings-back"].tap()
    func selectSkin(_ identifier:String,_ name:String){
      app.buttons["更多播放控制"].firstMatch.tap()
      let styles=app.buttons["播放界面样式"].firstMatch;XCTAssertTrue(styles.waitForExistence(timeout:5));styles.tap()
      let skin=app.descendants(matching:.any).matching(identifier:identifier).firstMatch
      for _ in 0..<8 {if skin.isHittable{break};app.swipeUp()}
      XCTAssertTrue(skin.isHittable,"Playback skin must remain reachable: \(identifier)");skin.tap()
      XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"cover-image-image").firstMatch.waitForExistence(timeout:10),"Clean loaded raster artwork must render on \(name)")
      XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"player-tape-cover").firstMatch.exists,"Cassette overlay must remain absent on \(name)")
      let screenshot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());screenshot.name="Clean loaded raster cover on \(name)";screenshot.lifetime = .keepAlways;add(screenshot)
    }
    let openBtn=app.buttons["打开播放页"].firstMatch
    XCTAssertTrue(openBtn.waitForExistence(timeout:10));openBtn.tap()
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"cover-image-image").firstMatch.waitForExistence(timeout:20))
    for (identifier,name) in [("play-skin-immersive","immersive"),("play-skin-wave","wave"),("play-skin-am","AM"),("play-skin-am2","AM2")]{selectSkin(identifier,name)}
    selectSkin("play-skin-classic","classic restored")
    app.buttons["收起播放页"].firstMatch.tap()
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"player-tape-cover").firstMatch.exists,"The mini player must keep its ordinary compact cover")
    app.terminate();app.launch()
    XCTAssertTrue(openBtn.waitForExistence(timeout:10));openBtn.tap()
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"cover-image-image").firstMatch.waitForExistence(timeout:20),"Clean raster cover must persist after restart")
    XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"player-tape-cover").firstMatch.exists)
    app.buttons["收起播放页"].firstMatch.tap()
    if createdFixtureAccount {
      openNavidromeSources(app)
      let remove=app.buttons["移除连接：fixture-user"]
      XCTAssertTrue(remove.waitForExistence(timeout:10));remove.tap();app.alerts.buttons["移除"].tap()
      XCTAssertTrue(app.staticTexts["连接与凭据已移除"].waitForExistence(timeout:10))
    }
  }
  func testAppearancePersistenceAndPrimaryNavigation() throws {
    let app=XCUIApplication();app.launch()
    let discover=app.descendants(matching:.any).matching(identifier:"tab-discover").firstMatch
    XCTAssertTrue(discover.waitForExistence(timeout:15));discover.tap()
    XCTAssertTrue(app.staticTexts["发现"].firstMatch.exists)
    openSettings(app,page:"accent")
    let blue=app.descendants(matching:.any).matching(identifier:"accent-blue").firstMatch
    for _ in 0..<14 {if blue.isHittable{break};app.swipeUp()}
    XCTAssertTrue(blue.isHittable);blue.tap()
    openSettings(app,page:"background")
    let classic=app.descendants(matching:.any).matching(identifier:"visual-classic").firstMatch
    for _ in 0..<20 {if classic.isHittable{break};app.swipeUp()};XCTAssertTrue(classic.isHittable);classic.tap()
    openSettings(app,page:"theme")
    let light=app.descendants(matching:.any).matching(identifier:"theme-light").firstMatch
    for _ in 0..<3 {if light.isHittable{break};app.swipeDown()};light.tap()
    app.buttons["settings-back"].tap()
    let settingsImage=XCTAttachment(screenshot:app.screenshot());settingsImage.lifetime = .keepAlways;add(settingsImage)
    app.terminate();app.launch()
    openSettings(app,page:"theme")
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"theme-light").firstMatch.isSelected,"Theme choice must persist after leaving page and relaunch")
    app.buttons["settings-back"].tap()
    openSettings(app,page:"accent")
    let restored=app.descendants(matching:.any).matching(identifier:"accent-blue").firstMatch
    for _ in 0..<14 {if restored.isHittable{break};app.swipeUp()}
    XCTAssertTrue(restored.isSelected)
    openSettings(app,page:"background")
    let pink=app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch
    for _ in 0..<3 {if pink.isHittable{break};app.swipeDown()};pink.tap()
    app.buttons["settings-back"].tap()
    app.descendants(matching:.any).matching(identifier:"tab-library").firstMatch.tap()
    app.descendants(matching:.any).matching(identifier:"tab-private").firstMatch.tap()
    XCTAssertTrue(app.staticTexts["私人曲库"].firstMatch.exists)
    discover.tap()
    let homeImage=XCTAttachment(screenshot:app.screenshot());homeImage.lifetime = .keepAlways;add(homeImage)
  }
  func testVisualImagesAndPlayerBackgroundPersistence() throws {
    try exerciseVisualImagesAndPlayerBackgroundPersistence(imageName:"Nexus Visual Fixture.png")
  }
  func testLiveBackgroundPersistence() throws {
    let app=XCUIApplication();app.launch()
    let player=app.buttons["打开播放页"].firstMatch;XCTAssertTrue(player.waitForExistence(timeout:10));player.tap()
    XCTAssertTrue(app.staticTexts["Shape of You"].firstMatch.waitForExistence(timeout:10))
    let play=app.buttons["播放"].firstMatch;if play.waitForExistence(timeout:3){play.tap()}
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:60))
    let progress=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","播放进度")).firstMatch
    XCTAssertTrue(progress.waitForExistence(timeout:10));let before=progress.value as? String ?? "";XCTAssertTrue(before.contains("/ 3:53"))
    RunLoop.current.run(until:Date().addingTimeInterval(4));XCTAssertNotEqual(progress.value as? String,before,"Public MP3 native timeline must advance")
    app.buttons["暂停"].firstMatch.tap();app.buttons["收起播放页"].firstMatch.tap()
    try exerciseVisualImagesAndPlayerBackgroundPersistence(imageName:"Shape-cover.jpg")
  }
  private func exerciseVisualImagesAndPlayerBackgroundPersistence(imageName:String) throws {
    let app=XCUIApplication();app.launch()
    let viewport=app.descendants(matching:.any).matching(identifier:"settings-scroll-background").firstMatch
    func reveal(_ element:XCUIElement,companion:XCUIElement?=nil,expectAbove:Bool?=nil){
      let backButton=app.buttons["settings-back"]
      func visibleRect()->CGRect {
        var rect=viewport.frame.intersection(app.frame)
        if backButton.exists {let top=max(rect.minY,backButton.frame.maxY+8);rect=CGRect(x:rect.minX,y:top,width:rect.width,height:max(0,rect.maxY-top))}
        return rect
      }
      func visible()->Bool {
        guard element.exists,viewport.exists,companion == nil || companion!.exists else{return false}
        let frame=companion.map{element.frame.union($0.frame)} ?? element.frame,rect=visibleRect()
        return frame.width>0 && frame.height>0 && rect.contains(CGPoint(x:frame.midX,y:frame.midY)) && frame.minY>=rect.minY+6 && frame.maxY<=rect.maxY-6 && (element.elementType == .staticText || element.isHittable || !element.isEnabled)
      }
      for _ in 0..<45 {
        if visible(){break}
        guard viewport.waitForExistence(timeout:10),waitForHittable(backButton,timeout:10) else{XCTFail("Background page must remain open during reveal: \(element.identifier)");return}
        let rect=visibleRect();guard !rect.isNull,rect.width>16,rect.height>80 else{XCTFail("Background scroll viewport must have visible geometry");return}
        let above=expectAbove ?? (element.exists && element.frame.midY<rect.midY),x=rect.minX+8,high=rect.minY+rect.height*0.3,low=rect.minY+rect.height*0.7
        let origin=app.coordinate(withNormalizedOffset:.zero)
        origin.withOffset(CGVector(dx:x-app.frame.minX,dy:(above ? high:low)-app.frame.minY)).press(forDuration:0.05,thenDragTo:origin.withOffset(CGVector(dx:x-app.frame.minX,dy:(above ? low:high)-app.frame.minY)))
      }
      if !visible(){let tree=XCTAttachment(string:app.debugDescription);tree.name="Background reveal geometry failure";tree.lifetime = .keepAlways;add(tree)}
      XCTAssertTrue(visible(),"Visual control must be visible: \(element.identifier)")
    }
    func choose(_ id:String,expectAbove:Bool?=nil){
      let control=app.descendants(matching:.any).matching(identifier:id).firstMatch
      let parts=id.split(separator:"-")
      if parts.count==3 && parts[0]=="visual" && (parts[2]=="up" || parts[2]=="down") {
        // Reveal the value header together with its stepper. A hittable plus
        // alone can leave the value clipped above the dismissal handle.
        let value=app.staticTexts["visual-value-"+String(parts[1])];XCTAssertTrue(value.waitForExistence(timeout:10))
        reveal(control,companion:value,expectAbove:expectAbove)
      }else{reveal(control,expectAbove:expectAbove)}
      control.tap()
    }
    func importFixture(_ id:String){
      choose(id)
      selectLocalFixture((imageName as NSString).deletingPathExtension,in:app)
    }
    func expectImported(_ id:String){
      let name=app.staticTexts[id]
      let ready=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@",imageName),object:name)
      let result=XCTWaiter.wait(for:[ready],timeout:20)
      if result != .completed {
        let image=XCTAttachment(screenshot:app.screenshot());image.name="Visual import failure";image.lifetime = .keepAlways;add(image)
        let hierarchy=XCTAttachment(string:app.debugDescription);hierarchy.name="Visual import failure hierarchy";hierarchy.lifetime = .keepAlways;add(hierarchy)
      }
      XCTAssertEqual(result,.completed,"Image name must update after import; status: \(app.staticTexts["visual-status"].exists ? app.staticTexts["visual-status"].label : "no status")")
    }
    openSettings(app,page:"background")
    // A prior failed run can leave an imported slot. Reset through the real
    // removal UI before asserting the empty-state contract.
    for slot in ["background","photo"] {
      let remove=app.buttons["visual-remove-"+slot]
      if remove.exists {
        reveal(remove);remove.tap();app.alerts.buttons["移除"].tap()
        let empty=XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","尚未导入"),object:app.staticTexts["visual-"+slot+"-name"])
        XCTAssertEqual(XCTWaiter.wait(for:[empty],timeout:10),.completed)
      }
    }
    let imageBackground=app.descendants(matching:.any).matching(identifier:"background-image").firstMatch
    reveal(imageBackground,expectAbove:true);XCTAssertFalse(imageBackground.isEnabled,"Image background must stay unavailable until a theme image is imported")
    let background=app.buttons["visual-import-background"];reveal(background);importFixture("visual-import-background")
    expectImported("visual-background-name")
    let photo=app.buttons["visual-import-photo"];reveal(photo);importFixture("visual-import-photo")
    expectImported("visual-photo-name")
    let importedImage=XCTAttachment(screenshot:app.screenshot());importedImage.name="Imported background and photo previews";importedImage.lifetime = .keepAlways;add(importedImage)
    choose("background-image",expectAbove:true);choose("player-background-photo")
    var savedValues:[String]=[]
    for id in ["backgroundOpacity","playerBlur","coverRadius"]{
      let value=app.staticTexts["visual-value-"+id];reveal(value,expectAbove:id=="backgroundOpacity" ? true:nil);let before=value.label
      choose("visual-"+id+"-up");reveal(value)
      // A retained live preference can already be at its upper bound. Keep
      // the original plus operation, then require a real edit before restart.
      if value.label==before{choose("visual-"+id+"-down");reveal(value)}
      XCTAssertNotEqual(value.label,before,"Parameter must actually change before persistence is checked: \(id)")
      savedValues.append(value.label)
    }
    for id in ["visual-cover-color","visual-motion"] {let control=app.switches[id];reveal(control);if control.value as? String != "1" {control.tap()};expectation(for:NSPredicate(format:"value == %@","1"),evaluatedWith:control);waitForExpectations(timeout:10)}
    app.terminate();app.launch();openSettings(app,page:"background")
    let restoredPhoto=app.staticTexts["visual-photo-name"];reveal(restoredPhoto);XCTAssertTrue(restoredPhoto.label.contains(imageName));let motion=app.switches["visual-motion"];reveal(motion);XCTAssertEqual(motion.value as? String,"1");let selected=app.descendants(matching:.any).matching(identifier:"player-background-photo").firstMatch;reveal(selected,expectAbove:true);XCTAssertTrue(selected.isSelected);var restoredValues:[String]=[];for id in ["backgroundOpacity","playerBlur","coverRadius"]{let value=app.staticTexts["visual-value-"+id];reveal(value,expectAbove:id=="backgroundOpacity" ? true:nil);restoredValues.append(value.label)};XCTAssertEqual(restoredValues,savedValues)
    let removeBackground=app.buttons["visual-remove-background"];reveal(removeBackground,expectAbove:true);removeBackground.tap();app.alerts.buttons["移除"].tap();expectation(for:NSPredicate(format:"label CONTAINS %@","尚未导入"),evaluatedWith:app.staticTexts["visual-background-name"]);waitForExpectations(timeout:10);let retainedPhoto=app.staticTexts["visual-photo-name"];reveal(retainedPhoto);XCTAssertTrue(retainedPhoto.label.contains(imageName),"Removing a shared background must retain the photo slot")
    let removePhoto=app.buttons["visual-remove-photo"];reveal(removePhoto);removePhoto.tap();app.alerts.buttons["移除"].tap();expectation(for:NSPredicate(format:"label CONTAINS %@","尚未导入"),evaluatedWith:app.staticTexts["visual-photo-name"]);waitForExpectations(timeout:10)
    app.terminate();app.launch();openSettings(app,page:"background");reveal(app.staticTexts["visual-background-name"]);XCTAssertTrue(app.staticTexts["visual-background-name"].label.contains("尚未导入"));XCTAssertTrue(app.staticTexts["visual-photo-name"].label.contains("尚未导入"))
    let screenshot=XCTAttachment(screenshot:app.screenshot());screenshot.name="Persisted visual image settings and fallback";screenshot.lifetime = .keepAlways;add(screenshot)
    let backButton=app.buttons["settings-back"]
    XCTAssertTrue(waitForHittable(backButton,timeout:10))
    backButton.tap()
    XCTAssertTrue(app.staticTexts["settings-title-appearance"].waitForExistence(timeout:10))
  }
  // Explicitly selected local-only live validation. Keep all imported sources.
  func testLiveSourceCatalog() throws {
    let bytes=try Data(contentsOf:URL(string:"http://127.0.0.1:18439/live-source-index")!)
    let rows=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [[String:Any]])
    XCTAssertFalse(rows.isEmpty);XCTAssertLessThanOrEqual(rows.count,32)
    let app=XCUIApplication();app.launch();openSettings(app,page:"sources")
    func reach(_ item:XCUIElement){
      for _ in 0..<30 {if item.isHittable{break};let above=item.exists && item.frame.midY<app.frame.midY
        if above{app.swipeDown()}else{app.swipeUp()}}
      XCTAssertTrue(item.isHittable)
    }
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    let address=app.textFields["音源订阅地址"],submit=app.buttons["从地址导入"]
    for row in rows {
      let index=try XCTUnwrap(row["index"] as? Int)
      reach(address);address.tap()
      for character in "http://127.0.0.1:18439/live-source-\(index).js"{address.typeText(String(character))}
      address.typeText("\n");reach(submit);submit.tap()
      let imported=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
        let value=address.value as? String ?? ""
        return !value.contains("127.0.0.1") && address.isEnabled
      },object:nil)
      XCTAssertEqual(XCTWaiter.wait(for:[imported],timeout:20),.completed,"Live source import must finish through the production catalog")
    }
    let select=app.buttons["全选"].firstMatch;reach(select);select.tap()
    let enable=app.buttons["启用"].firstMatch;reach(enable);enable.tap()
    let complete=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","完成 ")).firstMatch
    XCTAssertTrue(complete.waitForExistence(timeout:180));image("Live source catalog initialization results")
    try verifyLiveSourcePlayback(app)
  }
  func testLiveSourcePlayback() throws {
    let app=XCUIApplication();app.launch();try verifyLiveSourcePlayback(app)
  }
  // Batch 3 real-source acceptance: queue editing (index/total, lock, locate,
  // clear-after-current) runs against a live public search result queue. Pause
  // first: it aborts any in-flight resolution, so the auto-skip path cannot
  // move the current index under the assertions.
  func testLiveQueueEditing() throws {
    let app=XCUIApplication();app.launch()
    let handle=app.buttons["player-drag-handle"].firstMatch
    if handle.waitForExistence(timeout:2) {
      if handle.isHittable {handle.tap()} else {handle.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()}
      _ = waitForGone(handle,timeout:8)
    }
    func reach(_ item:XCUIElement){
      for _ in 0..<24 {if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}}
      XCTAssertTrue(item.isHittable)
    }
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10))
    let clearHistory=app.buttons["search-history-clear"]
    if clearHistory.exists {clearHistory.tap();XCTAssertTrue(app.buttons["search-history-0"].waitForNonExistence(timeout:5))}
    app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    query.tap();for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let first=app.buttons["search-track-wy-0"]
    XCTAssertTrue(first.waitForExistence(timeout:45),"Live public search must return real rows")
    reach(first);first.tap()
    XCTAssertTrue(app.buttons["打开播放页"].waitForExistence(timeout:30));app.buttons["打开播放页"].firstMatch.tap()
    let pause=app.buttons["暂停"].firstMatch
    if pause.waitForExistence(timeout:8) && pause.isHittable {pause.tap()}
    app.buttons["更多播放控制"].firstMatch.tap();app.buttons["播放界面样式"].firstMatch.tap()
    let classic=app.descendants(matching:.any).matching(identifier:"play-skin-classic").firstMatch
    XCTAssertTrue(classic.waitForExistence(timeout:10));classic.tap()
    XCTAssertTrue(classic.waitForNonExistence(timeout:10))
    let openQueue=app.buttons["查看播放队列"].firstMatch;reach(openQueue);openQueue.tap()
    let queue=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","完整队列与拖动排序")).firstMatch
    XCTAssertTrue(queue.waitForExistence(timeout:10));reach(queue);queue.tap()
    XCTAssertTrue(app.staticTexts["播放队列"].waitForExistence(timeout:10),"Queue panel must open from the classic player")
    let total=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","· [0-9]+/[0-9]+")).firstMatch
    XCTAssertTrue(total.waitForExistence(timeout:10),"Header must show the current index over the total")
    image("Live queue header index total")
    let rowEdits=NSPredicate(format:"label BEGINSWITH %@","移除：")
    XCTAssertTrue(app.buttons.matching(rowEdits).firstMatch.exists,"Unlocked rows must expose remove controls")
    app.switches["锁定队列"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["队列已锁定，逐行编辑已隐藏；点按歌曲仍可切换播放。"].waitForExistence(timeout:5))
    XCTAssertFalse(app.buttons.matching(rowEdits).firstMatch.exists,"Lock must hide per-row editing")
    XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","拖动排序：")).firstMatch.exists)
    image("Live queue locked hides row edits")
    app.switches["解锁队列"].firstMatch.tap()
    XCTAssertTrue(app.buttons.matching(rowEdits).firstMatch.waitForExistence(timeout:5))
    app.swipeUp();app.swipeUp()
    let clearAfter=app.buttons["queue-clear-after"];reach(clearAfter);clearAfter.tap()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","清除当前之后（0 首）")).firstMatch.waitForExistence(timeout:5),"Clear-after-current must drop every upcoming entry")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","· [0-9]+/[0-9]+")).firstMatch.exists)
    image("Live queue clear after current")
    app.buttons["收起队列"].firstMatch.tap()
    let collapse=app.buttons["收起播放页"].firstMatch;reach(collapse);collapse.tap()
    _ = waitForGone(collapse,timeout:10)
    let clear=app.buttons["search-clear"];reach(clear);clear.tap()
    if app.buttons["search-history-0"].waitForExistence(timeout:5) {app.buttons["search-history-clear"].tap();XCTAssertTrue(app.buttons["search-history-0"].waitForNonExistence(timeout:5))}
  }

  // Batch 2 real-source acceptance: the search state machine, explicit
  // load-more, history and suggestions must all run against live public
  // metadata with the user's real sources, not synthetic fixtures.
  func testLiveSourceSearchStates() throws {
    let app=XCUIApplication();app.launch()
    // A previous run can relaunch straight into the full-screen player; the
    // search tab is only reachable after that presentation is dismissed.
    let handle=app.buttons["player-drag-handle"].firstMatch
    if handle.waitForExistence(timeout:2) {
      if handle.isHittable {handle.tap()} else {handle.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()}
      _ = waitForGone(handle,timeout:8)
    }
    func reach(_ item:XCUIElement){
      for _ in 0..<24 {if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}}
      XCTAssertTrue(item.isHittable)
    }
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10))
    let clearHistory=app.buttons["search-history-clear"]
    if clearHistory.exists {clearHistory.tap();XCTAssertTrue(app.buttons["search-history-0"].waitForNonExistence(timeout:5))}
    app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    query.tap();for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let first=app.buttons["search-track-wy-0"]
    XCTAssertTrue(first.waitForExistence(timeout:45),"Live public search must return real rows");image("Live search real results")
    let more=app.buttons["search-load-more-wy"]
    XCTAssertTrue(more.waitForExistence(timeout:20),"A popular real query must expose the explicit load-more entry")
    reach(more);more.tap()
    XCTAssertTrue(app.buttons["search-track-wy-30"].waitForExistence(timeout:45),"Appending page two must extend the real result list")
    image("Live search after load more")
    // Unified playback intent: one tap on a row makes that result set the
    // authoritative queue and drives the current track without leaving search.
    // A restored session already shows a mini player and the mini title is
    // collapsed under its button label, so the check opens the full player and
    // matches its exposed title text. Scroll momentum can shift rows under the
    // tap point, so settle before tapping and prefer a row whose title differs
    // from row zero's to keep the assertion discriminating.
    func titleOf(_ index:Int)->String{app.buttons["search-track-wy-\(index)"].label}
    var pick = 1
    for index in 1...8 where titleOf(index) != titleOf(0) { pick = index; break }
    let row=app.buttons["search-track-wy-\(pick)"]
    reach(row);Thread.sleep(forTimeInterval:0.8);XCTAssertTrue(row.isHittable)
    let rowTitle=String(row.label.dropFirst(2))
    row.tap()
    let mini=app.descendants(matching:.any).matching(identifier:"mini-player").firstMatch
    XCTAssertTrue(mini.waitForExistence(timeout:30))
    app.buttons["打开播放页"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts[rowTitle].waitForExistence(timeout:20),"Tapping a row must drive the current track: \(rowTitle)")
    image("Live search single tap queue rebuild")
    let collapse=app.buttons["收起播放页"].firstMatch;reach(collapse);collapse.tap()
    XCTAssertTrue(waitForGone(collapse,timeout:10))
    let clear=app.buttons["search-clear"];reach(clear);clear.tap()
    let history=app.buttons["search-history-0"];XCTAssertTrue(history.waitForExistence(timeout:5))
    XCTAssertEqual(history.label,"搜索历史：Shape of You")
    image("Live search history recorded")
    query.tap();query.typeText("Shape")
    let suggestion=app.buttons["search-suggestion-0"];XCTAssertTrue(suggestion.waitForExistence(timeout:5))
    XCTAssertEqual(suggestion.label,"搜索建议：Shape of You")
    suggestion.tap()
    XCTAssertEqual(query.value as? String,"Shape of You")
    XCTAssertTrue(app.buttons["search-track-wy-0"].waitForExistence(timeout:45))
    image("Live search suggestion resubmit")
    reach(clear);clear.tap()
    XCTAssertTrue(app.buttons["search-history-0"].waitForExistence(timeout:5))
    app.buttons["search-history-clear"].tap()
    XCTAssertTrue(app.buttons["search-history-0"].waitForNonExistence(timeout:5))
    XCTAssertTrue(app.staticTexts["输入歌曲、歌手或专辑名开始搜索。"].exists)
    image("Live search history cleared")
  }
  private func verifyLiveSourcePlayback(_ app:XCUIApplication) throws {
    func reach(_ item:XCUIElement){
      for _ in 0..<30 {if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}}
      XCTAssertTrue(item.isHittable)
    }
    func image(_ name:String){let a=XCTAttachment(screenshot:app.screenshot());a.name=name;a.lifetime = .keepAlways;add(a)}
    // Real public metadata and live script resolution, with the production entry.
    openSettings(app,page:"playback")
    let basic=app.descendants(matching:.any).matching(identifier:"128k").firstMatch;reach(basic);basic.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];reach(query);query.tap()
    for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let search=app.buttons["run-online-search"];reach(search);search.tap()
    let first=app.buttons["search-track-wy-0"];XCTAssertTrue(first.waitForExistence(timeout:45));reach(first);image("Live source public search results");first.tap()
    let mini=app.buttons["打开播放页"];XCTAssertTrue(mini.waitForExistence(timeout:30));mini.tap()
    app.buttons["更多播放控制"].tap();app.buttons["播放界面样式"].tap()
    let classic=app.descendants(matching:.any).matching(identifier:"play-skin-classic").firstMatch
    XCTAssertTrue(classic.waitForExistence(timeout:10));classic.tap()
    XCTAssertTrue(classic.waitForNonExistence(timeout:10))
    let artwork=app.descendants(matching:.any).matching(identifier:"classic-artwork").firstMatch
    XCTAssertTrue(artwork.descendants(matching:.any).matching(identifier:"cover-image").firstMatch.waitForExistence(timeout:30),"Public song artwork must replace the placeholder")
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:120))
    let transport=app.buttons["暂停"].firstMatch
    XCTAssertTrue(transport.isHittable);XCTAssertLessThanOrEqual(transport.frame.maxY,app.windows.firstMatch.frame.maxY-16,"Long real lyrics must leave the full transport visible")
    XCTAssertTrue(app.buttons["上一首"].firstMatch.isHittable);XCTAssertTrue(app.buttons["下一首"].firstMatch.isHittable)
    image("Live source actual decoded playback")
    let pause=app.buttons["暂停"].firstMatch;reach(pause);pause.tap()
  }

  func testLiveSourceMeshBackground() throws {
    let app=XCUIApplication();app.launch()
    // A previous run can relaunch straight into the full-screen player; the
    // settings shell is only reachable after that presentation is dismissed.
    let handle=app.buttons["player-drag-handle"].firstMatch
    if handle.waitForExistence(timeout:2) {
      if handle.isHittable {handle.tap()} else {handle.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()}
      _ = waitForGone(handle,timeout:8)
    }
    func reach(_ item:XCUIElement){
      for _ in 0..<24 {if item.isHittable{break};if item.exists && item.frame.midY<app.frame.midY{app.swipeDown()}else{app.swipeUp()}}
      XCTAssertTrue(item.isHittable)
    }
    openSettings(app,page:"playback")
    let basic=app.descendants(matching:.any).matching(identifier:"128k").firstMatch;reach(basic);basic.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];reach(query);query.tap()
    for character in "Shape of You"{query.typeText(String(character))};query.typeText("\n")
    let search=app.buttons["run-online-search"];reach(search);search.tap()
    let first=app.buttons["search-track-wy-0"];XCTAssertTrue(first.waitForExistence(timeout:45));reach(first);first.tap()
    let mini=app.buttons["打开播放页"];XCTAssertTrue(mini.waitForExistence(timeout:30));mini.tap()
    app.buttons["更多播放控制"].tap();app.buttons["播放界面样式"].tap()
    let am=app.descendants(matching:.any).matching(identifier:"play-skin-am").firstMatch
    XCTAssertTrue(am.waitForExistence(timeout:10));am.tap()
    XCTAssertTrue(am.waitForNonExistence(timeout:10))
    // Decision 0081: the AM backdrop composes the native mesh from the real
    // cover palette, under the existing readability gradient.
    let mesh=app.descendants(matching:.any).matching(identifier:"ambient-mesh").firstMatch
    XCTAssertTrue(mesh.waitForExistence(timeout:30),"AM backdrop must run the native mesh with the real cover palette")
    XCTAssertGreaterThan(mesh.frame.width,300,"Mesh must cover the player width")
    XCTAssertGreaterThan(mesh.frame.height,600,"Mesh must cover the player height")
    let playing=XCTAttachment(screenshot:app.screenshot());playing.name="Live source AM mesh playing";playing.lifetime = .keepAlways;add(playing)
    let pause=app.buttons["暂停"].firstMatch;reach(pause);pause.tap()
    let still=app.descendants(matching:.any).matching(identifier:"ambient-mesh-still").firstMatch
    XCTAssertTrue(still.waitForExistence(timeout:10),"Paused intent must park the mesh drift")
    XCTAssertTrue(mesh.exists,"The mesh palette must survive the pause")
    let paused=XCTAttachment(screenshot:app.screenshot());paused.name="Live source AM mesh paused";paused.lifetime = .keepAlways;add(paused)
  }

  func testLiveLXPlayback() throws {
    let app=XCUIApplication();app.launch()
    openSettings(app,page:"sources")
    let field=app.textFields["音源订阅地址"]
    for _ in 0..<8 {if field.isHittable{break};app.swipeUp()}
    for _ in 0..<3 {
      let previous=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Live Validation Source").firstMatch
      if !previous.exists{break}
      for _ in 0..<8 {if previous.isHittable{break};app.swipeUp()};XCTAssertTrue(previous.isHittable);previous.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
      XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
    }
    for _ in 0..<8 {if field.isHittable{break};app.swipeDown()}
    XCTAssertTrue(field.exists);field.tap();for character in "http://127.0.0.1:18439/source.js" {field.typeText(String(character))};field.typeText("\n")
    app.buttons["从地址导入"].tap()
    let enable=app.buttons["启用音源：Nexus Live Validation Source"]
    for _ in 0..<5 {if enable.isHittable{break};app.swipeUp()}
    if enable.waitForExistence(timeout:3) {enable.tap()} else {XCTAssertTrue(app.buttons["停用音源：Nexus Live Validation Source"].exists)}
    XCTAssertTrue(app.staticTexts["已启用"].waitForExistence(timeout:25))
    // This live-service smoke test verifies a known basic route. Exhaustive
    // quality-first fallback is covered by contracts and the isolated App flow.
    openSettings(app,page:"playback")
    let basic=app.descendants(matching:.any).matching(identifier:"128k").firstMatch
    for _ in 0..<14 {if basic.isHittable{break};app.swipeUp()};XCTAssertTrue(basic.isHittable);basic.tap()
    app.descendants(matching:.any).matching(identifier:"tab-search").firstMatch.tap()
    let query=app.textFields["搜索歌曲或歌手"];XCTAssertTrue(query.waitForExistence(timeout:10))
    app.descendants(matching:.any).matching(identifier:"网易云").firstMatch.tap()
    query.tap();query.typeText("Shape of You\n");app.buttons["搜索"].firstMatch.tap()
    let first=app.descendants(matching:.any).matching(identifier:"search-track-wy-0").firstMatch
    XCTAssertTrue(first.waitForExistence(timeout:25));first.tap()
    app.buttons["打开播放页"].tap()
    XCTAssertTrue(app.staticTexts["实时音频频谱"].waitForExistence(timeout:45))
    for _ in 0..<3 {if app.buttons["暂停"].firstMatch.isHittable{break};app.swipeUp()}
    app.buttons["暂停"].firstMatch.tap()
    for _ in 0..<5 {if app.buttons["收起播放页"].isHittable{break};app.swipeDown()};app.buttons["收起播放页"].tap()
    openSettings(app,page:"sources")
    let selected=app.descendants(matching:.any).matching(identifier:"选择音源：Nexus Live Validation Source").firstMatch
    for _ in 0..<8 {if selected.isHittable{break};app.swipeUp()}
    selected.tap();app.buttons["删除"].firstMatch.tap();app.alerts.buttons["删除"].tap()
    XCTAssertTrue(app.staticTexts["完成 1 项"].waitForExistence(timeout:10))
    openSettings(app,page:"playback")
    let preferred=app.descendants(matching:.any).matching(identifier:"flac").firstMatch
    for _ in 0..<14 {if preferred.isHittable{break};app.swipeUp()};XCTAssertTrue(preferred.isHittable);preferred.tap()
  }

  // Focused capture for the visual lab: the two settings-sheet golden states
  // without the ~9 minute playback script. Keep the state steps identical to
  // testZNavidromePlaybackAndCredentials so the lab compares the same pixels.
  func testVisualLabAppearanceSheet(){
    captureAppearanceSheet(direct:false)
  }
  func testStructuredNavidromeLyrics(){
    // Offscreen UIKit controls diagnose fonts only; these are not App or
    // reference-alignment screenshots and never enter the shipping bundle.
    for explicitEmoji in [false,true] {
      let text="前👩‍💻中é后",font=UIFont.systemFont(ofSize:80,weight:.semibold)
      let paragraph=NSMutableParagraphStyle();paragraph.alignment = .center;paragraph.minimumLineHeight=100;paragraph.maximumLineHeight=100
      let attributes=NSMutableAttributedString(string:text,attributes:[.font:font,.foregroundColor:UIColor.white.withAlphaComponent(0.56),.paragraphStyle:paragraph])
      if explicitEmoji,let emoji=UIFont(name:"AppleColorEmoji",size:80){attributes.addAttribute(.font,value:emoji,range:NSRange(location:1,length:5))}
      let size=CGSize(width:382,height:300)
      let label=UILabel(frame:CGRect(origin:.zero,size:size));label.numberOfLines=0;label.attributedText=attributes
      let labelImage=UIGraphicsImageRenderer(size:size).image { renderer in
        UIColor.black.setFill();renderer.fill(CGRect(origin:.zero,size:size));label.layer.render(in:renderer.cgContext)
      }
      let storage=NSTextStorage(attributedString:attributes),manager=NSLayoutManager(),container=NSTextContainer(size:size)
      container.lineFragmentPadding=0;storage.addLayoutManager(manager);manager.addTextContainer(container);manager.ensureLayout(for:container)
      let textImage=UIGraphicsImageRenderer(size:size).image { renderer in
        UIColor.black.setFill();renderer.fill(CGRect(origin:.zero,size:size));manager.drawGlyphs(forGlyphRange:manager.glyphRange(for:container),at:.zero)
      }
      for (kind,image) in [("UILabel",labelImage),("TextKit",textImage)] {
        let attachment=XCTAttachment(image:image);attachment.name="Emoji control \(kind) explicit \(explicitEmoji)";attachment.lifetime = .keepAlways;add(attachment)
      }
    }
    let app=XCUIApplication();app.launch()
    let open=app.buttons["打开播放页"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout:30));open.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10));app.buttons["播放"].firstMatch.tap()
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    expectation(for:NSPredicate(format:"value CONTAINS %@","2:00"),evaluatedWith:progress);waitForExpectations(timeout:20)
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10));app.buttons["暂停"].firstMatch.tap()
    progress.coordinate(withNormalizedOffset:CGVector(dx:0.01,dy:0.5)).tap()
    app.buttons["更多播放控制"].tap();app.buttons["播放界面样式"].tap()
    let stage=app.descendants(matching:.any).matching(identifier:"play-skin-stage").firstMatch
    XCTAssertTrue(stage.waitForExistence(timeout:10));stage.tap()
    XCTAssertTrue(waitForGone(stage,timeout:10))
    let group=app.descendants(matching:.any).matching(identifier:"lyric-stage-group").firstMatch
    XCTAssertTrue(group.waitForExistence(timeout:15));XCTAssertEqual(group.value as? String,"逐字歌词","Start-only OpenSubsonic cues must reach the real native lyric view")
    XCTAssertTrue(["Synthetic ","lyric ","one"].contains(group.label))
    let words=XCTAttachment(screenshot:app.screenshot());words.name="Structured start-only timed group";words.lifetime = .keepAlways;add(words)
    let stageProgress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    stageProgress.coordinate(withNormalizedOffset:CGVector(dx:0.06,dy:0.5)).tap()
    expectation(for:NSPredicate(format:"label == %@ AND value == %@","Synthetic lyric two","行级歌词"),evaluatedWith:group);waitForExpectations(timeout:10)
    XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Seeking a bad cue fallback must preserve paused intent")
    let fallback=XCTAttachment(screenshot:app.screenshot());fallback.name="Structured invalid words readable fallback";fallback.lifetime = .keepAlways;add(fallback)
    stageProgress.coordinate(withNormalizedOffset:CGVector(dx:0.101,dy:0.5)).tap()
    expectation(for:NSPredicate(format:"label == %@","Guest"),evaluatedWith:group);waitForExpectations(timeout:10)
    stageProgress.coordinate(withNormalizedOffset:CGVector(dx:0.115,dy:0.5)).tap()
    expectation(for:NSPredicate(format:"label == %@ AND value == %@","Lead","逐字歌词"),evaluatedWith:group);waitForExpectations(timeout:10)
    let lead=XCTAttachment(screenshot:app.screenshot());lead.name="Structured later main replaces guest";lead.lifetime = .keepAlways;add(lead)
    stageProgress.coordinate(withNormalizedOffset:CGVector(dx:0.151,dy:0.5)).tap()
    expectation(for:NSPredicate(format:"label == %@ AND value == %@","前👩‍💻中é后","部分逐字歌词"),evaluatedWith:group);waitForExpectations(timeout:10)
    let sparseFrame=group.frame,scale=UIScreen.main.scale
    let pixelFrame=CGRect(x:floor(sparseFrame.minX*scale),y:floor(sparseFrame.minY*scale),width:floor(sparseFrame.width*scale),height:floor(sparseFrame.height*scale))
    let width=Int(pixelFrame.width),height=Int(pixelFrame.height)
    func sparsePixels(_ name:String?=nil)->[UInt8]{
      let shot=XCUIScreen.main.screenshot()
      if let name {let attachment=XCTAttachment(screenshot:shot);attachment.name=name;attachment.lifetime = .keepAlways;add(attachment)}
      guard width>0,height>0,width*height<2_000_000,let image=BackgroundPixels.decode(shot.pngRepresentation),let crop=image.cropping(to:pixelFrame) else{return []}
      var bytes=[UInt8](repeating:0,count:width*height*4)
      let ok=bytes.withUnsafeMutableBytes { memory -> Bool in
        guard let context=CGContext(data:memory.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue) else{return false}
        context.draw(crop,in:CGRect(x:0,y:0,width:width,height:height));return true
      }
      return ok ? bytes:[]
    }
    let before=sparsePixels("Structured sparse before cues");XCTAssertEqual(before.count,width*height*4)
    guard before.count==width*height*4 else{return}
    var left=width,right = -1
    for x in 0..<width {for y in 0..<height {let i=(y*width+x)*4;if before[i...i+2].max()!>80 {left=min(left,x);right=max(right,x)}}}
    XCTAssertGreaterThan(right-left,60,"The full sparse line must contain visible ink")
    guard right>left else{return}
    // The 80pt stage can wrap. Find the first and last static-ink row bands,
    // rather than treating a horizontal strip through every row as one glyph.
    let brightRows=(0..<height).filter { y in (0..<width).contains { x in let i=(y*width+x)*4;return before[i]>120 && before[i+1]>120 && before[i+2]>120 } }
    guard let first=brightRows.first,let last=brightRows.last else {XCTFail("Static sparse text must have full active ink");return}
    var firstEnd=first,lastStart=last
    while firstEnd+1<height && brightRows.contains(firstEnd+1){firstEnd+=1}
    while lastStart>0 && brightRows.contains(lastStart-1){lastStart-=1}
    func inkColumns(_ rows:ClosedRange<Int>)->[Int]{
      (0..<width).filter { x in rows.contains { y in let i=(y*width+x)*4;return before[i]>120 && before[i+1]>120 && before[i+2]>120 } }
    }
    let firstColumns=inkColumns(first...firstEnd),lastColumns=inkColumns(lastStart...last)
    guard let prefixX=firstColumns.first,let suffixX=lastColumns.last else {XCTFail("Static edge glyphs must have visible ink");return}
    let prefix=CGRect(x:prefixX,y:first,width:min(8,width-prefixX),height:firstEnd-first+1)
    let suffix=CGRect(x:max(0,suffixX-7),y:lastStart,width:min(8,suffixX+1),height:last-lastStart+1)
    print("Sparse frame \(sparseFrame), pixels \(pixelFrame), ink \(left)..\(right), static prefix \(prefix), suffix \(suffix)")
    func peak(_ region:CGRect)->UInt8 {
      var value:UInt8=0
      for y in Int(region.minY)..<Int(region.maxY) {for x in Int(region.minX)..<Int(region.maxX) {let i=(y*width+x)*4;value=max(value,before[i],before[i+1],before[i+2])}}
      return value
    }
    // The classic stage intentionally uses 56% white (143/255), not opaque white.
    XCTAssertGreaterThan(peak(prefix),120,"Untimed prefix must use full active ink, not the 32% timed base")
    XCTAssertGreaterThan(peak(suffix),120,"Untimed suffix must use full active ink, not the 32% timed base")
    func regionChange(_ other:[UInt8],_ region:CGRect)->Int {
      guard other.count==before.count else{return Int.max}
      var sum=0
      for y in Int(region.minY)..<Int(region.maxY) {for x in Int(region.minX)..<Int(region.maxX) {let i=(y*width+x)*4;for c in 0..<3 {sum+=abs(Int(before[i+c])-Int(other[i+c]))}}}
      return sum
    }
    func staticChange(_ other:[UInt8])->Int {
      guard other.count==before.count else{return Int.max}
      var sum=0
      for i in stride(from:0,to:before.count,by:4) {
        if before[i]>120 && before[i+1]>120 && before[i+2]>120 {
          for c in 0..<3 {sum+=abs(Int(before[i+c])-Int(other[i+c]))}
        }
      }
      return sum
    }
    func maxChange(_ other:[UInt8],_ region:CGRect)->Int {
      guard other.count==before.count else{return Int.max}
      var result=0
      for y in Int(region.minY)..<Int(region.maxY) {for x in Int(region.minX)..<Int(region.maxX) {let i=(y*width+x)*4;for c in 0..<3 {result=max(result,abs(Int(before[i+c])-Int(other[i+c])))}}}
      return result
    }
    func change(_ other:[UInt8],_ range:Range<Int>)->Int {
      guard other.count==before.count else{return Int.max}
      var sum=0
      for y in 0..<height {for x in range {let i=(y*width+x)*4;for c in 0..<3 {sum+=abs(Int(before[i+c])-Int(other[i+c]))}}}
      return sum
    }
    stageProgress.coordinate(withNormalizedOffset:CGVector(dx:0.207,dy:0.5)).tap()
    XCTAssertEqual(group.label,"前👩‍💻中é后");XCTAssertEqual(group.frame.minY,sparseFrame.minY,accuracy:1)
    let filled=sparsePixels("Structured sparse filled cues")
    XCTAssertGreaterThan(change(filled,left..<right),500,"Only real supplied cue spans must visibly fill after their end times")
    XCTAssertGreaterThan(maxChange(filled,CGRect(x:0,y:0,width:width,height:height)),16,"Timed fill must exceed one-step rendering quantization")
    XCTAssertEqual(regionChange(filled,prefix),0,"Untimed prefix must stay fully visible without invented timing")
    XCTAssertEqual(regionChange(filled,suffix),0,"Untimed suffix must stay fully visible without invented timing")
    XCTAssertEqual(staticChange(filled),0,"Every bright untimed ink pixel must remain stable across wrapped rows")
    let sparse=XCTAttachment(screenshot:app.screenshot());sparse.name="Structured sparse cues with static holes";sparse.lifetime = .keepAlways;add(sparse)
    stageProgress.coordinate(withNormalizedOffset:CGVector(dx:0.151,dy:0.5)).tap()
    XCTAssertEqual(change(sparsePixels(),left..<right),0,"Seeking backward while paused must restore source-timed ink exactly")
    XCTAssertTrue(app.buttons["播放"].firstMatch.exists,"Sparse seek must preserve paused intent")
    app.buttons["播放"].firstMatch.tap()
    let sparseMotion=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in maxChange(sparsePixels(),CGRect(x:0,y:0,width:width,height:height))>16},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[sparseMotion],timeout:5),.completed,"Real playback must advance the native sparse cue ink")
    let running=sparsePixels("Structured sparse running cues")
    var staticChanged=0,staticMax=0,staticTotal=0
    if running.count==before.count {
      for i in stride(from:0,to:before.count,by:4) {
        if before[i]>120 && before[i+1]>120 && before[i+2]>120 {
          staticTotal+=1
          let delta=(0..<3).map {abs(Int(before[i+$0])-Int(running[i+$0]))}.max() ?? 0
          if delta>0 {staticChanged+=1;staticMax=max(staticMax,delta)}
        }
      }
    }
    print("Sparse running static pixels: changed \(staticChanged)/\(staticTotal), max channel delta \(staticMax), prefix sum \(regionChange(running,prefix)), suffix sum \(regionChange(running,suffix)), total sum \(staticChange(running))")
    let emojiFamilies=UIFont.familyNames.filter{$0.localizedCaseInsensitiveContains("emoji")}
    print("Emoji font availability: \(UIFont(name:"AppleColorEmoji",size:80)?.fontName ?? "missing"), families \(emojiFamilies)")
    // Two independent captures measured a single 8-bit step during live
    // compositing. Paused/seek checks above still require exact equality.
    XCTAssertLessThanOrEqual(maxChange(running,prefix),1)
    XCTAssertLessThanOrEqual(maxChange(running,suffix),1)
    XCTAssertLessThanOrEqual(staticMax,1,"Static ink may quantize by one step, never dim or follow a cue")
    app.buttons["暂停"].firstMatch.tap()
    app.buttons["收起播放页"].firstMatch.tap();XCTAssertTrue(open.waitForExistence(timeout:5))
  }
  func testVisualLabClassicDirect(){captureClassicDirect(lines:3)}
  func testVisualLabClassicShortDirect(){captureClassicDirect(lines:2)}
  func testVisualLabClassicReferenceDirect(){captureClassicDirect(lines:3,reference:true)}
  func testVisualLabVinylReferenceDirect(){
    let app=XCUIApplication();app.launch()
    let open=app.buttons["打开播放页"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout:30));open.tap()
    let play=app.buttons["播放"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout:10));play.tap()
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    expectation(for:NSPredicate(format:"value CONTAINS %@","4:44"),evaluatedWith:progress);waitForExpectations(timeout:20)
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10))
    app.buttons["暂停"].firstMatch.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:10))
    var previous=CGRect.zero,stable=0
    let settled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let frame=progress.frame;stable=frame==previous ? stable+1:0;previous=frame
      return frame.height>0 && stable>=2
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:10),.completed)
    print("Vinyl progress frame \(progress.frame) app \(app.frame)")
    // Seek while paused so the clock is deterministic: a 92.2s seed plus the
    // ~1.1s of tap/AX/screenshot latency lands inside 01:33 at capture.
    progress.coordinate(withNormalizedOffset:CGVector(dx:92.2/284.0,dy:0.5)).tap()
    expectation(for:NSPredicate(format:"value CONTAINS %@","1:32"),evaluatedWith:progress);waitForExpectations(timeout:5)
    app.buttons["播放"].firstMatch.tap()
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:5))
    Thread.sleep(forTimeInterval:0.6)
    let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="Vinyl reference content";shot.lifetime = .keepAlways;add(shot)
    if app.buttons["暂停"].firstMatch.exists {app.buttons["暂停"].firstMatch.tap()}
  }
  private func captureClassicDirect(lines:Int,reference:Bool=false){
    let app=XCUIApplication();app.launch()
    let open=app.buttons["打开播放页"].firstMatch
    XCTAssertTrue(open.waitForExistence(timeout:30));open.tap()
    let play=app.buttons["播放"].firstMatch
    XCTAssertTrue(play.waitForExistence(timeout:10));play.tap()
    let progress=app.descendants(matching:.any).matching(identifier:"播放进度").firstMatch
    expectation(for:NSPredicate(format:"value CONTAINS %@",reference ? "4:44" : "2:00"),evaluatedWith:progress);waitForExpectations(timeout:20)
    XCTAssertTrue(app.buttons["暂停"].firstMatch.waitForExistence(timeout:10))
    var expectedLines=["这是一行合成歌词文字","音枢经典播放器三行布局测试","下一行用于验证歌词排版"]
    if reference {
      guard let data=try? Data(contentsOf:URL(string:"http://127.0.0.1:18439/classic-reference-scene")!),let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],let text=json["lyrics"] as? [String],text.count==3 else {XCTFail("Local reference scene is missing");return}
      expectedLines=text
    }
    for line in expectedLines.prefix(lines) {
      XCTAssertTrue(app.buttons[line].firstMatch.waitForExistence(timeout:15),"All three fixture lines must render before capture")
    }
    var previous=CGRect.zero,stable=0
    let settled=XCTNSPredicateExpectation(predicate:NSPredicate{_,_ in
      let frame=progress.frame;stable=frame==previous ? stable+1:0;previous=frame
      return frame.height>0 && stable>=2
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:10),.completed)
    if abs(app.frame.width-430)<1 && abs(app.frame.height-932)<1 {XCTAssertEqual(progress.frame.midY,671.17,accuracy:1,"Lyric line count must not shift the control stack")}
    // Aim inside the reference second so coordinate rounding does not floor
    // a seek on its boundary to 4:25. Querying AX before capture also advances
    // playback; judge the actual clock in the PNG rather than an earlier value.
    progress.coordinate(withNormalizedOffset:CGVector(dx:reference ? 266.5/284.0 : 0.93,dy:0.5)).tap()
    if !reference {expectation(for:NSPredicate(format:"value CONTAINS %@","1:52"),evaluatedWith:progress);waitForExpectations(timeout:5)}
    Thread.sleep(forTimeInterval:0.2)
    let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=reference ? "Classic reference content" : lines==3 ? "Classic direct three lines" : "Classic direct two lines";shot.lifetime = .keepAlways;add(shot)
    app.buttons["暂停"].firstMatch.tap()
    XCTAssertTrue(app.buttons["播放"].firstMatch.waitForExistence(timeout:5))
    app.buttons["收起播放页"].firstMatch.tap()
    XCTAssertTrue(open.waitForExistence(timeout:5))
  }
  func testVisualLabAppearanceDirect(){
    captureAppearanceSheet(direct:true)
  }
  private func captureAppearanceSheet(direct:Bool){
    let app=XCUIApplication();app.launchEnvironment["NEXUS_UI_APPEARANCE_SCROLL_ANCHOR"]="1";app.launch()
    if !direct {openSettings(app,page:"background")}
    let scroll=app.descendants(matching:.any).matching(identifier:"background-sheet-scroll").firstMatch
    func reveal(_ element:XCUIElement){for _ in 0..<40 {if element.isHittable{break};let above=element.exists && element.frame.midY<app.frame.midY;app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.35 : 0.65)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:above ? 0.65 : 0.35)))};XCTAssertTrue(element.isHittable)}
    func reachValue(_ identifier:String,_ target:String,_ up:Bool){
      let label=app.staticTexts["visual-value-"+identifier]
      for _ in 0..<18 {
        if label.exists && label.label==target {return}
        let step=app.buttons["visual-"+identifier+(up ? "-up":"-down")]
        if !step.exists {reveal(label)}
        XCTAssertTrue(step.waitForExistence(timeout:5));if !step.exists {return}
        if !step.isHittable {reveal(step)}
        let before=label.exists ? label.label : ""
        step.tap()
        for _ in 0..<20 {
          if label.exists && label.label != before {break}
          RunLoop.current.run(until:Date().addingTimeInterval(0.05))
        }
      }
    }
    func setPlayerBlurZero(){
      let label=app.staticTexts["visual-value-playerBlur"]
      if !label.exists{reveal(label)}
      let zero=NSPredicate(format:"label == %@","0")
      expectation(for:zero,evaluatedWith:label);waitForExpectations(timeout:5)
    }
    if !direct {
    let reset=app.buttons["appearance-reset"]
    XCTAssertTrue(reset.waitForExistence(timeout:10));reset.tap()
    func selectOption(_ element:XCUIElement){
      for _ in 0..<2 {
        if element.isSelected { return }
        element.tap()
        let selected=XCTNSPredicateExpectation(predicate:NSPredicate(format:"isSelected == true"),object:element)
        if XCTWaiter.wait(for:[selected],timeout:5) == .completed { return }
      }
      XCTAssertTrue(element.isSelected)
    }
    let solid=app.descendants(matching:.any).matching(identifier:"background-solid").firstMatch
    reveal(solid);selectOption(solid)
    reachValue("cardOpacity","30%",false)
    reachValue("backgroundOpacity","100%",true)
    setPlayerBlurZero()
    Thread.sleep(forTimeInterval:0.6)
    let preview=app.descendants(matching:.any).matching(identifier:"theme-preview-card").firstMatch
    XCTAssertTrue(preview.waitForExistence(timeout:10))
    // Reset and slider taps leave the sheet mid-page; reopening starts it at the
    // title so the 4855 capture matches the reference's scroll position.
    openSettings(app,page:"background")
    }
    let reopenedPreview=app.descendants(matching:.any).matching(identifier:"theme-preview-card").firstMatch
    XCTAssertTrue(reopenedPreview.waitForExistence(timeout:10))
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"background-solid").firstMatch.isSelected)
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch.isSelected)
    XCTAssertEqual(app.staticTexts["accent-hex"].label,"#E83D56")
    XCTAssertEqual(app.staticTexts["visual-value-cardOpacity"].label,"30%")
    let container=app.descendants(matching:.any).matching(identifier:"appearance-sheet-container").firstMatch
    XCTAssertTrue(container.exists)
    if abs(app.frame.width-430)<1 && abs(app.frame.height-932)<1 {XCTAssertEqual(container.frame.minY,86,accuracy:1,"Sheet container must own the reference top instead of compensating with child padding")}
    let primaryThemes=["blush","blushpink","pearl","mint","sunset","azure","marigold","violet","khaki","plumtea","lotus"]
    for identifier in primaryThemes {
      let element=app.descendants(matching:.any).matching(identifier:"visual-"+identifier).firstMatch
      XCTAssertTrue(element.exists,"Primary theme \(identifier) must remain reachable")
    }
    let themeRows=Dictionary(grouping:primaryThemes){identifier in Int(app.descendants(matching:.any).matching(identifier:"visual-"+identifier).firstMatch.frame.minY.rounded())}
      .values.map(\.count).sorted(by: { $0 > $1 })
    XCTAssertEqual(themeRows,[3,3,3,2],"IMG_4855 primary themes must keep the reference 3/3/3/2 rows")
    // The launch-only 4856 anchor can win the race against services loading and
    // land the sheet scrolled before this shot. IMG_4855 is the unscrolled top
    // state, so normalize through the real ScrollView; its title only returns
    // at the content origin.
    let sheetTitle=app.staticTexts["settings-title-background"]
    reveal(sheetTitle)
    XCTAssertTrue(sheetTitle.isHittable,"4855 capture must start at the sheet top")
    let favorite=app.buttons["appearance-favorite-theme"]
    XCTAssertTrue(favorite.waitForExistence(timeout:5))
    if favorite.isSelected {
      favorite.tap()
      expectation(for:NSPredicate(format:"selected == false"),evaluatedWith:favorite);waitForExpectations(timeout:5)
    }
    Thread.sleep(forTimeInterval:0.3)
    let top=XCTAttachment(screenshot:XCUIScreen.main.screenshot());top.name="Visual lab 4855 appearance top";top.lifetime = .keepAlways;add(top)
    favorite.tap()
    expectation(for:NSPredicate(format:"selected == true"),evaluatedWith:favorite);waitForExpectations(timeout:5)
    reachValue("backgroundOpacity","100%",true)
    reachValue("cardOpacity","30%",false)
    setPlayerBlurZero()
    Thread.sleep(forTimeInterval:0.6)
    // Slider accessibility steps may scroll the sheet while reaching the lower
    // rows. Reopen the same persisted state so the launch-only anchor can place
    // the color field without gesture momentum or screenshot-only pages.
    openSettings(app,page:"background")
    Thread.sleep(forTimeInterval:1.2)
    let colorField=app.descendants(matching:.any).matching(identifier:"accent-color-field").firstMatch
    XCTAssertTrue(colorField.waitForExistence(timeout:5))
    // The reference's first painted field edge and accessibility frame both
    // normalize to216pt. The launch-only fixture uses the real ScrollView to
    // measure and land the field; no synthetic page or gesture momentum is used.
    let referenceFieldTop:CGFloat=216, fieldFrameTarget:CGFloat=216
    for _ in 0..<20 {
      if abs(colorField.frame.minY-fieldFrameTarget)<0.6 {break}
      RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    }
    Thread.sleep(forTimeInterval:0.8)
    XCTAssertEqual(colorField.frame.minY,fieldFrameTarget,accuracy:4,"Scrolled capture must meet its declared field anchor")
    let title=app.staticTexts["settings-title-background"]
    if title.exists {XCTAssertFalse(title.isHittable,"Title must scroll away with its content")}
    let evidence=XCTAttachment(string:"accent-color-field minY=\(colorField.frame.minY)pt; frame target\(fieldFrameTarget)pt; reference painted edge\(referenceFieldTop)pt; container top=\(container.frame.minY)pt")
    evidence.name="Visual lab 4856 field evidence";evidence.lifetime = .keepAlways;add(evidence)
    let scrolled=XCTAttachment(screenshot:XCUIScreen.main.screenshot());scrolled.name="Visual lab 4856 appearance scrolled";scrolled.lifetime = .keepAlways;add(scrolled)
    let extraTheme=app.descendants(matching:.any).matching(identifier:"visual-soft").firstMatch
    reveal(extraTheme);extraTheme.tap()
    for _ in 0..<20 {if extraTheme.isSelected{break};RunLoop.current.run(until:Date().addingTimeInterval(0.05))}
    XCTAssertTrue(extraTheme.isSelected,"Extra Nexus themes remain selectable through the real scroll view")
    let close=app.buttons["background-sheet-close"]
    XCTAssertTrue(close.isHittable)
    close.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.1,thenDragTo:close.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:4.5)))
    XCTAssertTrue(waitForGone(close,timeout:5),"Handle swipe must dismiss after scrolling")
    openSettings(app,page:"background")
    reveal(extraTheme);XCTAssertTrue(extraTheme.isSelected,"Extra theme choice survives closing and normal navigation")
    XCTAssertTrue(close.isHittable);close.tap();XCTAssertTrue(waitForGone(close,timeout:5))
    openSettings(app,page:"background")
    let favoriteTheme=app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch
    reveal(favoriteTheme)
    favoriteTheme.tap()
    expectation(for:NSPredicate(format:"selected == true"),evaluatedWith:favoriteTheme);waitForExpectations(timeout:5)
    let favoriteButton=app.buttons["appearance-favorite-theme"]
    // The header row scrolls with the sheet content (settings-title-background
    // is asserted offscreen above), so returning to the first theme leaves the
    // bookmark action above the viewport. Reveal the real control before
    // asserting its persisted selection; no fixed-header contract exists.
    reveal(favoriteButton)
    XCTAssertTrue(favoriteButton.isSelected,"Favorite appearance theme survives normal navigation")
    XCTAssertTrue(close.isHittable);close.tap();XCTAssertTrue(waitForGone(close,timeout:5),"Fixed close handle remains reachable after reopening")
  }

  func testAppFullVisualAudit() throws {
    let app=XCUIApplication();app.launch()
    let dismiss=app.buttons["player-drag-handle"].firstMatch
    if dismiss.waitForExistence(timeout:2) {
      if dismiss.isHittable {dismiss.tap()} else {dismiss.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()}
      _ = waitForGone(dismiss,timeout:6)
    }
    func snap(_ name:String){
      Thread.sleep(forTimeInterval:0.7)
      let a=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
      a.name=name;a.lifetime = .keepAlways;add(a)
    }
    func tapTab(_ id:String){
      let t=app.descendants(matching:.any).matching(identifier:id).firstMatch
      if t.waitForExistence(timeout:8) && t.isHittable { t.tap() }
    }
    func reach(_ item:XCUIElement, maxSwipes:Int=12){
      for _ in 0..<maxSwipes {
        if item.exists && item.isHittable { break }
        if item.exists && item.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
      }
    }

    // Reset theme to Light + Blush so screenshots match the default light blush palette
    openSettings(app,page:"theme")
    let lightTheme=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","浅色")).firstMatch
    if lightTheme.waitForExistence(timeout:5) && lightTheme.isHittable { lightTheme.tap() }
    let themeClose=app.buttons["settings-back"].firstMatch
    if themeClose.waitForExistence(timeout:3) && themeClose.isHittable { themeClose.tap() }
    openSettings(app,page:"background")
    let blush=app.descendants(matching:.any).matching(identifier:"visual-blush").firstMatch
    if blush.waitForExistence(timeout:5) { reach(blush); if blush.isHittable { blush.tap() } }
    let bgClose=app.buttons["settings-back"].firstMatch
    if bgClose.waitForExistence(timeout:3) && bgClose.isHittable { bgClose.tap() }

    // 1. Discover Home & Playlist Detail
    tapTab("tab-discover")
    _ = app.buttons["discovery-item-0"].waitForExistence(timeout:20)
    snap("audit-01-discover-home")
    let firstPlaylist=app.buttons["discovery-item-0"]
    if firstPlaylist.exists && firstPlaylist.isHittable {
      firstPlaylist.tap()
      Thread.sleep(forTimeInterval:2.2)
      snap("audit-02-discover-playlist-detail")
      let back=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ OR label == %@","返回","发现")).firstMatch
      if back.exists && back.isHittable { back.tap() }
    }

    // 2. Search Home & Results (and start a live track so player & mini bar are populated)
    tapTab("tab-search")
    let query=app.textFields["搜索歌曲或歌手"]
    XCTAssertTrue(query.waitForExistence(timeout:10))
    snap("audit-03-search-home")
    let wy=app.descendants(matching:.any).matching(identifier:"网易云").firstMatch
    if wy.exists && wy.isHittable { wy.tap() }
    query.tap()
    for ch in "Shape of You" { query.typeText(String(ch)) }
    query.typeText("\n")
    let firstResult=app.buttons["search-track-wy-0"]
    if firstResult.waitForExistence(timeout:35) {
      snap("audit-04-search-results")
      let moreBtn=app.buttons["search-more-wy-0"].firstMatch
      if moreBtn.exists && moreBtn.isHittable {
        moreBtn.tap()
        snap("audit-28-sheet-track-actions")
        let closeTrack=app.buttons["收起歌曲更多操作"].firstMatch
        if closeTrack.exists && closeTrack.isHittable { closeTrack.tap() }
      }
      if firstResult.isHittable { firstResult.tap() }
    }
    Thread.sleep(forTimeInterval:2.0)

    // 3. Library & Local Audio
    tapTab("tab-library")
    Thread.sleep(forTimeInterval:1.0)
    snap("audit-05-library-home")
    tapTab("tab-local")
    Thread.sleep(forTimeInterval:1.0)
    snap("audit-06-local-audio")

    // 4. Settings Home & Key Subpages
    tapTab("tab-settings")
    Thread.sleep(forTimeInterval:0.8)
    snap("audit-07-settings-home")
    let subpages:[(String,String)]=[
      ("playback","audit-08-settings-playback"),
      ("equalizer","audit-09-settings-equalizer"),
      ("appearance","audit-10-settings-appearance"),
      ("accounts","audit-11-settings-accounts"),
      ("downloads","audit-12-settings-download"),
      ("storage","audit-13-settings-cache"),
      ("sources","audit-14-settings-sources"),
    ]
    for (page,name) in subpages {
      openSettings(app,page:page)
      Thread.sleep(forTimeInterval:1.0)
      snap(name)
    }

    // 5. Full Player — all 8 skins & interactive sheets
    tapTab("tab-discover")
    let openPlayer=app.buttons["打开播放页"].firstMatch
    if openPlayer.waitForExistence(timeout:10) {
      openPlayer.tap()
      Thread.sleep(forTimeInterval:1.5)
      func closePlayerOptions(){
        let closeOpt=app.buttons["收起播放选项"].firstMatch
        if closeOpt.waitForExistence(timeout:3) && closeOpt.isHittable {
          closeOpt.tap()
          _ = waitForGone(closeOpt,timeout:6)
          Thread.sleep(forTimeInterval:0.5)
        }
      }
      func switchSkin(_ id:String){
        closePlayerOptions()
        let more=app.buttons["更多播放控制"].firstMatch
        if more.waitForExistence(timeout:5) && more.isHittable {
          more.tap()
          let styleBtn=app.buttons["播放界面样式"].firstMatch
          if styleBtn.waitForExistence(timeout:5) {
            reach(styleBtn); styleBtn.tap()
            let skin=app.descendants(matching:.any).matching(identifier:"play-skin-\(id)").firstMatch
            if skin.waitForExistence(timeout:5) {
              reach(skin); skin.tap()
              _ = skin.waitForNonExistence(timeout:6)
              Thread.sleep(forTimeInterval:1.2)
            }
          }
        }
      }

      switchSkin("classic")
      snap("audit-15-player-classic")
      // Capture sheets from classic player
      let more=app.buttons["更多播放控制"].firstMatch
      if more.waitForExistence(timeout:5) && more.isHittable {
        more.tap()
        snap("audit-23-sheet-player-menu")
        let offsetBtn=app.buttons["歌词时间偏移"].firstMatch
        if offsetBtn.waitForExistence(timeout:4) {
          reach(offsetBtn); offsetBtn.tap()
          snap("audit-26-sheet-lyric-offset")
          let back=app.buttons["返回播放选项"].firstMatch
          if back.exists && back.isHittable { back.tap(); Thread.sleep(forTimeInterval:0.5) }
        }
        let rateBtn=app.buttons["播放倍速"].firstMatch
        if rateBtn.waitForExistence(timeout:4) {
          reach(rateBtn); rateBtn.tap()
          Thread.sleep(forTimeInterval:0.5)
          snap("audit-24-sheet-rate")
          let back=app.buttons["返回播放选项"].firstMatch
          if back.exists && back.isHittable { back.tap(); Thread.sleep(forTimeInterval:0.8) }
        }
        let sleepBtn=app.buttons["睡眠定时器"].firstMatch
        if sleepBtn.waitForExistence(timeout:4) {
          reach(sleepBtn); sleepBtn.tap()
          Thread.sleep(forTimeInterval:0.5)
          snap("audit-25-sheet-sleep")
          let back=app.buttons["返回播放选项"].firstMatch
          if back.exists && back.isHittable { back.tap(); Thread.sleep(forTimeInterval:0.8) }
        }
        closePlayerOptions()
      }

      // Comments sheet
      let commentBtn=app.buttons["歌曲评论"].firstMatch
      if commentBtn.waitForExistence(timeout:4) && commentBtn.isHittable {
        commentBtn.tap()
        Thread.sleep(forTimeInterval:2.0)
        snap("audit-27-sheet-comments")
        let closeComments=app.buttons["收起歌曲评论"].firstMatch
        if closeComments.exists && closeComments.isHittable { closeComments.tap(); _ = waitForGone(closeComments,timeout:5); Thread.sleep(forTimeInterval:0.5) }
      }

      switchSkin("vinyl")
      snap("audit-16-player-vinyl")

      switchSkin("am")
      snap("audit-17-player-am-cover")
      let amLyrics=app.descendants(matching:.any).matching(identifier:"am-content-lyrics").firstMatch
      if amLyrics.exists && amLyrics.isHittable { amLyrics.tap(); snap("audit-18-player-am-lyrics") }
      let amQueue=app.descendants(matching:.any).matching(identifier:"am-content-queue").firstMatch
      if amQueue.exists && amQueue.isHittable { amQueue.tap(); snap("audit-19-player-am-queue") }

      switchSkin("am2")
      snap("audit-20-player-am2-cover")
      let am2Lyrics=app.descendants(matching:.any).matching(identifier:"am2-content-lyrics").firstMatch
      if am2Lyrics.exists && am2Lyrics.isHittable { am2Lyrics.tap(); snap("audit-21-player-am2-lyrics") }

      switchSkin("immersive")
      snap("audit-22-player-immersive")

      switchSkin("wave")
      snap("audit-29-player-wave")

      switchSkin("photo")
      snap("audit-30-player-photo")
      let photoToggle=app.descendants(matching:.any).matching(identifier:"photo-actions-toggle").firstMatch
      if photoToggle.exists && photoToggle.isHittable { photoToggle.tap(); snap("audit-31-player-photo-actions") }

      switchSkin("stage")
      snap("audit-32-player-stage")

      // Return to classic & pause
      switchSkin("classic")
      let pause=app.buttons["暂停"].firstMatch
      if pause.exists && pause.isHittable { pause.tap() }
    }
  }

}
