import XCTest

final class LauncherUITests: XCTestCase {
    @MainActor
    func testNavigationAndProfile() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launch()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout: 15))
        capture("01-dashboard")
        tabs.buttons["Библиотека"].tap()
        let profiles = app.buttons["profiles-link"]
        XCTAssertTrue(profiles.waitForExistence(timeout: 15))
        capture("02-library")
        profiles.tap()
        let nick = app.textFields["profile-name"]
        XCTAssertTrue(nick.waitForExistence(timeout: 15))
        nick.tap()
        let user = "Alex" + String(UUID().uuidString.prefix(6))
        nick.typeText(user)
        app.buttons["Создать и выбрать"].tap()
        let created = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", user)).firstMatch
        XCTAssertTrue(created.waitForExistence(timeout: 15))
        capture("03-profile")
        tabs.buttons["Главная"].tap()
        let active = app.buttons["dashboard-profile"]
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        XCTAssertTrue(active.label.contains(user), active.label)
        capture("04-active")
        tabs.buttons["Моды"].tap()
        XCTAssertTrue(app.navigationBars["Modrinth"].waitForExistence(timeout: 15), String(app.debugDescription.prefix(4000)))
        capture("05-modrinth")
        tabs.buttons["Настройки"].tap()
        XCTAssertTrue(app.buttons["Обновить"].waitForExistence(timeout: 15))
        capture("06-settings")
        let editor = app.buttons["open-hud-editor"]
        for _ in 0..<5 {
            if editor.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(editor.isHittable)
        editor.tap()
        XCTAssertTrue(app.buttons["Изменить"].waitForExistence(timeout: 15))
        capture("07-editor")
        app.buttons["Изменить"].tap()
        XCTAssertTrue(app.buttons["Готово"].waitForExistence(timeout: 15))
        capture("08-layout")
        app.buttons["Готово"].tap()
        app.buttons["Сохранить"].tap()
    }
}
