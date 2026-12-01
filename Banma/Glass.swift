import SwiftUI

/// 液态玻璃效果：iOS 26+ 用系统 glassEffect，低版本用磨砂材质兜底。
/// 玻璃上有颜色的地方用 tint 透出底色，没颜色的用透明玻璃。
extension View {
    @ViewBuilder
    func banmaGlass(tint: Color? = nil, interactive: Bool = false, cornerRadius: CGFloat = 18) -> some View {
        if #available(iOS 26, *) {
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
            self.background(tint, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    /// 只在 iPad 上才加的修饰：iPhone 上原样返回，iPad 的播放页用它铺全屏。
    @ViewBuilder
    func ifPad(_ transform: (Self) -> some View) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            transform(self)
        } else {
            self
        }
    }
}

/// 暖色背景：给毛玻璃一个透的东西看（淡淡的奶油 + 蜜桃渐变 + 两团柔光）。
/// 深色模式下换成深底，免得晚上刺眼。
struct BanmaBackground: View {
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.11, green: 0.10, blue: 0.13), Color(red: 0.16, green: 0.13, blue: 0.17)]
                    : [Color(red: 1.0, green: 0.97, blue: 0.90), Color(red: 1.0, green: 0.92, blue: 0.82)],
                startPoint: .top, endPoint: .bottom
            )
            Circle()
                .fill(Color.orange.opacity(colorScheme == .dark ? 0.10 : 0.18))
                .frame(width: 280, height: 280)
                .blur(radius: 40)
                .offset(x: -120, y: -260)
            Circle()
                .fill(Color.yellow.opacity(colorScheme == .dark ? 0.08 : 0.20))
                .frame(width: 240, height: 240)
                .blur(radius: 40)
                .offset(x: 130, y: 200)
        }
        .ignoresSafeArea()
    }
}
