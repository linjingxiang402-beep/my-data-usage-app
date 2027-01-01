import AppIntents
import SwiftUI

extension IslandContent {
    var color: Color { isLow ? Color(hex: 0xFF7A59) : Color(hex: 0x5CE1E6) }
}

/// 灵动岛收起来时左边的小圆环，中间是一滴水。
struct IslandRing: View {
    let content: IslandContent
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            Circle()
                .stroke(content.color.opacity(0.28), lineWidth: size * 0.13)
            Circle()
                .trim(from: 0, to: content.fraction)
                .stroke(content.color, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "drop.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(content.color)
        }
        .padding(size * 0.07)
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("剩余")
        .accessibilityValue("\(Int((content.fraction * 100).rounded()))%")
    }
}

struct IslandAmount: View {
    let content: IslandContent
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(content.number)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(content.unit)
                .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }
}

/// 还剩多少的横条。
struct IslandBar: View {
    let content: IslandContent

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                if content.fraction > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: [content.color, .white], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, space.size.width * content.fraction))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct IslandRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 13, weight: .medium)).opacity(0.85)
            Text(value).font(.system(size: 14, weight: .bold))
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

struct IslandRows: View {
    let content: IslandContent

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            IslandRow(title: "今天用了", value: content.today)
            IslandRow(title: "每天可用", value: content.perDay)
        }
    }
}

/// 最下面一行：几点的数据、几天后重置、刷新。
struct IslandFooter: View {
    let content: IslandContent

    var body: some View {
        HStack(spacing: 8) {
            Text("\(content.freshness) · \(content.daysUntilReset) 天后重置")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(0.85)
            Spacer(minLength: 0)
            Button(intent: RefreshUsageIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 44, height: 28)
                    .background(.white.opacity(0.2), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("刷新")
        }
    }
}

/// 锁屏上的那一条，背景是和主页一样的海。
struct IslandLockView: View {
    let content: IslandContent

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(content.title) · 共 \(content.total)")
                        .font(.system(size: 13, weight: .semibold))
                    IslandAmount(content: content, size: 38)
                }
                Spacer(minLength: 8)
                IslandRows(content: content)
                    .padding(.bottom, 6)
            }
            IslandBar(content: content)
            IslandFooter(content: content)
        }
        .foregroundStyle(.white)
        .shadow(color: Color(hex: 0x03204A, opacity: 0.75), radius: 4, y: 1)
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 12)
        // 海面放得很高，字都在水下，白天也看得清。
        .background { SeaPicture(name: content.pictureName, seaLevel: 0.1) }
    }
}
