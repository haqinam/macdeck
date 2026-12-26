import SwiftUI
import Testing
@testable import MacDeck

struct StagePlanTests {
    private func plan(_ width: CGFloat, _ height: CGFloat, fold: CGRect? = nil, top: CGFloat = 0, bottom: CGFloat = 0, keyboard: StagePlan.Keyboard = .none) -> StagePlan {
        StagePlan(size: CGSize(width: width, height: height), insets: (top, 0, bottom, 0), fold: fold, pictureAspect: 1.54, keyboard: keyboard)
    }

    // The hinge crosses the long side, so a laptop is the inner display in portrait and a book is landscape.
    private let tableFold = CGRect(x: 0, y: 455.5, width: 669, height: 40)
    private let bookFold = CGRect(x: 455.5, y: 0, width: 40, height: 669)

    @Test func halfFoldedOnATableIsALaptop() {
        let plan = plan(669, 951, fold: tableFold)
        #expect(plan.style == .laptop)
        #expect(plan.screen.maxY == tableFold.minY)
        #expect(plan.deck.minY == tableFold.maxY)
        #expect(plan.deck.maxY == 951)
        #expect(plan.light.midY == tableFold.midY)
    }

    @Test func aLaptopHasRoomForAKeyboardAndATrackpad() {
        #expect(StagePlan.fitsMacKeyboard(size: CGSize(width: 669, height: 951), fold: tableFold))
        let space = plan(669, 951, fold: tableFold, bottom: 34, keyboard: .mac).deck.height - StagePlan.crease - 34
        #expect(space - StagePlan.keyboardHeight(in: space) - StagePlan.gap >= StagePlan.shortestPad)
    }

    @Test func aBookKeepsItsPagesAboveTheKeyboard() {
        let plan = plan(951, 669, fold: bookFold, bottom: 300, keyboard: .system)
        #expect(plan.style == .book)
        #expect(plan.screen.maxX == bookFold.minX)
        #expect(plan.deck.maxY == 369)
    }

    @Test func shortWindowsUseTheSystemKeyboard() {
        for (width, height) in [(678.0, 466.0), (874, 402), (900, 500), (402, 874)] as [(CGFloat, CGFloat)] {
            #expect(!StagePlan.fitsMacKeyboard(size: CGSize(width: width, height: height), fold: nil))
        }
        for (width, height) in [(951.0, 669.0), (669, 951), (1133, 744), (1366, 1024)] as [(CGFloat, CGFloat)] {
            #expect(StagePlan.fitsMacKeyboard(size: CGSize(width: width, height: height), fold: nil))
        }
        #expect(!StagePlan.fitsMacKeyboard(size: CGSize(width: 951, height: 669), fold: bookFold))
    }

    @Test func halfFoldedInTheHandIsABook() {
        let plan = plan(951, 669, fold: bookFold)
        #expect(plan.style == .book)
        #expect(plan.screen.maxX == bookFold.minX)
        #expect(plan.deck.minX == bookFold.maxX)
        #expect(plan.light.midX == bookFold.midX)
    }

    @Test func openAndFlatIsAllScreen() {
        #expect(plan(951, 669).style == .immersive)
        #expect(plan(1366, 1024).style == .immersive)
    }

    @Test func tallWindowsKeepTheControlsBelow() {
        for (width, height) in [(466.0, 678.0), (402, 874), (1024, 1366), (669, 951)] as [(CGFloat, CGFloat)] {
            let plan = plan(width, height, top: 40, bottom: 30)
            #expect(plan.style == .stacked)
            #expect(plan.deck.height >= StagePlan.minimumDeck)
            #expect(plan.screen.maxY <= plan.deck.minY)
        }
    }

    @Test func macKeyboardTakesTheLowerPartOfAFlatScreen() {
        let plan = plan(951, 669, bottom: 20, keyboard: .mac)
        #expect(plan.style == .stacked)
        #expect(plan.deck.maxY == 669)
        #expect(plan.screen.maxY == plan.deck.minY)
    }

    @Test func keyboardNeverCoversTheCrease() {
        let plan = plan(402, 874, top: 59, bottom: 336, keyboard: .system)
        #expect(plan.deck.maxY == CGFloat(874 - 336))
        #expect(plan.screen.maxY <= plan.deck.minY)
    }

    @Test func aTallPhoneKeepsATrackpadAboveTheKeyboard() {
        let plan = plan(402, 874, top: 59, bottom: 336, keyboard: .system)
        #expect(plan.deck.height >= StagePlan.crease + StagePlan.gap + StagePlan.shortestPad)
    }

    @Test func aShortPhoneGivesThePictureWhatTheKeyboardLeaves() {
        let plan = plan(874, 402, bottom: 209, keyboard: .system)
        #expect(plan.deck.height == StagePlan.crease)
        #expect(plan.screen.height == plan.deck.minY)
    }

    // A closed Duo: the camera is in the top right corner, and iOS keeps the whole column below it clear.
    private func closedDuo(camera: CGRect, aspect: CGFloat = 1.54) -> StagePlan {
        .filling(size: CGSize(width: 466, height: 678), insets: EdgeInsets(top: 84, leading: 0, bottom: 20, trailing: 84),
                 cameras: [camera], fold: nil, pictureAspect: aspect, keyboard: .none)
    }

    @Test func thePictureFillsAClosedDuoBelowItsCamera() {
        let plan = closedDuo(camera: CGRect(x: 382, y: 0, width: 84, height: 84))
        #expect(plan.style == .stacked)
        #expect(plan.screen.width == 466)
        #expect(plan.screen.minY == 84)
        #expect(plan.deck.height >= StagePlan.minimumDeck)
    }

    @Test func thePictureStaysClearOfACameraBesideIt() {
        #expect(closedDuo(camera: CGRect(x: 382, y: 200, width: 84, height: 84)).screen.width == 382)
    }

    @Test func aTallPictureStaysNarrowerToKeepTheTrackpad() {
        let plan = closedDuo(camera: CGRect(x: 382, y: 0, width: 84, height: 84), aspect: 1.25)
        #expect(plan.style == .stacked)
        #expect(plan.screen.width == 382)
    }
}
