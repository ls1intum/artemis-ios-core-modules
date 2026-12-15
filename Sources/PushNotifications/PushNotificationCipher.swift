//
//  File.swift
//
//
//  Created by Sven Andabaka on 19.02.23.
//

import Foundation
import CryptoSwift
import SwiftyBeaver
import UserStore
import Common

class PushNotificationCipher {

    /// Decrypts a push with the current key and returns it with the login session that the key belongs to.
    static func decrypt(payload: String, iv: String) -> (notification: PushNotification, sessionID: UUID)? {
        guard let decryptionKey = UserSessionFactory.shared.getCurrentNotificationDecryptionKey() else {
            return nil
        }
        let privateKey = decryptionKey.key

        // Decode IV from base64 to String
        guard let ivAsData = Data(base64Encoded: iv) else {
            return nil
        }

        let uint8Key = [UInt8](privateKey)
        let uint8Iv = [UInt8](ivAsData)

        guard let payloadAsData = Data(base64Encoded: payload) else {
            return nil
        }
        let uint8payload = [UInt8](payloadAsData)

        do {
            let decrypted = try AES(key: uint8Key, blockMode: CBC(iv: uint8Iv), padding: .pkcs7).decrypt(uint8payload)

            // Decode payload
            let decoder = JSONDecoder()

            let version = try decoder.decode(PushNotificationVersion.self, from: Data(decrypted))
            guard version.isValid else {
                throw PushNotificationVersionError.invalidVersion
            }

            return (try decoder.decode(PushNotification.self, from: Data(decrypted)), decryptionKey.sessionID)
        } catch {
            log.error("error decrypting: \(error)")
            return nil
        }
    }
}
