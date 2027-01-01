import Foundation
import Readme
import ReadmeServer

// The Swift blocks of README.md that a server copies, held as those of Client.swift beside it are.

struct UserID: Hashable, Sendable {}

/// A request as a server's HTTP library gives it, and who the server finds that its token is of.
struct Received {
  let verb: String
  let path: String
  let body: Data
  let user: UserID?
}

struct Settings: Decodable {}

/// Kept at once, but for the note that is "slow", which waits until its task is cancelled or a minute is over.
private func keep(_ note: API.Note, of identity: UserID) async throws(CancellationError) -> Bool {
  guard note.id == "slow" else { return note.id != "gone" }
  do { try await Task.sleep(for: .seconds(60)) } catch { throw CancellationError() }
  return true
}
private func google(_ idToken: String) async throws(OneRPCHandlerError<Refused>) {
  guard idToken == "Google's token" else { throw .failed(.notSignedIn) }
}
private func apple(_ idToken: String, _ code: String) async throws(OneRPCHandlerError<Refused>) {
  guard idToken == "Apple's token", code == "code" else { throw .failed(.notSignedIn) }
}
private func userID(of received: Received) async throws(OneRPCHandlerError<Refused>) -> UserID {
  guard let user = received.user else { throw .failed(.notSignedIn) }
  return user
}
private func log(_ outcome: OneRPCAnswer<Refused>.Outcome, caller: UserID?) {}

enum Refused: OneRPCFailure {
  case notSignedIn
  case noSuchNote(id: String)
  case bodyTooLarge

  var status: Int {
    switch self {
    case .notSignedIn: 401
    case .noSuchNote: 404
    case .bodyTooLarge: 413
    }
  }

  var body: API.ErrorBody {
    switch self {
    case .notSignedIn: API.ErrorBody(code: "notSignedIn", message: "")
    case .noSuchNote(let id): API.ErrorBody(code: "noSuchNote", message: id)
    case .bodyTooLarge: API.ErrorBody(code: "bodyTooLarge", message: "")
    }
  }

  static func body(of unanswered: OneRPCUnanswered) -> API.ErrorBody {
    switch unanswered {
    case .noSuchMethod: API.ErrorBody(code: "noSuchMethod", message: "")
    case .wrongVerb: API.ErrorBody(code: "wrongVerb", message: "")
    case .unreadableInput: API.ErrorBody(code: "unreadableInput", message: "")
    case .unwritableOutput: API.ErrorBody(code: "serverFault", message: "")
    case .cancelled: API.ErrorBody(code: "cancelled", message: "")
    }
  }
}

struct SignedIn: OneRPCSignedInHandler {
  func putNote(_ input: API.PutNote.Input, as identity: UserID)
    async throws(OneRPCHandlerError<Refused>) -> API.PutNote.Output
  {
    let isKept: Bool
    do throws(CancellationError) {
      isKept = try await keep(input.note, of: identity)
    } catch {
      throw .cancelled
    }
    guard isKept else { throw .failed(.noSuchNote(id: input.note.id)) }
    return API.PutNote.Output(note: input.note)
  }
}

/// The functions of the schema's other signed-in methods, which README.md's handler leaves out.
extension SignedIn {
  func link(_ input: API.Link.Input, as identity: UserID) async throws(OneRPCHandlerError<Refused>)
    -> API.Link.Output
  {
    API.Link.Output(linked: [input.provider])
  }

  func addPicture(_ input: API.AddPicture.Input, as identity: UserID)
    async throws(OneRPCHandlerError<Refused>) -> API.AddPicture.Output
  {
    API.AddPicture.Output(pictures: [input.picture])
  }
}

struct SignedOut: OneRPCSignedOutHandler {
  func listNotes() async throws(OneRPCHandlerError<Refused>) -> API.ListNotes.Output {
    API.ListNotes.Output(notes: [])
  }

  func signIn(_ input: API.SignIn.Input) async throws(OneRPCHandlerError<Refused>) {
    switch input.credential {
    case .google(let login): try await google(login.idToken)
    case .apple(let login): try await apple(login.idToken, login.authorizationCode)
    }
  }
}

enum Log {
  @TaskLocal static var caller: UserID?
}

func answered(_ received: Received) async -> OneRPCResponse {
  // received: the HTTP request the server read
  var caller: UserID?
  let answer = await oneRPCAnswer(
    verb: received.verb, path: received.path, body: received.body, signedOut: SignedOut(),
    signedIn: SignedIn()
  ) { call throws(OneRPCHandlerError<Refused>) in
    let id = try await userID(of: received)
    caller = id
    return await Log.$caller.withValue(id) { await call(id) }
  }
  log(answer.outcome, caller: caller)
  return answer.response
}

/// A story: its text by language, and a tag that is looked up in a Set.
struct Story: Decodable {
  private enum CodingKeys: CodingKey { case tag, text }

  let tag: String
  let text: [String: String]

  init(from decoder: any Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    tag = try fields.decode(String.self, forKey: .tag)
    if let why = OneRPCWire.whyCostly(text: tag, nameOfTheWhole: "the tag") {
      throw OneRPCWire.decodingError(
        at: fields.codingPath + [CodingKeys.tag], problemThatMayBeLogged: why.problem)
    }
    text = try fields.decode([String: String].self, forKey: .text)
    guard text["en"] != nil else {
      throw OneRPCWire.decodingError(
        at: decoder.codingPath, problemThatMayBeLogged: "has no text in en")
    }
  }
}

/// The failure of a server whose handlers hold the block below, with the one case that it takes.
enum LimitedRefused: OneRPCFailure {
  case unreadable(OneRPCMisfit)

  var status: Int { 400 }
  var body: API.ErrorBody { API.ErrorBody(code: "unreadable", message: "") }

  static func body(of unanswered: OneRPCUnanswered) -> API.ErrorBody {
    Refused.body(of: unanswered)
  }
}

/// Throws what a handler throws, so that the block compiles here only as it does in one.
func limited(client: String, settings: String, limits: [String: Int])
  throws(OneRPCHandlerError<LimitedRefused>) -> (Int, Settings)
{
  typealias Refused = LimitedRefused
  // client: a header's value; settings: a String of the input that holds a JSON
  if let why = OneRPCWire.whyCostly(text: client, nameOfTheWhole: "the header client") {
    throw .failed(Refused.unreadable(why))  // one case more of the server's own
  }
  let limit = limits[client] ?? 10
  let read: Settings
  do throws(OneRPCMisfit) {
    read = try OneRPCWire.read(
      Settings.self, from: Data(settings.utf8), nameOfTheWhole: "the field settings")
  } catch {
    throw .failed(Refused.unreadable(error))
  }
  return (limit, read)
}
