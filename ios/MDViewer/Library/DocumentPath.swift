import Foundation

enum DocumentPath {
    /// 앱을 업데이트·재설치하면 컨테이너 경로의 UUID가 바뀐다. 그 부분을 빼고 비교해야
    /// 같은 문서가 최근 목록에 두 번 들어가지 않는다.
    static func stableKey(_ path: String) -> String {
        path.replacingOccurrences(of: #"^(/private)?/.*/Containers/Data/Application/[0-9A-Fa-f-]{36}/"#,
                                  with: "app:/", options: .regularExpression)
    }
}
