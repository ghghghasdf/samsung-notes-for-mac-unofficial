import Foundation
import CryptoKit

enum UpdateError: LocalizedError {
    case untrusted, invalid, damaged, inaccessible, service, storage, restart, busy, denied
    var errorDescription:String? {
        switch self {
        case .untrusted: return "배포 서명을 확인하지 못해 업데이트를 중단했어요."
        case .invalid: return "업데이트 정보가 올바르지 않아요."
        case .damaged: return "설치 파일 크기 또는 SHA-256이 일치하지 않아 설치를 중단했어요."
        case .inaccessible: return "업데이트 파일에 접근할 수 없어요. 비공개 저장소라면 GitHub 연결을 확인하세요."
        case .service: return "GitHub에 연결하지 못했어요. 잠시 후 다시 시도하세요."
        case .storage: return "키체인에 GitHub 연결을 저장하지 못했어요."
        case .restart: return "새 버전을 실행하지 못해 이전 앱을 복원했어요."
        case .busy: return "다른 창에서 앱을 업데이트하고 있어요."
        case .denied: return "응용 프로그램 폴더에 앱을 복사한 뒤 업데이트하세요. 쓰기 권한이 필요해요."
        }
    }
}

struct ReleaseInfo: Decodable {
    let product:String, platform:String, version:String, notes:String, sha256:String
    let size:Int
    var file:String { "Samsung-Notes-for-Mac-Unofficial-\(version)-arm64.dmg" }

    // Only the publisher's public verification key belongs in this repository.
    private static let publicKey = "2TQGh12wayVYLj4I6amWAjFDY7PHH02nmFcl2h5LrrI="
    private struct Envelope:Decodable { let signature:Data, payload:Data }

    static func numbers(_ text:String) -> [Int]? {
        let parts=text.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==3, parts.allSatisfy({ (1...6).contains($0.count) && ($0=="0" || $0.first != "0") && $0.utf8.allSatisfy{(48...57).contains($0)} }) else {return nil}
        return parts.compactMap{Int($0)}
    }
    static func newer(_ candidate:String, than current:String) -> Bool {
        guard let a=numbers(candidate),let b=numbers(current) else{return false}
        return b.lexicographicallyPrecedes(a)
    }
    static func verified(_ data:Data) throws -> ReleaseInfo {
        guard data.count<=65536,
              let wrapped=try? JSONDecoder().decode(Envelope.self,from:data),
              let bytes=Data(base64Encoded:publicKey),
              let key=try? Curve25519.Signing.PublicKey(rawRepresentation:bytes),
              key.isValidSignature(wrapped.signature,for:wrapped.payload) else {throw UpdateError.untrusted}
        guard let info=try? JSONDecoder().decode(ReleaseInfo.self,from:wrapped.payload),
              info.product=="local.tabnotes.reader",info.platform=="macos-arm64",
              numbers(info.version) != nil,info.notes.count<=4000,
              (1...95_000_000).contains(info.size),info.sha256.utf8.count==64,
              info.sha256.utf8.allSatisfy({(48...57).contains($0) || (97...102).contains($0)}) else{throw UpdateError.invalid}
        return info
    }

    func verifyImage(_ data:Data) throws {
        guard data.count==size, SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==sha256 else{throw UpdateError.damaged}
    }
}
