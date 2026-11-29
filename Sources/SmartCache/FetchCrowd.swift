import Foundation

final class FetchCrowd: @unchecked Sendable{
    private let lock = NSLock()
    private var waiting = 0

    func join() -> FetchTicket{
        lock.lock()
        waiting += 1
        lock.unlock()
        return FetchTicket(crowd: self)
    }

    func leave() -> Bool{
        lock.lock()
        waiting -= 1
        let deserted = waiting < 1
        lock.unlock()
        return deserted
    }
}

final class FetchTicket: @unchecked Sendable{
    private let crowd: FetchCrowd
    private let lock = NSLock()
    private var released = false

    init(crowd: FetchCrowd){
        self.crowd = crowd
    }

    @discardableResult
    func release() -> Bool{
        lock.lock()
        let first = !released
        released = true
        lock.unlock()

        guard first else{
            return false
        }
        return crowd.leave()
    }
}
