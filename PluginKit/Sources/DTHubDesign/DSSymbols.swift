import AppKit
import SwiftUI

/// The symbol of every button that calls the language model. `text.bubble.badge.sparkles.fill` arrives with macOS 27;
/// before it, the same idea is drawn: the filled text bubble with a sparkle cut into its top corner. The size and the
/// colour follow the font and the foreground style around it, as for any symbol.
public struct DSLLMSymbol: View {
  public static let name = "text.bubble.badge.sparkles.fill"
  private static let isAvailable = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil

  public init() {}

  public var body: some View {
    if Self.isAvailable {
      Image(systemName: Self.name)
    } else {
      Image(systemName: "text.bubble.fill")
        .mask {
          Rectangle().padding(-8)
            .overlay {
              GeometryReader { proxy in
                Circle()
                  .frame(width: proxy.size.height * 0.85, height: proxy.size.height * 0.85)
                  .position(x: proxy.size.width * 0.92, y: proxy.size.height * 0.12)
                  .blendMode(.destinationOut)
              }
            }
            .compositingGroup()
        }
        .overlay {
          GeometryReader { proxy in
            Image(systemName: "sparkles")
              .resizable()
              .scaledToFit()
              .frame(width: proxy.size.height * 0.7, height: proxy.size.height * 0.7)
              .position(x: proxy.size.width * 0.95, y: proxy.size.height * 0.1)
          }
        }
        .accessibilityHidden(true)
    }
  }
}

/// A button that is its symbol alone, with no glass behind it: the name is the tooltip and the accessibility label.
public struct DSIconButton<Icon: View>: View {
  let title: String
  let tint: Color?
  let action: () -> Void
  let icon: Icon
  @Environment(\.isEnabled) private var isEnabled

  /// `help` replaces the tooltip when there is more to say than the name (why it is disabled, say).
  private let help: String?

  public init(
    _ title: String, tint: Color? = nil, help: String? = nil, action: @escaping () -> Void,
    @ViewBuilder icon: () -> Icon
  ) {
    self.title = title
    self.tint = tint
    self.help = help
    self.action = action
    self.icon = icon()
  }

  public var body: some View {
    Button(action: action) {
      icon
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(tint ?? Color.primary)
        .frame(minWidth: 30, minHeight: 30)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .opacity(isEnabled ? 1 : 0.4)
    .help(help ?? title)
    .accessibilityLabel(title)
  }
}

extension DSIconButton where Icon == Image {
  public init(
    _ title: String, systemImage: String, tint: Color? = nil, help: String? = nil, action: @escaping () -> Void
  ) {
    self.init(title, tint: tint, help: help, action: action) { Image(systemName: systemImage) }
  }
}

/// Buttons that belong together in one glass pill (put `DSIconButton`s inside).
public struct DSButtonPill<Content: View>: View {
  let content: Content

  public init(@ViewBuilder content: () -> Content) { self.content = content() }

  public var body: some View {
    HStack(spacing: 6) { content }
      .padding(.horizontal, 10)
      .frame(height: DS.pillHeight)
      .dsGlass(Capsule(style: .continuous))
      .fixedSize()
  }
}
