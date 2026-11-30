import SwiftUI

/// Confirms a sign-in that happened without the reader opening 签到, and says what it paid.
struct SignInRewardToast: View {
    let gain: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(.inkAttended)
                .foregroundStyle(Color.seekGreen)
                .accessibilityHidden(true)
            Text("签到成功")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.seekInk)
            Text(gain > 0 ? "+\(gain)" : gain.formatted())
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Color.seekGreen)
            Text("个鸡腿")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.seekTray, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.seekHairline, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("签到成功，获得 \(gain) 个鸡腿")
    }
}
