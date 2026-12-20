import Foundation
import CryptoKit
@main struct UpdateChecks {
    static func main() throws {
        precondition(ReleaseInfo.newer("1.10.0",than:"1.9.9"))
        precondition(!ReleaseInfo.newer("1.5.0",than:"1.5.0"))
        precondition(!ReleaseInfo.newer("1.4.9",than:"1.5.0"))
        for version in ["v1.5.0","1.02.0","1.5","../2.1.0","1.2.3-rc","1.2.-3"] {
            precondition(ReleaseInfo.numbers(version)==nil)
        }
        let invalid=Data(#"{"payload":"e30=","signature":"bWlzc2luZw=="}"#.utf8)
        precondition((try? ReleaseInfo.verified(invalid)) == nil)
        if CommandLine.arguments.count == 4 {
            let bytes=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
            let info=try ReleaseInfo.verified(bytes)
            precondition(info.version==CommandLine.arguments[3])
            var image=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))
            try info.verifyImage(image)
            image[image.startIndex] ^= 1
            do {try info.verifyImage(image);preconditionFailure("Bad checksum accepted")} catch UpdateError.damaged {}
            var record=try JSONSerialization.jsonObject(with:bytes) as! [String:String]
            record["payload"]=Data("changed".utf8).base64EncodedString()
            let modified=try JSONSerialization.data(withJSONObject:record)
            precondition((try? ReleaseInfo.verified(modified))==nil)
            print("PASS authentic signed release and rejection of changed files")
        }
        print("PASS version comparison and invalid update rejection")
    }
}
