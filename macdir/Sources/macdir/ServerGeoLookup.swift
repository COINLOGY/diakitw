import Foundation
import MacdirCore

/// Запрос страны по адресу сервера. Отдельно от страны выхода: там спрашивают
/// «откуда я виден», здесь — «где стоит этот узел».
final class ServerGeoLookup: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
 func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                 newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
  completionHandler(nil)
 }

 static func fetch(_ address: String) async -> ServerGeo? {
  guard let url = ServerGeoRules.lookupURL(address) else { return nil }
  let configuration = URLSessionConfiguration.ephemeral
  configuration.timeoutIntervalForRequest = 8
  configuration.timeoutIntervalForResource = 8
  configuration.httpShouldSetCookies = false
  configuration.httpCookieStorage = nil
  configuration.urlCredentialStorage = nil
  configuration.urlCache = nil
  configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
  let session = URLSession(configuration: configuration, delegate: ServerGeoLookup(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  do {
   let (bytes, response) = try await session.bytes(from: url)
   guard let http = response as? HTTPURLResponse, http.statusCode == 200,
         http.expectedContentLength <= Int64(ServerGeoRules.maxBytes) else { return nil }
   var data = Data()
   for try await byte in bytes {
    try Task.checkCancellation()
    guard data.count < ServerGeoRules.maxBytes else { return nil }
    data.append(byte)
   }
   try Task.checkCancellation()
   return ServerGeoRules.decode(data, status: 200, address: address, now: Date().timeIntervalSince1970)
  } catch {
   return nil
  }
 }
}
