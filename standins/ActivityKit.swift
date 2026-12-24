// ActivityKit for iOS 16.0, which has none: Apple added it in 16.1. Live Activities stay off. Nothing is ever shown, and the lists and
// sequences are empty. The declarations are those of the framework's public interface, so the compiler gives them the same names.
//
// Sequences wait instead of ending, as they do on a phone where nothing happens: an app may start one again as soon as it ends.
import Combine
import Foundation

@usableFromInline func waitForever() async {
    let stream = AsyncStream<Never> { _ in }
    for await _ in stream {}
}

final public class ActivityAuthorizationInfo {
    public struct ActivityEnablementUpdates: AsyncSequence {
        public typealias Element = Bool
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> Bool? { await waitForever(); return nil }
            public typealias Element = Bool
        }
        public typealias AsyncIterator = Iterator
    }
    public struct FrequentPushEnablementUpdates: AsyncSequence {
        public typealias Element = Bool
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> Bool? { await waitForever(); return nil }
            public typealias Element = Bool
        }
        public typealias AsyncIterator = Iterator
    }
    final public var frequentPushesEnabled: Bool { false }
    final public var areActivitiesEnabled: Bool { false }
    final public let activityEnablementUpdates: ActivityEnablementUpdates
    final public let frequentPushEnablementUpdates: FrequentPushEnablementUpdates
    public init() { activityEnablementUpdates = .init(); frequentPushEnablementUpdates = .init() }
}

public protocol ActivityAttributes: Decodable, Encodable {
    associatedtype ContentState: Decodable, Encodable, Hashable
}

public struct ActivityContent<State> where State: Decodable, State: Encodable, State: Hashable {
    public let state: State
    public let staleDate: Date?
    public let relevanceScore: Double
    public init(state: State, staleDate: Date?, relevanceScore: Double = 0.0) {
        self.state = state; self.staleDate = staleDate; self.relevanceScore = relevanceScore
    }
}
extension ActivityContent: Sendable where State: Sendable {}
extension ActivityContent: CustomStringConvertible { public var description: String { "ActivityContent(\(state))" } }

// There is never one of these: request throws and the lists are empty.
public class Activity<Attributes>: Identifiable where Attributes: ActivityAttributes {
    public typealias ContentState = Attributes.ContentState
    public static func request(attributes: Attributes, contentState: Activity<Attributes>.ContentState, pushType: PushType? = nil) throws -> Activity<Attributes> {
        throw ActivityAuthorizationError.unsupported
    }
    public static func request(attributes: Attributes, content: ActivityContent<Activity<Attributes>.ContentState>, pushType: PushType? = nil) throws -> Activity<Attributes> {
        throw ActivityAuthorizationError.unsupported
    }
    public static var activities: [Activity<Attributes>] { [] }
    public static var activityUpdates: ActivityUpdates { ActivityUpdates() }
    final public let id: String
    public var activityState: ActivityState { .ended }
    public var activityStateUpdates: ActivityStateUpdates { ActivityStateUpdates() }
    public var contentState: Activity<Attributes>.ContentState { current.state }
    public var contentStateUpdates: ContentStateUpdates { ContentStateUpdates() }
    public var content: ActivityContent<Activity<Attributes>.ContentState> { current }
    public var contentUpdates: ContentUpdates { ContentUpdates() }
    public var pushToken: Data? { nil }
    public var pushTokenUpdates: PushTokenUpdates { PushTokenUpdates() }
    final public let attributes: Attributes
    public func update(using contentState: Activity<Attributes>.ContentState) async {}
    public func update(_ content: ActivityContent<Activity<Attributes>.ContentState>) async {}
    public func update(using contentState: Activity<Attributes>.ContentState, alertConfiguration: AlertConfiguration? = nil) async {}
    public func update(_ content: ActivityContent<Activity<Attributes>.ContentState>, alertConfiguration: AlertConfiguration? = nil) async {}
    public func end(using contentState: Activity<Attributes>.ContentState? = nil, dismissalPolicy: ActivityUIDismissalPolicy = .default) async {}
    public func end(_ content: ActivityContent<Activity<Attributes>.ContentState>?, dismissalPolicy: ActivityUIDismissalPolicy = .default) async {}
    public typealias ID = String

    private let current: ActivityContent<Attributes.ContentState>
    init(attributes: Attributes, content: ActivityContent<Attributes.ContentState>) { id = ""; self.attributes = attributes; current = content }
}

extension Activity {
    public struct ActivityUpdates: AsyncSequence {
        public typealias Element = Activity<Attributes>
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public func next() async -> ActivityUpdates.Element? { await waitForever(); return nil }
            public typealias Element = ActivityUpdates.Element
        }
        public typealias AsyncIterator = Iterator
    }
    public struct ActivityStateUpdates: AsyncSequence {
        public typealias Element = ActivityState
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public func next() async -> ActivityStateUpdates.Element? { await waitForever(); return nil }
            public typealias Element = ActivityStateUpdates.Element
        }
        public typealias AsyncIterator = Iterator
    }
    public struct ContentStateUpdates: AsyncSequence {
        public typealias Element = Activity<Attributes>.ContentState
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public func next() async -> ContentStateUpdates.Element? { await waitForever(); return nil }
            public typealias Element = ContentStateUpdates.Element
        }
        public typealias AsyncIterator = Iterator
    }
    public struct ContentUpdates: AsyncSequence {
        public typealias Element = ActivityContent<Activity<Attributes>.ContentState>
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public func next() async -> ContentUpdates.Element? { await waitForever(); return nil }
            public typealias Element = ContentUpdates.Element
        }
        public typealias AsyncIterator = Iterator
    }
    /// Encore makes one of these itself (shims/mobile/ActivityKitRequest.s): the one field has to be a publisher.
    public struct PushTokenUpdates: AsyncSequence {
        let publisher: AnyPublisher<Data, Never>
        init() { publisher = Empty(completeImmediately: false).eraseToAnyPublisher() }
        public typealias Element = Data
        public func makeAsyncIterator() -> Iterator { Iterator() }
        public struct Iterator: AsyncIteratorProtocol {
            public func next() async -> PushTokenUpdates.Element? { await waitForever(); return nil }
            public typealias Element = PushTokenUpdates.Element
        }
        public typealias AsyncIterator = Iterator
    }
}

public enum ActivityState: Sendable, Codable, Hashable { case active, ended, dismissed, stale }

public struct AlertConfiguration: Equatable {
    public var title: LocalizedStringResource
    public var body: LocalizedStringResource
    public var sound: AlertSound
    public init(title: LocalizedStringResource, body: LocalizedStringResource, sound: AlertSound) { self.title = title; self.body = body; self.sound = sound }
    public struct AlertSound: Equatable {
        let name: String?
        public static var `default`: AlertSound { AlertSound(name: nil) }
        public static func named(_ name: String) -> AlertSound { AlertSound(name: name) }
    }
}

public struct ActivityUIDismissalPolicy: Equatable {
    let date: Date?
    public static let `default` = ActivityUIDismissalPolicy(date: nil)
    public static let immediate = ActivityUIDismissalPolicy(date: .distantPast)
    public static func after(_ date: Date) -> ActivityUIDismissalPolicy { ActivityUIDismissalPolicy(date: date) }
}

public enum ActivityAuthorizationError: CustomNSError, LocalizedError {
    public static var errorDomain: String { "com.apple.ActivityKit.ActivityInput" }
    case attributesTooLarge, unsupported, denied, globalMaximumExceeded, targetMaximumExceeded, unsupportedTarget, visibility
    case persistenceFailure, missingProcessIdentifier, unentitled, malformedActivityIdentifier, reconnectNotPermitted
    public var errorCode: Int { hashValueOfCase }
    private var hashValueOfCase: Int {
        switch self {
        case .attributesTooLarge: return 0
        case .unsupported: return 1
        case .denied: return 2
        case .globalMaximumExceeded: return 3
        case .targetMaximumExceeded: return 4
        case .unsupportedTarget: return 5
        case .visibility: return 6
        case .persistenceFailure: return 7
        case .missingProcessIdentifier: return 8
        case .unentitled: return 9
        case .malformedActivityIdentifier: return 10
        case .reconnectNotPermitted: return 11
        }
    }
    public var failureReason: String? { "Live Activities need iOS 16.1." }
    public var recoverySuggestion: String? { nil }
}
extension ActivityAuthorizationError: Equatable {}
extension ActivityAuthorizationError: Hashable {}

public struct PushType: Equatable {
    let kind = 0
    public static var token: PushType { PushType() }
}
