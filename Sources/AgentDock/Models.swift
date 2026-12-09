import Foundation

enum SessionStatus: Equatable {
    case idle      // 会话已开，还没给任务
    case working   // 正在干活
    case waiting   // 等你确认 / 回复
    case done      // 本轮完成
}

struct ActivityEntry: Identifiable, Equatable {
    enum Kind { case prompt, tool, waiting, done }
    let id = UUID()
    let time: Date
    let kind: Kind
    let text: String
}

/// 主页「最近动态」里的一条：所有 agent 混在一起按时间排
struct FeedItem: Identifiable, Equatable {
    enum Kind { case started, edited, waiting, done }
    let id = UUID()
    let time: Date
    let agentName: String
    let project: String
    let kind: Kind
    let text: String
}

struct AgentSession: Identifiable, Equatable {
    let id: String
    var agentName = "Claude Code"
    var cwd: String
    var status: SessionStatus = .idle
    /// 你最近一次给它的任务（prompt 的第一行）
    var task: String?
    /// 它此刻在做什么，如「编辑 useSession.ts」
    var activity: String?
    /// 等你处理的事情
    var waitingMessage: String?
    /// 等你批准的具体命令 / 文件（弹窗里的代码块）
    var waitingCommand: String?
    /// hook 正挂着等 AgentDock 给出批准 / 拒绝
    var canDecide = false
    /// agent 通过 MCP 汇报的真实进度（第几步 / 共几步）
    var reportedDone: Int?
    var reportedTotal: Int?
    var editedFiles: Set<String> = []
    var toolCount = 0
    var turnStartedAt: Date?
    var statusSince = Date()
    var lastEventAt = Date()
    /// 会话所在终端 app 的 bundle id 或 TERM_PROGRAM
    var terminal: String?
    /// 最近的活动记录（最多 200 条）
    var history: [ActivityEntry] = []
    var startedAt = Date()

    mutating func log(_ kind: ActivityEntry.Kind, _ text: String) {
        history.append(ActivityEntry(time: Date(), kind: kind, text: text))
        if history.count > 200 { history.removeFirst(history.count - 200) }
    }

    var project: String {
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? cwd : name
    }
}
