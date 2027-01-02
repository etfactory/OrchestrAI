import OrchestrAICore
import SwiftUI

/// 읍면동까지 검색해서 날씨 지역을 고른다.
struct RegionPicker: View {
    private static let maxResults = 20
    private static let list = RegionList(
        text: Bundle.main.url(forResource: "Regions", withExtension: "tsv")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")

    let region: Region?
    let choose: (Region?) -> Void
    @State private var query = ""

    var body: some View {
        let results = Self.list.search(query, limit: Self.maxResults)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("날씨 지역")
                Spacer()
                Text(region?.name ?? "고르지 않음").foregroundStyle(.secondary)
                if region != nil { Button("받지 않기") { choose(nil) } }
            }
            TextField("지역 검색", text: $query, prompt: Text("시, 군, 구나 읍, 면, 동 이름으로 검색. 예: 강남구 역삼동"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { results.first.map(pick) }
            if query.nonBlank != nil {
                if results.isEmpty {
                    Text("찾지 못했습니다. 행정동 이름이나 시, 군, 구 이름으로 검색해 보세요.").font(.caption).foregroundStyle(.secondary)
                }
                if results.count == Self.maxResults {
                    Text("결과가 많아 \(Self.maxResults)곳만 보여 줍니다. 시 이름을 함께 적어 보세요.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(results, id: \.self) { region in
                    Button { pick(region) } label: {
                        Text(region.name).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .buttonStyle(HitAreaButtonStyle(minSize: 0))
                }
            }
        }
    }

    private func pick(_ region: Region) {
        choose(region)
        query = ""
    }
}
