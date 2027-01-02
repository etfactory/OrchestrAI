import Foundation
import OrchestrAICore

/// 디스크와 메모리를 살펴보고, 나빠지면 알린다. 파일이나 앱은 건드리지 않는다.
extension AppModel {
    private static let healthID = "health"

    func setHealthAlerts(_ isOn: Bool) async {
        alerts.watchesMac = isOn ? await mayNotify() : false
    }

    func checkHealth() async {
        let status = MacStatus.current
        if status != macStatus { macStatus = status }
        guard alerts.watchesMac else { return }
        // 모델을 쓰는 동안에는 OrchestrAI 때문에 메모리가 부족할 수 있다.
        let judged = MacStatus(disks: status.disks, isMemoryShort: status.isMemoryShort && !isModelBusy)
        let (history, warnings) = alerts.healthHistory.observing(judged, now: .now)
        alerts.healthHistory = history
        if let announcement = Announcement(health: warnings) { await notify(announcement, id: Self.healthID) }
    }
}

extension MacStatus {
    /// 설치용 디스크 이미지 같은 작은 디스크는 가득 차 있는 것이 정상이다.
    private static let minDiskSize = 30_000_000_000
    private static let normalPressure: Int32 = 1

    static var current: MacStatus {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        let disks = volumes.compactMap { volume -> DiskStatus? in
            guard let values = try? volume.resourceValues(forKeys: keys), values.volumeIsLocal == true,
                values.volumeIsReadOnly != true, let total = values.volumeTotalCapacity, total >= minDiskSize
            else { return nil }
            // macOS가 필요할 때 비울 수 있는 공간까지 센다. 외장 디스크에서는 0일 수 있어 큰 쪽을 쓴다.
            let free = max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0))
            return DiskStatus(
                path: volume.path, name: values.volumeName ?? volume.lastPathComponent, free: free, total: Int64(total))
        }
        var pressure = normalPressure
        var size = MemoryLayout<Int32>.size
        // 읽지 못하면 처음 값인 정상으로 본다.
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0)
        return MacStatus(disks: disks, isMemoryShort: pressure > normalPressure)
    }
}
