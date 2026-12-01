import HubKit
import SwiftUI

/// Width and height in multiples of 64, aspect ratios, swap, ratio lock (spec §6).
struct DimensionsCard: View {
  @Bindable var controller: GenerationController

  var body: some View {
    DSCollapsibleCard(
      String(localized: "card.dimensions"), systemImage: "aspectratio",
      isExpanded: controller.cards.binding("dimensions")
    ) {
      VStack(spacing: DS.rowGap) {
        CardRow(label: String(localized: "card.dimensions.width"), fields: [.width]) {
          IntField(
            label: String(localized: "card.dimensions.width"),
            value: Binding(
              get: { controller.parameters.width },
              set: { controller.parameters.setWidth($0, keepingRatio: controller.lockedRatio) }),
            range: GenerationParameters.sizeRange.lowerBound...controller.parameters.sizeLimit, step: 64,
            commit: { GenerationParameters.snap(Double($0), limit: controller.parameters.sizeLimit) })
        }
        CardRow(label: String(localized: "card.dimensions.height"), fields: [.height]) {
          IntField(
            label: String(localized: "card.dimensions.height"),
            value: Binding(
              get: { controller.parameters.height },
              set: { controller.parameters.setHeight($0, keepingRatio: controller.lockedRatio) }),
            range: GenerationParameters.sizeRange.lowerBound...controller.parameters.sizeLimit, step: 64,
            commit: { GenerationParameters.snap(Double($0), limit: controller.parameters.sizeLimit) })
        }
        HStack(spacing: DS.controlGap) {
          Menu {
            ForEach(AspectRatio.presets, id: \.self) { ratio in
              Button {
                controller.apply(ratio)
              } label: {
                Text(verbatim: ratio.label)
              }
            }
          } label: {
            DSMenuLabel(String(localized: "card.dimensions.presets"), systemImage: "rectangle.ratio.4.to.3")
          }
          .dsMenuPill()
          Button {
            controller.swapDimensions()
          } label: {
            Image(systemName: "rectangle.portrait.rotate")
          }
          .buttonStyle(DSGlassCircleButtonStyle())
          .help(String(localized: "card.dimensions.swap"))
          .accessibilityLabel(String(localized: "card.dimensions.swap"))
          Button {
            controller.lockRatio.toggle()
          } label: {
            Image(systemName: "lock.rectangle")
              .foregroundStyle(controller.lockRatio ? Color.black.opacity(0.88) : Color.primary)
              .frame(width: DS.glassButtonSize, height: DS.glassButtonSize)
              .background(Circle().fill(controller.lockRatio ? DS.accent : Color.clear))
          }
          .buttonStyle(DSGlassCircleButtonStyle())
          .help(String(localized: "card.dimensions.lockRatio"))
          .accessibilityLabel(String(localized: "card.dimensions.lockRatio"))
          .accessibilityAddTraits(controller.lockRatio ? .isSelected : [])
          Spacer(minLength: 0)
        }
      }
    }
  }
}
