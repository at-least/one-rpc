import App
import AppServer
import Foundation

/// Each name that was taken out of OneRPCWire, called as it was written at the last version that had it, 0.28.0.
func called() {
  _ = OneRPCWire.decodingError(at: [], problemQuotingNoValue: "has no text in en")
}

/// oneRPCAnswer and a handler's function, used as at 0.30.0, the last version whose handlers and signedInCall threw the
/// Failure itself.
func answered<SignedOut: OneRPCSignedOutHandler, SignedIn: OneRPCSignedInHandler>(
  signedOut: SignedOut, signedIn: SignedIn, nobody: SignedIn.Failure
) async where SignedOut.Failure == SignedIn.Failure {
  _ = await oneRPCAnswer(
    verb: "GET", path: "/v1/Ping", body: Data(), signedOut: signedOut, signedIn: signedIn
  ) { call throws(SignedIn.Failure) in throw nobody }
  let _: () async throws(SignedOut.Failure) -> Void = signedOut.ping
  let _: (SignedIn.Identity) async throws(SignedIn.Failure) -> Void = signedIn.keep
}
