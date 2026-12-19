//
//  NetworkErrorHandler.swift
//  Pods
//
//  Created by Elliot Schrock on 9/11/17.
//
//

import Foundation
import Habitica_Models
import ReactiveSwift

extension Notification.Name {
    static let invalidCredentials = Notification.Name("InvalidCredentialsLogout")
}

public protocol ErrorMessage {
    var message: String { get }
    var forCode: Int { get }
}

public protocol NetworkErrorHandler {
    var disposable: ScopedDisposable<CompositeDisposable> { get }
    var errorMessages: [ErrorMessage]? { get }
    func handle(error: NetworkError, messages: [String])
}

public extension NetworkErrorHandler {
    func observe(signal: Signal<NSError, Never>) {
        disposable.inner.add(signal.observeValues({ error in
            self.handle(error: NetworkError(message: error.localizedDescription, url: "", code: error.code), messages: [])
        }))
    }
    func observe(signal: Signal<(NetworkError, [String]), Never>) {
        disposable.inner.add(signal.observeValues({ (error, response) in
            self.handle(error: error, messages: response)
        }))
    }
    func observe(signal: Signal<[NetworkError], Never>) {
        disposable.inner.add(signal.observeValues({ messages in
            self.handle(error: messages.first ?? NetworkError(message: "", url: ""), messages: messages.map({ error in
                return error.message
            }))
        }))
    }
}

public struct PrintNetworkErrorHandler: NetworkErrorHandler {
    public let disposable = ScopedDisposable(CompositeDisposable())
    public var errorMessages: [ErrorMessage]?
    
    public func handle(error: NetworkError, messages: [String] = []) {
        for message in messages {
            print(message)
        }
        print(error.localizedDescription)
    }
}

public struct CallbackNetworkErrorHandler: NetworkErrorHandler {
    let onError: (NetworkError) -> Void
    
    public let disposable = ScopedDisposable(CompositeDisposable())
    public var errorMessages: [ErrorMessage]?
    
    public func handle(error: NetworkError, messages: [String] = []) {
        onError(error)
    }
}

public class NetworkError: NSError, @unchecked Sendable {
    public var url: String
    var message: String
    
    init(message: String, url: String, code: Int = -1000) {
        self.message = message
        self.url = url
        super.init(domain: "NetworkError", code: code, userInfo: nil)
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override var localizedDescription: String {
        return message
    }
}

// Local replacement for the former API client's username-check response.
class APIVerifyUsernameResponse: VerifyUsernameResponse {
    var isUsable: Bool = false
    var issues: [String]? = []
}

// MARK: - Offline replacements for the former Habitica API client calls
//
// The offline build no longer links Habitica_API_Client, but the
// repositories still call these types. They never touch the network:
// each one emits a single local result on the main queue, after the
// caller has had a chance to attach its observers, and then completes.
// Retrieve-style calls emit nil so locally stored data is left alone,
// while action-style calls emit a value so the repositories' local
// save, delete and toast handling still runs.

private func offlineSignal<Value>(_ value: Value) -> Signal<Value, Never> {
    let (signal, observer) = Signal<Value, Never>.pipe()
    DispatchQueue.main.async {
        observer.send(value: value)
        observer.sendCompleted()
    }
    return signal
}

private func offlineHTTPResponseSignal() -> Signal<HTTPURLResponse, Never> {
    let (signal, observer) = Signal<HTTPURLResponse, Never>.pipe()
    DispatchQueue.main.async {
        let url = URL(string: "https://habitica.com") ?? URL(fileURLWithPath: "/")
        if let response = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil) {
            observer.send(value: response)
        }
        observer.sendCompleted()
    }
    return signal
}

class OfflineObjectCall<Object> {
    let objectSignal: Signal<Object?, Never>
    let habiticaResponseSignal: Signal<HabiticaResponse<APIEmptyResponse>?, Never>
    let httpResponseSignal: Signal<HTTPURLResponse, Never>
    let serverErrorSignal: Signal<NSError, Never> = Signal.empty

    init(object: Object?) {
        // The HTTP response is scheduled first so that callers chaining
        // from it (create/clone challenge) attach to objectSignal before
        // the object value is emitted.
        httpResponseSignal = offlineHTTPResponseSignal()
        objectSignal = offlineSignal(object)
        let response = HabiticaResponse<APIEmptyResponse>()
        response.success = true
        response.data = APIEmptyResponse()
        habiticaResponseSignal = offlineSignal<HabiticaResponse<APIEmptyResponse>?>(response)
    }
}

class OfflineArrayCall<Element> {
    let arraySignal: Signal<[Element]?, Never>

    init() {
        arraySignal = offlineSignal<[Element]?>(nil)
    }
}

class OfflineChatMessage: NSObject, ChatMessageProtocol {
    var id: String?
    var userID: String?
    var text: String?
    var attributedText: NSAttributedString?
    var timestamp: Date?
    var displayName: String?
    var username: String?
    var flagCount: Int = 0
    var contributor: ContributorProtocol?
    var likes: [ChatMessageReactionProtocol] = []
    var flags: [ChatMessageReactionProtocol] = []
    var userStyles: UserStyleProtocol?
    var isValid: Bool {
        return true
    }

    init(text: String) {
        super.init()
        id = UUID().uuidString
        userID = AuthenticationManager.shared.currentUserId
        self.text = text
        timestamp = Date()
    }
}

class RetrieveGroupsCall: OfflineArrayCall<GroupProtocol> {
    init(_ groupType: String) {
        super.init()
    }
}

class RetrieveGroupCall: OfflineObjectCall<GroupProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class RetrieveChallengesCall: OfflineArrayCall<ChallengeProtocol> {
    init(page: Int, memberOnly: Bool) {
        super.init()
    }
}

class RetrieveChallengeCall: OfflineObjectCall<ChallengeProtocol> {
    init(challengeID: String) {
        super.init(object: nil)
    }
}

class RetrieveChallengeTasksCall: OfflineArrayCall<TaskProtocol> {
    init(challengeID: String) {
        super.init()
    }
}

class RetrieveGroupMembersCall: OfflineArrayCall<MemberProtocol> {
    init(groupID: String) {
        super.init()
    }
}

class RetrieveChatCall: OfflineArrayCall<ChatMessageProtocol> {
    init(groupID: String) {
        super.init()
    }
}

class RetrieveMemberCall: OfflineObjectCall<MemberProtocol> {
    init(userID: String, fromHall: Bool = false, onError: ((NetworkError) -> Void)?) {
        super.init(object: nil)
    }
}

class RetrieveMemberUsernameCall: OfflineObjectCall<MemberProtocol> {
    init(username: String) {
        super.init(object: nil)
    }
}

class FindUsernamesCall: OfflineArrayCall<MemberProtocol> {
    init(username: String, context: String?, id: String?) {
        super.init()
    }
}

class UpdateMemberCall: OfflineObjectCall<MemberProtocol> {
    init(userID: String, updateDict: [String: Encodable]) {
        super.init(object: nil)
    }
}

class MarkChatSeenCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class LikeChatMessageCall: OfflineObjectCall<ChatMessageProtocol> {
    init(groupID: String, chatMessage: ChatMessageProtocol) {
        super.init(object: chatMessage)
    }
}

class FlagChatMessageCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String, chatMessage: ChatMessageProtocol, data: [String: Any]) {
        super.init(object: APIEmptyResponse())
    }
}

class FlagInboxMessageCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(message: InboxMessageProtocol, data: [String: Any]) {
        super.init(object: APIEmptyResponse())
    }
}

class FlagChallengeCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(challengeID: String, data: [String: Any]) {
        super.init(object: APIEmptyResponse())
    }
}

class FlagMemberCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(memberID: String, data: [String: Any]) {
        super.init(object: APIEmptyResponse())
    }
}

class DeleteChatMessageCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String, chatMessage: ChatMessageProtocol) {
        super.init(object: APIEmptyResponse())
    }
}

class DeleteInboxMessageCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(message: InboxMessageProtocol) {
        super.init(object: APIEmptyResponse())
    }
}

class PostChatMessageCall: OfflineObjectCall<ChatMessageProtocol> {
    init(groupID: String, chatMessage: String) {
        super.init(object: OfflineChatMessage(text: chatMessage))
    }
}

class PostInboxMessageCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(userID: String, inboxMessage: String) {
        super.init(object: APIEmptyResponse())
    }
}

class JoinGroupCall: OfflineObjectCall<GroupProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class LeaveGroupCall: OfflineObjectCall<GroupProtocol> {
    init(groupID: String, leaveChallenges: Bool) {
        super.init(object: nil)
    }
}

class RejectGroupInvitationCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class InviteToGroupCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String, members: [String: Any]) {
        super.init(object: APIEmptyResponse())
    }
}

class CreateGroupCall: OfflineObjectCall<GroupProtocol> {
    init(group: GroupProtocol) {
        if group.id == nil || group.id?.isEmpty == true {
            group.id = UUID().uuidString
        }
        if group.leaderID == nil {
            group.leaderID = AuthenticationManager.shared.currentUserId
        }
        super.init(object: group)
    }
}

class UpdateGroupCall: OfflineObjectCall<GroupProtocol> {
    init(group: GroupProtocol) {
        super.init(object: group)
    }
}

class RemoveMemberCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String, userID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class BlockMemberCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(userID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class CreateChallengeCall: OfflineObjectCall<ChallengeProtocol> {
    init(challenge: ChallengeProtocol) {
        if challenge.id == nil || challenge.id?.isEmpty == true {
            challenge.id = UUID().uuidString
        }
        if challenge.leaderID == nil {
            challenge.leaderID = AuthenticationManager.shared.currentUserId
        }
        super.init(object: challenge)
    }
}

class UpdateChallengeCall: OfflineObjectCall<ChallengeProtocol> {
    init(challenge: ChallengeProtocol) {
        super.init(object: challenge)
    }
}

class JoinChallengeCall: OfflineObjectCall<ChallengeProtocol> {
    init(challengeID: String) {
        super.init(object: nil)
    }
}

class LeaveChallengeCall: OfflineObjectCall<ChallengeProtocol> {
    init(challengeID: String, keepTasks: Bool) {
        super.init(object: nil)
    }
}

class DeleteChallengeCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(challengeID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class SelectChallengeWinnerCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(challengeID: String, winnerID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class CloneChallengeCall: OfflineObjectCall<ChallengeProtocol> {
    init(challengeID: String, challenge: ChallengeProtocol) {
        if challenge.id == nil || challenge.id?.isEmpty == true || challenge.id == challengeID {
            challenge.id = UUID().uuidString
        }
        if challenge.leaderID == nil {
            challenge.leaderID = AuthenticationManager.shared.currentUserId
        }
        super.init(object: challenge)
    }
}

class MarkInboxAsSeenCall: OfflineObjectCall<EmptyResponseProtocol> {
    init() {
        super.init(object: APIEmptyResponse())
    }
}

class RejectQuestInvitationCall: OfflineObjectCall<QuestStateProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class AcceptQuestInvitationCall: OfflineObjectCall<QuestStateProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class CancelQuestInvitationCall: OfflineObjectCall<QuestStateProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class AbortQuestCall: OfflineObjectCall<QuestStateProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class ForceStartQuestCall: OfflineObjectCall<QuestStateProtocol> {
    init(groupID: String) {
        super.init(object: nil)
    }
}

class LeaveQuestCall: OfflineObjectCall<EmptyResponseProtocol> {
    init(groupID: String) {
        super.init(object: APIEmptyResponse())
    }
}

class HatchPetCall: OfflineObjectCall<UserItemsProtocol> {
    init(egg: String, potion: String) {
        super.init(object: nil)
    }
}

class FeedPetCall {
    let habiticaResponseSignal: Signal<HabiticaResponse<Int>?, Never>
    let httpResponseSignal: Signal<HTTPURLResponse, Never>

    init(pet: String, food: String) {
        httpResponseSignal = offlineHTTPResponseSignal()
        habiticaResponseSignal = offlineSignal<HabiticaResponse<Int>?>(nil)
    }
}
