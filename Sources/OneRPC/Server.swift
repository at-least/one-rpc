/// The parameter of a case's closure that the body is read as.
private func bodyParameter(_ input: Structure?) -> String {
  input.map { "input: API.\($0.name)" } ?? "_: OneRPCWire.Nothing"
}

/// What the compiler says of a handler's function or a signedInCall that throws the Failure itself, as at 0.30.0.
private let throwsAHandlerError =
  "write throws(OneRPCHandlerError<Failure>) in place of throws(Failure), and throw .failed(<the Failure>), or .cancelled where the call's task was cancelled"

/// The functions that a handler protocol had at 0.30.0, as they were declared there, each a public name that was taken out.
/// They stand in an extension, as no member of the protocol itself may be unavailable. A call of a handler's function, or
/// a handler written as at 0.30.0, is refused by the compiler for what it throws, and not with the message given here.
private func extensionOfBefore(_ handler: String, _ functions: String) -> String {
  functions.isEmpty ? "" : "\nextension \(handler) {\n\(functions)}\n"
}

func serverText(_ schema: Schema, module: String, schemaFolder: String, runtime: String) -> String {
  let methods = schema.methods
  var signedOut = ""
  var signedIn = ""
  /// The same functions as 0.30.0 had them, which threw the Failure itself.
  var signedOutBefore = ""
  var signedInBefore = ""
  var answers = ""
  for method in methods {
    let function = swiftName(lowercasingFirst(method.name))
    let name = method.name
    let comment = swiftComment(method.comment, indent: "  ")
    let returned = method.output.map { " -> API.\($0.name)" } ?? ""
    func declared(_ parameters: String) -> String {
      "  func \(function)(\(parameters)) async throws(OneRPCHandlerError<Failure>)\(returned)\n"
    }
    func declaredBefore(_ parameters: String) -> String {
      """
        @available(*, unavailable, message: "\(throwsAHandlerError)")
        public func \(function)(\(parameters)) async throws(Failure)\(returned) { Swift.fatalError("unavailable") }

      """
    }
    /// The method's case: what the runtime's answer is given after the name, and the closure that calls the handler. The
    /// closure names each of its types, so that none is left to the compiler to infer.
    func answer(
      arguments: String, closureParameters: String, handler: String, handlerCall: String
    ) -> String {
      let (output, end) =
        method.output.map { ("API.\($0.name)", "") }
        ?? ("OneRPCNoOutput", "\n        return OneRPCNoOutput()")
      return """
            case "\(name)":
              return try await Failed.answer("\(name)", \(arguments)) {
                (\(closureParameters)) throws(OneRPCHandlerError<\(handler).Failure>) -> \(output) in
                try await \(lowercasingFirst(handler)).\(handlerCall)\(end)
              }

        """
    }
    switch method.call {
    case .get:
      signedOut += comment + declared("")
      signedOutBefore += declaredBefore("")
      answers += answer(
        arguments: "sent: verb", closureParameters: "", handler: "SignedOut",
        handlerCall: "\(function)()")
    case .signedOut(let input):
      let parameter = input.map { "_ input: API.\($0.name)" } ?? ""
      signedOut += comment + declared(parameter)
      signedOutBefore += declaredBefore(parameter)
      answers += answer(
        arguments: "sent: verb, body", closureParameters: bodyParameter(input),
        handler: "SignedOut",
        handlerCall: "\(function)(\(input == nil ? "" : "input"))")
    case .signedIn(let input):
      let parameters = (input.map { "_ input: API.\($0.name), " } ?? "") + "as identity: Identity"
      signedIn += comment + declared(parameters)
      signedInBefore += declaredBefore(parameters)
      answers += answer(
        arguments: "sent: verb, body, signedInCall",
        closureParameters: bodyParameter(input) + ", caller: SignedIn.Identity",
        handler: "SignedIn",
        handlerCall: "\(function)(\(input == nil ? "" : "input, ")as: caller)")
    }
  }
  var out = header(schemaFolder: schemaFolder)
  out += """

    \(["Foundation", module].sorted().map { "public import \($0)" }.joined(separator: "\n"))


    """
  out += """
    /// The methods a caller has before it signs in. An API with none has it too, empty, so a server's call of
    /// oneRPCAnswer is the same whatever kinds of method the API has.
    public protocol OneRPCSignedOutHandler: Sendable {
      /// What a method throws in OneRPCHandlerError.failed: a OneRPCFailure, answered as its status and body. A method whose
      /// task was cancelled throws OneRPCHandlerError.cancelled, answered as OneRPCUnanswered.cancelled.
      associatedtype Failure: OneRPCFailure
    \(signedOut.isEmpty ? "" : "\n" + signedOut)}
    \(extensionOfBefore("OneRPCSignedOutHandler", signedOutBefore))

    /// The methods of a signed-in caller, each given who calls. An API with none has it too, empty.
    public protocol OneRPCSignedInHandler: Sendable {
      /// Who calls, as the server knows them.
      associatedtype Identity: Sendable
      /// What a method throws in OneRPCHandlerError.failed: a OneRPCFailure, answered as its status and body. A method whose
      /// task was cancelled throws OneRPCHandlerError.cancelled, answered as OneRPCUnanswered.cancelled.
      associatedtype Failure: OneRPCFailure
    \(signedIn.isEmpty ? "" : "\n" + signedIn)}
    \(extensionOfBefore("OneRPCSignedInHandler", signedInBefore))

    """
  // The one of 0.30.0, after the one below it, stands without its where clause: with it the two would differ in what
  // signedInCall throws alone, which is one signature to the compiler, and a call written as at 0.30.0 would be refused
  // without the message that says what to write.
  out += """
    /// The answer to one HTTP request, whatever comes of it. verb is the request's method as it was sent, and path its
    /// path below the server's base URL, with the slash before it and without the query: "/" + API.pathPrefix and a
    /// method's name. The answer is 200 and the JSON of the method's output, its keys sorted, from the handler the
    /// request names; the status and the JSON of the body of the Failure that was thrown; or, for a request it answers
    /// itself, one whose handler or signedInCall threw .cancelled among them, an OneRPCUnanswered's status and the JSON of
    /// Failure.body(of:).
    ///
    /// signedInCall stands around each call of a signed-in method, and is called for no other: it finds who calls, or
    /// throws, and returns what call, the rest of it from reading the input on, answers:
    /// { call throws(OneRPCHandlerError<Failure>) in await call(try await userID()) }.
    /// It runs on the caller's actor, so it may read what that actor holds.
    public func oneRPCAnswer<SignedOut: OneRPCSignedOutHandler, SignedIn: OneRPCSignedInHandler>(
      verb: String, path: String, body: Data, signedOut: SignedOut, signedIn: SignedIn,
      isolation: isolated (any Actor)? = #isolation,
      signedInCall: (_ call: @Sendable (SignedIn.Identity) async -> OneRPCAnswer<SignedIn.Failure>) async throws(OneRPCHandlerError<SignedIn.Failure>) -> OneRPCAnswer<SignedIn.Failure>
    ) async -> OneRPCAnswer<SignedIn.Failure> where SignedOut.Failure == SignedIn.Failure {
      typealias Failed = OneRPCAnswerError<SignedIn.Failure>
      do throws(Failed) {
        switch Failed.method(at: path, under: API.pathPrefix) {
    \(answers)    default:
          throw .unanswered(.noSuchMethod(path: path))
        }
      } catch {
        return error.answer
      }
    }

    @available(*, unavailable, message: "\(throwsAHandlerError)")
    public func oneRPCAnswer<SignedOut: OneRPCSignedOutHandler, SignedIn: OneRPCSignedInHandler>(
      verb: String, path: String, body: Data, signedOut: SignedOut, signedIn: SignedIn,
      isolation: isolated (any Actor)? = #isolation,
      signedInCall: (_ call: @Sendable (SignedIn.Identity) async -> OneRPCAnswer<SignedIn.Failure>) async throws(SignedIn.Failure) -> OneRPCAnswer<SignedIn.Failure>
    ) async -> OneRPCAnswer<SignedIn.Failure> { Swift.fatalError("unavailable") }

    """
  return out + runtime
}
