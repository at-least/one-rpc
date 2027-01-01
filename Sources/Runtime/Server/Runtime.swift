public import APIRuntime
import Foundation

/// A request oneRPCAnswer answers itself, with neither a handler's output nor a Failure, and why.
public enum OneRPCUnanswered: Hashable, Sendable {
  /// The API has no method at this path, which is as it was sent: a server that compares it, or counts by it in a
  /// Dictionary, first asks OneRPCWire.whyCostly(text:) of it.
  case noSuchMethod(path: String)
  /// The method is sent with another verb than allowed, the one it has.
  case wrongVerb(method: String, allowed: OneRPCVerb)
  /// The body is not the method's input as JSON, or OneRPCWire.read refuses it before it decodes it: why.place is the
  /// field, nil when there is none to name.
  case unreadableInput(method: String, why: OneRPCMisfit)
  /// The handler's output is one JSON cannot hold (a Double that is no number, a time outside the years -9999 to 9999) or
  /// one that OneRPCWire.json(of:nameOfTheWhole:) refuses as nested too deep: the server's fault.
  case unwritableOutput(method: String, why: OneRPCMisfit)
  /// The method's handler or signedInCall threw OneRPCHandlerError.cancelled. oneRPCAnswer never looks itself whether the
  /// call's task is cancelled: a handler that gives its output all the same is answered with it.
  case cancelled(method: String)

  /// The status oneRPCAnswer answers it with.
  public var status: Int {
    switch self {
    case .noSuchMethod: 404
    case .wrongVerb: 405
    case .unreadableInput: 400
    case .unwritableOutput: 500
    case .cancelled: 503
    }
  }
}

/// What a handler or signedInCall throws: a Failure of the server's own, or that the call's task was cancelled.
public enum OneRPCHandlerError<Failure: OneRPCFailure>: Error {
  /// The response the caller is answered with in place of the method's output.
  case failed(Failure)
  /// The call's task was cancelled, as a CancellationError that the handler caught or Task.isCancelled says: answered as
  /// OneRPCUnanswered.cancelled.
  case cancelled
}

extension OneRPCHandlerError: Equatable where Failure: Equatable {}
extension OneRPCHandlerError: Hashable where Failure: Hashable {}

/// A server's own failure, which a handler throws as OneRPCHandlerError.failed: the response the caller is answered with
/// in place of the method's output.
public protocol OneRPCFailure: Error {
  /// The status of its response, which has the error body. A failure that gives one with no error body is answered 500: 200,
  /// which is an output's alone, 1xx, 204, 205 and 304, which HTTP gives no body, and a number that is no status, below 100
  /// or above 599.
  var status: Int { get }
  var body: OneRPCErrorBody { get }
  /// What the caller is told when oneRPCAnswer answers the request itself, under that case's own status.
  static func body(of unanswered: OneRPCUnanswered) -> OneRPCErrorBody
}

extension OneRPCFailure {
  /// The response oneRPCAnswer gives when this is thrown, for a request the server refuses before oneRPCAnswer is called.
  public var response: OneRPCResponse { written.response }

  fileprivate var written: (response: OneRPCResponse, unwritableErrorBody: OneRPCMisfit?) {
    writtenError(body, status: hasAnErrorBody(status) ? status : 500)
  }
}

private func hasAnErrorBody(_ status: Int) -> Bool {
  switch status {
  case 200, 204, 205, 304: false
  case 201...599: true
  default: false
  }
}

/// 500 and {} for a body JSON cannot hold, and why.
private func writtenError(_ body: OneRPCErrorBody, status: Int) -> (
  response: OneRPCResponse, unwritableErrorBody: OneRPCMisfit?
) {
  do throws(OneRPCMisfit) {
    let json = try OneRPCWire.json(of: body, nameOfTheWhole: "the body")
    return (OneRPCResponse(status: status, body: json), nil)
  } catch {
    return (OneRPCResponse(status: 500, body: Data("{}".utf8)), error)
  }
}

/// What oneRPCAnswer gives for one request: the response to send, and what it was answered from.
public struct OneRPCAnswer<Failure: OneRPCFailure>: Sendable {
  /// The status and body the server sends as they are.
  public let response: OneRPCResponse
  public let outcome: Outcome
  /// Why the outcome's error body is one JSON cannot hold, the response then 500 and {}; nil when it was written.
  public let unwritableErrorBody: OneRPCMisfit?

  // without it the server's module has Swift's own init, and an answer oneRPCAnswer never gave compiles there
  fileprivate init(response: OneRPCResponse, outcome: Outcome, unwritableErrorBody: OneRPCMisfit?) {
    self.response = response
    self.outcome = outcome
    self.unwritableErrorBody = unwritableErrorBody
  }

  /// What the response's Allow header holds, which a 405 has and no other response does.
  public var allowedVerb: OneRPCVerb? {
    if case .unanswered(.wrongVerb(_, let allowed)) = outcome { allowed } else { nil }
  }

  /// What a response was answered from.
  public enum Outcome: Sendable {
    /// The handler's output of this method, answered 200.
    case output(method: String)
    /// The Failure that the method's handler or signedInCall threw, answered 500 when its status is one with no error body.
    case failed(method: String, Failure)
    /// A request oneRPCAnswer answered itself.
    case unanswered(OneRPCUnanswered)
  }
}

extension OneRPCAnswer: Equatable where Failure: Equatable {}
extension OneRPCAnswer.Outcome: Equatable where Failure: Equatable {}

private enum OneRPCAnswerError<Failure: OneRPCFailure>: Error {
  case unanswered(OneRPCUnanswered)
  case failed(method: String, Failure)

  /// What a handler or signedInCall threw.
  init(_ thrown: OneRPCHandlerError<Failure>, of method: String) {
    switch thrown {
    case .failed(let failure): self = .failed(method: method, failure)
    case .cancelled: self = .unanswered(.cancelled(method: method))
    }
  }

  var answer: OneRPCAnswer<Failure> {
    let written: (response: OneRPCResponse, unwritableErrorBody: OneRPCMisfit?)
    let outcome: OneRPCAnswer<Failure>.Outcome
    switch self {
    case .unanswered(let unanswered):
      written = writtenError(Failure.body(of: unanswered), status: unanswered.status)
      outcome = .unanswered(unanswered)
    case .failed(let method, let failure):
      written = failure.written
      outcome = .failed(method: method, failure)
    }
    return OneRPCAnswer(
      response: written.response, outcome: outcome, unwritableErrorBody: written.unwritableErrorBody
    )
  }

  /// What stands after the prefix in path, for a switch over the methods' names, and "" where no method can be meant.
  /// Each name is ASCII, and so is a path of one: a switch would take U+212A, the Kelvin sign, for K.
  static func method(at path: String, under prefix: String) -> Substring {
    let start = "/" + prefix
    return path.utf8.allSatisfy { $0 < 0x80 } && path.hasPrefix(start)
      ? path.dropFirst(start.count) : ""
  }

  /// A Get's answer: what its handler gives.
  nonisolated(nonsending) static func answer<Output: Encodable & Sendable>(
    _ method: String, sent verb: String,
    handler: nonisolated(nonsending) () async throws(OneRPCHandlerError<Failure>) -> Output
  ) async throws(Self) -> OneRPCAnswer<Failure> {
    try allow(.get, sent: verb, to: method)
    return try await handled(method, by: handler)
  }

  /// A signed-out POST's: its body read, and what its handler gives.
  nonisolated(nonsending) static func answer<
    Input: Decodable & Sendable, Output: Encodable & Sendable
  >(
    _ method: String, sent verb: String, _ body: Data,
    handler: nonisolated(nonsending) (Input) async throws(OneRPCHandlerError<Failure>) -> Output
  ) async throws(Self) -> OneRPCAnswer<Failure> {
    try allow(.post, sent: verb, to: method)
    let input: Input = try Self.input(body, of: method)
    return try await handled(method) { () throws(OneRPCHandlerError<Failure>) in
      try await handler(input)
    }
  }

  /// A signed-in POST's: signedInCall stands around the reading of the body, the handler and the writing of
  /// its output.
  nonisolated(nonsending) static func answer<
    Input: Decodable & Sendable, Output: Encodable & Sendable, Identity: Sendable
  >(
    _ method: String, sent verb: String, _ body: Data,
    _ signedInCall: (_ call: @Sendable (Identity) async -> OneRPCAnswer<Failure>)
      async throws(OneRPCHandlerError<Failure>) -> OneRPCAnswer<Failure>,
    handler:
      @escaping @Sendable (Input, Identity) async throws(OneRPCHandlerError<Failure>) -> Output
  ) async throws(Self) -> OneRPCAnswer<Failure> {
    try allow(.post, sent: verb, to: method)
    do throws(OneRPCHandlerError<Failure>) {
      return try await signedInCall { caller in
        do throws(Self) {
          let input: Input = try Self.input(body, of: method)
          return try await handled(method) { () throws(OneRPCHandlerError<Failure>) in
            try await handler(input, caller)
          }
        } catch {
          return error.answer
        }
      }
    } catch {
      throw Self(error, of: method)
    }
  }

  /// What each of the three ends in: the handler run, and its output written.
  private nonisolated(nonsending) static func handled<Output: Encodable & Sendable>(
    _ method: String,
    by handler: nonisolated(nonsending) () async throws(OneRPCHandlerError<Failure>) -> Output
  ) async throws(Self) -> OneRPCAnswer<Failure> {
    let output: Output
    do throws(OneRPCHandlerError<Failure>) { output = try await handler() } catch {
      throw Self(error, of: method)
    }
    let response = OneRPCResponse(status: 200, body: try Self.output(output, of: method))
    return OneRPCAnswer(
      response: response, outcome: .output(method: method), unwritableErrorBody: nil)
  }

  private static func allow(_ allowed: OneRPCVerb, sent verb: String, to method: String)
    throws(Self)
  {
    // by bytes, as a String of combining marks costs the square of its length to compare
    if !verb.utf8.elementsEqual(allowed.rawValue.utf8) {
      throw .unanswered(.wrongVerb(method: method, allowed: allowed))
    }
  }

  private static func input<Input: Decodable>(_ body: Data, of method: String) throws(Self) -> Input
  {
    do throws(OneRPCMisfit) {
      return try OneRPCWire.read(Input.self, from: body, nameOfTheWhole: "the body")
    } catch {
      throw .unanswered(.unreadableInput(method: method, why: error))
    }
  }

  private static func output<Output: Encodable>(_ output: Output, of method: String) throws(Self)
    -> Data
  {
    do throws(OneRPCMisfit) {
      return try OneRPCWire.json(of: output, nameOfTheWhole: "the body")
    } catch {
      throw .unanswered(.unwritableOutput(method: method, why: error))
    }
  }
}

/// The output of a method that has none, written as {}.
private struct OneRPCNoOutput: Encodable {}
