// 한국어·영어. 두 문장을 나란히 적어 두고 고른 말로 보여준다
import SwiftUI

final class Lang: ObservableObject {
    static let shared = Lang()
    /// 한국어만 있던 때부터 쓰던 사람은 한국어 그대로. "" = 맥 설정을 따름, "ko", "en"
    @Published var pick = UserDefaults.standard.string(forKey: "lang") ?? (UserDefaults.standard.string(forKey: "token") != nil ? "ko" : "") { didSet { UserDefaults.standard.set(pick, forKey: "lang"); Presenter.shared.sendInfo() } }
    var english: Bool { pick.isEmpty ? !(Locale.preferredLanguages.first ?? "ko").hasPrefix("ko") : pick == "en" }
}
func L(_ ko: String, _ en: String) -> String { Lang.shared.english ? en : ko }
