import CoreGraphics
import Testing
@testable import MacDeck

struct StagePlanTests {
    private func plan(_ width: CGFloat, _ height: CGFloat, fold: CGRect? = nil, top: CGFloat = 0, bottom: CGFloat = 0, keyboard: StagePlan.Keyboard = .none) -> StagePlan {
        StagePlan(size: CGSize(width: width, height: height), insets: (top, 0, bottom, 0), fold: fold, pictureAspect: 1.54, keyboard: keyboard)
    }

    @Test func halfFoldedOnATableIsALaptop() {
        let plan = plan(951, 669, fold: CGRect(x: 0, y: 315, width: 951, height: 40))
        #expect(plan.style == .laptop)
        #expect(plan.screen.maxY == 315)
        #expect(plan.deck.minY == 355)
        #expect(plan.deck.maxY == 669)
    }

    @Test func halfFoldedInTheHandIsABook() {
        let plan = plan(951, 669, fold: CGRect(x: 455, y: 0, width: 40, height: 669))
        #expect(plan.style == .book)
        #expect(plan.screen.maxX == 455)
        #expect(plan.deck.minX == 495)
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
        #expect(plan.deck.maxY == 874 - 336)
        #expect(plan.screen.maxY <= plan.deck.minY)
    }
}
