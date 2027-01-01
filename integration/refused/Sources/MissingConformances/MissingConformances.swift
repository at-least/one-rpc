import App
import AppServer

private enum Whole: OneRPCFailure {
  case refused

  var status: Int { 409 }
  var body: API.ErrorBody { API.ErrorBody(code: "", message: "", retryAfter: 0) }

  static func body(of unanswered: OneRPCUnanswered) -> API.ErrorBody {
    API.ErrorBody(code: "", message: "", retryAfter: 0)
  }
}

/// A failure with all but the body of a request no handler answers.
private enum NoBodyOfUnanswered: OneRPCFailure {
  case refused

  var status: Int { 409 }
  var body: API.ErrorBody { API.ErrorBody(code: "", message: "", retryAfter: 0) }
}

/// A handler with the function of every signed-out method but putDraft.
private struct NoPutDraft: OneRPCSignedOutHandler {
  func listShelves() async throws(OneRPCHandlerError<Whole>) -> API.ListShelves.Output {
    throw .failed(.refused)
  }
  func showPicture(_ input: API.ShowPicture.Input) async throws(OneRPCHandlerError<Whole>)
    -> API.ShowPicture.Output
  {
    throw .failed(.refused)
  }
  func ping() async throws(OneRPCHandlerError<Whole>) {}
  func wake() async throws(OneRPCHandlerError<Whole>) {}
  func countShelves() async throws(OneRPCHandlerError<Whole>) -> API.CountShelves.Output {
    throw .failed(.refused)
  }
  func `is`(_ input: API.Is.Input) async throws(OneRPCHandlerError<Whole>) {}
}

/// A handler with the function of every signed-in method but putNote.
private struct NoPutNote: OneRPCSignedInHandler {
  func dropNote(_ input: API.DropNote.Input, as identity: String)
    async throws(OneRPCHandlerError<Whole>)
  {}
  func whoAmI(as identity: String) async throws(OneRPCHandlerError<Whole>) -> API.WhoAmI.Output {
    throw .failed(.refused)
  }
  func keep(as identity: String) async throws(OneRPCHandlerError<Whole>) {}
  func kEEP(as identity: String) async throws(OneRPCHandlerError<Whole>) {}
  func pOST(_ input: API.POST.Input, as identity: String) async throws(OneRPCHandlerError<Whole>)
    -> API.POST.Output
  {
    throw .failed(.refused)
  }
}
