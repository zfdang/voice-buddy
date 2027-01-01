import SwiftUI

struct ReleaseHistoryView: View {
    let installed: String
    let target: String
    let preferencesStore: PreferencesStore
    @State private var releases: [UpdateRelease]?

    private var changelog: URL {
        guard UpdateRelease.valid(installed), UpdateRelease.valid(target) else {
            return UpdateRelease.repository.appending(path: "releases")
        }
        return UpdateRelease.repository.appending(path: "compare/v\(installed)...v\(target)")
    }

    var body: some View {
        let label = preferencesStore.label
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(label("What's new", "版本更新记录")).bold()
                Spacer()
                Link(label("All changes ↗", "查看全部改动 ↗"), destination: changelog)
            }
            if let releases {
                if releases.first?.version != target {
                    Text(label("Some notes are unavailable. See all changes on GitHub.",
                               "部分更新说明暂时不可用，可在 GitHub 查看全部改动。"))
                        .foregroundStyle(.secondary)
                }
                ForEach(releases) { release in
                    Divider()
                    HStack {
                        Link("v\(release.version) ↗", destination: UpdateRelease.repository
                            .appending(path: "releases/tag/v\(release.version)"))
                        Text(verbatim: release.date).font(.caption).foregroundStyle(.secondary)
                    }
                    let formatNotes: ([String]) -> String = { items in
                        items.count > 1 ? items.map { "• " + $0 }.joined(separator: "\n") : items.joined()
                    }
                    let notes = label(formatNotes(release.en), formatNotes(release.zh))
                    Text(verbatim: notes.isEmpty ? label("See release details above.", "点击版本号查看发布详情。") : notes)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(3)
                }
            } else {
                ProgressView(label("Loading changes…", "正在加载更新记录…")).controlSize(.small)
            }
        }
        .task {
            releases = (try? await UpdateRelease.load(installed: installed, target: target)) ?? []
        }
    }
}
