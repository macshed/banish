import Foundation
import Security

/// What an app's code signature says it owns.
public struct CodeInfo: Sendable, Equatable {
    public let appGroups: Set<String>
    public let sandboxed: Bool
    /// "Ad-hoc signed", "Signed", or nil when the app carries no signature.
    public let signature: String?
    public let teamID: String?
    /// Subject summary of the signing certificate ("Developer ID Application: …").
    public let signerName: String?

    public init(
        appGroups: Set<String> = [],
        sandboxed: Bool = false,
        signature: String? = nil,
        teamID: String? = nil,
        signerName: String? = nil
    ) {
        self.appGroups = appGroups
        self.sandboxed = sandboxed
        self.signature = signature
        self.teamID = teamID
        self.signerName = signerName
    }

    public static func read(_ url: URL) -> CodeInfo {
        var code: SecStaticCode?
        var info: CFDictionary?

        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code,
              SecCodeCopySigningInformation(
                  code, SecCSFlags(rawValue: kSecCSSigningInformation), &info
              ) == errSecSuccess,
              let dictionary = info as? [String: Any] else {
            return CodeInfo()
        }

        let entitlements = dictionary[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        let flags = (dictionary[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        // CS_ADHOC is 0x2; a signature without a team or identifier is ad-hoc.
        let hasIdentifier = (dictionary[kSecCodeInfoIdentifier as String] as? String)?.isEmpty == false

        let signature: String?
        if flags & 0x2 != 0 {
            signature = "Ad-hoc signed"
        } else if hasIdentifier {
            signature = "Signed"
        } else {
            signature = nil
        }

        let team = (dictionary[kSecCodeInfoTeamIdentifier as String] as? String)
            .flatMap { $0.isEmpty ? nil : $0 }
        var signer: String?
        if let certificates = dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let first = certificates.first,
           let summary = SecCertificateCopySubjectSummary(first) as String?,
           !summary.isEmpty {
            signer = summary
        }

        return CodeInfo(
            appGroups: Set(entitlements?["com.apple.security.application-groups"] as? [String] ?? []),
            sandboxed: (entitlements?["com.apple.security.app-sandbox"] as? Bool) == true,
            signature: signature,
            teamID: team,
            signerName: signer
        )
    }
}
