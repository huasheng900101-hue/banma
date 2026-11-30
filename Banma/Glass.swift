import SwiftUI

/// 液态玻璃：iOS 26/27 用系统原生的 glassEffect，老系统用磨砂材质或纯色兜底。
/// 玻璃要放在最后加（先排好字和内边距，再套玻璃）。
extension View {
    @ViewBuilder
    func banmaGlass(tint: Color? = nil, interactive: Bool = false, cornerRadius: CGFloat = 18) -> some View {
        if #available(iOS 26.0, *) {
            if let tint = tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: RoundedRectangle(cornerRadius: cornerRadius))
                } else {
                    self.glassEffect(.regular.tint(tint), in: RoundedRectangle(cornerRadius: cornerRadius))
                }
            } else if interactive {
                self.glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius))
            }
        } else if let tint = tint {
            // 老系统：有颜色的直接用纯色，保证字看得清
            self.background(tint, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            // 老系统：没颜色的用磨砂材质
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

/// 暖色背景：给玻璃一个透的东西看（淡淡的奶油 + 蜜桃渐变 + 两团柔光）。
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
