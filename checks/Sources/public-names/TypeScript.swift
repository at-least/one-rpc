/// The declarations of a .d.ts that tsc wrote, which has each on a line of its own, and a line that ends in { before those
/// that stand in it. A type and a value of one name are two, as a project's code names either: so a class is both. A
/// declaration that the file does not export, and a member keyed by a symbol, are no names of a project's code: neither is
/// read, nor is a line of the block that either opens.
func typeScriptDeclarations(_ text: String) -> [Declaration] {
  var found: [Declaration] = []
  var scope: [String] = []
  // the depth of the blocks a declaration not read opened: no line in them is read
  var unread = 0
  for line in text.split(separator: "\n") {
    let line = line.drop { $0 == " " }
    if line.hasPrefix("}") {
      // "} | {" goes on with another shape of the same type
      if !line.hasSuffix("{") {
        if unread > 0 { unread -= 1 } else { scope.removeLast() }
      }
      continue
    }
    if unread > 0 {
      if line.hasSuffix("{") { unread += 1 }
      continue
    }
    let name =
      /(?:(?:export|declare|abstract|static|readonly|get|function|const) )*(?:(class|interface|type|namespace) )?("[^"]*"|[^ (:;?<=]+)/
    guard !line.hasPrefix("#private"), !line.hasPrefix("private "), !line.hasPrefix("export {}"),
      let read = line.prefixMatch(of: name)
    else { continue }
    let kind = read.1 == "interface" ? "type" : read.1
    let own = kind == nil || kind == "class" ? String(read.2) : "\(kind ?? "") \(read.2)"
    guard !scope.isEmpty || line.hasPrefix("export "),
      read.2.wholeMatch(of: #/\[[A-Za-z_$][\w$]*\]/#) == nil
    else {
      if line.hasSuffix("{") { unread = 1 }
      continue
    }
    let isScope = line.hasSuffix("{")
    let written = (isScope ? line.dropLast() : line.last == ";" ? line.dropLast() : line)
      .trimmingPrefix("export ").trimmingPrefix("declare ")
      // a project's code reads a getter as it does a property
      .replacing(/^get ([^(]+)\(\)/) { "readonly \($0.1)" }
    found.append(typeScriptDeclaration(scope + [own], String(written)))
    if kind == "class" {
      let parameters = typeScriptTypeParameters(String(written))
      found.append(typeScriptDeclaration(scope + ["type \(read.2)"], "type \(read.2)\(parameters)"))
    }
    if isScope { scope.append(own) }
  }
  return found
}

func typeScriptDeclaration(_ path: [String], _ written: String) -> Declaration {
  let text = written.hasSuffix(" ") ? String(written.dropLast()) : written
  let words = #": "write "#
  let compared = typeScriptWithPlainTypeParameters(text)
    .replacing(#/^(static )?readonly /#) { $0.1 ?? "" }
    // a call is the same of a method that a class above another leaves to it
    .replacing(#/^abstract (?!class )/#, with: "")
    // an interface and a type of the same fields are one to a project's code
    .replacing(#/^interface /#, with: "type ").replacing(#/ =$/#, with: "")
  let read = parts(compared)
  let parameters = read?.parameters.filter { !$0.hasPrefix(#"this: "write "#) }.map { parameter in
    // no call hangs on a parameter's name
    let type =
      parameter.firstRange(of: ": ").map { String(parameter[$0.upperBound...]) } ?? parameter
    return Parameter(
      text: type, isOptional: parameter.contains(/^(\.\.\.|\w+\?)/), isNamed: false)
  }
  let isTold =
    text.contains(words) || text.contains(#"= "write "#)
    || text.contains(#": readonly ["write "#) || text.contains(#"= readonly ["write "#)
  let isProperty = path.count > 1 && text.contains(/^(static )?(readonly )?("[^"]*"|[^ (:?<]+)\??:/)
  return Declaration(
    path: path, text: text, isTold: isTold, head: read?.head ?? compared,
    parameters: parameters, tail: read?.tail ?? "",
    isSettable: isProperty && !text.contains(#/^(static )?readonly /#))
}
