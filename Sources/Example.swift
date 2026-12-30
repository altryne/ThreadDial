import SwiftUI

// A self-contained sample. It uses the same label checks as the live composer,
// with no reference to a real text field, thread, clipboard or key event.
enum Example: Equatable {
    case suggestion, draft, sent
    var button: String {
        switch self {
        case .suggestion: return "Accept suggestion"
        case .draft: return "Send sample"
        case .sent: return "Try again"
        }
    }
    mutating func advance() {
        switch self {
        case .suggestion:
            if ComposerAction.isSuggestion(
                "Use suggested prompt", enabled: true, hasText: false, question: false, approval: false)
            {
                self = .draft
            }
        case .draft:
            if ComposerAction.forButton("Submit message", question: false, enabled: true, hasText: true) == .send {
                self = .sent
            }
        case .sent: self = .suggestion
        }
    }
}

struct ExampleView: View {
    let state: Example
    var cursor: Double = 1
    private let gray = Color(rgb: 0xbebdd2)
    private let green = Color(rgb: 0x7ce7c1)
    private let lavender = Color(rgb: 0xc5aeff)
    private let phrase = "Can you walk me through the new onboarding flow?"
    private var title: String {
        switch state {
        case .suggestion: return "Accept a suggestion"
        case .draft: return "Review the draft"
        case .sent: return "Message sent"
        }
    }
    private var hint: String {
        switch state {
        case .suggestion: return "Press ✓ once when the Tab hint appears."
        case .draft: return "Edit it in T3 Code, or press ✓ again to send."
        case .sent: return "The second press sends your message."
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 18))
                Text("ThreadDial").font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Text("T3 Code  /  Demo").font(.system(size: 14, weight: .medium)).foregroundStyle(gray)
            }.foregroundStyle(green)
            Text(title).font(.system(size: 30, weight: .bold, design: .rounded)).tracking(-0.6).padding(.top, 14)
            Text(hint).font(.system(size: 18)).foregroundStyle(gray).padding(.top, 7)
            Group {
                if state == .sent {
                    VStack(alignment: .trailing, spacing: 10) {
                        Text(phrase).font(.system(size: 18)).foregroundStyle(.white)
                            .padding(.horizontal, 21).padding(.vertical, 16)
                            .background(Color(rgb: 0x463b63), in: RoundedRectangle(cornerRadius: 19))
                        Label("Sent", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(green).font(.system(size: 15, weight: .semibold))
                    }.frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 3) {
                            Text(phrase).font(.system(size: 18))
                                .foregroundStyle(state == .draft ? Color(rgb: 0x171721) : Color(rgb: 0x767682))
                                .fixedSize(horizontal: false, vertical: true)
                            if state == .suggestion {
                                Text("⇥ Tab").font(.system(size: 15, weight: .medium)).foregroundStyle(
                                    Color(rgb: 0x666675)
                                )
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(rgb: 0xd4d4dd)))
                                .padding(.leading, 4)
                            } else {
                                Capsule().fill(Color(rgb: 0x704aae)).frame(width: 2, height: 22).opacity(cursor)
                            }
                            Spacer(minLength: 0)
                        }
                        Spacer()
                        HStack(spacing: 18) {
                            Image(systemName: "paperclip")
                            Spacer()
                            Image(systemName: "mic")
                            Image(systemName: "arrow.up").foregroundStyle(.white).fontWeight(.bold)
                                .frame(width: 36, height: 36).background(
                                    Color(rgb: state == .draft ? 0x6a49b0 : 0x83839c), in: Circle())
                        }.foregroundStyle(Color(rgb: 0x747485)).font(.system(size: 18))
                    }.padding(21).background(Color(rgb: 0xfafafa), in: RoundedRectangle(cornerRadius: 19))
                        .overlay(
                            RoundedRectangle(cornerRadius: 19).stroke(
                                state == .draft ? lavender : Color.clear, lineWidth: 2))
                }
            }.frame(height: 137).padding(.top, 30)
        }.foregroundStyle(.white).frame(width: 569)
    }
}
