// 앱 아이콘과 백호 그림을 PNG 로 만든다: make_art <폴더>
import SwiftUI
@main struct Art {
    @MainActor static func main() throws {
        func save<V: View>(_ v: V, _ name: String) throws {
            let b = NSBitmapImageRep(cgImage: ImageRenderer(content: v).cgImage!)
            try b.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
        }
        try save(AppIconArt(), "icon.png")
        try save(Tiger().frame(width: 512, height: 512), "tiger.png")
    }
}
