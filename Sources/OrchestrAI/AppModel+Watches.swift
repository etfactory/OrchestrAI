import Foundation
import OrchestrAICore

/// 정한 간격으로 페이지를 읽고, 기다리던 변화가 있으면 알린다.
extension AppModel {
    /// 추가했으면 true.
    func addWatch(address: String, name: String, condition: String, interval: Int) -> Bool {
        do {
            let watch = try PageWatch(address: address, name: name, condition: condition, interval: interval)
            commit(library.adding(watch))
            checkWatch(watch)
            // 알림을 거부해도 승인함에서 볼 수 있다.
            Task { _ = await mayNotify() }
            return true
        } catch PluginError.badAddress {
            notice = "https로 시작하는 공개 웹사이트 주소만 쓸 수 있습니다. 브라우저의 주소를 그대로 붙여 넣어 주세요."
        } catch {
            notice = error.localizedDescription
        }
        return false
    }

    func removeWatch(_ id: UUID) { commit(library.removingWatch(id)) }

    func changeWatch(_ id: UUID, interval: Int? = nil, isOn: Bool? = nil) {
        commit(library.changingWatch(id, interval: interval, isOn: isOn))
    }

    func seeWatchAlert(_ id: UUID) { commit(library.seeingAlert(of: id)) }

    func checkDueWatches() { library.dueWatches(at: .now).forEach(checkWatch) }

    func checkWatch(_ watch: PageWatch) {
        guard !checkingWatches.contains(watch.id) else { return }
        checkingWatches.insert(watch.id)
        readPageInTurn { [self] in
            let current = library.watches.first { $0.id == watch.id && $0.isOn }
            let result = if let current { await readTwiceIfNew(current) } else { nil as Result<String, InstalledPlugin.Failure>? }
            checkingWatches.remove(watch.id)
            guard let result else { return }
            commit(library.recordingPage(result, for: watch.id, now: .now))
            judgeWatches()
        }
    }

    /// 덜 불러온 화면이나 잠깐 달라진 화면을 변화로 여기지 않도록, 바뀌었으면 한 번 더 읽는다.
    private func readTwiceIfNew(_ watch: PageWatch) async -> Result<String, InstalledPlugin.Failure> {
        let first = await readText(watch.manifest)
        guard case .success(let text) = first, watch.isNews(text) else { return first }
        return await readText(watch.manifest)
    }

    private func readText(_ manifest: PluginManifest) async -> Result<String, InstalledPlugin.Failure> {
        do {
            return .success(manifest.watchedText(in: try await Self.read(manifest)))
        } catch {
            return .failure(Self.pageFailure(error))
        }
    }

    /// 바뀐 페이지가 있을 때만 모델을 쓴다. 모델이 바쁘면 1분 뒤에 다시 시도한다.
    func judgeWatches() {
        guard !isModelBusy, !MacConditions.now.isStrained, !library.watchesToJudge(at: .now).isEmpty else { return }
        watchStatus = "바뀐 페이지를 살펴보는 중…"
        watchTask = Task {
            let judge = PageJudge(model: engine)
            for id in library.watchesToJudge(at: .now).map(\.id) where !Task.isCancelled {
                await judgeWatch(id, with: judge)
            }
            watchTask = nil
            watchStatus = nil
        }
    }

    private func judgeWatch(_ id: UUID, with judge: PageJudge) async {
        // 기다리는 동안 끄거나 지웠을 수 있다.
        guard let watch = library.watchesToJudge(at: .now).first(where: { $0.id == id }), let change = watch.change else { return }
        do {
            let verdict = try await judge.judge(change, for: watch)
            guard !Task.isCancelled else { return }
            commit(library.settling(change, as: verdict, for: id, now: .now))
            guard case .match = verdict, let updated = library.watches.first(where: { $0.id == id && $0.isOn }),
                let announcement = Announcement(watch: updated)
            else { return }
            await notify(announcement, id: "watch-\(id)")
        } catch {
            // 멈춘 것은 실패가 아니다. 바뀐 내용은 그대로 남아 다음에 다시 본다.
            guard !Task.isCancelled else { return }
            commit(library.failingToJudge(id, reason: error.localizedDescription, now: .now))
        }
    }
}
