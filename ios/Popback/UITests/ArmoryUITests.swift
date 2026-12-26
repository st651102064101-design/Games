import XCTest

/// The armory and range are offline on all devices. Only a simulator goes
/// into drone training, so these tests never request a camera feed.
final class ArmoryUITests:XCTestCase {
    @MainActor func testArmoryHoldTapAndDrag() throws {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-seenDuelGuideV2","YES"]
        let device=XCUIDevice.shared
        let previous=device.orientation
        device.orientation = .landscapeRight
        defer { device.orientation = previous }
        app.launch()
        func button(_ label:String,timeout:TimeInterval=12) -> XCUIElement {
            let b=app.buttons[label].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout:timeout),"Missing \(label)")
            return b
        }
        func photo(_ title:String) {
            let proof=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            proof.name=title
            proof.lifetime = .keepAlways
            add(proof)
        }
        func waitForFullMagazine() {
            // A previously resolved button may still report the pre-reload
            // value when SwiftUI has replaced its accessibility element.
            let filled = app.buttons.matching(NSPredicate(
                format:"label == %@ AND value == %@", "ยิง", "30 นัด"
            )).firstMatch
            XCTAssertTrue(filled.waitForExistence(timeout:6),"M16 did not refill to 30")
        }
        button("เล่นคนเดียว").tap()
        let picker=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@", "เลือกอาวุธ")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        picker.tap()
        button("ไรเฟิล").tap()
        button("M16").tap()
        button("ฟังเสียง").tap()
        photo("Armory")
        button("ลองยิง").tap()
        let testFire=button("ยิง")
        func localAmmo() throws -> Int {
            let text=try XCTUnwrap(testFire.value as? String)
            return try XCTUnwrap(Int(text.split(separator:" ").first ?? ""))
        }
        XCTAssertEqual(try localAmmo(),30)
        testFire.tap()
        XCTAssertEqual(try localAmmo(),29)
        testFire.press(forDuration:0.74)
        let testLeft=try localAmmo()
        XCTAssertTrue((21...24).contains(testLeft),"Unexpected rounds left \(testLeft)")
        print("M16 range: 30 → 29 → \(testLeft)")
        photo("Range")
        button("เดิน").tap()
        button("หยุดเดิน").tap()
        button("เล็งขยาย 1.5 เท่า").tap()
        XCTAssertTrue(button("กลับมุมปกติ").exists)
        photo("Bench")
        button("รีโหลด").tap()
        waitForFullMagazine()
        XCTAssertEqual(try localAmmo(),30)
        button("ปิดการลองยิง").tap()
        button("ใช้อาวุธ M16").tap()
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        XCTAssertTrue(picker.label.contains("M16"))
        picker.tap()
        button("ปืนพก").tap()
        button("ปิดคลังอาวุธ").tap()
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        XCTAssertTrue(picker.label.contains("M16"))
        #if targetEnvironment(simulator)
        button("ฝึกยิงโดรน").tap()
        let fire=button("ยิง",timeout:25)
        func rounds() throws -> Int {
            let text=try XCTUnwrap(fire.value as? String)
            return try XCTUnwrap(Int(text.split(separator:" ").first ?? ""))
        }
        XCTAssertEqual(try rounds(),30)
        fire.tap()
        XCTAssertEqual(try rounds(),29)
        photo("Tap")
        fire.press(forDuration:0.74)
        let left=try rounds()
        // First shot after 145 ms, then 90 ms between shots. Allow some
        // scheduling latency on the simulator, but reject a burst on release.
        XCTAssertTrue((21...24).contains(left),"Expected 5–8 rounds, fired \(29-left)")
        print("M16 simulator: 30 → 29 → \(left)")
        photo("Hold")
        XCTAssertEqual(try rounds(),left)
        let before=fire.frame
        let center=fire.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        let destination=fire.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:-0.75))
        center.press(forDuration:0.03,thenDragTo:destination,withVelocity:.fast,thenHoldForDuration:0)
        XCTAssertEqual(fire.frame.midY,before.midY,accuracy:1)
        XCTAssertEqual(fire.frame.midX,before.midX,accuracy:1)
        XCTAssertLessThanOrEqual(try rounds(),left)
        button("เล็งขยาย 1.5 เท่า").tap()
        XCTAssertTrue(button("กลับมุมปกติ").exists)
        photo("Aim")
        button("รีโหลด").tap()
        waitForFullMagazine()
        XCTAssertEqual(try rounds(),30)
        photo("Refilled")
        #else
        button("กลับ").tap()
        XCTAssertTrue(button("เล่นคนเดียว").exists)
        #endif
    }

    @MainActor func testMinigun() async throws {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-seenDuelGuideV2","YES"]
        let device=XCUIDevice.shared
        let previous=device.orientation
        device.orientation = .landscapeRight
        defer { device.orientation=previous }
        app.launch()
        func button(_ label:String,timeout:TimeInterval=8) -> XCUIElement {
            let b=app.buttons[label].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout:timeout),"Missing \(label)")
            return b
        }
        func photo(_ name:String) {
            let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name="Minigun-"+name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func ammo() throws -> Int {
            let value=try XCTUnwrap(button("ยิง").value as? String)
            return try XCTUnwrap(Int(value.split(separator:" ").first ?? ""))
        }
        func full() {
            let trigger=app.buttons.matching(NSPredicate(format:"label == %@ AND value == %@", "ยิง", "99 นัด")).firstMatch
            XCTAssertTrue(trigger.waitForExistence(timeout:7))
        }
        button("เล่นคนเดียว").tap()
        let picker=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@", "เลือกอาวุธ")).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        picker.tap()
        let heavy=button("ปืนกลหนัก")
        if !heavy.isHittable { button("ไรเฟิล").swipeLeft() }
        heavy.tap()
        button("M134 MINIGUN").tap()
        button("ฟังเสียง").tap()
        photo("Armory")
        button("ลองยิง").tap()
        full()
        let fire=button("ยิง")
        try await Task.sleep(for:.seconds(1.4))
        photo("Ready")
        fire.tap()
        XCTAssertEqual(try ammo(),98)
        fire.press(forDuration:1.04)
        let left=try ammo()
        print("M134 range: 99 → 98 → \(left)")
        XCTAssertTrue((78...88).contains(left))
        photo("Hold")
        button("เดิน").tap()
        button("วิ่ง").tap()
        photo("Sprint")
        button("หยุดวิ่ง").tap()
        button("ดูปืน").tap()
        try await Task.sleep(for:.seconds(1.3))
        photo("Check")
        button("เล็งขยาย 1.5 เท่า").tap()
        XCTAssertTrue(button("กลับมุมปกติ").exists)
        photo("Aim")
        XCTAssertEqual(try ammo(),left)
        button("รีโหลด").tap()
        try await Task.sleep(for:.seconds(1.25))
        photo("Reload")
        full()
        XCTAssertEqual(try ammo(),99)
        fire.press(forDuration:6.4)
        let empty=try ammo()
        print("M134 range after long press: \(empty)")
        XCTAssertEqual(empty,0)
        photo("Empty")
        full()
        XCTAssertEqual(try ammo(),99)
        button("ปิดการลองยิง").tap()
        button("ใช้อาวุธ M134 MINIGUN").tap()
        XCTAssertTrue(picker.waitForExistence(timeout:6))
        XCTAssertTrue(picker.label.contains("M134 MINIGUN"))
        #if targetEnvironment(simulator)
        button("ฝึกยิงโดรน").tap()
        let live=button("ยิง",timeout:25)
        XCTAssertEqual(try ammo(),99)
        live.press(forDuration:1.04)
        let remaining=try ammo()
        print("M134 simulator: 99 → \(remaining)")
        XCTAssertTrue((79...89).contains(remaining))
        photo("Solo")
        button("รีโหลด").tap()
        full()
        #endif
    }
}
