import Foundation

struct CommitGraphLayout {
    private struct Lane {
        let hash: String
        let color: Int
    }

    private var lanes: [Lane?] = []
    private var nextColor = 0

    mutating func row(for hash: String, parents: [String]) -> CommitGraphRow {
        let existingLane = lanes.firstIndex { $0?.hash == hash }
        let lane: Int
        if let existingLane {
            lane = existingLane
        } else {
            lane = lanes.firstIndex(where: { $0 == nil }) ?? lanes.count
            let tip = Lane(hash: hash, color: nextColor)
            nextColor += 1
            if lane == lanes.count { lanes.append(tip) }
            else { lanes[lane] = tip }
        }

        let before = lanes
        let color = before[lane]!.color
        let incoming = before.enumerated().compactMap { index, active -> CommitGraphEdge? in
            guard let active, index != lane || existingLane != nil else { return nil }
            return CommitGraphEdge(from: index, to: index, color: active.color)
        }

        lanes[lane] = nil
        var outgoing = before.enumerated().compactMap { index, active -> CommitGraphEdge? in
            guard let active, index != lane else { return nil }
            return CommitGraphEdge(from: index, to: index, color: active.color)
        }
        for (number, parent) in parents.enumerated() {
            let destination: Int
            let parentColor: Int
            if let existing = lanes.firstIndex(where: { $0?.hash == parent }) {
                destination = existing
                parentColor = lanes[existing]!.color
            } else {
                destination = number == 0 && lanes[lane] == nil
                    ? lane : (lanes.firstIndex(where: { $0 == nil }) ?? lanes.count)
                parentColor = number == 0 ? color : nextColor
                if number > 0 { nextColor += 1 }
                let continuation = Lane(hash: parent, color: parentColor)
                if destination == lanes.count { lanes.append(continuation) }
                else { lanes[destination] = continuation }
            }
            outgoing.append(CommitGraphEdge(from: lane, to: destination, color: parentColor))
        }
        let width = max(before.count, lanes.count)
        while lanes.last == nil { lanes.removeLast() }
        return CommitGraphRow(lane: lane, color: color, width: width,
                              incoming: incoming, outgoing: outgoing)
    }
}
