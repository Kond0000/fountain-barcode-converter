// Called interactively by register-mac-secrets.zsh. Pass only one app certificate.
// Send the password-protected PKCS#12 directly to gh, never to the screen.
import Foundation
import Security
import Darwin

func requireSuccess(_ status: OSStatus) {
  if status != errSecSuccess {
    let reason = SecCopyErrorMessageString(status, nil) as String? ?? "Security error \(status)"
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
  }
}

guard CommandLine.arguments.count == 2, isatty(STDOUT_FILENO) == 0,
      let password = readLine(), password.count == 64 else { exit(1) }
let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
guard let cert = SecCertificateCreateWithData(nil, bytes as CFData),
      let serial = SecCertificateCopySerialNumberData(cert, nil) else { exit(1) }
var ref: CFTypeRef?
let query: [CFString: Any] = [kSecClass:kSecClassCertificate, kSecAttrSerialNumber:serial, kSecReturnRef:true, kSecMatchLimit:kSecMatchLimitOne]
requireSuccess(SecItemCopyMatching(query as CFDictionary, &ref))
guard let ref, CFEqual(ref,cert) else { exit(1) }
var identity: SecIdentity?
requireSuccess(SecIdentityCreateWithCertificate(nil, ref as! SecCertificate, &identity))
guard let identity else { exit(1) }

var params = SecItemImportExportKeyParameters()
let passphrase = password as CFString
params.passphrase = Unmanaged.passUnretained(passphrase)
var result: CFData?
let status = withExtendedLifetime(passphrase) {
  SecItemExport(identity, .formatPKCS12, [], &params, &result)
}
requireSuccess(status)
guard let data = result as Data? else { exit(1) }
FileHandle.standardOutput.write(data.base64EncodedData())
