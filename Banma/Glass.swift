import SwiftUI

/// 毛玻璃效果：液态玻璃暂时拿掉（GitHub 的 macOS 26 机器排不上队，先用磨砂材质顶着，
/// 以后再把 glassEffect 加回来）。接口不变，所有调用的地方不用改。
/// 有颜色的用纯色，没颜色的用磨砂材质，保证字看得清。
extension View {
    @ViewBuilder
    func banmaGlass(tint: Color? = nil, interactive: Bool = false, cornerRadius: CGFloat = 18) -> some View {
        if let tint = tint {
            self.background(tint, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

/// 暖色背景：给毛玻璃一个透的东西看（淡淡的奶油 + 蜜桃渐变 + 两团柔光）。
struct BanmaBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.97, blue: 0.90), Color(red: 1.0, green: 0.92, blue: 0.82)],
                startPoint: .top, endPoint: .bottom
            )
            Circle()
                .fill(Color.orange.opacity(0.18))
                .frame(width: 280, height: 280)
                .blur(radius: 40)
                .offset(x: -120, y: -260)
            Circle()
                .fill(Color.yellow.opacity(0.20))
                .frame(width: 240, height: 240)
                .blur(radius: 40)
                .offset(x: 130, y: 200)
        }
        .ignoresSafeArea()
    }
}
