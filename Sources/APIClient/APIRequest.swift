//
//  File.swift
//
//
//  Created by Sven Andabaka on 09.01.23.
//

import Foundation
import Common
import UserStore

public protocol APIRequest: Encodable, Sendable {
    associatedtype Response: Decodable

    var resourceName: String { get }
    var method: HTTPMethod { get }
    var params: [URLQueryItem] { get }
    var body: Encodable? { get }
}

// default implementation for some fields
public extension APIRequest {
    var params: [URLQueryItem] { [] }
    var body: Encodable? { nil }
}

public struct MultipartFormDataRequest: Sendable {
    private let boundary: String = UUID().uuidString
    private var httpBody = Data()
    let url: URL
    let method: HTTPMethod

    /// - Parameter method: Most endpoints that take a form are posted to. Some, such as the profile picture, are put.
    public init(path: String, method: HTTPMethod = .post) {
        guard let baseUrl = UserSessionFactory.shared.institution?.baseURL,
              let url = URL(string: path, relativeTo: baseUrl) else {
            fatalError("Bad resourceName: \(path)")
        }
        self.url = url
        self.method = method
    }

    public mutating func addTextField(named name: String, value: String) {
        httpBody.append(textFormField(named: name, value: value))
    }

    private func textFormField(named name: String, value: String) -> String {
        var fieldString = "--\(boundary)\r\n"
        fieldString += "Content-Disposition: form-data; name=\"\(name)\"\r\n"
        fieldString += "Content-Type: text/plain; charset=ISO-8859-1\r\n"
        fieldString += "Content-Transfer-Encoding: 8bit\r\n"
        fieldString += "\r\n"
        fieldString += "\(value)\r\n"

        return fieldString
    }

    public mutating func addDataField(named name: String, filename: String?, data: Data, mimeType: String) {
        httpBody.append(dataFormField(named: name, filename: filename, data: data, mimeType: mimeType))
    }

    private func dataFormField(named name: String,
                               filename: String?,
                               data: Data,
                               mimeType: String) -> Data {
        let fieldData = NSMutableData()

        fieldData.append("--\(boundary)\r\n")
        fieldData.append("Content-Disposition: form-data; name=\"\(name)\"\(filename != nil ? "; filename=\"\(filename!)\" " : "" )\r\n")
        fieldData.append("Content-Type: \(mimeType)\r\n")
        fieldData.append("\r\n")
        fieldData.append(data)
        fieldData.append("\r\n")

        return fieldData as Data
    }

    func asURLRequest() -> URLRequest {
        var request = URLRequest(url: url)

        request.httpMethod = method.description
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        // Closing the body on a copy keeps the request reusable, a retry would otherwise send the trailer twice.
        var body = httpBody
        body.append("--\(boundary)--")
        request.httpBody = body
        return request
    }
}

public struct RawResponse: Decodable, Sendable {
    public let rawData: String
}

/// Response type for endpoints that return bytes, for example files, images or PDFs.
/// Specify it as `Response` of a request to receive the body unchanged.
public struct DataResponse: Decodable, Sendable {
    public let data: Data
}

extension NSMutableData {
    func append(_ string: String) {
        if let data = string.data(using: .utf8) {
            self.append(data)
        }
    }
}

extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}
