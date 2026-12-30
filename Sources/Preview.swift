import SwiftUI

@MainActor struct DialPreview: View {
    @ObservedObject var model: Controller
    private var bank: ThreadBank { model.bank }
    private let lilac = Color(rgb: 0xc3adff)
    private let muted = Color(rgb: 0xc2bfce)

    private func neighbor(_ step: Int) -> some View {
        let left = step < 0
        let target = bank.offset(step)
        let name = left ? "Previous thread preview" : "Next thread preview"
        return Button {
            model.key(left ? "threaddial.previous" : "threaddial.next")
        } label: {
            HStack(spacing: 6) {
                if left { Image(systemName: "arrow.left").foregroundStyle(lilac) }
                Text(target?.title ?? "—").lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
                if !left { Image(systemName: "arrow.right").foregroundStyle(lilac) }
            }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(muted)
                .frame(maxWidth: .infinity).frame(height: 27).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(name).accessibilityValue(target?.title ?? "None")
            .help(target?.title ?? name).disabled(bank.ordered.count < 2)
    }

    @ViewBuilder private var openButton: some View {
        if bank.browsing {
            Button {
                model.key("threaddial.map")
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "dial.medium.fill").font(.system(size: 15))
                    Text("Press dial to open")
                }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(rgb: 0x211632))
                    .padding(.horizontal, 13).frame(height: 36)
                    .background(lilac, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Open preview")
        } else {
            HStack(spacing: 6) {
                Image(systemName: "dial.medium").font(.system(size: 16))
                Text("Turn to preview")
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(lilac)
        }
    }

    var body: some View {
        let target = bank.offset(0)
        let current = target != nil && target?.id == bank.selected
        let title = target?.title ?? "No open threads"
        let caption = bank.browsing ? "DIAL PREVIEW" : (current ? "CURRENT THREAD" : "ON THIS PAGE")
        let active = bank.browsing
        let statusColor =
            target?.phase == .working ? Color(rgb: 0x79bbff) : Color(rgb: target?.phase.light.color ?? 0x9695a8)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(caption).font(.system(size: 10.5, weight: .bold)).tracking(0.75).foregroundStyle(lilac)
                if let target {
                    HStack(spacing: 5) {
                        Image(systemName: "folder").font(.system(size: 11))
                        Text(target.project).lineLimit(1).layoutPriority(1)
                        if !target.branch.isEmpty {
                            Image(systemName: "arrow.triangle.branch").font(.system(size: 11)).padding(.leading, 4)
                            Text(target.branch).lineLimit(1).truncationMode(.middle)
                        }
                    }.foregroundStyle(muted).font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 2)
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 7, height: 7)
                        Text(target.phase.rawValue).font(.system(size: 12, weight: .semibold)).foregroundStyle(
                            statusColor)
                    }.fixedSize()
                } else {
                    Spacer()
                }
            }.frame(height: 18)
            HStack(spacing: 12) {
                Text(title).font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.73).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).help(title)
                if target != nil { openButton.fixedSize() }
            }.frame(height: 60)
            Divider().overlay(.white.opacity(0.09))
            HStack(spacing: 12) {
                neighbor(-1)
                Text("\((bank.focusIndex ?? -1)+1) of \(bank.ordered.count)")
                    .font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white).fixedSize()
                neighbor(1)
            }.padding(.top, 5)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 7)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color(rgb: active ? 0x34294d : 0x25232f))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(
                lilac.opacity(active ? 0.8 : 0.23), lineWidth: active ? 1.5 : 1))
    }
}
