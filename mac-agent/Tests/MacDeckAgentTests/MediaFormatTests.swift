import CoreGraphics
import XCTest
@testable import MacDeckAgent

final class MediaFormatTests: XCTestCase {
    func testSwapsLengthsForStartCodes() {
        var bytes: [UInt8] = [0, 0, 0, 2, 9, 9, 0, 0, 0, 1, 7]
        XCTAssertTrue(AnnexB.replaceLengths(in: &bytes))
        XCTAssertEqual(bytes, [0, 0, 0, 1, 9, 9, 0, 0, 0, 1, 7])
    }

    func testRefusesLengthsThatDoNotAddUp() {
        for broken in [[], [0, 0], [0, 0, 0, 0], [0, 0, 0, 9, 1], [255, 255, 255, 255, 1], [0, 0, 0, 1, 5, 0]] as [[UInt8]] {
            var bytes = broken
            XCTAssertFalse(AnnexB.replaceLengths(in: &bytes))
        }
    }

    func testInterleavesAndLimitsSound() {
        let left: [Float32] = [0, 1], right: [Float32] = [-1, 9]
        let pcm = StereoPCM.encode(frames: 2, channels: 2) { channel, frame in channel == 0 ? left[frame] : right[frame] }
        let values = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)).map(Int16.init(littleEndian:)) }
        XCTAssertEqual(values, [0, -32767, 32767, 32767])
    }

    func testMonoGoesToBothSides() {
        let pcm = StereoPCM.encode(frames: 1, channels: 1) { channel, _ in channel == 0 ? 1 : 0 }
        XCTAssertEqual([UInt8](pcm), [0xFF, 0x7F, 0xFF, 0x7F])
    }

    func testPointerStaysOnADisplay() {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), monitor = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(InputController.nearestPoint(to: CGPoint(x: 1600, y: 1000), in: [laptop, monitor]), CGPoint(x: 1600, y: 1000))
        XCTAssertEqual(InputController.nearestPoint(to: CGPoint(x: 700, y: 1050), in: [laptop, monitor]), CGPoint(x: 700, y: 981))
        XCTAssertEqual(InputController.nearestPoint(to: CGPoint(x: -9, y: -9), in: [laptop]), .zero)
    }

    func testTypedAddressLeavesOutTheUsualPort() {
        func address(port: Int, dns: String?) -> String {
            NetworkInfo(hostname: "Mac", port: port, lanIP: "192.168.1.4", lanUrl: nil, tailscaleIP: "100.64.0.1", tailscaleDNS: dns,
                        tailscaleUrl: nil, tailscaleServeActive: false, preferredUrl: "").typedAddress
        }
        XCTAssertEqual(address(port: 9455, dns: "mac.tail.ts.net"), "100.64.0.1")
        XCTAssertEqual(address(port: 9000, dns: nil), "100.64.0.1:9000")
    }

    func testPictureKeepsEveryPixelOfTheDisplay() {
        func size(_ width: Double, _ height: Double, backing: Double, codec: String) -> [Int] {
            let edge = PictureSize.longestEdge(codec: codec)
            let size = PictureSize.pixels(width: width, height: height, requested: 2, backing: backing, longestEdge: edge)
            return [size.width, size.height]
        }
        XCTAssertEqual(size(1728, 1117, backing: 2, codec: "hevc"), [3456, 2234])
        XCTAssertEqual(size(1728, 1117, backing: 2, codec: "h264")[0], 2560)
        XCTAssertEqual(size(1920, 1080, backing: 1, codec: "hevc"), [1920, 1080])
        XCTAssertEqual(size(3008, 1692, backing: 2, codec: "hevc"), [5120, 2880])
        XCTAssertEqual(PictureSize.frameRate(requested: 120, width: 3456, height: 2234), 120)
        XCTAssertEqual(PictureSize.frameRate(requested: 120, width: 5120, height: 2880), 60)
    }

    func testEveryoneGetsVideoTheyCanPlay() {
        XCTAssertEqual(SharedCodec.choose(["hevc", "hevc"]), "hevc")
        XCTAssertEqual(SharedCodec.choose(["hevc", "h264"]), "h264")
        XCTAssertEqual(SharedCodec.choose(["hevc", "auto"]), "auto")
    }
}
