import HubCore
import HubKit
import SwiftUI

/// The words for the Control tab: where an image came from, what changed, what went wrong.
enum ControlText {
  static func error(_ error: ControlError) -> String {
    switch error {
    case .unreadable(let name): String(format: String(localized: "control.error.unreadable"), name)
    case .cannotSave(let detail): String(format: String(localized: "control.error.cannotSave"), detail)
    case .localEditOpen: String(localized: "control.notice.localEditOpen")
    case .localEditChanged: String(localized: "control.error.localEditChanged")
    }
  }

  static func source(_ source: ReferenceImage.Source, plugins: PluginRegistry? = nil) -> String {
    switch source {
    case .file: String(localized: "control.source.file")
    case .result: String(localized: "control.source.result")
    case .pasteboard: String(localized: "control.source.pasteboard")
    case .color: String(localized: "control.source.color")
    case .plugin(let id):
      String(format: String(localized: "control.source.plugin"), plugins?.entries.first { $0.id == id }?.name ?? id)
    }
  }

  static func notice(_ notice: ControlNotice) -> String {
    switch notice {
    case .removed(let name): String(format: String(localized: "control.notice.removed"), name)
    case .replaced(let name): String(format: String(localized: "control.notice.replaced"), name)
    case .cleared: String(localized: "control.notice.cleared")
    case .missingAtLaunch(let name): String(format: String(localized: "control.notice.missing"), name)
    case .maskMissingAtLaunch: String(localized: "control.notice.maskMissing")
    case .paintMissingAtLaunch: String(localized: "control.notice.paintMissing")
    case .localEditOpen: String(localized: "control.notice.localEditOpen")
    }
  }

  static func warning(_ warning: ControlWarning) -> String {
    switch warning {
    case .strongCrop(let percent): String(format: String(localized: "control.warning.crop"), percent)
    case .manyReferences(let count): String(format: String(localized: "control.warning.many"), count)
    case .moodboardIgnored: String(localized: "control.warning.ignored")
    }
  }
}
