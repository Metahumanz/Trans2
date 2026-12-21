import SwiftUI
import TransCore

/// Left rail: the task queue only. Task settings live in the main workspace;
/// this rail never opens a settings sheet.
struct TaskSidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.workbenchLayoutMode) private var layoutMode
    @State private var isClearConfirmationPresented = false

    private var isLocked: Bool { model.isRunning || model.isScanningMedia }

    var body: some View {
        VStack(spacing: 0) {
            queueHeader

            if model.inputFiles.isEmpty {
                emptyQueue
            } else {
                queueList
            }

            if !model.inputFiles.isEmpty {
                dropHint
            }
            Divider()
            queueFooter
        }
        .frame(width: layoutMode.queueWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.tr("queue.title")))
        .confirmationDialog(
            L.tr("alert.clear_queue_title"),
            isPresented: $isClearConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(L.tr("button.clear_list_confirm"), role: .destructive) {
                model.clearInputFiles()
            }
            Button(L.tr("button.cancel"), role: .cancel) {}
        } message: {
            Text(L.tr("alert.clear_queue_message", model.inputFiles.count))
        }
    }

    private var queueHeader: some View {
        HStack(spacing: 8) {
            Text(L.tr("queue.title"))
                .font(.system(size: UITypographyScale.scaled(13), weight: .semibold))
            Spacer()
            Text(L.tr("label.file_count", model.inputFiles.count))
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.inputFiles.isEmpty {
                Button {
                    model.chooseInputFiles()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .disabled(isLocked)
                .help(L.tr("button.add_media"))
                .accessibilityLabel(Text(L.tr("button.add_media")))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    private var emptyQueue: some View {
        VStack(spacing: 5) {
            Image(systemName: "tray")
                .font(.system(size: UITypographyScale.scaled(24)))
                .foregroundStyle(.tertiary)
            Text(L.tr("queue.empty.title"))
                .font(.system(size: UITypographyScale.scaled(13)))
            Text(L.tr("queue.empty.detail"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var queueList: some View {
        List(model.inputFiles, id: \.path) { url in
            queueRow(url)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(maxHeight: .infinity)
    }

    private func queueRow(_ url: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: iconForExtension(url.pathExtension))
                .font(.system(size: UITypographyScale.scaled(14)))
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .font(.system(size: UITypographyScale.scaled(13)))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(url.deletingLastPathComponent().path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 0)

            if let state = model.queueState(for: url) {
                queueStateBadge(state)
            }

            if !isLocked {
                Button {
                    model.removeInputFile(url)
                } label: {
                    Image(systemName: "xmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L.tr("button.remove"))
                .accessibilityValue(Text(url.lastPathComponent))
            }
        }
        .padding(.vertical, 7)
        .help(url.path)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(url.lastPathComponent), \(url.deletingLastPathComponent().path)"))
    }

    @ViewBuilder
    private func queueStateBadge(_ state: AppModel.QueueFileState) -> some View {
        switch state {
        case .working:
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel(Text(L.tr("queue.state.working")))
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemGreen))
                .accessibilityLabel(Text(L.tr("queue.state.done")))
        case .noSpeech:
            Image(systemName: "waveform.badge.exclamationmark")
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemOrange))
                .accessibilityLabel(Text(L.tr("result.no_speech.badge")))
        case .failed:
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemRed))
                .accessibilityLabel(Text(L.tr("queue.state.failed")))
        }
    }

    private var dropHint: some View {
        Button {
            model.chooseInputFiles()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "plus.circle")
                    .font(.system(size: UITypographyScale.scaled(14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.tr("workbench.drop.title"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(L.tr("workbench.drop.detail"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                    .foregroundStyle(Color(nsColor: .separatorColor))
            )
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private var queueFooter: some View {
        HStack(spacing: 8) {
            if isLocked {
                Image(systemName: "lock")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(L.tr("queue.locked"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "lock.shield")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text(model.privacySummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button(L.tr("button.clear_list")) {
                isClearConfirmationPresented = true
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .disabled(model.inputFiles.isEmpty || model.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func iconForExtension(_ pathExtension: String) -> String {
        let ext = pathExtension.lowercased()
        if ext == "srt" { return "captions.bubble" }
        let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
        return videoExtensions.contains(ext) ? "film" : "music.note"
    }
}

/// Compact-width replacement for the queue rail: a horizontally scrollable
/// file strip that stays above the workbench and never hides file removal or
/// adding behind another sheet.
struct CompactQueueBar: View {
    @EnvironmentObject private var model: AppModel
    @State private var isClearConfirmationPresented = false

    private var isLocked: Bool { model.isRunning || model.isScanningMedia }

    var body: some View {
        HStack(spacing: 8) {
            Text(L.tr("queue.title"))
                .font(.system(size: UITypographyScale.scaled(12), weight: .semibold))
                .foregroundStyle(.secondary)
                .fixedSize()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if model.inputFiles.isEmpty {
                        Text(L.tr("queue.empty.title"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.inputFiles, id: \.path) { url in
                            compactFileChip(url)
                        }
                    }
                    if !model.inputFiles.isEmpty {
                        Button {
                            model.chooseInputFiles()
                        } label: {
                            Label(L.tr("button.add_media"), systemImage: "plus")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .disabled(isLocked)
                    }
                }
            }

            Spacer(minLength: 0)
            Text(L.tr("label.file_count", model.inputFiles.count))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
            Button {
                isClearConfirmationPresented = true
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(model.inputFiles.isEmpty || model.isBusy)
            .help(L.tr("button.clear_list"))
            .accessibilityLabel(Text(L.tr("button.clear_list")))
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.tr("queue.title")))
        .confirmationDialog(
            L.tr("alert.clear_queue_title"),
            isPresented: $isClearConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(L.tr("button.clear_list_confirm"), role: .destructive) {
                model.clearInputFiles()
            }
            Button(L.tr("button.cancel"), role: .cancel) {}
        } message: {
            Text(L.tr("alert.clear_queue_message", model.inputFiles.count))
        }
    }

    private func compactFileChip(_ url: URL) -> some View {
        HStack(spacing: 5) {
            Image(systemName: iconForExtension(url.pathExtension))
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(url.lastPathComponent)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 170, alignment: .leading)
            if let state = model.queueState(for: url) {
                compactStateBadge(state)
            }
            if !isLocked {
                Button {
                    model.removeInputFile(url)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(L.tr("button.remove")))
                .accessibilityValue(Text(url.lastPathComponent))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.055))
        )
        .help(url.path)
    }

    @ViewBuilder
    private func compactStateBadge(_ state: AppModel.QueueFileState) -> some View {
        switch state {
        case .working:
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel(Text(L.tr("queue.state.working")))
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(Color(nsColor: .systemGreen))
                .accessibilityLabel(Text(L.tr("queue.state.done")))
        case .noSpeech:
            Image(systemName: "waveform.badge.exclamationmark")
                .font(.caption2)
                .foregroundStyle(Color(nsColor: .systemOrange))
                .accessibilityLabel(Text(L.tr("result.no_speech.badge")))
        case .failed:
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.caption2)
                .foregroundStyle(Color(nsColor: .systemRed))
                .accessibilityLabel(Text(L.tr("queue.state.failed")))
        }
    }

    private func iconForExtension(_ pathExtension: String) -> String {
        let ext = pathExtension.lowercased()
        if ext == "srt" { return "captions.bubble" }
        let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
        return videoExtensions.contains(ext) ? "film" : "music.note"
    }
}
